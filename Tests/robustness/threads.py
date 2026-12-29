"""Threads: the exit status after a run-time error in one, their calls as statements, and state that is a thread's own.

A run-time error in a thread ends that thread. The program goes on, and ends with the exit status the
error would have had in its main part, unless it gives one itself. See Docs/threading.md.
"""
from cases import Case

ON = "main goes on\n"
ZERO = "division by zero"

PASCAL = """program p;
{$R+}
%s
var t, z: Integer; a: array[1..3] of Integer;
procedure w;
begin
  %s
end;
begin
  t := spawn w; join t;
  %s
end.
"""
CLIKE = """int z;
void w() { printf("%%d\\n", 5 / z); }
int main() { int t = spawn w(); join t; %s }
"""
REA = """int z = 0;
void w() { writeln(5 %% z); }
int t = spawn w(); join t; %s
"""

DIVIDES = {
    "pascal": (PASCAL % ("", "writeln(5 div z);", "writeln('main goes on');"), 200),
    "clike": (CLIKE % 'printf("main goes on\\n"); return 0;', 1),
    "rea": (REA % 'writeln("main goes on");', 1),
}


def pascal(name, work, main, status, out=ON, uses="", **more):
    return Case("threads/pascal/" + name, "pascal", PASCAL % (uses, work, main), status, out, **more)


CASES = [
    Case("threads/%s/an error in a thread" % tool, tool, text, status, ON, says="ero") for tool, (text, status) in DIVIDES.items()
] + [
    # The same as an executable, and as bytecode that pscalvm runs.
    Case("threads/%s/an error in a thread, bundled" % tool, tool, text, status, ON, apart=True,
         commands=[[tool, "--bundle", "-o", "prog", Case("", tool).file], ["./prog"]])
    for tool, (text, status) in DIVIDES.items()
] + [
    Case("threads/%s/an error in a thread, by pscalvm" % tool, tool, text, status, ON,
         commands=[[tool, "--dump-ast-json", Case("", tool).file, ">", "t.json"],
                   ["pscaljson2bc", "--frontend", tool, "-o", "t.bc", "t.json"], ["pscalvm", "t.bc"]])
    for tool, (text, status) in DIVIDES.items()
] + [
    pascal("a range error in a thread", "z := 9; a[z] := 1;", "writeln('main goes on');", 201),
    pascal("with SysUtils the error is an exception", "writeln(5 div z);", "writeln('main goes on');", 217, uses="uses SysUtils;"),
    pascal("which the thread can catch", "try writeln(5 div z); except writeln('caught'); end;", "writeln('main goes on');", 0,
           "caught\n" + ON, uses="uses SysUtils;"),
    pascal("raise in a thread ends the program", "raise Exception.Create('oops');", "Sleep(3000); writeln('main goes on');", 217, "",
           uses="uses SysUtils;", says="oops"),
    pascal("halt(0) keeps 0", "writeln(5 div z);", "halt(0);", 0, ""),
    pascal("ExitCode is kept", "writeln(5 div z);", "ExitCode := 7;", 7, ""),
    pascal("halt in a thread ends the program", "halt(3);", "writeln('main goes on');", 3, ""),
    pascal("no error", "z := 1;", "writeln('main goes on');", 0),
    Case("threads/pascal/WaitForThread says that it failed", "pascal", """program p;
var t: Thread; z: Integer;
procedure w(p: Pointer); begin writeln(5 div z); end;
begin t := CreateThread(@w, nil); writeln(WaitForThread(t), ' ', WaitForThread(t)); end.
""", 200, "1 0\n"),
    Case("threads/pascal/slots are used again after a failure", "pascal", """program p;
var i, n, z: Integer; t: array[1..4] of Integer;
procedure w; begin writeln(5 div z); end;
procedure ok; begin InterlockedIncrement(n); end;
begin
  for i := 1 to 4 do t[i] := spawn w;
  for i := 1 to 4 do join t[i];
  for i := 1 to 4 do t[i] := spawn ok;
  for i := 1 to 4 do join t[i];
  writeln(n);
end.
""", 200, "4\n", lines=250),
    Case("threads/pascal/one that still runs at the end is no failure", "pascal", """program p;
var t: Integer;
procedure w; begin while true do; end;
begin t := spawn w; writeln('done'); end.
""", 0, "done\n"),
    Case("threads/clike/exit(0) keeps 0", "clike", CLIKE % "exit(0);", 0, ""),
    Case("threads/clike/what main returns is kept", "clike", CLIKE % "return 4;", 4, ""),
    Case("threads/rea/halt(0) keeps 0", "rea", REA % "halt(0);", 0, ""),
    Case("threads/aether/par ends the program", "aether", """fn w(z: Int) -> Int { ret 5 mod z; }
fn show(z: Int) -> Void { fx { println(w(z)); } }
fn main() -> Void { par { show(0); show(0); } fx { println("main goes on"); } }
""", 1, "", says="AETH-RUNTIME-DIV-ZERO"),

    # What one thread does must not show in another: the last error of files and sockets, and an exception on its way.
    Case("threads/pascal/IOResult is the thread's own", "pascal", """program p;
{$I-}
var bad, i: Integer; stop: Boolean; f: Text; id: PtrUInt;
function noise(p: Pointer): LongInt;
var g: Text;
begin
  Assign(g, 'noise.txt'); Rewrite(g);
  while not stop do writeln(g, 1);
  Close(g); noise := 0;
end;
begin
  BeginThread(@noise, nil, id);
  for i := 1 to 5000 do begin Assign(f, 'no/such/file'); Reset(f); if IOResult = 0 then bad := bad + 1; end;
  stop := true; WaitForThreadTerminate(id, 0);
  writeln(bad);
end.
""", 0, "0\n"),
    Case("threads/pascal/an exception is the thread's own", "pascal", """program p;
uses SysUtils;
var bad, i: Integer; t: array[1..4] of Integer;
procedure w;
var i, k: Integer;
begin
  for i := 1 to 3000 do begin
    k := 0;
    try
      try raise Exception.Create('x'); finally k := k + 1; end;
    except k := k + 10; end;
    if k <> 11 then InterlockedIncrement(bad);
  end;
end;
begin
  for i := 1 to 4 do t[i] := spawn w;
  for i := 1 to 4 do join t[i];
  writeln(bad);
end.
""", 0, "0\n"),
    Case("threads/aether/try_read_file's answer is the thread's own", "aether", """type Tally { bad: Int; }
fn count(path: Text, want: Bool, out: Tally) -> Void {
    fx { loop i in 0..5000 { let (t, ok) = try_read_file(path); if ok != want { out.bad = out.bad + 1; } } }
}
fn main() -> Void {
    let a: Tally = Tally { bad: 0 };
    let b: Tally = Tally { bad: 0 };
    fx { write_file("here.txt", "hello"); }
    par { count("here.txt", true, a); count("missing.txt", false, b); }
    fx { println(a.bad, " ", b.bad); }
}
""", 0, "0 0\n"),
    # The other thread keeps one socket. With a new one each time there were none left on the whole Mac now and then.
    Case("threads/clike/a socket's error is the thread's own", "clike", """int stop;
void noise() { int s = socketcreate(0); while (!stop) socketsetblocking(s, 1); socketclose(s); }
int main() {
  int bad = 0; int i;
  int t = spawn noise();
  for (i = 0; i < 1500; i++) {
    int s = socketcreate(0);
    if (socketconnect(s, "127.0.0.1", 1) != 0 && socketlasterror() == 0) bad++;
    socketclose(s);
  }
  stop = 1; join t;
  printf("%d\\n", bad);
  return 0;
}
""", 0, "0\n", limit=60),

    # Their arguments were evaluated twice in a statement, and left on the stack.
    Case("threads/pascal/WaitForThread(spawn w) starts one", "pascal", """program p;
var runs: Integer;
procedure w; begin InterlockedIncrement(runs); end;
begin WaitForThread(spawn w); writeln(runs); end.
""", 0, "1\n"),
    Case("threads/pascal/CreateThread evaluates its argument once", "pascal", """program p;
var n: Integer;
function arg: Pointer; begin n := n + 1; arg := nil; end;
procedure w(p: Pointer); begin end;
begin CreateThread(@w, arg()); writeln(n); end.
""", 0, "1\n"),
    Case("threads/clike/WaitForThread(spawn w()) starts one", "clike", """int runs;
void w() { runs = runs + 1; }
int main() { WaitForThread(spawn w()); printf("%d\\n", runs); return 0; }
""", 0, "1\n"),
    Case("threads/rea/WaitForThread(spawn w()) starts one", "rea", """int runs = 0;
void w() { runs = runs + 1; }
WaitForThread(spawn w()); writeln(runs);
""", 0, "1\n"),
    Case("threads/pascal/two million waits", "pascal", """program p;
var i, id, n: Integer;
procedure w; begin Inc(n); end;
begin id := spawn w; for i := 1 to 2000000 do WaitForThread(id); writeln(n); end.
""", 0, "1\n", limit=60),
    Case("threads/clike/two million waits", "clike", """int n;
void w() { n = n + 1; }
int main() { int i; int id = spawn w(); for (i = 0; i < 2000000; i++) WaitForThread(id); printf("%d\\n", n); return 0; }
""", 0, "1\n", limit=60),
    Case("threads/rea/two million waits", "rea", """int n = 0;
void w() { n = n + 1; }
int id = spawn w();
for (int i = 0; i < 2000000; i++) { WaitForThread(id); }
writeln(n);
""", 0, "1\n", limit=60),
    Case("threads/pascal/two million mutexes as statements", "pascal", """program p;
var i: Integer;
begin for i := 1 to 2000000 do begin mutex(); destroy(0); end; writeln('done'); end.
""", 0, "done\n", limit=60),
] + [
    # The message came, and then the program ran.
    Case("threads/%s/wrong arguments: %s" % (tool, call), tool, program % call, 1, "", says=says)
    for tool, program, calls in (
        ("pascal", "program p; var m: Integer; begin %s; writeln(1); end.\n",
         (("lock()", "lock"), ("m := mutex(3)", "mutex"), ("m := rcmutex(3)", "mutex"), ("WaitForThread(1, 2)", "WaitForThread"),
          ("CreateThread()", "CreateThread"), ("unlock(1, 2)", "unlock"), ("destroy()", "destroy"))),
        ("clike", 'int main() { int m; %s; printf("1\\n"); return 0; }\n',
         (("lock()", "lock"), ("m = mutex(3)", "mutex"), ("WaitForThread(1, 2)", "WaitForThread"), ("unlock(1, 2)", "unlock"))),
        ("rea", "int m = 0; %s; writeln(1);\n",
         (("lock()", "lock"), ("m = mutex(3)", "mutex"), ("WaitForThread(1, 2)", "WaitForThread"), ("destroy(1, 2)", "destroy"))))
    for call, says in calls
]
