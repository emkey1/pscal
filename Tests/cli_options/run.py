#!/usr/bin/env python3
"""What PSCAL's programs say of themselves, and that it is true.

Every program answers -h, --help, -v and --version alike, and refuses an option that it doesn't know in two
lines. Its help names every option that its source takes and none that it refuses, and so does its manual.

  run.py [--bin DIR] [PROGRAM...]

Exit status 0 when everything is so.
"""
import argparse
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CORE = "components/pscal-core/src"
FRONT_ENDS = "components/%s/src/"

# The source that reads the command line, where the version stands, and the manual that lists the options.
PROGRAMS = {
    "pascal": ("components/pascal/src/Pascal/main.c", "pascal", "components/pascal/README.md"),
    "clike": ("components/clike/src/clike/main.c", "clike", "components/clike/README.md"),
    "clike-repl": ("components/clike/src/clike/repl.c", "clike", "components/clike/docs/clike_repl_tutorial.md"),
    "rea": ("components/rea/src/rea/main.c", "rea", "components/rea/docs/rea_programmers_guide.md"),
    "aether": ("components/rea/src/rea/main.c", "aether", "components/aether/docs/aether_manual.md"),
    "exsh": ("components/exsh/src/shell/main.c", "exsh", "components/exsh/docs/exsh_overview.md"),
    "pscalvm": (CORE + "/vm/vm_main.c", None, "components/pscal-core/docs/pscal_vm_overview.md"),
    "pscald": ("src/disassembler/main.c", None, "components/pscal-core/docs/pscalasm.md"),
    "pscalasm": ("src/disassembler/assembler_main.c", None, "components/pscal-core/docs/pscalasm.md"),
    "pscaljson2bc": ("src/tools/json2bc.c", None, "components/pscal-core/docs/pscaljson2bc.md"),
}
# Functions of pscal-core through which a program takes options, and the files they are in.
SHARED = {
    "pscalFxIsCliFlag": CORE + "/vm/vm_fx_policy.c",
    "pscalExtIsCliFlag": CORE + "/ext_builtins/plugin_loader.c",
    "pscalStepOption": CORE + "/vm/step.c",
}
# Taken, and not in the help on purpose.
UNSAID = {
    "rea": {},
    "aether": {"--verbose-errors": "the old name of --verbose-compat", "--strict": "Rea's, without effect here"},
}
# Aether is built from Rea's main.c, with this defined.
HOOKS = "PSCAL_FRONTEND_INSTALL_HOOKS"
VALUES = {"LIST": "clock", "N": "7", "--frontend NAME": "clike", "-o NAME": "errexit", "-O NAME": "extglob"}
NEEDS_A_FILE = ("--ext", "--fx-replay")  # which has to be there
OPTION = re.compile(r"--[a-z][a-z0-9-]*")

failures = 0


def check(ok, program, what, *details):
    global failures
    print("%s %s: %s" % ("PASS" if ok else "FAIL", program, what))
    if not ok:
        failures += 1
        for detail in details:
            print("     " + str(detail).rstrip().replace("\n", "\n     "))


def run(command, folder):
    done = subprocess.run(command, cwd=folder, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, timeout=120)
    return done.returncode, done.stdout.decode(errors="replace"), done.stderr.decode(errors="replace")


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as handle:
        return handle.read()


def compiled(text, defined):
    """The lines that are compiled when HOOKS is defined or not; other conditions are left alone."""
    kept, stack = [], []
    for line in text.split("\n"):
        word = re.match(r"\s*#\s*(if\w*|else|elif|endif)\b\s*(\w*)", line)
        if word and word.group(1).startswith("if"):
            stack.append(None if word.group(2) != HOOKS else (word.group(1) == "ifdef") == defined)
        elif word and word.group(1) == "endif":
            stack.pop()
        elif word and word.group(1) == "else" and stack[-1] is not None:
            stack[-1] = not stack[-1]
        elif False not in stack:
            kept.append(line)
    return "\n".join(kept)


def taken(program):
    """The long options that the program's source compares a word of its command line with."""
    text = compiled(read(PROGRAMS[program][0]), program == "aether")
    for name, path in SHARED.items():
        if name + "(" in text:
            text += re.search(r"\nbool %s\(.*?\n}" % name, read(path), re.S).group(0)
    return {quoted.rstrip("=") for quoted in re.findall(r'"(--[a-z][a-z0-9-]*=?)"', text)}


def described(text):
    """The options in a help: (name, name and value as written) in the order they stand there."""
    found = []
    for line in text.split("\n"):
        head = line[2:28].strip()
        if not re.match(r"(  -|      --)", line) or not head:
            continue
        for form in head.split(", "):
            name = re.split(r"[ =]", form)[0]
            value = re.search(r" [A-Z]+$", head)  # `-o, --output FILE`: of both, but not of letters of `set`
            found.append((name, name + value.group(0) if value and form == name and len(name) == 2 else form))
    return found


def value_of(form, folder):
    """What stands behind an option on the command line: a list of words, and whether it is part of the option."""
    name, joined, value = re.match(r"(-+[\w-]*)([ =]?)(.*)", form).groups()
    if value in ("", "[-o FILE]"):
        return [name]
    word = VALUES.get(value) or VALUES.get(form) or os.path.join(folder, "none" if name in NEEDS_A_FILE else "file")
    return [name + "=" + word] if joined == "=" else [name, word]


def ways(program, form, folder):
    """The command lines that try an option, without the program's name."""
    words = value_of(form, folder)
    if program != "exsh" or words[0].startswith("--") and words[0] != "--":
        return [words + ["--help"]]
    if words[0] == "-c":
        return [["-c", ":"]]
    if len(words[0]) > 2 and words[0] != "--":  # letters of `set`
        return [[sign + letter, "-c", ":"] for letter in words[0][1:] for sign in "-+"]
    return [["-c", "--", ":"]] if words[0] == "--" else [words + ["-c", ":"]]


def check_program(program, bin_dir, folder):
    source, component, manual = PROGRAMS[program]
    path = os.path.join(bin_dir, program)

    status, text, errors = run([path, "--help"], folder)
    check(status == 0 and not errors, program, "--help ends with status 0", status, errors)
    check(run([path, "-h"], folder) == (status, text, errors), program, "-h says the same")
    check(re.match(r"Usage: %s\b" % re.escape(program), text) and text.endswith("\n") and "\n\n\n" not in text,
          program, "the help begins with its usage", text[:200])
    wide = [line for line in text.split("\n") if len(line) > 80 or line != line.rstrip()]
    check(not wide, program, "no line of it is longer than 80", *wide)

    status, version, errors = run([path, "--version"], folder)
    check(status == 0 and not errors and 1 <= version.count("\n") <= 2, program, "--version", status, version, errors)
    check(run([path, "-v"], folder) == (status, version, errors), program, "-v says the same")
    if component:
        number = read("components/%s/VERSION" % component).split()[0]
        check(number in version, program, "the version is the one of its VERSION", number, version)

    status, out, errors = run([path, "--no-such-option"], folder)
    check(status != 0 and not out and errors.count("\n") <= 2 and program in errors and "--no-such-option" in errors,
          program, "an unknown option is refused by its name", status, out, errors)

    options = described(text)
    names = {name for name, _ in options}
    for form in dict.fromkeys(form for _, form in options):
        for words in ways(program, form, folder):
            status, out, errors = run([path] + words, folder)
            if words[0] in NEEDS_A_FILE:
                good = status != 0 and words[1] in errors
            else:
                good = status == 0 and "option" not in errors
            check(good, program, "takes " + " ".join(words[:-1]).replace(folder + "/", ""), status, out[:300], errors)

    source_takes = taken(program)
    unsaid = {name for name in source_takes if name not in OPTION.findall(text)}
    check(unsaid == set(UNSAID.get(program, {})), program, "the help names every option of " + source,
          *sorted(unsaid ^ set(UNSAID.get(program, {}))))

    page = read(manual)
    told = set(re.findall(r"(?<![\w-])--?[A-Za-z][\w-]*", page))
    letters = {name for name in names if len(name) > 2 and not name.startswith("--") and name != "-O0"}
    missing = sorted(name for name in names - letters if name != "--" and name not in told)
    check(not missing, program, "%s names every option of the help" % manual, *missing)
    # What the manual lists: the first words of a table's row or of a point.
    listed = set()
    for line in page.split("\n"):
        row = re.match(r"(?:\| |- )((?:`[^`]*`(?:, | or )?)+)", line)
        if row and OPTION.match(row.group(1).lstrip("`")):
            listed.update(OPTION.findall(row.group(1)))
    others = set()
    if manual == PROGRAMS["pscalasm"][2]:
        others = {name for name, _ in described(run([os.path.join(bin_dir, "pscald"), "--help"], folder)[1])}
    wrong = sorted(listed - set(OPTION.findall(text)) - others)
    check(not wrong, program, "%s lists none that isn't there" % manual, *wrong)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--bin", default=os.path.join(ROOT, "build", "bin"))
    parser.add_argument("programs", nargs="*", metavar="PROGRAM")
    options = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="cli_options.") as folder:
        for program in options.programs or PROGRAMS:
            if not os.path.exists(os.path.join(options.bin, program)):
                print("SKIP %s: not built" % program)
                continue
            check_program(program, os.path.abspath(options.bin), folder)
    print("%d failure(s)" % failures)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
