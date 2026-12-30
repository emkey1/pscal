#!/usr/bin/env python3
"""What a program reads when somebody types at a terminal.

Eof and Read take their input through a FILE, which reads the whole line that
was typed; Readln takes the terminal directly. Until 2026-12-26 that line was
lost, so `while not eof do readln(s)` skipped the first line and never ended
at Ctrl-D, and a Readln after a Read waited for another line. A file or a pipe
as the input never showed it.

What is typed while a program works is shown, can be corrected, and may be
Ctrl-D. Every read used to leave line mode until the next one, for programs
that never ask for a key too: that Ctrl-D was a character on Linux, and the
program waited for ever.

The last tests are about what the terminal gets: text in the colours that a
program puts into TextAttr, and what a text window clears. An assignment to
TextAttr used to do nothing in Pascal, ClrScr in a window emptied the whole
screen, WhereX straight after GotoXY told the place before, and the terminal
went on scrolling the window's rows after the program.

Usage: run.py [directory with pascal, clike and rea]
"""
import fcntl
import os
import pty
import re
import select
import signal
import struct
import sys
import tempfile
import termios
import time
import unicodedata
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
# The same, and each line takes a while. (Colours alone make no program for the screen.)
SLOW_LOOP = {
    "pascal": """program p; var s: string;
begin textcolor(2); while not eof do begin readln(s); writeln('[', s, ']'); delay(700) end; writeln('<end>') end.
""",
    "clike": """int main() {
    str s;
    while (!eof()) { readln(s); printf("[%s]\\n", s); delay(700); }
    printf("<end>\\n");
    return 0;
}
""",
    "rea": """str s;
while (!eof()) { readln(s); writeln("[", s, "]"); delay(700); }
writeln("<end>");
""",
}
KEYS = """program p; var s: string; c: char;
begin readln(s); writeln('[', s, ']'); delay(700); c := readkey; writeln('(', c, ')') end.
"""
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
COLOURS = {
    "pascal": """program p; uses crt;
begin
  writeln('a'); TextAttr := $1E; writeln('b'); TextColor(Red); writeln('c'); TextAttr := TextAttr xor 3; writeln('d=', TextAttr)
end.
""",
    "rea": """#import "crt"
writeln("a"); CRT.TextAttr = 30; writeln("b"); textcolor(CRT.Red); writeln("c"); CRT.TextAttr = CRT.TextAttr ^ 3; writeln("d=", CRT.TextAttr);
""",
}
# Two windows side by side: each wraps, scrolls and moves lines in its own columns only.
WINDOWS = """program p; uses crt;
var row: integer; s: string;
begin
  ClrScr;
  for row := 1 to 8 do begin GotoXY(1, row); write('....................') end;
  Window(3, 2, 7, 5); TextBackground(1); ClrScr;
  write('abcdefg'); writeln; writeln('two'); write('three'); writeln; write('four and five');
  TextBackground(0); Window(11, 2, 16, 6); ClrScr;
  writeln('1'); writeln('2'); writeln('3'); writeln('4'); write('5'); GotoXY(2, 2); DelLine; write('x'); GotoXY(1, 1); InsLine; write('new');
  GotoXY(3, 3); ClrEol; GotoXY(9, 1); write('!'); GotoXY(1, 5); write('?'); readln(s); write('<', s, '>');
  Window(1, 11, 80, 13); writeln('one'); writeln('two'); writeln('three'); write('four'); GotoXY(1, 1); DelLine; InsLine; write('five');
  Window(18, 2, 20, 4); write('äöü漢字'); GotoXY(1, 3); write('end'); Window(1, 1, 80, 25); GotoXY(1, 22); write('done')
end.
"""
WINDOWS_SHOW = """....................
..three...1     .äöü
..four ...3x!   .漢.
..and f...4     .end
..ive  ...?hi   ....
..........<hi>  ....
....................
....................


five
three
four








done"""
WINDOW = """program p; uses crt;
var x, y, row: integer; s: string;
begin
  ClrScr;
  for row := 1 to 8 do begin GotoXY(1, row); write('..........') end;
  Window(3, 2, 7, 5); ClrScr;
  writeln('ab'); write('cdefg'); GotoXY(3, 2); x := WhereX; y := WhereY; ClrEol;
  GotoXY(1, 3); write('?'); readln(s); write('<', s, '>');
  Window(1, 1, 80, 25); GotoXY(1, 10); SaveCursor; GotoXY(20, 1); write('!'); RestoreCursor;
  PushScreen; ClrScr; write('other'); PopScreen;
  writeln(x, ',', y, ' ', WhereX, ',', WhereY);
  Window(1, 12, 80, 14); writeln('1'); writeln('2'); writeln('3'); write('4')
end.
"""
WINDOW_SHOWS = """..........         !
..ab   ...
..cd   ...
..?hi  ...
..<hi> ...
..........
..........
..........

3,2 1,10

2
3
4"""


class Screen:
    """What a terminal of 24 rows and 80 columns shows, as far as the screen routines go."""

    def __init__(self):
        self.ground = "0"
        self.full = False  # the last column is written, and the next character wraps
        self.clear()
        self.row = self.column = 0
        self.first, self.last = 0, 23  # the rows that scroll
        self.kept = (0, 0)
        self.other = None
        self.rest = b""

    def clear(self):
        self.rows = [[" "] * 80 for _ in range(24)]
        self.grounds = [[self.ground] * 80 for _ in range(24)]

    def scroll(self, first, by):
        """The rows from `first` to the last that scrolls go up (1) or down (-1)."""
        for rows, blank in (self.rows, " "), (self.grounds, self.ground):
            del rows[first if by > 0 else self.last]
            rows.insert(self.last if by > 0 else first, [blank] * 80)

    def text(self):
        return "\n".join("".join(row).rstrip() for row in self.rows).rstrip()

    def feed(self, data):
        """Shows the bytes, and gives back what the terminal answers to them."""
        answer = b""
        self.rest += data
        while True:
            match = re.match(rb"\x1b\[([?\d;]*)([A-Za-z])|\x1b\][^\x07]*\x07|\x1b([78])|"
                             rb"([\xc2-\xdf][\x80-\xbf]|[\xe0-\xef][\x80-\xbf]{2}|[\xf0-\xf4][\x80-\xbf]{3}|[\x00-\x1a\x1c-\x7f])",
                             self.rest)
            if not match:  # nothing more, or the rest of a sequence is still to come
                return answer
            self.rest = self.rest[match.end():]
            digits, letter, keep, char = [(part or b"").decode() for part in match.groups()]
            numbers = [int(number or 0) for number in digits.strip("?").split(";")]
            many = max(numbers[0], 1)
            if letter != "m":
                full, self.full = self.full, False
            if letter == "H":
                self.row, self.column = many - 1, max(numbers[-1], 1) - 1 if len(numbers) > 1 else 0
            elif letter == "J" and numbers[0] == 2:
                self.clear()
            elif letter == "K":
                self.rows[self.row][self.column:] = [" "] * (80 - self.column)
                self.grounds[self.row][self.column:] = [self.ground] * (80 - self.column)
            elif letter == "X":
                many = min(many, 80 - self.column)
                self.rows[self.row][self.column:self.column + many] = [" "] * many
                self.grounds[self.row][self.column:self.column + many] = [self.ground] * many
            elif letter and letter in "LM":
                self.scroll(self.row, -1 if letter == "L" else 1)
                self.column = 0
            elif letter == "m":
                for number in numbers:
                    self.ground = "0" if number == 0 else str(number - 40) if 40 <= number <= 47 else self.ground
            elif letter == "C":
                self.column = min(self.column + many, 79)
            elif letter == "r":
                self.first, self.last = (many - 1, numbers[1] - 1) if len(numbers) > 1 else (0, 23)
                self.row = self.column = 0
            elif letter == "s" or keep == "7":
                self.kept = (self.row, self.column)
            elif letter == "u" or keep == "8":
                self.row, self.column = self.kept
            elif digits == "6" and letter == "n":
                answer += b"\x1b[%d;%dR" % (self.row + 1, self.column + 1)
            elif digits == "?1049" and letter == "h":
                self.other = (self.rows, self.grounds, self.row, self.column)
                self.clear()
            elif digits == "?1049" and letter == "l":
                self.rows, self.grounds, self.row, self.column = self.other
            elif letter and letter not in "mhl":
                raise AssertionError(f"the screen doesn't know {match.group(0)!r}")
            elif char == "\r":
                self.column = 0
            elif char == "\n" and self.row == self.last:
                self.scroll(self.first, 1)
            elif char == "\n":
                self.row += 1
            elif char >= " ":
                wide = unicodedata.east_asian_width(char) in "WF"
                if full or (wide and self.column == 79):
                    self.column = 0
                    if self.row == self.last:
                        self.scroll(self.first, 1)
                    else:
                        self.row += 1
                self.rows[self.row][self.column] = char
                self.grounds[self.row][self.column] = self.ground
                if wide:
                    self.column += 1
                    self.rows[self.row][self.column] = ""
                    self.grounds[self.row][self.column] = self.ground
                self.full = self.column == 79
                self.column = min(self.column + 1, 79)


class Session:
    """One program at a terminal of its own."""

    def __init__(self, language, source, home):
        path = Path(home) / f"p.{language}"
        path.write_text(source)
        self.seen = self.before = b""
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            try:
                os.environ.update(HOME=home, PASCAL_LIB_DIR=f"{ROOT}/lib/pascal", REA_IMPORT_PATH=f"{ROOT}/lib/rea")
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
        self.before, self.seen = self.seen.split(text, 1)

    def takes_a_line(self, seconds=20):
        """Waits for the terminal's line mode: only then what is typed is shown."""
        end = time.time() + seconds
        while not termios.tcgetattr(self.fd)[3] & termios.ECHO:
            if time.time() > end:
                raise AssertionError("the terminal didn't go into line mode")
            time.sleep(0.01)

    def watch(self, screen, text=None):
        """Has the screen show what the program prints, up to `text` or to the program's end."""
        seen = b""
        while text is None or text not in seen:
            if not select.select([self.fd], [], [], 20)[0]:
                raise AssertionError(f"no more than {seen!r}")
            try:
                more = os.read(self.fd, 4096)
            except OSError:  # Linux: the program has ended
                more = b""
            if not more and text is None:
                return
            if not more:
                raise AssertionError(f"ended without {text!r}: {seen!r}")
            seen += more
            answer = screen.feed(more)
            if answer:
                self.type(answer)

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


def typed_meanwhile(session):
    """The second line, with a mistake that is taken back, and the end of the input come during the wait."""
    session.type(b"one\n")
    session.wait_for(b"[one]")
    time.sleep(0.2)
    session.type(b"twx\x7fo\n")
    session.type(CTRL_D)
    session.wait_for(b"o\r\n", 0.4)
    session.wait_for(b"[two]")
    session.wait_for(b"<end>")


def key_meanwhile(session):
    """A program that asks for keys: what is typed isn't shown, and needs no Enter."""
    session.type(b"one\n")
    session.wait_for(b"[one]")
    time.sleep(0.2)
    session.type(b"k")
    session.wait_for(b"(k)")
    if b"k" in session.before:
        raise AssertionError(f"the key was shown: {session.before!r}")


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


def colours(session):
    session.wait_for(b"a\r\n")
    if b"\x1b" in session.before:
        raise AssertionError(f"a colour before one was set: {session.before!r}")
    session.wait_for(b"\x1b[1;93;44mb")
    session.wait_for(b"\x1b[31;44mc")
    session.wait_for(b"\x1b[37;44md=23")


def window(session):
    fcntl.ioctl(session.fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
    screen = Screen()
    session.watch(screen, b"?")
    session.takes_a_line()
    session.type(b"hi\n")
    session.watch(screen)
    if screen.text() != WINDOW_SHOWS:
        raise AssertionError(f"the screen shows\n{screen.text()}\nand not\n{WINDOW_SHOWS}")
    if (screen.first, screen.last) != (0, 23):
        raise AssertionError(f"the terminal still scrolls only the rows {screen.first + 1} to {screen.last + 1}")


def windows(session):
    fcntl.ioctl(session.fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
    screen = Screen()
    session.watch(screen, b"?")
    session.takes_a_line()
    session.type(b"hi\n")
    session.watch(screen)
    if screen.text() != WINDOWS_SHOW:
        raise AssertionError(f"the screen shows\n{screen.text()}\nand not\n{WINDOWS_SHOW}")
    blue = ["".join(row).rstrip("0") for row in screen.grounds]
    if blue[:6] != ["", "0044444", "0044444", "0044444", "0044444", ""]:
        raise AssertionError(f"the backgrounds are {blue}")


def main():
    for language in LOOP:
        if not os.access(BIN / language, os.X_OK):
            sys.exit(f"no {BIN / language}")
    cases = [(f"{language}, {steps.__name__}", language, LOOP[language], steps)
             for language in LOOP for steps in (line_by_line, typed_ahead, ends_at_once)]
    cases += [(f"{language}, typed_meanwhile", language, SLOW_LOOP[language], typed_meanwhile) for language in SLOW_LOOP]
    cases.append(("pascal, key_meanwhile", "pascal", KEYS, key_meanwhile))
    cases.append(("pascal, read and then readln", "pascal", READ_THEN_READLN, rest_of_the_line))
    cases.append(("clike, scanf twice", "clike", SCANF, number_and_word))
    cases += [(f"{language}, colours", language, COLOURS[language], colours) for language in COLOURS]
    cases.append(("pascal, window", "pascal", WINDOW, window))
    cases.append(("pascal, windows side by side", "pascal", WINDOWS, windows))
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
    print(f"Ran {len(cases)} terminal test(s); {failed} failure(s)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
