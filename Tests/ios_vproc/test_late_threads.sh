#!/bin/bash
# A kill that finds threads which have not begun, or have ended already.
#   Every tool of the app is a thread of its one process, and a kill cancels it. On a busy machine the thread may begin
# only after its kill: then the program ran all the same, when the shell had long said that it was dead. And one that
# ends just as it is killed was cancelled after it had ended, which takes the app with it or ends another program.
#   Both are rare. A library that holds threads up (held_threads.c) makes them certain.
#   test_late_threads.sh <exsh>
set -u
EXE=${1:?usage: test_late_threads.sh <exsh>}
EXE=$(cd "$(dirname "$EXE")" && pwd)/$(basename "$EXE") # The cases change directory.
HERE=$(cd "$(dirname "$0")" && pwd)
BASE=$(mktemp -d "${TMPDIR:-/tmp}/exsh-late-threads.XXXXXX") || exit 1
case "$BASE" in
    */exsh-late-threads.*) ;;
    *) echo "bad scratch directory: $BASE"; exit 1 ;;
esac
trap 'rm -rf "$BASE"' EXIT
cc -dynamiclib -o "$BASE/held.dylib" "$HERE/held_threads.c" &&
    cc -DLIBRARY="\"$BASE/held.dylib\"" -DPROGRAM="\"$EXE\"" -o "$BASE/exsh" "$HERE/held_threads.c" || exit 1

NAMES=()

# start <name> <setting> <script> <output>: the output and the errors, and the status always 0.
start() {
    local name=$1 setting=$2 script=$3 want=$4 T="$BASE/$1"
    NAMES+=("$name")
    mkdir -p "$T"
    printf '%s\n' "$script" > "$T/t.sh"
    printf '%s\n' "$want" > "$BASE/$name.want"
    (
        cd "$T" || exit 1
        env "$setting" HELD_THREADS_LOADED="$BASE/$name.loaded" HELD_THREADS_ENDED="$BASE/$name.ended" \
            PATH_TRUNCATE="$T" HOME="$T" TMPDIR="$T" /usr/bin/perl "$HERE/within.pl" 100 \
            "$BASE/exsh" --no-cache t.sh > "$BASE/$name.out" 2>&1 < /dev/null
        echo $? > "$BASE/$name.rc"
    ) &
}

# Each program is dead before its thread has begun. It must not leave its file.
start killed_before_it_began HELD_THREADS_START=500 '
printf "program late;\nvar f: text;\nbegin\n  assign(f, paramstr(1)); rewrite(f); writeln(f); close(f)\nend.\n" > late.pas
i=0
for run in "touch" "cp t.sh" "pascal late.pas" "sh -c \"echo > \$0\""; do
    i=$((i + 1))
    eval "timeout --preserve-status -s TERM 0.1 $run f$i"
    echo "$? timeout $run"
    i=$((i + 1))
    eval "$run f$i &"
    kill $!; wait $!
    echo "$? $run &"
done
sleep 3
echo f*
exit 0' '143 timeout touch
143 touch &
143 timeout cp t.sh
143 cp t.sh &
143 timeout pascal late.pas
143 pascal late.pas &
143 timeout sh -c "echo > $0"
143 sh -c "echo > $0" &
f*'

# A front end runs on a second thread, which begins half a second after the first. The kill comes in between.
start killed_between_its_threads HELD_THREADS_START=500 '
printf "program late;\nvar f: text;\nbegin\n  assign(f, paramstr(1)); rewrite(f); writeln(f); close(f);\n  writeln(1)\nend.\n" > late.pas
for i in 1 2 3; do
    timeout --preserve-status -s TERM 0.7 pascal late.pas f$i
    echo "$? timeout"
    pascal late.pas g$i &
    v=$!; sleep 0.2; kill $v; wait $v
    echo "$? &"
done
sleep 2
echo f* g*
exit 0' '143 timeout
143 &
143 timeout
143 &
143 timeout
143 &
f* g*'

# These run on a thread that their starter makes, and what it is to do is on the stack of that starter.
start killed_before_the_client_began HELD_THREADS_START=500 '
echo one > f
for run in "ssh -G localhost" "vi f"; do
    timeout --preserve-status -s TERM 0.7 $run > /dev/null 2>&1
    echo "$? timeout $run"
    $run > /dev/null 2>&1 &
    v=$!; sleep 0.2; kill $v; wait $v
    echo "$? $run &"
done
sleep 2
cat f
exit 0' '143 timeout ssh -G localhost
143 ssh -G localhost &
143 timeout vi f
143 vi f &
one'

# A signal for timeout may come when its command runs, and timeout has only just started it. That ended timeout, which took
# the command along, whatever that had made of the signal.
start signalled_as_its_command_began HELD_THREADS_CREATE=timeout:700 '
for n in 1 2; do
    : > up
    timeout 9 sh -c "trap \"echo cleaned; exit 3\" TERM; echo > up; i=0; while [ \$i -lt 60 ]; do sleep 0.05; i=\$((i + 1)); done" &
    until [ -s up ]; do sleep 0.02; done
    kill $!; wait $!; echo "status $?"
done
exit 0' 'cleaned
status 3
cleaned
status 3'

# The threads of a tool end with it, and here all in the time that the kill takes to reach the next.
start ends_as_it_is_killed HELD_THREADS_CANCEL=20 '
mkfifo p
seq 1 30000 > big
sleep 100 > p & a=$!
printf "program waits;\nprocedure w; begin delay(9000) end;\nbegin WaitForThread(CreateThread(@w)) end.\n" > waits.pas
for run in "cat p" "sort big" "pascal waits.pas" "sh -c \"cat p; :\"" "find /" "sleep 9"; do
    for wait_for in 0.05 0.3; do
        eval "$run > /dev/null 2>&1 &"
        v=$!; sleep $wait_for; kill $v 2> /dev/null; wait $v
        eval "timeout -s TERM $wait_for $run > /dev/null 2>&1"
    done
done
kill $a
cat t.sh | head -2 | tail -1
exit 0' 'mkfifo p'

for job in $(jobs -p); do wait "$job"; done
fails=0
for name in "${NAMES[@]}"; do
    rc=$(cat "$BASE/$name.rc" 2>/dev/null)
    [ -e "$BASE/$name.loaded" ] || echo "the library that holds the threads up was not loaded" >> "$BASE/$name.want"
    if [ -s "$BASE/$name.ended" ]; then
        { echo "threads used after they had ended, times and way:"; sort "$BASE/$name.ended" | uniq -c; } >> "$BASE/$name.out"
    fi
    if [ "$rc" = 0 ] && cmp -s "$BASE/$name.want" "$BASE/$name.out"; then
        echo "ok $name"
    else
        echo "FAIL $name: status ${rc:-none}"
        diff "$BASE/$name.want" "$BASE/$name.out" | head -40
        fails=$((fails + 1))
    fi
done
echo "late threads: ${#NAMES[@]} cases, $fails failed"
[ "$fails" -eq 0 ]
