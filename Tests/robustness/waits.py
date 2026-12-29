"""Waiting for what never comes: a FIFO nobody opens, a line, room in a full pipe, a connection, a lock.

Whatever a program or one of its threads waits for, it ends: at Ctrl-C with exit status 130, when its main
part is over, and when a thread calls halt or raises an exception. A thread that is writing at the end
finishes its write first. See Docs/threading.md.
"""
import socket

from cases import LATE, NOBODY, SILENT, Case

PIPES = {"none": NOBODY, "mute": SILENT}


def port():
    """A TCP port that is free."""
    with socket.socket() as asked:
        asked.bind(("127.0.0.1", 0))
        return str(asked.getsockname()[1])


def wait(name, tool, text, status, out, signal=None, **more):
    return Case("waits/%s/%s" % (tool, name), tool, (lambda: text.replace("PORT", port())) if "PORT" in text else text,
                status, out, signal=signal, files=dict(PIPES, **more.pop("files", {})), limit=10, **more)


# What waits, and which of its input and output are the silent pipe. Each begins with a file `ready`.
PASCAL = """program p;
uses SysUtils%s;
var f: text; t, n, i, l, c: integer; s: string; big: ansistring; h: file of integer; b: file; a: array[0..99] of char;
  m: mstream; ch: channel;
procedure tell; var g: text; begin assign(g, 'ready'); rewrite(g); close(g) end;
procedure told; begin while not FileExists('ready') do delay(5); delay(100) end;
procedure forever; begin while true do delay(50) end;
procedure holds; begin lock(l); forever end;
procedure deep(k: integer); begin if k > 0 then deep(k - 1) else while true do n := n + 1 end;
procedure waits; begin tell; %s; writeln('went on') end;
procedure stops; begin told; writeln('leaving'); halt(4) end;
procedure raises; begin told; raise Exception.Create('oops') end;
begin
  %s
end.
"""
LISTEN = "l := SocketCreate(0); SocketBindAddr(l, '127.0.0.1', PORT); SocketListen(l, 4)"
CONNECT = LISTEN + "; c := SocketCreate(0); SocketConnect(c, '127.0.0.1', PORT)"
OPENS, READS, TYPED = "a FIFO's other end, to read", "a line of a pipe", "standard input"
PASCAL_WAITS = {
    OPENS: "assign(f, 'none'); reset(f)",
    "a FIFO's other end, to write": "assign(f, 'none'); rewrite(f)",
    "a FIFO's other end, to append": "assign(f, 'none'); append(f)",
    READS: "assign(f, 'mute'); reset(f); readln(f, s)",
    "eof": "assign(f, 'mute'); reset(f); if eof(f) then writeln('at its end')",
    "a typed file": "assign(h, 'mute'); reset(h); read(h, n)",
    "BlockRead": "assign(b, 'mute'); reset(b, 1); BlockRead(b, a, 100, n)",
    TYPED: ("readln(s)", "< mute"),
    "FileRead": ("n := FileRead(StdInputHandle, a, 5)", "< mute"),
    "ReadKey": ("s := ReadKey", "< mute", ", crt"),
    "MStreamLoadFromFile": "m := MStreamCreate(); MStreamLoadFromFile(m, 'mute')",
    "MD5File": ("s := MD5Print(MD5File('mute'))", "", ", md5"),
    "YyjsonReadFile": "n := YyjsonReadFile('mute')",
    "a connection": LISTEN + "; n := SocketAccept(l)",
    "a message": CONNECT + "; n := SocketAccept(l); m := SocketReceive(n, 10)",
    "room for a message": CONNECT + "; big := StringOfChar(chr(120), 60000); for i := 1 to 1000 do n := SocketSend(c, big)",
    "a web server": LISTEN + "; m := MStreamCreate(); n := HttpRequest(HttpSession(), 'GET', 'http://127.0.0.1:PORT/', '', m)",
    "a query": "n := SqliteOpen(':memory:'); n := SqliteExec(n, 'with recursive r(x) as (select 1 union all select x + 1 from r) select count(*) from r')",
    "a channel": "ch := ChannelCreate(1); n := ChannelReceive(ch)",
    "room in a channel": "ch := ChannelCreate(1); ChannelSend(ch, 1); ChannelSend(ch, 2)",
    "a lock": "l := mutex(); i := CreateThread(@holds); delay(100); lock(l)",
    "a thread": "i := CreateThread(@forever); WaitForThread(i)",
    "delay": "delay(60000)",
    "itself": "deep(20)",
}
# A program's end waits until a thread has written what it writes, so these are only for Ctrl-C.
PASCAL_WRITES = {
    "room in a pipe": "assign(f, 'mute'); rewrite(f); for i := 1 to 100000 do writeln(f, 'line ', i)",
    "room in the pipe it prints to": ("for i := 1 to 100000 do writeln('line ', i)", "> mute"),
}
THREAD = "t := CreateThread(@waits); "
# How it ends: its main part, the signal it gets, its exit status, its output, and what it says.
PASCAL_ENDS = {
    "Ctrl-C": ("writeln('waits'); waits", "INT", 130, "waits\n", ()),
    "Ctrl-C in a thread's wait": ("writeln('waits'); " + THREAD + "WaitForThread(t); writeln('went on')", "INT", 130, "waits\n", ()),
    "main ends": (THREAD + "told; writeln('main ends')", None, 0, "main ends\n", ()),
    "halt": (THREAD + "told; writeln('main ends'); halt(3)", None, 3, "main ends\n", ()),
    "an error in main": (THREAD + "told; n := 0; writeln(5 div n)", None, 217, "", "ivision by zero"),
    "halt in a thread": ("t := CreateThread(@stops); waits", None, 4, "leaving\n", ()),
    "raise in a thread": ("t := CreateThread(@raises); waits", None, 217, "", "oops"),
}




def crossed(tool, program, waits, ways, ends):
    """A case for each of the waits with each of the named ways to end."""
    for wanted, what in waits.items():
        what, redirect, uses = (list(what) + ["", ""])[:3] if isinstance(what, tuple) else (what, "", "")
        for end in ends:
            main, signal, status, out, says = ways[end]
            text = program % ((uses, what, main) if tool == "pascal" else (what, main))
            yield wait("%s: %s" % (wanted, end), tool, text, status, "" if ">" in redirect else out, signal, says=says, redirect=redirect)


def only(waits, *names):
    return {name: waits[name] for name in names}


CLIKE = """int n;
void tell() { text g; g = fopen("ready", "w"); fclose(g); }
void told() { while (!fileexists("ready")) delay(5); delay(100); }
int forever(int k) { while (1) n = n + 1; return 0; }
void deep(int k) { if (k > 0) deep(k - 1); else while (1) n = n + 1; }
void waits() { text f; str s; channel c; task t; tell(); %s; printf("went on\\n"); }
void stops() { told(); printf("leaving\\n"); exit(4); }
int main() { int t; %s return 0; }
"""
CLIKE_WAITS = {
    OPENS: 'f = fopen("none", "r")',
    READS: 'f = fopen("mute", "r"); readln(f, s)',
    TYPED: ("scanf(s)", "< mute"),
    "a task": "t = TaskSpawn(&forever, 1); TaskAwait(t)",
    "a channel": "c = ChannelCreate(1); ChannelReceive(c)",
    "itself": "deep(20)",
}
CLIKE_ENDS = {
    "Ctrl-C": ('printf("waits\\n"); waits();', "INT", 130, "waits\n", ()),
    "Ctrl-C in a thread's wait": ('printf("waits\\n"); t = spawn waits(); join t;', "INT", 130, "waits\n", ()),
    "main ends": ('t = spawn waits(); told(); printf("main ends\\n");', None, 0, "main ends\n", ()),
    "exit in a thread": ("t = spawn stops(); waits();", None, 4, "leaving\n", ()),
}
REA = """int n = 0;
void tell() { text g; assign(g, "ready"); rewrite(g); close(g); }
void told() { while (!fileexists("ready")) { delay(5); } delay(100); }
void deep(int k) { if (k > 0) { deep(k - 1); } else { while (true) { n = n + 1; } } }
void waits() { text f; str s; tell(); %s; writeln("went on"); }
void stops() { told(); writeln("leaving"); halt(4); }
%s
"""
REA_WAITS = {
    OPENS: 'assign(f, "none"); reset(f)',
    READS: 'assign(f, "mute"); reset(f); readln(f, s)',
    TYPED: ("readln(s)", "< mute"),
    "itself": "deep(20)",
}
REA_ENDS = {
    "Ctrl-C": ('writeln("waits"); waits();', "INT", 130, "waits\n", ()),
    "Ctrl-C in a thread's wait": ('writeln("waits"); int t = spawn waits(); join t;', "INT", 130, "waits\n", ()),
    "main ends": ('int t = spawn waits(); told(); writeln("main ends");', None, 0, "main ends\n", ()),
    "halt in a thread": ("int t = spawn stops(); waits();", None, 4, "leaving\n", ()),
}
AETHER = """fn deep(k: Int) -> Int { if k > 0 { ret deep(k - 1); } let mut n: Int = 0; loop while true { n = n + 1; } ret n; }
fn waits() -> Void { fx { write_file("ready", "x"); %s println("went on"); } }
fn idles() -> Void { fx { sleep(60000); } }
fn main() -> Int { fx { println("waits"); %s } ret 0; }
"""
AETHER_WAITS = {
    READS: 'let s = read_file("mute");',
    OPENS: 'let s = read_file("none");',
    "a JSON file": 'let d = toon_parse_file("mute");',
    "itself": "println(deep(20));",
}
AETHER_ENDS = {
    "Ctrl-C": ("waits();", "INT", 130, "waits\n", ()),
    "Ctrl-C in a thread's wait": ("par { waits(); idles(); }", "INT", 130, "waits\n", ()),
}


def counts(text):
    """What a program that counts wrote, as its late reader got it: whole lines, and what a pipe holds at least."""
    lines = text.replace("leaving\n", "", 1).split("\n")
    wrong = [n for n, line in enumerate(lines[:-1], 1) if line != "line %d" % n]
    if wrong or lines[-1]:
        return ["the late reader's text is broken at line %d of %d" % ((wrong or [len(lines)])[0], len(lines))]
    return ["the late reader got %d lines" % (len(lines) - 1)] if len(lines) < 500 else []


def counting(name, work, main, status, out, redirect="", **more):
    text = PASCAL % ("", work, main)
    told = "while not FileExists('ready')"  # Here the end waits for more lines than the reader has to get, and any pipe holds.
    assert told in text
    return wait(name, "pascal", text.replace(told, "while i < 600"), status, out, redirect=redirect, files={"late": LATE}, late=counts, **more)


COUNT = "for i := 1 to 100000000 do writeln("
DRAWS = "n := SierpinskiSpawnWorker(1, 1, 2, 2, 3, 3, 0, '*'); "
SERVER = LISTEN + "; for i := 1 to 3 do t := CreateThread(@waits); told; "
CASES = [
    *crossed("pascal", PASCAL, PASCAL_WAITS, PASCAL_ENDS, ["Ctrl-C", "Ctrl-C in a thread's wait", "main ends"]),
    *crossed("pascal", PASCAL, PASCAL_WRITES, PASCAL_ENDS, ["Ctrl-C", "Ctrl-C in a thread's wait"]),
    *crossed("pascal", PASCAL, only(PASCAL_WAITS, OPENS, READS, TYPED), PASCAL_ENDS,
             ["halt", "an error in main", "halt in a thread", "raise in a thread"]),
    *crossed("clike", CLIKE, CLIKE_WAITS, CLIKE_ENDS, ["Ctrl-C", "Ctrl-C in a thread's wait", "main ends"]),
    *crossed("clike", CLIKE, only(CLIKE_WAITS, READS), CLIKE_ENDS, ["exit in a thread"]),
    *crossed("rea", REA, REA_WAITS, REA_ENDS, ["Ctrl-C", "Ctrl-C in a thread's wait", "main ends"]),
    *crossed("rea", REA, only(REA_WAITS, READS), REA_ENDS, ["halt in a thread"]),
    *crossed("aether", AETHER, AETHER_WAITS, AETHER_ENDS, ["Ctrl-C", "Ctrl-C in a thread's wait"]),
    # What a thread writes to a pipe whose reader takes its time arrives whole, and its program waits for it.
    counting("a slow reader: main ends", "assign(f, 'late'); rewrite(f); " + COUNT + "f, 'line ', i)", THREAD + "told; writeln('main ends')", 0, "main ends\n"),
    counting("a slow reader of its output: main ends", COUNT + "'line ', i)", THREAD + "told", 0, "", redirect="> late"),
    counting("a slow reader of its output: halt in a thread", COUNT + "'line ', i)", "t := CreateThread(@stops); waits", 4, "",
             redirect="> late"),
    # Three threads wait on one socket and one gets what comes; the other two must not be left where nothing ends them.
    wait("a connection for one of three threads", "pascal", PASCAL % ("", "n := SocketAccept(l); writeln('got one')",
         SERVER + "c := SocketCreate(0); SocketConnect(c, '127.0.0.1', PORT); delay(300); writeln('main ends')"), 0, "got one\nwent on\nmain ends\n"),
    wait("a message for one of three threads", "pascal", PASCAL % ("", "m := SocketReceive(l, 10); writeln('got one')",
         CONNECT + "; l := SocketAccept(l); for i := 1 to 3 do t := CreateThread(@waits); told; SocketSend(c, 'hello'); delay(300); writeln('main ends')"),
         0, "got one\nwent on\nmain ends\n"),
    # A thread of the Sierpinski builtin draws when its program releases it. These programs don't.
    wait("a release that doesn't come: Ctrl-C", "pascal", PASCAL % ("", "delay(60000)", "writeln('waits'); " + DRAWS + "waits"), 130, "waits\n", "INT"),
    wait("a release that doesn't come: main ends", "pascal", PASCAL % ("", "", DRAWS + "delay(100); writeln('main ends')"), 0, "main ends\n"),
    # What isn't there needs no waiting.
    wait("FileExists of a FIFO", "pascal", "begin writeln(FileExists('none')) end.\n", 0, "TRUE\n"),
    wait("ReadKey at the end of its input", "pascal", "program p; uses crt; begin writeln(ord(ReadKey), ' ', ord(ReadKey)) end.\n", 0, "0 0\n"),
    wait("a JSON file that is a pipe", "pascal", "begin writeln(YyjsonReadFile('/dev/stdin') >= 0) end.\n", 0, "TRUE\n", stdin='{"a": 5}'),
    wait("standard error is written at once", "pascal", PASCAL % ("", "delay(60000)", "writeln(stderr, 'an error'); waits"), 143, "", "TERM", says="an error"),
]
