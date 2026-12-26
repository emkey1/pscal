#!/usr/bin/env python3
"""What a program reads when somebody types at a terminal.

Eof and Read take their input through a FILE, which reads the whole line that
was typed; Readln takes the terminal directly. Until 2026-12-26 that line was
lost, so `while not eof do readln(s)` skipped the first line and never ended
at Ctrl-D, and a Readln after a Read waited for another line. A file or a pipe
as the input never showed it.

Usage: run.py [directory with pascal, clike and rea]
"""
import os
import pty
import select
import signal
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BIN = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "build/bin").resolve()
CTRL_D = b"\x04"

LOOP = {
    "pascal": """program p; var s: string;
begin while not eof do begin readln(s); writeln('[', s, ']') end; writeln('<end>') end.
""",
    "clike": """int main() {
    str s;
    while (!eof()) { readln(s); printf("[%s]\\n", s); }
    printf("<end>\\n");
    return 0;
}
""",
    "rea": """str s;
while (!eof()) { readln(s); writeln("[", s, "]"); }
writeln("<end>");
""",
}
READ_THEN_READLN = """program p; var a: integer; s: string;
begin read(a); readln(s); writeln('<', a, '>[', s, ']') end.
"""
SCANF = """int main() {
    int n;
    str s;
    scanf(n);
    scanf(s);
    printf("<%d>[%s]\\n", n, s);
    return 0;
}
"""


class Session:
    """One program at a terminal of its own."""

    def __init__(self, language, source, home):
        path = Path(home) / f"p.{language}"
        path.write_text(source)
        self.seen = b""
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            try:
                os.environ["HOME"] = home
                os.execv(str(BIN / language), [language, "--no-cache", str(path)])
            finally:
                os._exit(127)

    def type(self, keys):
        os.write(self.fd, keys)

    def wait_for(self, text, seconds=20):
        """The text the program prints, after what was already waited for."""
        end = time.time() + seconds
        while text not in self.seen:
            ready, _, _ = select.select([self.fd], [], [], max(0, end - time.time()))
            if not ready:
                raise AssertionError(f"no {text!r}, only {self.seen!r}")
            try:
                more = os.read(self.fd, 4096)
            except OSError:  # Linux: the program has ended
                more = b""
            if not more:
                raise AssertionError(f"ended without {text!r}: {self.seen!r}")
            self.seen += more
        self.seen = self.seen.split(text, 1)[1]

    def ends(self, seconds=20):
        end = time.time() + seconds
        while time.time() < end:
            if select.select([self.fd], [], [], 0.05)[0]:
                try:
                    self.seen += os.read(self.fd, 4096)
                except OSError:
                    pass
            pid, status = os.waitpid(self.pid, os.WNOHANG)
            if pid:
                self.pid = 0
                if os.waitstatus_to_exitcode(status) != 0:
                    raise AssertionError(f"exit status {os.waitstatus_to_exitcode(status)}: {self.seen!r}")
                return
        raise AssertionError(f"still running: {self.seen!r}")

    def close(self):
        if self.pid:
            os.kill(self.pid, signal.SIGKILL)
            os.waitpid(self.pid, 0)
        os.close(self.fd)


def line_by_line(session):
    session.type(b"one\n")
    session.wait_for(b"[one]")
    session.type(b"  two\n")
    session.wait_for(b"[  two]")
    session.type(CTRL_D)
    session.wait_for(b"<end>")


def typed_ahead(session):
    session.type(b"one\n  two\n")
    session.wait_for(b"[one]")
    session.wait_for(b"[  two]")
    session.type(CTRL_D)
    session.wait_for(b"<end>")


def ends_at_once(session):
    time.sleep(0.5)
    session.type(CTRL_D)
    session.wait_for(b"<end>")


def rest_of_the_line(session):
    session.type(b"12 hello\n")
    session.wait_for(b"<12>[ hello]")


def number_and_word(session):
    session.type(b"  12\n")
    session.type(b"   word\n")
    session.wait_for(b"<12>[word]")


def main():
    for language in LOOP:
        if not os.access(BIN / language, os.X_OK):
            sys.exit(f"no {BIN / language}")
    cases = [(f"{language}, {steps.__name__}", language, LOOP[language], steps)
             for language in LOOP for steps in (line_by_line, typed_ahead, ends_at_once)]
    cases.append(("pascal, read and then readln", "pascal", READ_THEN_READLN, rest_of_the_line))
    cases.append(("clike, scanf twice", "clike", SCANF, number_and_word))
    failed = 0
    for name, language, source, steps in cases:
        with tempfile.TemporaryDirectory() as home:
            session = Session(language, source, home)
            try:
                steps(session)
                session.ends()
                print(f"[PASS] {name}")
            except AssertionError as problem:
                failed += 1
                print(f"[FAIL] {name}: {problem}")
            finally:
                session.close()
    print(f"Ran {len(cases)} terminal input test(s); {failed} failure(s)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
