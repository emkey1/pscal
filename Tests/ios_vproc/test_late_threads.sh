#!/bin/bash
# A kill that finds threads which have not begun, or have ended already.
#   Every tool of the app is a thread of its one process, and a kill cancels it. On a busy machine the thread may begin
# only after its kill: then the program ran all the same, when the shell had long said that it was dead. And one that
# ends just as it is killed was cancelled after it had ended, which takes the app with it or ends another program.
#   Both are rare. A library that holds threads up (held_threads.c) makes them certain.
#   test_late_threads.sh <exsh> [case...]
set -u
EXE=${1:?usage: test_late_threads.sh <exsh> [case...]}
EXE=$(cd "$(dirname "$EXE")" && pwd)/$(basename "$EXE") # The cases change directory.
ONLY=${*:2}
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

# start <name> <settings> <script> <output>: the output and the errors, and the status always 0.
start() {
    local name=$1 settings=$2 script=$3 want=$4 T="$BASE/$1"
    case " $ONLY " in "  " | *" $name "*) ;; *) return ;; esac
    NAMES+=("$name")
    mkdir -p "$T"
    printf '%s\n' "$script" > "$T/t.sh"
    printf '%s\n' "$want" > "$BASE/$name.want"
    (
        cd "$T" || exit 1
        env $settings HELD_THREADS_LOADED="$BASE/$name.loaded" HELD_THREADS_ENDED="$BASE/$name.ended" \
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

# The system's loader has an open of its own, where a cancel acts too, and one that does ends the whole process. OpenSSL looks
# itself up when it is first used. With each lock 1 ms late the kill comes in there.
start killed_while_a_library_loads HELD_THREADS_BEGIN=200:1 '
for run in "md5sum /dev/zero" "sha256sum /dev/zero" "ssh-keygen -q -t rsa -b 16384 -N x -f k"; do
    for pause in 0.1 0.2 0.3; do
        $run > /dev/null 2>&1 &
        v=$!; sleep $pause; kill $v; wait $v
        echo "$? $run"
    done
done
exit 0' '143 md5sum /dev/zero
143 md5sum /dev/zero
143 md5sum /dev/zero
143 sha256sum /dev/zero
143 sha256sum /dev/zero
143 sha256sum /dev/zero
143 ssh-keygen -q -t rsa -b 16384 -N x -f k
143 ssh-keygen -q -t rsa -b 16384 -N x -f k
143 ssh-keygen -q -t rsa -b 16384 -N x -f k'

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

# A pipeline's stages are threads too. Each of these jobs has started its first stage, which has not begun yet. It went on
# after the kill of its group.
start killed_before_its_stage_began HELD_THREADS_START=100 '
set -m
f() { { sleep 1; echo ran > f1; } | cat; }
echo "{ sleep 1; echo ran > f2; } | cat" > s
echo "{ sleep 1; echo ran > f3; } | cat" > t
for run in "f" ". ./s" "sh ./t" "eval \"{ sleep 1; echo ran > f4; } | cat\"" "{ sleep 1; echo ran > f5; } | cat" \
    "( { sleep 1; echo ran > f6; } | cat | cat )"; do
    eval "$run &"
    v=$!; sleep 0.15; kill -- -$v; wait $v
    echo "$? $run"
done
sleep 1.5
echo f?
exit 0' '143 f
143 . ./s
143 sh ./t
143 eval "{ sleep 1; echo ran > f4; } | cat"
143 { sleep 1; echo ran > f5; } | cat
143 ( { sleep 1; echo ran > f6; } | cat | cat )
f?'

# The same with a stop: that stage ran while its job was stopped.
start stopped_before_its_stage_began HELD_THREADS_START=100 '
set -m
f() { { sleep 0.5; echo ran > f1; } | cat; }
echo "{ sleep 0.5; echo ran > f2; } | cat" > s
echo "{ sleep 0.5; echo ran > f3; } | cat" > t
f & . ./s & sh ./t & eval "{ sleep 0.5; echo ran > f4; } | cat" &
{ sleep 0.5; echo ran > f5; } | cat &
( { sleep 0.5; echo ran > f6; } | cat | cat ) &
{ sleep 0.5; echo ran > f7; } &
sleep 0.15
for i in 1 2 3 4 5 6 7; do kill -STOP %$i; done
sleep 1.5
echo f?
for i in 1 2 3 4 5 6 7; do kill -CONT %$i; done
wait
echo f?
exit 0' 'f?
f1 f2 f3 f4 f5 f6 f7'

# A job that is stopped starts no other stage. It has started the first when the stop comes.
start stopped_between_its_stages HELD_THREADS_CREATE=eval:300 '
set -m
eval "{ sleep 0.5; echo ran > f1; } | { sleep 0.5; echo ran > f2; } | cat" &
sleep 0.15; kill -STOP %1
sleep 1.5
echo f?
kill -CONT %1
wait
echo f?
exit 0' 'f?
f1 f2'

# Ctrl-C and `kill 0` for a script in front. Its last stage, which runs at once, sends them, and the first went on.
start signalled_before_its_stage_began HELD_THREADS_START=150 '
n=0
for sig in INT TERM; do
    trap "echo trapped" $sig
    for run in "sh ./s" "sh -c \". ./s\"" "sh -c \"eval \\\"\\\$(cat s)\\\"\"" ". ./s"; do
        n=$((n + 1))
        echo "{ sleep 1; echo ran > f$n; } | { sleep 0.05; kill -$sig 0; cat; }" > s
        eval "$run"
        echo "$sig $? $run"
    done
    trap - $sig
done
trap "" TERM
{ sleep 0.3; echo ran > ignored; } | { sleep 0.05; kill -TERM 0; cat; }
sleep 1.5
echo f? ignored
exit 0' 'trapped
INT 130 sh ./s
trapped
INT 130 sh -c ". ./s"
trapped
INT 130 sh -c "eval \"\$(cat s)\""
trapped
INT 130 . ./s
trapped
TERM 143 sh ./s
trapped
TERM 143 sh -c ". ./s"
trapped
TERM 143 sh -c "eval \"\$(cat s)\""
trapped
TERM 143 . ./s
f? ignored'

# Here the job itself sees that it was killed, just before the kill ends its thread. It put what the pipeline had been
# before in the place of what its first stage was about to read, and that ended the app.
start killed_between_its_stages "HELD_THREADS_START=150 HELD_THREADS_CREATE=eval:100 HELD_THREADS_CANCEL=100" '
set -m
for i in 1 2 3; do
    eval "{ sleep 1; echo ran > f$i; } | { sleep 1; echo ran > g$i; } | cat" &
    v=$!; sleep 0.2; kill -- -$v; wait $v
    echo $?
done
sleep 1.5
echo f? g?
exit 0' '143
143
143
f? g?'

# In the apps a job that is killed alone takes its stages along, and not only those that have begun.
start its_stages_end_with_the_job HELD_THREADS_START=100 '
f() { { sleep 1; echo ran > f1; } | cat; }
f & v=$!; sleep 0.15; kill $v; wait $v; echo $?
eval "{ sleep 1; echo ran > f2; } | cat" & v=$!; sleep 0.15; kill $v; wait $v; echo $?
sleep 1.5
echo f?
exit 0' '143
143
f?'

# The kill comes when the script has looked for signals and the command that follows is not there yet: that one ran on for
# as long as it liked, or until the script was cut off after two seconds.
start no_command_begins_after_the_kill HELD_THREADS_IN=vprocRegisterThread:200 '
for i in 0 1 2 3 4 5 6 7 8 9 0 2 4 6 1 3 5 7; do
    exsh -c "eval \"sleep 9\"; echo no" > /dev/null & v=$!; sleep 0.00$i; from=$EPOCHREALTIME; kill $v; wait $v; s=$?; to=$EPOCHREALTIME
    echo $s $(((${to/./} - ${from/./}) / 1500000))
done
exit 0' '143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0
143 0'

# Nor when a stage begins just after the job was killed. It saw its pipe close, since the stage before it was dead, and
# went on with what comes next.
for held in HELD_THREADS_IN=vprocWaitIfStopped:80 HELD_THREADS_IN=vprocSetShellTask:80 "HELD_THREADS_START=30 HELD_THREADS_BEGIN=20:5"; do
    case $held in *Stopped*) name=no_stage_begins_after_the_kill ;; *Task*) name=no_stage_begins_after_the_kill_2 ;; *) name=no_stage_begins_after_the_kill_3 ;; esac
    start $name "$held" '
i=0
while [ $i -lt 4 ]; do
    i=$((i + 1))
    sleep 1 | ( read x; echo no ) & v=$!; sleep 0.05; kill $v; wait $v; s=$?
    sleep 1 | { read x; echo no; } & v=$!; sleep 0.05; kill $v; wait $v; s="$s $?"
    { sleep 1; echo ran > f$i; } | cat & v=$!; sleep 0.15; kill $v; wait $v; s="$s $?"
    sleep 1 | ( trap "echo bye" EXIT; read x; echo no ) | cat & v=$!; sleep 0.05; kill $v; wait $v; echo "$s $?"
done
sleep 1.5
echo f?
exit 0' '143 143 143 143
143 143 143 143
143 143 143 143
143 143 143 143
f?'
done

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

# A shell acts on a signal before its next command. Any of its threads may take the signal for it, such as the one of a
# command that ends just then, and until that had noted it the shell found nothing: its trap came a command late.
start trapped_before_the_next_command HELD_THREADS_IN=vprocNoteCaughtSignal:300,vprocNoteSignal:300 '
echo "sleep 5; echo no" > s
later() { ( sleep 0.5; kill -$1 0 ) & }
for sig in TERM INT; do
    trap "echo trapped" $sig
    later $sig; ( sleep 5; echo no )
    echo "$sig $? subshell"; wait
    later $sig; ( sleep 5; echo no ) | cat
    echo "$sig ${PIPESTATUS[*]} subshell in a pipeline"; wait
    later $sig; ( ( sleep 5; echo no ); echo no )
    echo "$sig $? two of them"; wait
    later $sig; sleep 5
    echo "$sig $? command"; wait
    later $sig; sh ./s
    echo "$sig $? script"; wait
    trap - $sig
done
exit 0' 'trapped
TERM 143 subshell
trapped
TERM 143 143 subshell in a pipeline
trapped
TERM 143 two of them
trapped
TERM 143 command
trapped
TERM 143 script
trapped
INT 130 subshell
trapped
INT 130 130 subshell in a pipeline
trapped
INT 130 two of them
trapped
INT 130 command
trapped
INT 130 script'

# A script signals its group, itself included, while the jobs in it end. Its own trap was noted in the middle of that,
# and the kill then ended threads that had left meanwhile.
start signals_its_group_as_its_jobs_end HELD_THREADS_IN=vprocNoteCaughtSignal:300,vprocNoteSignal:300 '
set -m
echo "trap \"echo trapped >> log\" TERM; sleep 0.3; kill -TERM 0; echo \"sent \$?\" >> log" > s
echo "sleep 0.5 & sleep 0.55 & ( sleep 0.6 ) & { sleep 0.5; } | cat & sleep 0.65 | cat &
sh ./s
echo no" > t
for i in 1 2 3; do
    sh ./t
    echo $?
    until grep -q sent log 2>/dev/null; do sleep 0.1; done
    cat log; rm log
done
exit 0' '143
trapped
sent 0
143
trapped
sent 0
143
trapped
sent 0'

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
