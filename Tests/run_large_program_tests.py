#!/usr/bin/env python3
"""Large generated programs, in every language.

Two things are checked. A routine may have more variables than one byte can count (several hundred of them, with
captures, arrays, strings, records and loops among them), and gives the same result compiled fresh, from the cache,
unoptimized and as native code. And the time to compile a program grows with its size, not with its square: a program
four times as large may take at most seven times as long.

Usage: run_large_program_tests.py [--bin DIR] [--only WORD]   (WORD: part of a test's name)
"""

import argparse
import concurrent.futures
import os
import re
import resource
import shutil
import subprocess
import sys
import tempfile

LOCALS = 700


def pascal_locals():
    n = LOCALS
    names = [f"v{i}" for i in range(n)]
    out = ["program ManyLocals;", "type TRec = record a: integer; s: string; end;", "     PInt = ^integer;",
           "var total: integer;",
           "procedure work(p0: integer; var res: integer);", "var"]
    out += [f"  {v}: integer;" for v in names]
    out += ["  arr: array[1..5] of integer;", "  rec: TRec;", "  txt: string;", "  short: string[4];",
            "  ptr: PInt;", "  d: double;", "  f: text;", "  i, last: integer;",
            "  procedure inner(k: integer);",
            "  begin", f"    last := last + k + v{n - 1};", "    txt := txt + 'x';", "    arr[2] := arr[2] + k;",
            f"    v{n - 1} := v{n - 1} + 1;", "  end;", "begin", "  last := 0; txt := 'ab'; d := 1.5;"]
    out += [f"  {v} := p0 + {i};" for i, v in enumerate(names)]
    out += ["  for i := 1 to 5 do arr[i] := i * 10;", "  rec.a := 7; rec.s := 'rec'; short := 'toolong';",
            "  new(ptr); ptr^ := 5; ptr^ := ptr^ + 1;", "  inner(3); inner(4);",
            f"  for v{n - 2} := 1 to 1000 do last := last + 1;",
            f"  i := 0; while i < 1000 do begin i := i + 1; if v{n - 3} > 5 then last := last + v{n - 3} mod 7; end;",
            "  writeln(last, ' ', txt, ' ', arr[2], ' ', rec.a, rec.s, ' ', short, ' ', ptr^, ' ', d:0:2);",
            "  dispose(ptr); res := 0;"]
    out += [f"  res := res + {v};" for v in names]
    out += ["end;", "begin", "  work(1, total);", "  writeln(total);", "end."]
    v = [1 + i for i in range(n)]
    last = 3 + v[n - 1] + 4 + v[n - 1] + 1
    v[n - 1] += 2
    last += 1000 + 1000 * (v[n - 3] % 7)
    v[n - 2] = 1000
    return "\n".join(out) + "\n", f"{last} abxx 27 7rec tool 6 1.50\n{sum(v)}\n"


def clike_locals():
    n = LOCALS
    out = ["struct Rec { int a; int b; };", "int work(int p0) {"]
    out += [f"  int v{i} = p0 + {i};" for i in range(n)]
    out += ["  int arr[5];", "  struct Rec rec;", "  str txt = \"ab\";", "  double d = 1.5;", "  int *ptr;", "  int i;",
            "  int last = 0;", "  for (i = 0; i < 5; i++) arr[i] = i * 10;", "  rec.a = 7; rec.b = 8;", f"  ptr = &v{n - 1};",
            "  *ptr = *ptr + 1;", "  arr[2] += 5;", "  for (i = 0; i < 1000; i++) { last = last + 1; if (last > 5000) break; }",
            "  i = 0; while (i < 1000) { i = i + 1; last += arr[1] % 7; }",
            '  printf("%d %s %d %d%d %.2f\\n", last, txt, arr[2], rec.a, rec.b, d);', "  int res = 0;"]
    out += [f"  res = res + v{i};" for i in range(n)]
    out += ["  return res;", "}", "int main() {", '  printf("%d\\n", work(1));', "  return 0;", "}"]
    return "\n".join(out) + "\n", f"4000 ab 25 78 1.50\n{sum(1 + i for i in range(n)) + 1}\n"


def rea_locals():
    n = LOCALS
    out = ["class Box { int a; void Box(int v) { my.a = v; } int get() { return my.a; } }", "int work(int p0) {"]
    out += [f"  int v{i} = p0 + {i};" for i in range(n)]
    out += ["  int arr[5];", "  str txt = \"ab\";", "  Box box = new Box(9);", "  int last = 0;", "  int i = 0;",
            "  for (i = 0; i < 5; i = i + 1) { arr[i] = i * 10; }",
            f"  int inner(int k) {{ v{n - 1} = v{n - 1} + 1; return v{n - 1} + k; }}",
            "  arr[2] = arr[2] + 5;", "  for (i = 0; i < 1000; i = i + 1) { last = last + 1; }",
            "  i = 0; while (i < 1000) { i = i + 1; last = last + arr[1] % 7; }",
            '  writeln(last, " ", txt, " ", arr[2], " ", box.get(), " ", inner(3));', "  int res = 0;"]
    out += [f"  res = res + v{i};" for i in range(n)]
    out += ["  return res;", "}", "writeln(work(1));"]
    return "\n".join(out) + "\n", f"4000 ab 25 9 {n + 4}\n{sum(1 + i for i in range(n)) + 1}\n"


def aether_locals():
    n = LOCALS
    out = ["type Box {", "  a: Int;", "}", "fn work(p0: Int) -> Int {"]
    out += [f"  let v{i}: Int = p0 + {i};" for i in range(n)]
    out += ["  let arr: Int[] = [0, 10, 20, 30];", '  let txt: Text = "ab";', "  let box = new Box();", "  box.a = 9;",
            "  let last: Int = 0;", "  arr[2] = arr[2] + 5;", "  loop i in 0..1000 {", "    last = last + arr[1] % 7 + i - i;", "  }",
            '  fx { println(last, " ", txt, " ", arr[2], " ", box.a); }', "  let res: Int = 0;"]
    out += [f"  res = res + v{i};" for i in range(n)]
    out += ["  ret res;", "}", "fn main() -> Void {", "  let r: Int = work(1);", "  fx { println(r); }", "}"]
    return "\n".join(out) + "\n", f"3000 ab 25 9\n{sum(1 + i for i in range(n))}\n"


LANGUAGES = {"pascal": "pas", "clike": "cl", "rea": "rea", "aether": "ae", "exsh": "sh"}
LOCAL_TESTS = {"pascal": pascal_locals, "clike": clike_locals, "rea": rea_locals, "aether": aether_locals}


# Programs of n parts, whose compile time is measured.
def grow_pascal_routines(n):
    out = ["program P; var g: integer;"]
    out += [f"procedure q{i}(a: integer);\nvar b: integer;\nbegin b := a + {i}; g := g + b; end;" for i in range(n)]
    return "\n".join(out + ["begin"] + [f"  q{i}({i});" for i in range(n)] + ["  writeln(g);", "end."])


def grow_pascal_types(n):
    out = ["program P; type"] + [f"  T{i} = record a, b{i}: integer; end;" for i in range(n)] + ["var"]
    out += [f"  r{i}: T{i};" for i in range(n)] + ["begin"] + [f"  r{i}.b{i} := {i};" for i in range(n)]
    return "\n".join(out + [f"  writeln(r{n - 1}.b{n - 1});", "end."])


def grow_clike_globals(n):
    out = [f"int v{i} = {i};" for i in range(n)] + ["int main() {", "  int g = 0;"]
    return "\n".join(out + [f"  g += v{i};" for i in range(n)] + ['  printf("%d\\n", g);', "  return 0;", "}"])


def grow_clike_structs(n):
    out = [f"struct S{i} {{ int a; int b{i}; }};\nint u{i}() {{ struct S{i} s; s.a = {i}; return s.a; }}" for i in range(n)]
    return "\n".join(out + ["int main() {", "  int g = 0;"] + [f"  g += u{i}();" for i in range(n)] +
                     ['  printf("%d\\n", g);', "  return 0;", "}"])


def grow_rea_classes(n):
    out = [f"class C{i} {{ int a; void C{i}(int v) {{ my.a = v; }} int get() {{ return my.a; }} }}" for i in range(n)]
    out += ["int g = 0;"] + [f"C{i} c{i} = new C{i}({i}); g = g + c{i}.get();" for i in range(n)]
    return "\n".join(out + ["writeln(g);"])


def grow_aether_functions(n):
    out = [f"fn q{i}(a: Int) -> Int {{\n  let b: Int = a + {i};\n  ret b;\n}}" for i in range(n)]
    out += ["fn main() -> Void {", "  let g: Int = 0;"] + [f"  g = g + q{i}({i});" for i in range(n)]
    return "\n".join(out + ["  fx { println(g); }", "}"])


def grow_shell_functions(n):
    out = [f"f{i}() {{\n  local a=$1\n  if [[ $a -gt 5 ]]; then g=$((g + a)); fi\n}}" for i in range(n)]
    return "\n".join(out + [f"f{i} {i}" for i in range(n)] + ["echo $g"])


def grow_shell_words(n):
    return "\n".join(["set --"] + ["[ a = b ] || set -- c d e f"] * (n // 10) + ["echo $#"])


# Name, language, program, its size, and what it prints at a size.
GROWTH_TESTS = [
    ("pascal-routines", "pascal", grow_pascal_routines, 3000, lambda n: n * (n - 1)),
    ("pascal-types", "pascal", grow_pascal_types, 2000, lambda n: n - 1),
    ("clike-globals", "clike", grow_clike_globals, 3000, lambda n: n * (n - 1) // 2),
    ("clike-structs", "clike", grow_clike_structs, 2000, lambda n: n * (n - 1) // 2),
    ("rea-classes", "rea", grow_rea_classes, 1000, lambda n: n * (n - 1) // 2),
    ("aether-functions", "aether", grow_aether_functions, 2000, lambda n: n * (n - 1)),
    ("exsh-functions", "exsh", grow_shell_functions, 3000, lambda n: n * (n - 1) // 2 - 15),
    ("exsh-words", "exsh", grow_shell_words, 40000, lambda n: 4),
]
GROWTH_LIMIT = 7.0


def run(command, home, timeout=240):
    env = dict(os.environ, HOME=home, TMPDIR=home)
    return subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, env=env,
                          timeout=timeout, text=True, errors="replace")


def check_locals(language, bin_dir, work, native):
    name = f"{language}-many-locals"
    home = os.path.join(work, name)
    os.makedirs(home)
    program, expected = LOCAL_TESTS[language]()
    path = os.path.join(home, f"many.{LANGUAGES[language]}")
    with open(path, "w") as handle:
        handle.write(program)
    tool = os.path.join(bin_dir, language)
    modes = [("fresh", ["--no-cache"]), ("saved", []), ("from the cache", []), ("-O0", ["--no-cache", "-O0"])]
    if native:
        modes.append(("native", ["--native"]))
    problems = []
    for mode, options in modes:
        result = run([tool, *options, path], home)
        if result.returncode != 0 or result.stdout != expected:
            problems.append(f"{name} ({mode}): status {result.returncode}, printed {result.stdout[:300]!r}, "
                            f"expected {expected!r}")
    dumped = run([tool, "--dump-bytecode-only", path], home).stdout
    if "WIDE_LOCAL" in dumped or not re.search(r"GET_LOCAL +[3-9]\d\d \(slot\)", dumped):
        problems.append(f"{name}: the listing doesn't show the slots behind 255 with their numbers")
    return name, problems


def cpu_seconds(command, home):
    before = resource.getrusage(resource.RUSAGE_CHILDREN)
    result = run(command, home)
    after = resource.getrusage(resource.RUSAGE_CHILDREN)
    return result, after.ru_utime + after.ru_stime - before.ru_utime - before.ru_stime


def check_growth(test, bin_dir, work):
    name, language, program, size, answer = test
    home = os.path.join(work, name)
    os.makedirs(home)
    times = []
    for n in (size, size * 4):
        path = os.path.join(home, f"{name}{n}.{LANGUAGES[language]}")
        with open(path, "w") as handle:
            handle.write(program(n) + "\n")
        best = None
        for _ in range(3):
            result, seconds = cpu_seconds([os.path.join(bin_dir, language), "--no-cache", path], home)
            if result.returncode != 0 or result.stdout.strip() != str(answer(n)):
                return name, [f"{name}: {n} parts: status {result.returncode}, printed {result.stdout[:300]!r}, "
                              f"expected {answer(n)}"]
            best = seconds if best is None else min(best, seconds)
        times.append(best)
    ratio = times[1] / max(times[0], 0.02)
    print(f"  {name}: {size} parts {times[0]:.2f} s, {size * 4} parts {times[1]:.2f} s", flush=True)
    if ratio > GROWTH_LIMIT:
        return name, [f"{name}: four times the program takes {ratio:.1f} times as long (at most {GROWTH_LIMIT:.0f})"]
    return name, []


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--bin", default=os.path.join(root, "build", "bin"))
    parser.add_argument("--only", default="")
    options = parser.parse_args()
    bin_dir = os.path.abspath(options.bin)
    native = shutil.which("cc") is not None and not os.environ.get("PSCAL_TEST_NO_NATIVE")
    ran, problems, skipped = 0, [], 0

    def usable(name, language):
        nonlocal skipped
        if options.only not in name:
            return False
        if os.access(os.path.join(bin_dir, language), os.X_OK):
            return True
        skipped += 1
        return False

    with tempfile.TemporaryDirectory(prefix="pscal-large-") as work:
        chosen = [language for language in LOCAL_TESTS if usable(f"{language}-many-locals", language)]
        with concurrent.futures.ThreadPoolExecutor() as pool:
            for name, found in pool.map(lambda language: check_locals(language, bin_dir, work, native), chosen):
                ran += 1
                problems += found
                print(f"{'FAIL' if found else 'ok  '} {name}", flush=True)
        # One at a time: their processor time is measured.
        for test in GROWTH_TESTS:
            if usable(test[0], test[1]):
                name, found = check_growth(test, bin_dir, work)
                ran += 1
                problems += found
                print(f"{'FAIL' if found else 'ok  '} {name}", flush=True)
    for problem in problems:
        print(problem, file=sys.stderr)
    print(f"Ran {ran} large-program test(s); {len(problems)} failure(s); {skipped} skipped")
    return 1 if problems or not ran else 0


if __name__ == "__main__":
    sys.exit(main())
