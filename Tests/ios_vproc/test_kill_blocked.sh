#!/bin/bash
# A killed command ends even when it is blocked on a FIFO, and `wait` reports it only once it has.
# The host's read, write and open in the app cannot be cancelled, so the command's thread stayed
# in them: `wait` said 143 while it was still there, as a reader that took the next writer's data
# or closed under it. A killed program takes nothing with it that others need, and leaves what it
# had printed. Each case runs in its own throwaway root, with a copy of what is in $BASE/files and a
# FIFO `p`. mkfifo is the host's: the app has none.
#   test_kill_blocked.sh <exsh>
set -u
EXE=${1:?usage: test_kill_blocked.sh <exsh>}
EXE=$(cd "$(dirname "$EXE")" && pwd)/$(basename "$EXE") # The cases change directory.
HERE=$(cd "$(dirname "$0")" && pwd)
BASE=$(mktemp -d "${TMPDIR:-/tmp}/exsh-kill-blocked.XXXXXX") || exit 1
case "$BASE" in
    */exsh-kill-blocked.*) ;;
    *) echo "bad scratch directory: $BASE"; exit 1 ;;
esac
trap 'rm -rf "$BASE"' EXIT

fails=0
n=0

# check <name> <script> <output>, with the status always 0. Stops a case that hangs after 15 s.
check() {
    local name=$1 script=$2 want=$3
    n=$((n + 1))
    T="$BASE/r$n"
    mkdir -p "$T"
    [ ! -d "$BASE/files" ] || cp "$BASE/files"/* "$T/"
    mkfifo "$T/p"
    printf '%s\n' "$script" > "$T/t.sh"
    local out rc
    # To a file: a pipe would wait for anything the script left blocked on the FIFO.
    (cd "$T" && PATH_TRUNCATE="$T" HOME="$T" TMPDIR="$T" /usr/bin/perl "$HERE/within.pl" 15 "$EXE" --no-cache t.sh > out.txt 2>/dev/null < /dev/null)
    rc=$?
    out=$(cat "$T/out.txt")
    if [ "$rc" != 0 ] || [ "$out" != "$want" ]; then
        echo "FAIL $name: status $rc"
        printf 'want:\n%s\ngot:\n%s\n' "$want" "$out"
        fails=$((fails + 1))
    else
        echo "ok $name"
    fi
}

check blocked_opening_to_read '
cat p > c.out &
j=$!
sleep 0.3
kill $j
wait $j
echo "wait $?"
( echo hi > p; echo done > w ) &
sleep 0.5
if [ -f w ]; then echo "a reader was left"; else echo "no reader"; fi
if [ -s c.out ]; then echo "the killed cat wrote"; fi
echo end
exit 0' 'wait 143
no reader
end'

check blocked_opening_to_write '
echo lost > p &
j=$!
sleep 0.3
kill $j
wait $j
echo "wait $?"
cat p > c.out &
r=$!
sleep 0.5
if [ -s c.out ]; then echo "the killed echo wrote"; else echo "nothing came"; fi
kill $r
wait $r
echo end
exit 0' 'wait 143
nothing came
end'

check blocked_reading '
exec 3<>p
cat p > c.out &
j=$!
sleep 0.3
kill $j
wait $j
echo "wait $?"
echo hi >&3
sleep 0.5
if [ -s c.out ]; then echo "the killed cat wrote"; else echo "not written"; fi
read line <&3
echo "$line"
exit 0' 'wait 143
not written
hi'

check blocked_writing '
exec 3<>p
( while :; do echo xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx; done ) > p &
j=$!
sleep 0.3
kill $j
wait $j
echo "wait $?"
exit 0' 'wait 143'

# What a FIFO has always done must still work: either end may come first, and an end of file reaches
# a reader whose writer came and went. Writes over PIPE_BUF arrive whole and in order.
check writer_first '
echo hi > p &
sleep 0.2
cat p
wait
echo "wait $?"' 'hi
wait 0'

check reader_first '
cat p &
sleep 0.2
echo hi > p
wait
echo "wait $?"' 'hi
wait 0'

check end_of_file_only '
cat p &
sleep 0.2
: > p
wait
echo "wait $?"' 'wait 0'

check long_write_whole '
echo 0123456789012345678901234567890123456789012345678901234567890123 > f
i=0
while [ $i -lt 11 ]; do cat f f > g; mv g f; i=$((i+1)); done
cat f > p &
cat p > o
wait
echo "wait $?"' 'wait 0'
if ! cmp -s "$T/f" "$T/o"; then
    echo "FAIL long_write_whole: the file did not come through whole"
    fails=$((fails + 1))
fi

# Of two readers one gets the line, and of two writers one the room. The other had been told that there was
# some, and stayed in its call.
check two_on_one_fifo '
exec 3<>p
ended() {
    kill $x $y
    for i in 1 2 3 4 5 6 7 8 9 10 11 12; do # not long: after 2 s it was called ended, and was not
        kill -0 $x 2> /dev/null || kill -0 $y 2> /dev/null || { echo "both $1 ended"; return; }
        sleep 0.1
    done
    echo "one of the $1 stays"
}
for round in 1 2 3; do
    cat p > a & x=$!
    cat p > b & y=$!
    sleep 0.3; echo hi >&3; sleep 0.3
    ended readers
    cat a b
done
yes > p & x=$!
yes > p & y=$!
sleep 0.3
ended writers
exit 0' 'both readers ended
hi
both readers ended
hi
both readers ended
hi
both writers ended'

mkdir "$BASE/files"
cat > "$BASE/files/waits.pas" <<'P'
program waits;
var f: text;
begin assign(f, './p'); reset(f); writeln('opened') end.
P
cat > "$BASE/files/prints.pas" <<'P'
program prints;
var f: text;
begin assign(f, './g'); rewrite(f); writeln(f, 'x'); close(f); writeln('printed') end.
P
# All programs of the app shared one lock, and one that waited for a file had it.
check one_waits_the_other_runs '
pascal waits.pas &
j=$!
sleep 0.5
pascal prints.pas
kill -KILL $j
wait $j
echo "wait $?"
pascal prints.pas
exit 0' 'printed
wait 137
printed'

# What a program printed before it was killed was lost when it looped in its main part.
cat > "$BASE/files/loops.pas" <<'P'
program loops;
var f: text;
begin writeln('there'); assign(f, 'ready'); rewrite(f); close(f); while true do end.
P
cat > "$BASE/files/loops.rea" <<'P'
writeln("there"); text f; assign(f, "ready"); rewrite(f); close(f); while (true) { }
P
check killed_after_printing '
set -m
for run in "pascal loops.pas" "rea loops.rea"; do
    for sig in INT TERM KILL; do
        cat p > got &
        r=$!
        $run > p &
        j=$!
        until [ -e ready ]; do sleep 0.02; done
        rm ready
        kill -$sig $j
        wait $j
        s=$?
        wait $r
        echo "$run: $s $(cat got)"
    done
done
exit 0' 'pascal loops.pas: 130 there
pascal loops.pas: 143 there
pascal loops.pas: 137 there
rea loops.rea: 130 there
rea loops.rea: 143 there
rea loops.rea: 137 there'

# The threads of a killed program came back from a call to memory that was gone. In the app that ends
# every tab.
cat > "$BASE/files/threads.cl" <<'P'
void work() { double x; while (1) x = chudnovsky(20000000); }
int main() { text f; int t = spawn work(); f = fopen("ready", "w"); fclose(f); while (1) ; return 0; }
P
check killed_with_a_busy_thread '
clike threads.cl &
j=$!
until [ -e ready ]; do sleep 0.02; done
sleep 0.05
kill $j
wait $j
echo "wait $?"
sleep 1
echo on
exit 0' 'wait 143
on'

# A thread of the Sierpinski builtin waits until its program releases it. Killed there, it kept the lock.
cat > "$BASE/files/holds.pas" <<'P'
program holds;
var t: integer; f: text;
begin t := SierpinskiSpawnWorker(1, 1, 2, 2, 3, 3, 0, '*'); assign(f, 'ready'); rewrite(f); close(f); while true do delay(50) end.
P
cat > "$BASE/files/draws.pas" <<'P'
program draws;
var t: integer;
begin t := SierpinskiSpawnWorker(1, 1, 2, 2, 3, 3, 0, '*'); SierpinskiReleaseWorkers; WaitForThread(t) end.
P
check killed_before_the_release '
pascal holds.pas &
j=$!
until [ -e ready ]; do sleep 0.02; done
sleep 0.2
kill $j
wait $j
echo "wait $?"
pascal draws.pas | tr -d "\033" | tr "H" "\n" | grep -c "*"
exit 0' 'wait 143
3'

# A job killed while it starts a pipeline: a stage thread was using the job's vproc as the job
# destroyed it. In the app that ends every tab. It takes about 3 runs in 100, so it needs many.
n=$((n + 1))
T="$BASE/r$n"
mkdir -p "$T"
printf '%s\n' '( while :; do echo hi | cat > /dev/null; done ) & p=$!; sleep 0.02; kill $p; wait $p; echo "wait $?"' > "$T/t.sh"
bad=0
last=
i=0
while [ $i -lt 300 ]; do
    i=$((i + 1))
    began=$SECONDS
    (cd "$T" && PATH_TRUNCATE="$T" HOME="$T" TMPDIR="$T" /usr/bin/perl "$HERE/within.pl" 15 "$EXE" --no-cache t.sh > out.txt 2>/dev/null < /dev/null)
    rc=$?
    if [ "$rc" != 0 ] || [ "$(cat "$T/out.txt")" != "wait 143" ]; then
        bad=$((bad + 1))
        # 137 is the time limit after 15 s; sooner, something else killed the shell.
        last="status $rc after $((SECONDS - began)) s, printed: $(cat "$T/out.txt")"
    fi
done
if [ "$bad" != 0 ]; then
    echo "FAIL killed_starting_pipeline: $bad of 300, the last with $last"
    fails=$((fails + 1))
else
    echo "ok killed_starting_pipeline"
fi

echo "kill_blocked: $n cases, $fails failed"
[ "$fails" -eq 0 ]
