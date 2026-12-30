#!/usr/bin/env python3
"""A value behaves the same wherever it lies.

Each line of uses.txt is something a Pascal program does with a value, `@` standing for
the value. The same line is run on a variable of the routine's own, a global one, a
parameter by `var`, by value and by `const`, a variable and a parameter of the routine
around it, a field of a record, an element of an array, what a pointer points to, a
variable that has the name of something else, and more of the kind. All of them have to
print what the line says.

  run.py PASCAL [--native] [--every N] [--only TEXT] [--place TEXT] [--jobs N] [--show] [--single] [--print]

A program holds all the lines for values of one type in one kind of place, and is run as
it is and with -O0. When it goes wrong, or with --single, each line gets a program of its
own. --native translates the programs to C and runs only that. --every takes one in N of
the places, others for each type, --only the lines with TEXT in them, --place the places
so named. --show prints what the lines without an expected output (`=> ?`) print, --print
the programs.
"""
import argparse
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
UNITS = os.path.join(HERE, "..", "..", "lib", "pascal")

# A place: its name, what the program's own part does, the declarations a use needs for
# itself, and those all of them share. T is the type, INIT the statements that give the
# value and USE the line itself, both with the value they are about; LOCALS are the
# variables the lines use.
LOCALS = "i, j, n: integer; s: string"
HOLDER = "type H = record a: integer; v: T; b: integer end;"
METHODS = "type H = record a: integer; v: T; METHODS b: integer end;"
PLACES = [
    ("own", "run", "procedure run; var v: T; LOCALS; begin INIT(v); USE(v) end;", ""),
    ("global", "run", "var v: T;\nprocedure run; var LOCALS; begin INIT(v); USE(v) end;", ""),
    ("in the program's own part", "INIT(v); USE(v)", "var v: T; LOCALS;", ""),
    ("var", "go", "procedure run(var v: T); var LOCALS; begin USE(v) end;\n"
                  "procedure go; var w: T; begin INIT(w); run(w) end;", ""),
    ("var, twice", "go", "procedure run(var v: T); var LOCALS; begin USE(v) end;\n"
                         "procedure between(var u: T); begin run(u) end;\n"
                         "procedure go; var w: T; begin INIT(w); between(w) end;", ""),
    ("by value", "go", "procedure run(v: T); var LOCALS; begin USE(v) end;\n"
                       "procedure go; var w: T; begin INIT(w); run(w) end;", ""),
    ("const", "go", "procedure run(const v: T); var LOCALS; begin USE(v) end;\n"
                    "procedure go; var w: T; begin INIT(w); run(w) end;", ""),
    ("of the routine around", "go", "procedure go; var v: T;\n  procedure run; var LOCALS; begin USE(v) end;\n"
                                    "begin INIT(v); run end;", ""),
    ("var of the routine around", "INIT(w); go(w)",
     "procedure go(var v: T);\n  procedure run; var LOCALS; begin USE(v) end;\nbegin run end;\nvar w: T;", ""),
    ("var two routines out", "INIT(w); go(w)",
     "procedure go(var v: T);\n  procedure mid;\n    procedure run; var LOCALS; begin USE(v) end;\n"
     "  begin run end;\nbegin mid end;\nvar w: T;", ""),
    ("by value of the routine around", "INIT(w); go(w)",
     "procedure go(v: T);\n  procedure run; var LOCALS; begin USE(v) end;\nbegin run end;\nvar w: T;", ""),
    ("const of the routine around", "INIT(w); go(w)",
     "procedure go(const v: T);\n  procedure run; var LOCALS; begin USE(v) end;\nbegin run end;\nvar w: T;", ""),
    ("field", "run", "procedure run; var h: H; LOCALS; begin INIT(h.v); USE(h.v) end;", HOLDER),
    ("field of a var", "INIT(w.v); run(w)", "procedure run(var h: H); var LOCALS; begin USE(h.v) end;\nvar w: H;", HOLDER),
    ("field of a var around", "INIT(w.v); go(w)",
     "procedure go(var h: H);\n  procedure run; var LOCALS; begin USE(h.v) end;\nbegin run end;\nvar w: H;", HOLDER),
    ("field by with", "run", "procedure run; var h: H; LOCALS; begin INIT(h.v); with h do begin USE(v) end end;", HOLDER),
    ("field by with, the pointer gone", "run",
     "procedure run; var q: P; LOCALS; begin new(q); INIT(q^.v); with q^ do begin q := nil; USE(v) end end;", HOLDER + " P = ^H;"),
    ("field by with in a with", "run",
     "procedure run; var q: P; LOCALS; begin new(q); new(q^.o); INIT(q^.o^.v); with q^ do with o^ do begin q := nil; USE(v) end end;",
     "type P = ^H; H = record a: integer; o: ^K end; K = record b: integer; v: T end;"),
    ("field by with of what a function gives", "run",
     "function get: H; begin get.a := 1; INIT(get.v) end;\nprocedure run; var LOCALS; begin with get do begin USE(v) end end;", HOLDER),
    ("field in a method", "INIT(w.v); w.run", "procedure H.run; var LOCALS; begin USE(v) end;\nvar w: H;", METHODS),
    ("field by with in a method", "INIT(w.rows[1].v); w.run",
     "procedure H.run; var LOCALS; begin i := 1; with rows[i] do begin USE(v) end end;\nvar w: H;",
     "type R = record v: T; b: integer end; H = record a: integer; rows: array[1..2] of R; METHODS end;"),
    ("element", "run", "procedure run; var e: A; LOCALS; begin INIT(e[2]); USE(e[2]) end;", "type A = array[1..3] of T;"),
    ("element of a var", "INIT(w[2]); run(w, 2)",
     "procedure run(var e: A; k: integer); var LOCALS; begin USE(e[k]) end;\nvar w: A;", "type A = array[1..3] of T;"),
    ("element of a dynamic array", "run",
     "procedure run; var e: A; LOCALS; begin setlength(e, 3); INIT(e[1]); USE(e[1]) end;", "type A = array of T;"),
    ("element of an open array", "INIT(w[2]); run(w)",
     "procedure run(var e: array of T); var LOCALS; begin USE(e[1]) end;\nvar w: A;", "type A = array[1..3] of T;"),
    ("element by two indices", "run(2)",
     "procedure run(k: integer); var e: A; LOCALS; begin INIT(e[2, 1]); USE(e[k, 1]) end;", "type A = array[1..2, 1..3] of T;"),
    ("behind a pointer", "run", "procedure run; var q: P; LOCALS; begin new(q); INIT(q^); USE(q^) end;", "type P = ^T;"),
    ("address of a variable", "run", "var w: T;\nprocedure run; var q: P; LOCALS; begin INIT(w); q := @w; USE(q^) end;", "type P = ^T;"),
    ("address of an element", "run",
     "var w: A;\nprocedure run; var q: P; LOCALS; begin INIT(w[2]); q := @w[2]; USE(q^) end;", "type P = ^T; A = array[1..3] of T;"),
    ("field behind a pointer", "run",
     "procedure run; var q: P; LOCALS; begin new(q); INIT(q^.v); USE(q^.v) end;", HOLDER + " P = ^H;"),
    ("var, inline", "go", "procedure run(var v: T); inline; begin USE(v) end;\n"
                          "procedure go; var w: T; begin INIT(w); run(w) end;", "var LOCALS;"),
    ("by value, inline", "go", "procedure run(v: T); inline; begin USE(v) end;\n"
                               "procedure go; var w: T; begin INIT(w); run(w) end;", "var LOCALS;"),
    ("const, inline", "go", "procedure run(const v: T); inline; begin USE(v) end;\n"
                            "procedure go; var w: T; begin INIT(w); run(w) end;", "var LOCALS;"),
    ("var, inline, among names of the caller's", "go",
     "procedure run(var v: T); inline; begin USE(v) end;\n"
     "procedure go; var w: T; v, i, j, s, gn, sum: record q: integer end; const n = 'n'; begin INIT(w); run(w) end;", "var LOCALS;"),
    ("var, inline, with variables of its own", "go",
     "procedure run(var v: T); inline; var LOCALS; begin USE(v) end;\n"
     "procedure go; var w: T; v, i, j, n, s: record q: integer end; begin INIT(w); run(w) end;", ""),
    ("field, in a routine inside a method", "INIT(w.v); w.run",
     "procedure H.run; var LOCALS; procedure inside; begin USE(v) end; begin inside end;\nvar w: H;", METHODS),
    ("field by with, in a routine inside a method", "INIT(w.rows[2].v); w.run",
     "procedure H.run;\n  procedure inside; var LOCALS; begin i := 2; with rows[i] do begin USE(v) end end;\n"
     "begin inside end;\nvar w: H;",
     "type R = record v: T; b: integer end; H = record a: integer; rows: array[1..2] of R; METHODS end;"),
    ("field in an inline method", "go",
     "procedure H.run; begin USE(v) end;\nprocedure go; var w: H; begin INIT(w.v); w.run end;", METHODS.replace("METHODS", "INLINES") + " var LOCALS;"),
    ("absolute", "run", "procedure run; var w: T; v: T absolute w; LOCALS; begin INIT(w); USE(v) end;", ""),
    ("result", "w := f", "function f: T; var LOCALS; begin INIT(result); USE(result) end;\nvar w: T;", ""),
]
# What else a variable's name may mean outside the routine.
for other, declared in [("a type", "type v = record q: integer end;"), ("another variable", "var v: double;"),
                        ("a constant", "const v = 'text';"), ("a value of a type", "type TOther = (u1, v, u2);"),
                        ("a function", "function v: string; begin v := 'f' end;"),
                        ("a procedure", "procedure v(a: integer); begin end;"), ("a built-in", None), ("a built-in type", None)]:
    name = {"a built-in": "hi", "a built-in type": "shortint"}.get(other, "v")
    PLACES += [
        ("own, named like " + other, "run", "procedure run; var %s: T; LOCALS; begin INIT(%s); USE(%s) end;" % (name, name, name), declared or ""),
        ("var, named like " + other, "go",
         "procedure run(var %s: T); var LOCALS; begin USE(%s) end;\nprocedure go; var w: T; begin INIT(w); run(w) end;" % (name, name), declared or ""),
        ("field by with, named like " + other, "run",
         "procedure run; var h: H; LOCALS; begin INIT(h.%s); with h do begin USE(%s) end end;" % (name, name),
         HOLDER.replace("v:", name + ":") + "\n" + (declared or "")),
        ("field in a method, named like " + other, "INIT(w.%s); w.run" % name,
         "procedure H.run; var LOCALS; begin USE(%s) end;\nvar w: H;" % name, METHODS.replace("v:", name + ":") + "\n" + (declared or "")),
        ("of the routine around, named like " + other, "go",
         "procedure go; var %s: T;\n  procedure run; var LOCALS; begin USE(%s) end;\nbegin INIT(%s); run end;" % (name, name, name), declared or ""),
    ]
# Places whose value a program can't change.
READ_ONLY = {"const", "const of the routine around", "const, inline"}
# The names a use declares outside its routines, which differ from use to use.
OWN_NAMES = r"\b(run|go|mid|between|f|get|w)\b"


def uses(path):
    """The types with their first values, and the lines: (number, type, flags, use, expected)."""
    head, types, out, current = [], {}, [], None
    lines = open(path, encoding="utf-8").read().split("\n")
    for number, line in enumerate(lines, 1):
        if line.startswith("|"):
            head.append(line[1:].strip())
        elif line.startswith("# ") or not line.strip():
            continue
        elif line.startswith("== "):
            name, start = line[3:].split(" := ", 1)
            types[name] = start
            current = name
        else:
            use, _, want = line.partition(" => ")
            reads = not use.startswith("! ")
            out.append((number, current, reads, use[0 if reads else 2:].strip(), want))
    return "\n".join(head), types, out


def program(head, kind, start, place, lines):
    """One program for these lines, which prints ~NUMBER after each of them."""
    where, main, code, shared = place
    names = OWN_NAMES
    if where in ("global", "in the program's own part"):
        names = r"\b(run|v)\b"

    def filled(text, number, use):
        def put(match):
            text = {"INIT": start, "USE": use}[match.group(1)]
            return text.replace("@@", "\0").replace("@", match.group(2)).replace("\0", "@")
        text = re.sub(names, lambda m: "%s%d" % (m.group(1), number), text).replace("LOCALS", LOCALS)
        return re.sub(r"\b(INIT|USE)\(([^()]*)\)", put, re.sub(r"\bT\b", kind, text))

    for word, how in ("METHODS", ""), ("INLINES", " inline;"):
        shared = shared.replace(word, " ".join("procedure run%d;%s" % (number, how) for number, use, want in lines))
    shared = shared.replace("LOCALS", LOCALS)
    parts = ["program places;", "{$mode objfpc}{$H+}{$modeswitch advancedrecords}", head, re.sub(r"\bT\b", kind, shared)]
    parts += [filled(code, number, use) for number, use, want in lines]
    parts.append("begin")
    parts += ["  fresh; %s; writeln('~%d');" % (filled(main, number, use), number) for number, use, want in lines]
    return "\n".join(p for p in parts if p) + "\nend.\n"


def run(binary, text, options):
    with tempfile.TemporaryDirectory(prefix="value_places.") as folder:
        path = os.path.join(folder, "p.pas")
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        try:
            done = subprocess.run([binary, "--no-cache", *options, path], capture_output=True, stdin=subprocess.DEVNULL, cwd=folder,
                                  env={"PASCAL_LIB_DIR": UNITS, **os.environ}, timeout=float(os.environ.get("TEST_TIMEOUT", "60")))
        except subprocess.TimeoutExpired:
            return "", "ran too long", 1
    return done.stdout.decode("utf-8", "replace"), done.stderr.decode("utf-8", "replace"), done.returncode


def shown(text):
    return text.rstrip("\n").replace("\n", "|")


def check(binary, head, types, kind, place, lines, options, single):
    """What went wrong: (number, use, wanted, printed, message)."""
    alone = [x for x in lines if single or "[status" in x[2] or place[0] == "in the program's own part"]
    together = [x for x in lines if x not in alone]
    wrong, count = [], 0
    if together:
        count += 1
        out, err, status = run(binary, program(head, kind, types[kind], place, together), options)
        parts = dict((int(n), shown(text)) for text, n in re.findall(r"(.*?)~(\d+)\n", out, re.S))
        off = [(n, use, want, parts.get(n, "nothing"), "") for n, use, want in together if want != "?" and parts.get(n) != want]
        if status or err.strip() or off:
            alone, wrong = lines, off
    one_by_one = []
    for line in alone:
        count += 1
        number, use, want = line
        out, err, status = run(binary, program(head, kind, types[kind], place, [line]), options)
        got = shown(re.sub(r"~%d\n" % number, "", out))
        if status or err.strip():
            got += (" " if got else "") + "[status %d]" % status
        if want != "?" and got != want:
            one_by_one.append((number, use, want, got, err.strip().split("\n")[0]))
        elif want == "?" and place[0] == "own":
            print("%d: %s => %s" % (number, use, got))
    if together and len(alone) == len(lines) and not one_by_one:
        wrong = wrong or [(together[0][0], together[0][1], "[status 0]", "[status %d]" % status, err.strip().split("\n")[0])]
        return [(n, use + "   (right in a program of its own)", want, got, message) for n, use, want, got, message in wrong], count
    return one_by_one or wrong, count


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("pascal")
    p.add_argument("--native", action="store_true")
    p.add_argument("--only", default="")
    p.add_argument("--place", default="")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    p.add_argument("--show", action="store_true")
    p.add_argument("--single", action="store_true", help="a program for each line")
    p.add_argument("--print", action="store_true", help="print the programs instead of running them")
    p.add_argument("--every", type=int, default=1, help="only every Nth kind of place for a type, for a slow build")
    p.add_argument("--uses", default=os.path.join(HERE, "uses.txt"))
    args = p.parse_args()
    binary = os.path.abspath(args.pascal)
    head, types, table = uses(args.uses)
    ways = [("translated to C: ", ["--native"])] if args.native else [("", []), ("-O0: ", ["-O0"])]
    jobs, seen = [], set()
    for at, kind in enumerate(types):
        for where, place in enumerate(PLACES):
            if args.place not in place[0] or (at + where) % args.every:
                continue
            lines = [(number, use, want) for number, of, reads, use, want in table
                     if of == kind and args.only in use + " " + kind and (reads or place[0] not in READ_ONLY) and
                     (want != "?" or args.show)]
            if not lines:
                continue
            seen.update(line[0] for line in lines)
            if args.print:
                print("{ %s, %s }\n%s" % (kind, place[0], program(head, kind, types[kind], place, lines)))
                continue
            jobs += [(kind, place, lines, way) for way in ways]
    if args.print:
        return 0
    wrong = programs = tried = 0
    with ThreadPoolExecutor(args.jobs) as pool:
        results = pool.map(lambda j: check(binary, head, types, j[0], j[1], j[2], j[3][1], args.single), jobs)
        for (kind, place, lines, (way, _)), (failed, count) in zip(jobs, results):
            programs += count
            tried += len(lines)
            wrong += len(failed)
            for number, use, want, got, message in failed:
                print("[FAIL] %sline %d, %s, %s: %s\n    prints  %s\n    must be %s" % (way, number, kind, place[0], use, got[:300], want[:300]))
                if message:
                    print("    " + message[:300])
    print("%d uses, %d with their places, in %d programs, %d wrong" % (len(seen), tried, programs, wrong))
    return 1 if wrong or not tried else 0


if __name__ == "__main__":
    sys.exit(main())
