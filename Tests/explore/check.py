#!/usr/bin/env python3
"""Checks --explore of every front end that has it (the format: pscal-core's compiler/explore.h)."""
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
BIN = Path(sys.argv[1])
STAGES = {
    "pascal": ["parsed", "checked", "optimized"],
    "clike": ["parsed", "checked", "optimized", "shared"],
    "rea": ["parsed", "checked"],
    "aether": ["parsed", "checked"],
}
SAMPLES = {"pascal": "sample.pas", "clike": "sample.cl", "rea": "sample.rea", "aether": "sample.aether"}
BROKEN = {
    "pascal": "program Broken;\nvar I: Integer;\nbegin\n  I := Missing + 1;\nend.\n",
    "clike": "int main() {\n    int i = missing + 1;\n    return i;\n}\n",
    "rea": "int i = 0;\ni = missing + 1;\n",
    "aether": "fn main() -> Void {\n    let i: Int = missing + 1;\n    ret;\n}\n",
}
# Lines of each sample that do something: each has to be found again at every step.
WORKING_LINES = {
    "pascal": [16, 17, 19, 23, 24, 26, 27, 29, 30, 31, 32],
    "clike": [5, 6, 8, 12, 15, 16, 17, 19, 20, 21, 22, 23],
    "rea": [4, 9, 10, 12, 15, 17, 18, 19, 21, 22, 23, 24, 25],
    "aether": [8, 9, 11, 15, 16, 17, 18, 19, 21, 23, 24],
}
SAME_OP = {"PUSH_IMM_I8": "PUSH_IMMEDIATE_INT8"}  # the disassembler's own short name
failures = []


def check(name, ok, detail=""):
    if not ok:
        failures.append(name)
        print(f"[FAIL] {name} {str(detail)[:600]}")


def run(language, *args):
    return subprocess.run([str(BIN / language), *args], capture_output=True, cwd=HERE, timeout=60)


def explore(language, source, *options):
    with tempfile.TemporaryDirectory() as folder:
        out = Path(folder) / "steps.json"
        done = run(language, *options, f"--explore={out}", str(source))
        return done, [json.loads(line) for line in out.read_text(encoding="utf-8").splitlines()]


def steps(records, key):
    return [record for record in records if key in record]


def check_tokens(language, text, tokens):
    source = text.encode()
    starts = [0] + [i + 1 for i, byte in enumerate(source) if byte == 10]
    end = 0
    between = b""
    for token in tokens:
        at, length = token["at"], token["length"]
        check(f"{language}: tokens in order", at >= end, token)
        check(f"{language}: a token's text", source[at:at + length].decode() == token["text"], token)
        check(f"{language}: a token's place", starts[token["line"] - 1] + token["column"] - 1 == at, token)
        between += source[end:at]
        end = at + length
    between += source[end:]
    rest = re.sub(rb"\{[^}]*\}|/\*.*?\*/|//[^\n]*", b"", between, flags=re.S)
    check(f"{language}: only space and comments between tokens", not rest.strip(), rest)


def check_code(language, compiled, loaded, source):
    instructions = compiled["instructions"]
    starts = {instruction["at"] for instruction in instructions}
    end = 0
    for instruction in instructions:
        check(f"{language}: instructions follow one another", instruction["at"] == end, instruction)
        end += len(instruction["bytes"]) // 2
    starts.add(end)
    for instruction in instructions:
        if "to" in instruction:
            check(f"{language}: a jump's target", instruction["to"] in starts, instruction)
    for routine in compiled["routines"]:
        check(f"{language}: a routine's start", routine["at"] in starts, routine)
    check(f"{language}: routines", any("evensquare" in r["name"].lower() for r in compiled["routines"]), compiled["routines"])
    check(f"{language}: constants", compiled["constants"] and all("value" in c for c in compiled["constants"]))
    check(f"{language}: globals", isinstance(compiled["globals"], list))

    check(f"{language}: some instructions are fused", loaded["fused"])
    for run_ in loaded["fused"]:
        check(f"{language}: a fused run", run_["at"] in starts and run_["at"] + run_["length"] in starts, run_)

    # The disassembler lists the same instructions with the same words.
    listing = run(language, "--no-cache", "--dump-bytecode-only", source).stderr.decode()
    listed = re.findall(r"^(\d{4,})\s+(?:\||\d+)\s+(\S+) *(.*?)\s*$", listing, re.M)
    ours = [(i["at"], i["op"], i.get("operands", "").split("\n")[0].strip()) for i in instructions]
    theirs = [(int(at), SAME_OP.get(op, op), operands) for at, op, operands in listed]
    different = next(((a, b) for a, b in zip(ours, theirs) if a != b), None)
    check(f"{language}: the same as --dump-bytecode-only", ours == theirs, different or (len(ours), len(theirs)))


for language, sample in SAMPLES.items():
    done, records = explore(language, sample)
    check(f"{language}: status", done.returncode == 0, done.stderr)
    check(f"{language}: doesn't run the program", done.stdout == b"", done.stdout)
    head = records[0]
    text = (HERE / sample).read_text(encoding="utf-8")
    check(f"{language}: head", head["explore"] == 1 and head["language"] == language, head)
    check(f"{language}: text", head["text"] == text)
    check(f"{language}: end", records[-1] == {"end": True, "ok": True}, records[-1])

    tokens = steps(records, "tokens")[0]["tokens"]
    check_tokens(language, text, tokens)
    trees = steps(records, "tree")
    check(f"{language}: trees", [tree["tree"] for tree in trees] == STAGES[language], [t["tree"] for t in trees])
    lines = text.encode().split(b"\n")
    for tree in trees:
        depths = [node["depth"] for node in tree["nodes"]]
        check(f"{language}: one root, and children right below their parents",
              depths[0] == 0 and all(0 < after <= before + 1 for before, after in zip(depths, depths[1:])))
    # A statement is where it starts, not where the parser got to.
    if language == "clike":
        for node in trees[0]["nodes"]:
            start = {"IF": b"if", "FOR": b"for", "RETURN": b"return"}.get(node["node"])
            if start:
                check(f"{language}: {node['node']} at {node['line']}:{node['column']}",
                      lines[node["line"] - 1][node["column"] - 1:].startswith(start))
    for node in trees[0]["nodes"]:
        if "column" in node and "text" in node:
            # A string's place may be its quote or the text after it.
            there = lines[node["line"] - 1][node["column"] - 1:].decode(errors="replace")
            said = node["text"].splitlines()[0]
            if language == "clike" and re.match(r"\+\+|--|[-+*/%&|^]=", there):
                continue  # `i++` and `i += n` are parsed as the assignment they stand for
            check(f"{language}: a node's place", there.lstrip("'\"").lower().startswith(said.lower()), (node["node"], said, there))
    codes = steps(records, "code")
    check(f"{language}: code", [code["code"] for code in codes] == ["compiled", "loaded"])
    check_code(language, codes[0], codes[1], sample)

    for line in WORKING_LINES[language]:
        check(f"{language}: line {line} has tokens", any(token["line"] == line for token in tokens))
        for tree in trees:
            check(f"{language}: line {line} has {tree['tree']} nodes", any(n.get("line") == line for n in tree["nodes"]))
        check(f"{language}: line {line} has instructions", any(i.get("line") == line for i in codes[0]["instructions"]))

    # -O0 runs what the compiler made, one instruction at a time.
    _, plain = explore(language, sample, "-O0")
    check(f"{language}: nothing fused under -O0", steps(plain, "code")[1]["fused"] == [])

    printed = run(language, "--explore=-", sample)
    check(f"{language}: standard output", [json.loads(x) for x in printed.stdout.decode().splitlines()] == records)

    refused = run(language, "--explore=/nowhere/steps.json", sample)
    check(f"{language}: a file it can't write", refused.returncode == 1 and b"/nowhere/steps.json" in refused.stderr, refused)

    with tempfile.TemporaryDirectory() as folder:
        broken = Path(folder) / ("broken" + Path(sample).suffix)
        broken.write_text(BROKEN[language])
        done, records = explore(language, broken)
        plain = run(language, "--no-cache", str(broken))
        check(f"{language}: a broken program's status", done.returncode == plain.returncode != 0, (done, plain))
        check(f"{language}: a broken program's message", b"missing" in done.stderr.lower(), done.stderr)
        check(f"{language}: a broken program's steps",
              steps(records, "tokens") and steps(records, "tree") and not steps(records, "code"))
        check(f"{language}: a broken program's end", records[-1] == {"end": True, "ok": False}, records[-1])

    print(f"{language}: {len(tokens)} tokens, {len(trees)} trees, {len(codes[0]['instructions'])} instructions")

print("explore: " + (f"{len(failures)} failed" if failures else "all passed"))
sys.exit(1 if failures else 0)
