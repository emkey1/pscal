#!/bin/bash
# What runs at the same time in the app's one process keeps to itself, and what asks for more
# processes, files or calls than there are ends with an error, not a hang or a crash.
#   Applets kept their state in variables that all of them shared: `md` twice at once, or `ls`, ended
# the app. $? was one for all shells. A nested shell saw the functions, aliases and options of the one
# that started it. /proc/self was a link that everyone rewrote, /proc/<pid> stayed when its task had
# ended. A pipeline whose stages could not all be started waited for ever.
#   Each case runs in its own process and its own throwaway root, all at the same time.
#   test_together.sh <exsh> [name...]
set -u
EXE=${1:?usage: test_together.sh <exsh> [name...]}
EXE=$(cd "$(dirname "$EXE")" && pwd)/$(basename "$EXE") # The cases change directory.
HERE=$(cd "$(dirname "$0")" && pwd)
shift
ONLY=" $* "
BASE=$(mktemp -d "${TMPDIR:-/tmp}/exsh-together.XXXXXX") || exit 1
case "$BASE" in
    */exsh-together.*) ;;
    *) echo "bad scratch directory: $BASE"; exit 1 ;;
esac
trap 'rm -rf "$BASE"' EXIT

NAMES=()

# start <name> <script> <output> [open files]: the output and the errors, and the status always 0.
# A case that hangs is stopped after a minute, or IOS_HOST_PATIENCE=N minutes; the slowest wait 15 s, as bash does, for a
# process.
#   HELD=1 start ...: with threads held up now and then, as on a busy machine (held_threads.c).
#   HELD=TOOL:N start ...: that tool's threads also where they take a lock, one time in N.
#   HELD=1 NAPS=N start ...: with short sleeps that last N times as long, as on a Mac's slow cores.
start() {
    local name=$1 script=$2 want=$3 files=${4:-} held=${HELD:-} naps=${NAPS:-1}
    [ "$ONLY" = "  " ] || case $ONLY in *" $name "*) ;; *) return ;; esac
    NAMES+=("$name")
    local T="$BASE/$name"
    mkdir -p "$T"
    printf '%s\n' "$script" > "$T/t.sh"
    printf '%s\n' "$want" > "$BASE/$name.want"
    if [ -n "$held" ] && [ ! -e "$BASE/held.dylib" ]; then
        cc -dynamiclib -o "$BASE/held.dylib" "$HERE/held_threads.c" || exit 1
    fi
    (
        cd "$T" || exit 1
        if [ -n "$files" ]; then
            ulimit -Sn "$files" && ulimit -Hn "$files" || exit 1
        fi
        # To a file: a pipe would wait for anything the script left behind.
        # The library's name goes in through env: the system drops it where it runs perl.
        PATH_TRUNCATE="$T" HOME="$T" TMPDIR="$T" /usr/bin/perl "$HERE/within.pl" 60 \
            ${held:+/usr/bin/env DYLD_INSERT_LIBRARIES="$BASE/held.dylib" HELD_THREADS_LOADED="$BASE/$name.held" HELD_THREADS_LOCKS="$held" HELD_THREADS_NAPS="$naps"} \
            "$EXE" --no-cache t.sh > "$BASE/$name.out" 2>&1 < /dev/null
        echo $? > "$BASE/$name.rc"
        [ -z "$held" ] || [ -e "$BASE/$name.held" ] || echo "the library was not loaded" >> "$BASE/$name.out"
    ) &
}

start md_at_once '
n=0
while [ $n -lt 8 ]; do
    i=0
    while [ $i -lt 40 ]; do echo "See [link $n $i][r$n-$i] and *text*."; echo; i=$((i+1)); done > m$n.md
    i=0
    while [ $i -lt 40 ]; do echo "[r$n-$i]: http://example.com/$n/$i"; i=$((i+1)); done >> m$n.md
    md m$n.md > one$n 2>&1
    n=$((n+1))
done
bad=0
for round in 1 2 3 4 5; do
    for n in 0 1 2 3 4 5 6 7; do md m$n.md > all$n 2>&1 & done
    wait
    for n in 0 1 2 3 4 5 6 7; do cmp -s one$n all$n || bad=$((bad+1)); done
done
[ -s one0 ] && echo "different: $bad"
exit 0' 'different: 0'

start ls_at_once '
mkdir l
n=0
while [ $n -lt 200 ]; do : > l/f$n; n=$((n+1)); done
ls -t l > want.t; ls -S -l l > want.s; ls -r l > want.r; ls l > want.p
bad=0
for round in 1 2 3 4 5 6 7 8 9 10 11 12; do
    ls -t l > got.t & ls -S -l l > got.s & ls -r l > got.r & ls l > got.p &
    wait
    for k in t s r p; do cmp -s want.$k got.$k || bad=$((bad+1)); done
done
[ -s want.p ] && echo "different: $bad"
exit 0' 'different: 0'

start status_of_its_own '
# A builtin that leaves $? alone must give 0, whatever the other shells do.
busy() {
    local i=0 bad=0
    while [ $i -lt 200 ]; do
        false; builtin delay int:0
        [ $? -eq 0 ] || bad=$((bad+1))
        i=$((i+1))
    done
    echo "wrong: $bad"
}
for n in 1 2 3 4 5 6 7 8; do busy & done
wait
exit 0' 'wrong: 0
wrong: 0
wrong: 0
wrong: 0
wrong: 0
wrong: 0
wrong: 0
wrong: 0'

start nested_shell_of_its_own '
f() { echo "still here"; }
alias outer="echo outer"
shopt -s nullglob
set -f
cat > n.sh <<"END"
type f > /dev/null 2>&1 || echo "no function"
alias outer > /dev/null 2>&1 || echo "no alias"
shopt -q nullglob || echo "no nullglob"
case $- in *f*) echo "noglob is on" ;; *) echo "no noglob" ;; esac
g() { :; }
alias inner=x
shopt -s dotglob
set -u
END
exsh n.sh
type g > /dev/null 2>&1 || echo "no function back"
alias inner > /dev/null 2>&1 || echo "no alias back"
shopt -q dotglob || echo "no dotglob back"
echo "no nounset back$nothing"
f
shopt -q nullglob && echo "nullglob stays"
exit 0' 'no function
no alias
no nullglob
no noglob
no function back
no alias back
no dotglob back
no nounset back
still here
nullglob stays'

# A journal, the cost warnings and the list of what is denied are one run's, not the app's.
start journals_of_their_own '
cat > read.aether <<\A
fn main() -> Void {
    let s = "";
    fx { s = read_file("in.txt"); print(s); }
}
A
cat > slow.aether <<\A
@cost 1 ms
fn slow(n: Int) -> Int {
    let t = 0;
    loop i in 0..n { t = t + i mod 7; }
    ret t;
}
fn main() -> Void { fx { println("sum ", slow(2000000)); } }
A
echo first > in.txt
aether --no-cache --fx-record a.fx read.aether | cat
echo second > in.txt
i=0
while [ $i -lt 6 ]; do
    aether --no-cache --fx-replay a.fx read.aether > old$i &
    aether --no-cache read.aether > new$i &
    aether --no-cache --fx-record b$i.fx read.aether > made$i &
    i=$((i+1))
done
wait
cat old? | sort | uniq -c
cat new? made? | sort | uniq -c
i=0
while [ $i -lt 6 ]; do aether --no-cache --fx-replay b$i.fx read.aether; i=$((i+1)); done | sort | uniq -c
aether --no-cache --check-cost slow.aether 2>&1 | grep -c COST-001
aether --no-cache slow.aether 2>&1 | grep -c COST-001
export PSCAL_VM_DENY=io
aether --no-cache read.aether 2>&1 | grep -c "denied by"
unset PSCAL_VM_DENY
aether --no-cache read.aether
exit 0' 'first
      6 first
     12 second
      6 second
1
0
1
second'

start endless_calls '
f() { f; }
{
    f & wait $!; echo "a job: $?"
    f | cat; echo "a stage: ${PIPESTATUS[0]}"
    x=$(f); echo "a substitution: $?"
    ( f ); echo "a subshell: $?"
    echo "f() { f; }; f; echo not here" > n.sh
    exsh n.sh; echo "a shell: $?"
} 2> err.txt
grep -c "maximum function nesting level exceeded" err.txt
exit 0' 'a job: 1
a stage: 1
a substitution: 1
a subshell: 1
a shell: 1
5'

start endless_subshells '
ulimit -u 30
f() { ( f ); }
f
echo "after $?"
( echo "a subshell again" )
# The one that was refused has given its number back.
ps > list; grep -c " task$" list
exit 0' 't.sh: line 3: fork: retry: Resource temporarily unavailable
t.sh: line 3: fork: retry: Resource temporarily unavailable
t.sh: line 3: fork: retry: Resource temporarily unavailable
t.sh: line 3: fork: retry: Resource temporarily unavailable
t.sh: line 3: fork: Resource temporarily unavailable
after 254
a subshell again
0'

# Its first commands don't end while it waits for a process, 15 seconds in all. It counted naps, so on slow cores that
# took 45.
HELD=1 NAPS=3 start refused_pipeline '
( ulimit -u 8; eval "sleep 35 | sleep 35 | sleep 35 | sleep 35 | sleep 35 | sleep 35 | sleep 35 | sleep 35 | cat"; echo not reached )
echo "after $?"
ps > list; grep -c " task$" list
exit 0' 't.sh: line 2: fork: retry: Resource temporarily unavailable
t.sh: line 2: fork: retry: Resource temporarily unavailable
t.sh: line 2: fork: retry: Resource temporarily unavailable
t.sh: line 2: fork: retry: Resource temporarily unavailable
t.sh: line 2: fork: Resource temporarily unavailable
after 254
0'

# What waits for a time looks at the clock, however long its naps are. Delay took 6 seconds for these 2, and top the same.
HELD=1 NAPS=3 start waits_by_the_clock '
echo "uses crt; begin Delay(2000); end." > d.pas
took() {
    local t=${EPOCHREALTIME/./}
    "$@" > /dev/null
    t=$(( (${EPOCHREALTIME/./} - t) / 1000 ))
    if [ $t -ge 2000 ] && [ $t -lt 5000 ]; then echo "$1 in time"; else echo "$1 took $t ms"; fi
}
took sleep 2
took pascal d.pas
took top -b -d 1 -n 3
exit 0' 'sleep in time
pascal in time
top in time'

# Here they do, so there is room for the others in the end.
start crowded_pipeline '
for i in 1 2 3 4 5; do
( ulimit -u 8; eval "echo through | cat | cat | cat | cat | cat | cat | cat | cat | cat" 2>&1 | grep -v "fork: retry"; echo "after $?" )
done
exit 0' 'through
after 0
through
after 0
through
after 0
through
after 0
through
after 0'

# While all of its stages begin at once, it needs up to 80.
start few_files_pipeline '
p=cat
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do p="$p | cat"; done
eval "echo through | $p"
echo "after $?"
exit 0' 'through
after 0' 100

start few_files_subshells '
f() { if [ $1 -gt 0 ]; then ( f $(($1 - 1)) ); else echo bottom; fi; }
f 5
f 60
echo "after $?"
f 5
exit 0' 'bottom
t.sh: line 2: fork: Too many open files
after 254
bottom' 60

# The first command stays: with one that ends, the others end and give their files back while it still starts them.
start few_files_long_pipeline '
p=cat
i=0
while [ $i -lt 300 ]; do p="$p | cat"; i=$((i+1)); done
( eval "sleep 50 | $p" ) > out.txt 2>&1
echo "after $?"
sort -u out.txt
exit 0' 'after 254
t.sh: line 5: fork: Too many open files' 60

# A front end that ended woke a thread of its own with a SIGINT, and in macOS one that is sent to a thread goes to any that
# waits for it: the program beside it, or one in another tab, was interrupted as if by Ctrl-C.
HELD=1 start programs_side_by_side '
echo "int main() { return 0; }" > quiet.clike
echo "int main() { printf(\"through\\n\"); return 0; }" > says.clike
i=0
while [ $i -lt 60 ]; do
    clike --no-cache quiet.clike | clike --no-cache says.clike
    i=$((i+1))
done > out.txt
echo "$(grep -c "^through$" out.txt) of $i"
exit 0' '60 of 60'

# An applet that works on and on asks now and then whether it was interrupted. A Ctrl-C that came while it asked left it
# waiting for a signal of the host, for ever. With one long line `yes` asks at every line.
HELD=yes:20 start interrupted_as_it_asks '
set -m
line=$(printf %070000d 1)
i=0
while [ $i -lt 15 ]; do
    p=
    for n in 1 2 3 4 5 6 7 8; do yes $line > /dev/null & p="$p $!"; done
    sleep 0.0$((RANDOM % 5))
    kill -INT $p
    wait $p
    i=$((i+1))
done 2> err.txt
echo "$i rounds"
exit 0' '15 rounds'

# The shell looked only five times a second whether the front end it ran had ended, so each took 0.2 s.
start many_short_programs '
SECONDS=0
i=0
while [ $i -lt 100 ]; do clike -v > /dev/null; i=$((i+1)); done
echo "$i programs, soon enough: $((SECONDS < 18 * ${IOS_HOST_PATIENCE:-1}))"
exit 0' '100 programs, soon enough: 1'

start proc_of_its_own '
look() {
    local i=0 bad=0 line parent
    while [ $i -lt 60 ]; do
        line=
        read -r line < /proc/self/stat
        # What is behind the name: the state, then the parent, which is this shell.
        line=${line##*) }
        parent=${line#* }
        parent=${parent%% *}
        [ "$parent" = "$BASHPID" ] || bad=$((bad+1))
        i=$((i+1))
    done
    echo "of another task: $bad"
}
for n in 1 2 3 4 5 6 7 8; do look & done
wait
exit 0' 'of another task: 0
of another task: 0
of another task: 0
of another task: 0
of another task: 0
of another task: 0
of another task: 0
of another task: 0'

# A look at one of many descriptors wrote the entries of all: a listing of 900 took minutes. And a
# new task got only the first 32 of them.
start many_files_listed '
i=10
while [ $i -lt 910 ]; do eval "exec $i< /dev/null"; i=$((i+1)); done
echo $(( $(ls /proc/self/fd | wc -l) >= 900 )) $(( $(ls -l /proc/$$/fd | grep -c /dev/null) >= 900 ))
( [ -e /proc/self/fd/909 ] && [ ! -e /proc/self/fd/910 ] && cat /proc/self/fdinfo/909 | head -1 )
exec 909<&-
[ ! -e /proc/$$/fd/909 ] && [ ! -e /proc/$$/fdinfo/909 ] && [ -e /proc/$$/fd/908 ] && echo closed
exit 0' '1 1
pos:	0
closed'

start proc_shows_what_is '
mkdir -p d/e
sleep 1 & p=$!
[ -d /proc/$p ] && cat /proc/$p/comm
cut -d " " -f 2 /proc/$p/stat
wait $p
[ -d /proc/$p ] && echo "$p is still there"
[ -d /proc/99999 ] && echo "99999 is there"
sleep 9 & a=$!
echo /proc/[0-9]* > first
sleep 9 & b=$!
case " $(echo /proc/[0-9]*) " in *" /proc/$b "*) echo "a pattern finds it" ;; esac
kill $a
wait $a 2> /dev/null
case " $(echo /proc/[0-9]*) " in *" /proc/$a "*) echo "$a is still found" ;; esac
cat /proc/[0-9]*/comm | grep -c "^sleep$"
kill $b
cd d/e
readlink /proc/$$/cwd | grep -c "/d/e$"
[ "$(ulimit -n)" = "$(grep "Max open files" /proc/self/limits | tr -s " " | cut -d " " -f 4)" ] && echo "its open files"
[ "$(ulimit -u)" = "$(grep "Max processes" /proc/self/limits | tr -s " " | cut -d " " -f 3)" ] && echo "its processes"
exec 300> f300
ls /proc/$$/fd | grep -c "^300$"
echo written > /dev/fd/300
cat f300
ls /proc/self/ | grep -c "^stat$"
exit 0' 'sleep
(sleep)
a pattern finds it
1
1
its open files
its processes
1
written
1'

wait
fails=0
for name in "${NAMES[@]}"; do
    rc=$(cat "$BASE/$name.rc" 2>/dev/null)
    if [ "$rc" = 0 ] && cmp -s "$BASE/$name.want" "$BASE/$name.out"; then
        echo "ok $name"
    else
        echo "FAIL $name: status ${rc:-none}"
        echo "want:"; cat "$BASE/$name.want"
        echo "got:"; head -40 "$BASE/$name.out"
        fails=$((fails + 1))
    fi
done
echo "together: ${#NAMES[@]} cases, $fails failed"
[ "$fails" -eq 0 ]
