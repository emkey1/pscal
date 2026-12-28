#!/bin/bash
# What a tool leaves behind when it is killed, or ends with things still open: nothing.
#   Every tool of the app is a thread of its one process, and a kill is a cancel. One that hit a tool
# while it held a lock left the lock taken: then no program could end any more, or open a file, or
# start an HTTP request, in any tab. A tool that only computed did not notice, and went on. One that
# was killed in fread took the app with it. Files, directories, sessions and databases stayed open.
#   Each case runs in its own process and its own throwaway root, all at the same time.
#   test_killed_tools.sh <exsh> [name...]
# On a slow machine IOS_HOST_PATIENCE=N lets each tool run N times as long before it is killed.
set -u
EXE=${1:?usage: test_killed_tools.sh <exsh> [name...]}
EXE=$(cd "$(dirname "$EXE")" && pwd)/$(basename "$EXE") # The cases change directory.
shift
ONLY=" $* "
HERE=$(cd "$(dirname "$0")" && pwd)
BASE=$(mktemp -d "${TMPDIR:-/tmp}/exsh-killed-tools.XXXXXX") || exit 1
case "$BASE" in
    */exsh-killed-tools.*) ;;
    *) echo "bad scratch directory: $BASE"; exit 1 ;;
esac
SERVER=
trap '[ -z "$SERVER" ] || kill "$SERVER" 2> /dev/null; rm -rf "$BASE"' EXIT

# Answers /fast at once, and /slow never.
cat > "$BASE/server.py" <<'P'
import socket, threading, time
s = socket.socket()
s.bind(('127.0.0.1', 0))
s.listen(100)
with open('port.new', 'w') as f:
    f.write(str(s.getsockname()[1]))
import os
os.rename('port.new', 'port')
def answer(c):
    if b'/slow' in c.recv(4096):
        time.sleep(600)
    c.sendall(b'HTTP/1.0 200 OK\r\nContent-Length: 3\r\n\r\nhi\n')
    c.close()
while True:
    c, _ = s.accept()
    threading.Thread(target=answer, args=(c,), daemon=True).start()
P
(cd "$BASE" && exec python3 server.py) > /dev/null 2>&1 &
SERVER=$!
for i in $(seq 100); do [ -s "$BASE/port" ] && break; sleep 0.1; done
PORT=$(cat "$BASE/port") || exit 1

NAMES=()

# When a program has started and is at what it is to be killed in.
PATIENCE=${IOS_HOST_PATIENCE:-1}
export THERE=$(awk "BEGIN { print 0.6 * $PATIENCE }")

# start <name> <script> <output> [open files]: the output and the errors, and the status always 0.
start() {
    local name=$1 script=$2 want=$3 files=${4:-}
    [ "$ONLY" = "  " ] || case $ONLY in *" $name "*) ;; *) return ;; esac
    NAMES+=("$name")
    local T="$BASE/$name"
    mkdir -p "$T"
    cp "$BASE"/*.pas "$T/"
    printf '%s\n' "$script" > "$T/t.sh"
    printf '%s\n' "$want" > "$BASE/$name.want"
    (
        cd "$T" || exit 1
        if [ -n "$files" ]; then
            ulimit -Sn "$files" && ulimit -Hn "$files" || exit 1
        fi
        # To a file: a pipe would wait for anything the script left behind.
        WITHIN_PID="$BASE/$name.pid" PATH_TRUNCATE="$T" HOME="$T" TMPDIR="$T" /usr/bin/perl "$HERE/within.pl" 60 \
            "$EXE" --no-cache t.sh > "$BASE/$name.out" 2>&1 < /dev/null
        echo $? > "$BASE/$name.rc"
    ) &
}

cat > "$BASE/hello.pas" <<'P'
program hello;
begin writeln('hello') end.
P
cat > "$BASE/slow.pas" <<P
program slow;
var s, code: integer; m: mstream;
begin
  s := HttpSession(); m := mstreamcreate();
  writeln('asking'); flush(output);
  if paramstr(1) = 'file' then code := HttpRequestToFile(s, 'GET', 'http://127.0.0.1:$PORT/slow', '', 'x.out')
  else if paramstr(1) = 'await' then code := HttpAwait(HttpRequestAsync(s, 'GET', 'http://127.0.0.1:$PORT/slow', ''), m)
  else code := HttpRequest(s, 'GET', 'http://127.0.0.1:$PORT/slow', '', m);
  writeln('not here ', code)
end.
P
cat > "$BASE/fast.pas" <<P
program fast;
var s, code: integer; m: mstream;
begin
  s := HttpSession(); m := mstreamcreate();
  code := HttpRequest(s, 'GET', 'http://127.0.0.1:$PORT/fast', '', m);
  writeln('code ', code)
end.
P
cat > "$BASE/open.pas" <<'P'
program open;
var i, s, db: integer;
begin
  s := HttpSession();
  db := SqliteOpen(':memory:');
  if (s < 0) or (db < 0) then writeln('none left')
end.
P
cat > "$BASE/begin.pas" <<'P'
program start;
var h, rc: integer;
begin
  h := SqliteOpen('t.db');
  rc := SqliteExec(h, 'create table if not exists t (a integer)');
  rc := SqliteExec(h, 'begin immediate');
  rc := SqliteExec(h, 'insert into t values (1)');
  writeln('in a transaction'); flush(output);
  if paramcount > 0 then while true do delay(50)
end.
P
cat > "$BASE/write.pas" <<'P'
program next;
var h, st, rc: integer;
begin
  h := SqliteOpen('t.db');
  rc := SqliteExec(h, 'insert into t values (2)');
  st := SqlitePrepare(h, 'select count(*) from t');
  if SqliteStep(st) = 100 then writeln('rows ', SqliteColumnInt(st, 0));
  rc := SqliteClose(h)
end.
P
cat > "$BASE/query.pas" <<'P'
program query;
var h, st, rc: integer;
begin
  h := SqliteOpen('q.db');
  st := SqlitePrepare(h, 'with recursive c(x) as (select 1 union all select x + 1 from c) select count(*) from c');
  writeln('asking'); flush(output);
  rc := SqliteStep(st);
  writeln('not here ', rc)
end.
P
cat > "$BASE/other.pas" <<'P'
program other;
begin
  HttpSetOption(0, 'timeout_ms', 1);
  writeln('not here')
end.
P
cat > "$BASE/otherdb.pas" <<'P'
program otherdb;
var rc: integer;
begin
  rc := SqliteExec(0, 'insert into t values (3)');
  writeln('not here ', rc)
end.
P
cat > "$BASE/waits.pas" <<P
program waits;
var t, m: integer;
procedure ask;
var s, code: integer; b: mstream;
begin
  s := HttpSession(); b := mstreamcreate();
  code := HttpRequest(s, 'GET', 'http://127.0.0.1:$PORT/slow', '', b);
  writeln('not here ', code)
end;
procedure hold;
begin lock(m); writeln('not here') end;
begin
  m := mutex(); lock(m);
  writeln('waiting'); flush(output);
  if paramstr(1) = 'mutex' then t := CreateThread(@hold) else t := CreateThread(@ask);
  WaitForThread(t);
  writeln('nor here')
end.
P

# A read or a write of a stream holds the stream's lock, and every program that ended waited for all.
start killed_in_a_fifo '
mkfifo p q
sleep 100 > p & a=$!
sleep 100 < q & b=$!
i=0
while [ $i -lt 4000 ]; do echo "line $i with more than one word"; i=$((i+1)); done > big
for tool in "cat p" "sort p" "grep x p" "awk 1 p" "sed s/a/b/ p" "wc p" "head p" "tail p" "uniq p" "cut -c1 p" "od p" "md5sum p"; do
    $tool > out 2>&1 &
    v=$!; sleep 0.2; kill $v; wait $v
    echo "$? $tool"
done
for tool in "cat big big big" "sort big big big" "awk {while(1)print} big" "sed p big big" "od big"; do
    $tool > q 2> out &
    v=$!; sleep 0.4; kill $v; wait $v
    echo "$? $tool"
done
pascal hello.pas
kill $a $b
exit 0' '143 cat p
143 sort p
143 grep x p
143 awk 1 p
143 sed s/a/b/ p
143 wc p
143 head p
143 tail p
143 uniq p
143 cut -c1 p
143 od p
143 md5sum p
143 cat big big big
143 sort big big big
143 awk {while(1)print} big
143 sed p big big
143 od big
hello'

# In the foreground many tools run on the shell's own thread, and the last of a pipeline always does. That
# thread cannot be ended for them, so they have to notice: those that wait, and those that only compute.
start killed_in_the_foreground '
mkfifo p
exec 9<> p
kill_it() {
    sleep $THERE
    for d in /proc/[0-9]*; do
        read -r name < $d/comm
        [ "$name" = "$1" ] && kill ${d#/proc/}
    done
}
for tool in "cat p" "sort p" "wc p" "head p" "tail p" "grep x p" "sed s/a/b/ p" "awk 1 p" "sleep 50"; do
    kill_it ${tool%% *} &
    $tool
    echo "$? $tool"
    wait $!
done
for tool in "awk {while(1)n++}" "awk {while(1)print} -" "sed :a;ba" "sed -n p /dev/zero"; do
    kill_it ${tool%% *} &
    echo x | $tool > /dev/null
    echo "$? ... | $tool"
    wait $!
done
pascal hello.pas
exit 0' '143 cat p
143 sort p
143 wc p
143 head p
143 tail p
143 grep x p
143 sed s/a/b/ p
143 awk 1 p
143 sleep 50
143 ... | awk {while(1)n++}
143 ... | awk {while(1)print} -
143 ... | sed :a;ba
143 ... | sed -n p /dev/zero
hello'

# fread lends the stream its own buffer, and this one was closed with it.
start killed_in_fread '
for tool in md5sum sha256sum base64; do
    i=0
    while [ $i -lt 6 ]; do
        ( yes | $tool ) > /dev/null 2>&1 & sleep 0.1$i; kill $!; wait $!
        echo $?
        i=$((i+1))
    done
done | sort | uniq -c
pascal hello.pas
exit 0' '     18 143
hello'

# Each path that is looked at takes a lock that all share.
start killed_on_a_walk '
mkdir tree
i=0
while [ $i -lt 40 ]; do mkdir -p tree/d$i/e; echo $i > tree/d$i/f; i=$((i+1)); done
i=0
while [ $i -lt 40 ]; do
    case $((i % 4)) in
        0) find / ;;
        1) ls -R / ;;
        2) du -a / ;;
        3) find /tree -name f -exec cat {} ";" ;;
    esac > /dev/null 2>&1 &
    sleep 0.0$((i % 10)); kill $! 2> /dev/null; wait $!
    i=$((i+1))
done
cat tree/d7/f
pascal hello.pas
exit 0' '7
hello'

# One file or directory left open by each would soon be too many.
start leaves_no_file_open '
mkdir tree
i=0
while [ $i -lt 30 ]; do mkdir -p tree/d$i/e; echo $i > tree/d$i/f; i=$((i+1)); done
seq 1 20000 > big
i=0
while [ $i -lt 16 ]; do
    for tool in "wc -c /dev/zero" "od /dev/zero" "sort big big big big" "awk BEGIN{while((getline<\"/dev/zero\")>=0);} big" "find /tree /tree /tree" "du -a /tree /tree /tree" "sed -n p /dev/zero" "grep -r nothing /tree /tree /tree"; do
        $tool > /dev/null 2>&1 &
        sleep 0.0$((i % 6)); kill $! 2> /dev/null; wait $!
    done
    i=$((i+1))
done
yes | head -1
seq 1 100000 | head -1
cat tree/d7/f
pascal hello.pas
exit 0' 'y
1
7
hello' 80

# Killed, they went on for as long as the app ran.
start goes_on_no_longer '
for tool in "awk BEGIN{while(1);}" "awk BEGIN{while(1)s=s\"x\"}" "wc -c /dev/zero" "od /dev/zero" "md5sum /dev/zero" "sha256sum /dev/zero" "seq 1 100000000000" "sed :a;ba t.sh"; do
    $tool > /dev/null 2>&1 &
    v=$!; sleep 0.2; kill $v; wait $v
    echo "$? $tool"
done
echo > killed
sleep '"$((4 * PATIENCE))"'
exit 0' '143 awk BEGIN{while(1);}
143 awk BEGIN{while(1)s=s"x"}
143 wc -c /dev/zero
143 od /dev/zero
143 md5sum /dev/zero
143 sha256sum /dev/zero
143 seq 1 100000000000
143 sed :a;ba t.sh'

# curl was left in the middle of a request, and the session locked: the next program waited for good.
start killed_in_a_request '
for how in request file await; do for sig in TERM INT; do
    timeout --preserve-status -s $sig $THERE pascal slow.pas $how
    echo "$? $how"
    pascal fast.pas
done; done
for tool in "curl -s http://127.0.0.1:'"$PORT"'/slow" "wget -q -O w http://127.0.0.1:'"$PORT"'/slow"; do for sig in TERM INT; do
    timeout --preserve-status -s $sig $THERE $tool
    echo "$? ${tool%% *}"
done; done
curl -s http://127.0.0.1:'"$PORT"'/fast
exit 0' 'asking
143 request
code 200
asking
130 request
code 200
asking
143 file
code 200
asking
130 file
code 200
asking
143 await
code 200
asking
130 await
code 200
143 curl
130 curl
143 wget
130 wget
hi'

start killed_in_a_query '
for sig in TERM INT; do
    timeout --preserve-status -s $sig $THERE pascal query.pas
    echo $?
done
echo > t.sql
pascal begin.pas
pascal write.pas
exit 0' 'asking
143
asking
130
in a transaction
rows 1'

start killed_while_its_threads_wait '
for how in mutex request; do for sig in TERM INT; do
    timeout --preserve-status -s $sig $THERE pascal waits.pas $how
    echo "$? $how"
done; done
sleep 0.2
lps | grep -c "[w]aits"
pascal fast.pas
exit 0' 'waiting
143 mutex
waiting
130 mutex
waiting
143 request
waiting
130 request
0
code 200'

# A program that ends has closed its files on Linux, whatever it left open.
start leaves_no_session_open '
i=0
while [ $i -lt 70 ]; do pascal open.pas; i=$((i+1)); done
pascal fast.pas
exit 0' 'code 200'

start leaves_no_transaction_open '
pascal begin.pas
pascal write.pas
pascal begin.pas x & v=$!
sleep $THERE; kill $v; wait $v
echo $?
pascal write.pas
exit 0' 'in a transaction
rows 1
in a transaction
143
rows 2'

# A file that an editor has open is open in a window, and nobody could open it again once that editor was killed.
start leaves_no_file_in_a_window '
echo one > f
for sig in TERM KILL; do
    vi f > /dev/null 2>&1 &
    v=$!; sleep $THERE; kill -$sig $v; wait $v
    echo $?
    timeout --preserve-status -s $sig $THERE vi f > /dev/null 2>&1
    echo $?
done
EXINIT="q!" vi f 2>&1 | grep "already open"
echo "the file: $(cat f)"
exit 0' '143
143
137
137
the file: one'

# The numbers of sessions and databases are one program'"'"'s, as those of its files are.
start has_its_own_handles '
pascal begin.pas x & v=$!
sleep $THERE
pascal otherdb.pas 2>&1 | grep -v "^ *$" | head -1
kill $v; wait $v
pascal slow.pas & v=$!
sleep $THERE
pascal other.pas 2>&1 | grep -v "^ *$" | head -1
kill $v; wait $v
exit 0' 'in a transaction
SqliteExec received invalid database handle 0.
asking
httpSetOption: invalid session id.'

# goes_on_no_longer: what the process computes once all of them are killed.
if [ -d "$BASE/goes_on_no_longer" ]; then
    for i in $(seq $((400 * PATIENCE))); do [ -f "$BASE/goes_on_no_longer/killed" ] && break; sleep 0.1; done
    sleep 0.7
    pid=$(cat "$BASE/goes_on_no_longer.pid")
    used() { ps -o time= -p "$pid" | awk -F'[:.]' '{ print $(NF-2) * 6000 + $(NF-1) * 100 + $NF }'; }
    before=$(used)
    sleep 1.5
    after=$(used)
    if [ -z "$before" ] || [ -z "$after" ]; then
        echo "no process to look at: $pid" >> "$BASE/goes_on_no_longer.want"
    elif [ $((after - before)) -gt 30 ]; then
        echo "nothing computed: it took $((after - before)) hundredths of a second in 1.5 s" >> "$BASE/goes_on_no_longer.want"
    fi
fi

for job in $(jobs -p); do [ "$job" = "$SERVER" ] || wait "$job"; done
fails=0
for name in "${NAMES[@]}"; do
    rc=$(cat "$BASE/$name.rc" 2>/dev/null)
    if [ "$rc" = 0 ] && cmp -s "$BASE/$name.want" "$BASE/$name.out"; then
        echo "ok $name"
    else
        echo "FAIL $name: status ${rc:-none}"
        diff "$BASE/$name.want" "$BASE/$name.out" | head -40
        fails=$((fails + 1))
    fi
done
echo "killed tools: ${#NAMES[@]} cases, $fails failed"
[ "$fails" -eq 0 ]
