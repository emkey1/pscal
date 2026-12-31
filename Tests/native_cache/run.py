#!/usr/bin/env python3
"""A program compiled with --native is never given another program's library, Ctrl-C ends one that is being compiled,
and a shell script is not compiled at all.

The compiled libraries are kept in one folder and found by a name made from the
program. The C has small arrays' bounds, elements' and fields' types written
into it, none of which is in the bytecode: once the name left them out, a
program whose record field had gone from longint to byte still ran with the
longint's library, and gave its result.

usage: run.py [--bin DIR]
"""
import argparse
import os
import signal
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

FIELD = """program p;
type r = record a: %s; end;
function f(x: longint): longint; var v: r; begin v.a := x + 1; f := v.a; end;
begin writeln(f(70000)); end.
"""
ELEMENT = """program p;
type t = %s;
function f(n: longint): longint;
var a: array[1..3] of t; i, s: longint;
begin
  s := 0;
  for i := 1 to 3 do a[i] := n;
  for i := 1 to 3 do s := s + a[i];
  f := s;
end;
begin writeln(f(70000)); end.
"""
RANGE = """program p;
function f(n: longint): longint;
var a: array[%s] of longint; i, s: longint;
begin
  s := 0;
  for i := 200 to n do a[i] := i;
  for i := 200 to n do s := s + a[i];
  f := s;
end;
begin writeln(f(250)); end.
"""
CLIKE = """int f(int n) {
  int a[%s]; int i; int s = 0;
  for (i = 0; i < n; i++) a[i] = i;
  for (i = 0; i < n; i++) s = s + a[i];
  return s;
}
int main() { printf("%%d\\n", f(300)); return 0; }
"""
REA = """int f(int n) {
  int a[%s]; int s = 0;
  for (int i = 0; i < n; i++) a[i] = i;
  for (int i = 0; i < n; i++) s = s + a[i];
  return s;
}
writeln(f(300));
"""

# Two programs that differ in one declaration, in one cache.
PAIRS = [
    ("a record field's type", "pascal", "pas", FIELD, "longint", "byte"),
    ("an element's type", "pascal", "pas", ELEMENT, "longint", "word"),
    ("an array's bounds", "pascal", "pas", RANGE, "200..300", "200..249"),
    ("an array's size in CLike", "clike", "cl", CLIKE, "300", "299"),
    ("an array's size in Rea", "rea", "rea", REA, "300", "299"),
]

# A type's name can be in the type table twice. A program loaded from the
# bytecode cache has to be the same program as when it was compiled: with
# another definition, or another library to compile, it isn't.
AGAIN = [
    ("a class", "rea", "rea", """class Animal {
  int legs = 4;
  str name = "none";
  str speak() { return "..."; }
}
class Dog extends Animal {
  int age = 3;
  Animal friend = nil;
  str speak() { return "Woof"; }
}
Dog d = new Dog();
d.friend = new Animal();
writeln(d.name, " ", d.legs, " ", d.age, " ", d.speak(), " ", d.friend.legs);
"""),
    ("a recursive record", "aether", "aether", """type Node {
    value: Int = 1;
    children: Node[];
}
fn total(n: Node) -> Int {
    let sum: Int = n.value;
    loop i in 0..length(n.children) { sum = sum + total(n.children[i]); }
    ret sum;
}
fn main() -> Void {
    let leaf: Node = new Node();
    leaf.value = 3;
    let root: Node = new Node();
    root.children = [leaf, new Node()];
    fx { println(total(root)); }
}
"""),
    ("a record that names itself", "pascal", "pas", """program p;
type
  link = ^node;
  node = record v: longint; next: link; end;
var a, b: link; s: longint;
begin
  new(a); new(b); a^.v := 1; a^.next := b; b^.v := 2; b^.next := nil;
  s := 0; while a <> nil do begin s := s + a^.v; a := a^.next; end;
  writeln(s);
end.
"""),
]

# Ctrl-C while the C compiler is at work: the front end ends of it, as it would a moment later. It passed over the
# key, took the compiler for a broken one and ran the program in the VM.
INTERRUPTED = [
    ("pascal", "pas", "begin writeln('ran'); end.\n"),
    ("clike", "cl", 'int main() { printf("ran\\n"); return 0; }\n'),
    ("rea", "rea", 'writeln("ran");\n'),
    ("aether", "aether", 'fn main() -> Void { fx { println("ran"); } }\n'),
]

# A shell script runs in the VM whatever is asked for: its time goes into functions of the shell's, which C would call
# as the VM does, and a script of 350 lines took half a minute to compile.
SHELL = "n=0; for w in a b c; do n=$((n + 1)); done; echo $n $w\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--bin", default=os.environ.get("PSCAL_BIN_DIR") or os.path.join(ROOT, "build", "bin"))
    bin_dir = os.path.abspath(parser.parse_args().bin)

    with tempfile.TemporaryDirectory(prefix="native_cache.") as work:
        # The libraries' speed is not looked at, and unoptimised ones are made in a third of the time.
        compiler = os.path.join(work, "cc")
        with open(compiler, "w") as out:
            out.write('#!/bin/sh\nexec %s "$@" -O0\n' % (os.environ.get("CC") or "cc"))
        os.chmod(compiler, 0o755)

        def run(home, lang, source, *options):
            log = os.path.join(home, "log")
            environment = dict(os.environ, HOME=home, TMPDIR=home, PSCAL_CC=compiler, PSCAL_NATIVE_LOG=log,
                               PSCAL_NATIVE_CACHE=os.path.join(home, "native"), PSCAL_NATIVE_JOBS="1")
            done = subprocess.run([os.path.join(bin_dir, lang), *options, source], cwd=home, env=environment,
                                  stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  timeout=300)
            text = done.stdout.decode("latin-1")
            ran = open(log).read().split("\n")[:-1] if os.path.exists(log) else []
            if ran:
                os.unlink(log)
            return done.returncode, text, ran

        def libraries(home):
            folder = os.path.join(home, "native")
            return len([n for n in os.listdir(folder) if n.endswith(".so")]) if os.path.isdir(folder) else 0

        def pair(number):
            what, lang, ext, text, first, second = PAIRS[number]
            home = os.path.join(work, "pair%d" % number)
            os.mkdir(home)
            source = os.path.join(home, "p." + ext)
            faults, results = [], []
            for declared in (first, second):
                with open(source, "w") as out:
                    out.write(text % declared)
                in_vm = run(home, lang, source, "--no-cache")
                native = run(home, lang, source, "--no-cache", "--native")
                results.append(in_vm[:2])
                if native[2] != ["native"]:
                    faults.append("%s: did not run translated: %s" % (declared, native))
                if native[:2] != in_vm[:2]:
                    faults.append("%s: %r in the VM, %r translated" % (declared, in_vm[:2], native[:2]))
            if results[0] == results[1]:
                faults.append("the two programs give the same: this pair tests nothing")
            if not faults and libraries(home) != 2:
                faults.append("%d libraries for two programs" % libraries(home))
            return "%s, %s then %s" % (what, first, second), faults

        def again(number):
            what, lang, ext, text = AGAIN[number]
            home = os.path.join(work, "again%d" % number)
            os.mkdir(home)
            source = os.path.join(home, "p." + ext)
            with open(source, "w") as out:
                out.write(text)
            os.utime(source, (1, 1))
            faults, results = [], [run(home, lang, source, "--native") for _ in range(2)]
            if not any(name.endswith(".bc") for _, _, names in os.walk(home) for name in names):
                faults.append("nothing in the bytecode cache")
            if results[0][0] != 0 or results[0][2] != ["native"] or results[0] != results[1]:
                faults.append("compiled %r, from the cache %r" % (results[0], results[1]))
            if not faults and libraries(home) != 1:
                faults.append("%d libraries for one program" % libraries(home))
            return "%s, compiled and from the bytecode cache" % what, faults

        def interrupted(case):
            lang, ext, text = case
            home = os.path.join(work, "interrupted-" + lang)
            os.mkdir(home)
            source = os.path.join(home, "p." + ext)
            with open(source, "w") as out:
                out.write(text)
            slow = os.path.join(home, "cc")
            with open(slow, "w") as out:
                out.write('#!/bin/sh\necho $$ > "$HOME/at.work.$$"\nexec sleep 60\n')
            os.chmod(slow, 0o755)
            environment = dict(os.environ, HOME=home, TMPDIR=home, PSCAL_CC=slow, PSCAL_NATIVE_JOBS="2",
                               PSCAL_NATIVE_CACHE=os.path.join(home, "native"))

            def compilers():
                return [int(name.split(".")[-1]) for name in os.listdir(home) if name.startswith("at.work.")]

            def alive(pid):
                try:
                    os.kill(pid, 0)
                except ProcessLookupError:
                    return False
                return True

            faults = []
            # A group of its own, which the key goes to: the front end, the shell it has started and what that runs.
            printed = os.path.join(home, "out")
            with open(printed, "wb") as out:
                program = subprocess.Popen([os.path.join(bin_dir, lang), "--no-cache", "--native", source], cwd=home,
                                           env=environment, stdin=subprocess.DEVNULL, stdout=out,
                                           stderr=subprocess.STDOUT, start_new_session=True)
            until = time.monotonic() + 60
            while len(compilers()) < 2 and program.poll() is None and time.monotonic() < until:
                time.sleep(0.02)
            started = compilers()
            if len(started) < 2:
                faults.append("%d compilers started, want 2" % len(started))
            os.killpg(program.pid, signal.SIGINT)
            try:
                program.wait(timeout=30)
            except subprocess.TimeoutExpired:
                program.kill()
                program.wait()
                faults.append("still there 30 s after the key")
            text = open(printed, encoding="latin-1").read()
            if program.returncode != -signal.SIGINT or text:
                faults.append("ended with %d and wrote %r, want SIGINT and nothing" % (program.returncode, text))
            until = time.monotonic() + 10
            while any(map(alive, started)) and time.monotonic() < until:
                time.sleep(0.02)
            for pid in filter(alive, started):
                faults.append("a compiler went on")
                os.kill(pid, signal.SIGKILL)
            folder = os.path.join(home, "native")
            left = sorted(os.listdir(folder)) if os.path.isdir(folder) else []
            if left:
                faults.append("left in the cache: %s" % left)
            return "Ctrl-C while %s compiles" % lang, faults

        def shell(options):
            home = os.path.join(work, "shell" + "".join(options))
            os.mkdir(home)
            source, tool, called = (os.path.join(home, name) for name in ("p.sh", "tool", "called"))
            with open(source, "w") as out:
                out.write(SHELL)
            spy = os.path.join(home, "cc")
            with open(spy, "w") as out:
                out.write('#!/bin/sh\n: > "%s"\nexit 1\n' % called)
            os.chmod(spy, 0o755)
            environment = dict(os.environ, HOME=home, TMPDIR=home, PSCAL_CC=spy,
                               PSCAL_NATIVE_CACHE=os.path.join(home, "native"))

            def start(*words):
                done = subprocess.run(words, cwd=home, env=environment, stdin=subprocess.DEVNULL,
                                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=60)
                return done.returncode, done.stdout.decode("latin-1")

            exsh, faults = os.path.join(bin_dir, "exsh"), []
            if options == ("--build",):
                wrote = start(exsh, "--build", source, "-o", tool)
                if wrote[0] != 0:
                    faults.append("--build: %r" % (wrote,))
                got = start(tool) if os.path.exists(tool) else None
            else:
                got = start(exsh, *options, *([SHELL] if "-c" in options else [source]))
            if got != (0, "3 c\n"):
                faults.append("got %r" % (got,))
            if os.path.exists(called) or os.path.exists(os.path.join(home, "native")):
                faults.append("the C compiler was called")
            return "exsh %s compiles nothing" % " ".join(options), faults

        with ThreadPoolExecutor(4) as pool:
            results = (list(pool.map(pair, range(len(PAIRS)))) + list(pool.map(again, range(len(AGAIN)))) +
                       list(pool.map(interrupted, INTERRUPTED)) +
                       list(pool.map(shell, [("--native",), ("--native", "-c"), ("--build",)])))
    failures = 0
    for what, faults in results:
        print("[%s] %s" % ("FAIL" if faults else "PASS", what))
        for fault in faults:
            print("       " + fault)
        failures += bool(faults)
    print("Ran %d native cache test(s); %d failure(s)" % (len(results), failures))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
