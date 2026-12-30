#!/bin/bash
# Applets where their output is known, run in the app's shell.
#   test_applets.sh <exsh>
set -u
EXE=${1:?usage: test_applets.sh <exsh>}
EXE=$(cd "$(dirname "$EXE")" && pwd)/$(basename "$EXE") # The cases change directory.
HERE=$(cd "$(dirname "$0")" && pwd)
BASE=$(mktemp -d "${TMPDIR:-/tmp}/exsh-applets.XXXXXX") || exit 1
case "$BASE" in
    */exsh-applets.*) ;;
    *) echo "bad scratch directory: $BASE"; exit 1 ;;
esac
trap 'rm -rf "$BASE"' EXIT

fails=0
n=0

# check <name> <script> <output>, with the status always 0. Each case has a root of its own, with a copy
# of what is in $BASE/files.
check() {
    local name=$1 script=$2 want=$3 out rc
    n=$((n + 1))
    local T="$BASE/r$n"
    mkdir -p "$T"
    [ ! -d "$BASE/files" ] || cp "$BASE/files"/* "$T/"
    printf '%s\n' "$script" > "$T/t.sh"
    (cd "$T" && PATH_TRUNCATE="$T" HOME="$T" TMPDIR="$T" /usr/bin/perl "$HERE/within.pl" 20 "$EXE" --no-cache t.sh > out.txt 2>&1 < /dev/null)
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

# A link to an absolute path led nowhere, since the kernel looked for it outside the app's tree.
# So did a relative one that climbs past the root, which is stored and read as an absolute one.
check absolute_links '
mkdir -p a/b other
echo inside > a/b/f
ln -s /a/b/f file
ln -s /a/b dir
ln -s / top
ln -s /a/b/none none
ln -s ../../../../a/b/f a/b/up
cat file dir/f top/a/b/f a/b/up
readlink file dir top none a/b/up
echo "seen: $(ls -l file | sed "s/.* file/file/"), $(stat -c %s file) bytes"
[ -e file ] && [ ! -e none ] && [ -L none ] && [ -d dir ] && echo tests
readlink -f dir/f; realpath top/a/b
cp -P file other/; mv dir other/; cat other/file other/dir/f; readlink other/dir
tar cf t.tar file other; mkdir out; tar xf t.tar -C out; cat out/file out/other/dir/f; readlink out/file
cd other/dir && pwd && pwd -P
echo more >> /file; wc -l < /a/b/f | tr -d " "
rm /file; ls /a/b/f; find /other -type l | sort
ln -s /proc/self/cmdline /me; readlink /me; ln -sf /dev/null /void; echo x > /void && readlink /void
exit 0' 'inside
inside
inside
inside
/a/b/f
/a/b
/
/a/b/none
/a/b/f
seen: file -> /a/b/f, 6 bytes
tests
/a/b/f
/a/b
inside
inside
/a/b
inside
inside
/a/b/f
/other/dir
/a/b
2
/a/b/f
/other/dir
/other/file
/proc/self/cmdline
/dev/null'

# `bash` is this shell in the apps, by every way to start it.
check command_bash '
printf "%s\n" "#!/bin/bash" "echo script \$# \$1" > s.sh; chmod +x s.sh
bash -c "echo c \$0 \$1" name one
bash s.sh a b; ./s.sh a; /bin/bash s.sh; /usr/bin/bash -e s.sh x; /usr/bin/env bash s.sh y
echo "echo from input" | bash
bash --norc --noprofile -c "set -o pipefail; false | true; echo \$?"
echo z | xargs bash -c "echo xargs \$1" _
find s.sh -exec bash -c "echo find \$1" _ {} \;
bash -c "exit 7"; echo $?
type -t bash; command -v bash > /dev/null && echo there
( exec bash -c "echo exec" )
bash -c "echo \${BASH_VERSINFO[0]}"
exit 0' 'c name one
script 2 a
script 1 a
script 0
script 1 x
script 1 y
from input
1
xargs z
find s.sh
7
builtin
there
exec
5'

# A link to a folder, named on the command line, shows the folder unless the listing is long. It
# printed the link's own name whenever the output was not coloured, as in a pipe.
check ls_link_to_folder '
mkdir d
touch d/x
ln -s d l
ln -s nowhere n
echo "l:" $(ls l)
echo "l/:" $(ls l/)
echo "-L:" $(ls -L l)
echo "-H:" $(ls -H l)
echo "-d:" $(ls -d l)
echo "-F:" $(ls -F l)
echo "-l:" $(ls -l l | grep -c -e "-> d")
echo "-l l/:" $(ls -l l/ | grep -c "x$")
echo "a link to nothing:" $(ls n)
exit 0' 'l: x
l/: x
-L: x
-H: x
-d: l
-F: l@
-l: 1
-l l/: 1
a link to nothing: n'

# What a program prints comes in the order it was printed, whether it names the output or not and
# whichever of its threads prints it, and is there at a flush. The app had a stream for each thread, and
# `output` and `stdout` named another one.
mkdir "$BASE/files"
cat > "$BASE/files/order.pas" <<'P'
program order;
begin
  writeln('a'); writeln(output, 'b'); write(output, 'c '); write('d ');
  writeln(output); writeln('e'); flush(output); writeln(output, 'f')
end.
P
cat > "$BASE/files/order.cl" <<'P'
int main() {
    printf("a\n"); fprintf(stdout, "b\n"); printf("c\n"); fprintf(stdout, "d\n"); printf("e\n"); fprintf(stderr, "f\n"); printf("g\n");
    return 0;
}
P
cat > "$BASE/files/order.rea" <<'P'
writeln("a"); writeln(stdout, "b"); writeln("c"); printf("d\n"); fprintf(stdout, "e\n"); writeln("f");
P
cat > "$BASE/files/flushes.pas" <<'P'
program flushes;
var n: integer;
begin
  writeln('there'); flush(output);
  while true do n := n + 1
end.
P
cat > "$BASE/files/threads.pas" <<'P'
program threads;
var t: integer;
procedure work; begin writeln('b') end;
begin
  writeln('a'); t := CreateThread(@work); WaitForThread(t);
  writeln('c'); t := CreateThread(@work); WaitForThread(t); writeln('d')
end.
P
cat > "$BASE/files/threads.aether" <<'P'
fn b() -> Void { fx { println("b"); } }
fn quiet() -> Void { ret; }
fn main() -> Int { fx { println("a"); } par { b(); quiet(); } fx { println("c"); } par { b(); quiet(); } fx { println("d"); } ret 0; }
P
cat > "$BASE/files/reads.pas" <<'P'
program reads;
var t, n: integer;
procedure work; var m: integer; begin read(m); writeln('thread ', m) end;
begin
  read(n); writeln('main ', n); t := CreateThread(@work); WaitForThread(t); read(n); writeln('main ', n)
end.
P
check output_in_order '
for p in "pascal order.pas" "clike order.cl" "rea order.rea" "pascal threads.pas" "aether threads.aether"; do
    $p > o 2>&1; echo "$p:" $(cat o)
    $p 2>&1 | cat > o; echo "$p, a pipe:" $(cat o)
done
echo "pascal reads.pas:" $(echo 1 2 3 | pascal reads.pas)
pascal flushes.pas > flushed & v=$!
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do [ -s flushed ] && break; sleep 0.2; done
cat flushed
kill $v
exit 0' 'pascal order.pas: a b c d e f
pascal order.pas, a pipe: a b c d e f
clike order.cl: a b c d e f g
clike order.cl, a pipe: a b c d e f g
rea order.rea: a b c d e f
rea order.rea, a pipe: a b c d e f
pascal threads.pas: a b c b d
pascal threads.pas, a pipe: a b c b d
aether threads.aether: a b c b d
aether threads.aether, a pipe: a b c b d
pascal reads.pas: main 1 thread 2 main 3
there'

# Commands that share an input file go on where the one before stopped. A program or a tool that reads
# ahead kept what it had not used.
cat > "$BASE/files/line.pas" <<'P'
program aline; var s: string; begin readln(s); write(s, ' ') end.
P
cat > "$BASE/files/char.pas" <<'P'
program achar; var c: char; begin read(c); write('<', c, '> '); if eof then writeln('?') end.
P
cat > "$BASE/files/halts.pas" <<'P'
program halts; var s: string; begin readln(s); write(s, ' '); halt(3) end.
P
cat > "$BASE/files/line.cl" <<'P'
int main() { str s; readln(s); printf("%s ", s); return 0; }
P
cat > "$BASE/files/line.rea" <<'P'
str s; readln(s); write(s, " ");
P
cat > "$BASE/files/line.aether" <<'P'
fn main() -> Void { fx { let s: Text = read_line(); print(s, " "); } ret; }
P
check input_goes_on '
printf "1\n2\n3\n4\n5\n6\n7\n8\n" > in
rest() { echo $(cat); }
{ pascal line.pas; clike line.cl; rea line.rea; aether line.aether; rest; } < in
{ pascal halts.pas; read x; echo "$? $x"; pascal line.pas; rest; } < in
{ pascal char.pas; pascal char.pas; rest; } < in
( pascal line.pas; rest ) < in
sh -c "pascal line.pas; cat" < in | (rest)
{ head -n 1; pascal line.pas; sed 1q; rest; } < in
{ awk "NR == 2 { exit }"; rest; } < in
{ grep -m 1 3; grep -A 1 -m 1 5; rest; } < in
{ dd bs=2 count=1 2> /dev/null; pascal line.pas; rest; } < in
{ cat; pascal line.pas; echo "none"; } < in | (rest)
cat in | { pascal line.pas; echo; }
exit 0' '1 2 3 4 5 6 7 8
1 0 2
3 4 5 6 7 8
<1> <
> 2 3 4 5 6 7 8
1 2 3 4 5 6 7 8
1 2 3 4 5 6 7 8
1
2 3
4 5 6 7 8
3 4 5 6 7 8
3
5
6
6 7 8
1
2 3 4 5 6 7 8
1 2 3 4 5 6 7 8 none
1 '

# A command that had to be killed gives 137, one that went when it was asked 124. Options as GNU's timeout takes them.
check timeout_status '
timeout -s KILL 0.3 sleep 5; echo "KILL $?"
timeout -k 0.3 1 sh -c "trap \"\" TERM; sleep 5; sleep 5"; echo "-k $?"
timeout 0.3 sleep 5; echo "TERM $?"
timeout -p 0.3 sleep 5; echo "-p $?"
timeout -ps INT 0.3 sleep 5; echo "-ps INT $?"
timeout -ps QUIT 0.3 sleep 5; echo "-ps QUIT $?"
timeout --foreground --sig=sigterm --pres 0.3 sleep 5; echo "long $?"
timeout -v 0.3 sleep 5 2>&1; echo "-v $?"
timeout -vk0.2 1 sh -c "trap \"\" TERM; sleep 5; sleep 5" 2>&1; echo "-vk $?"
timeout -k 1 5 sh -c "exit 7"; echo "own $?"
timeout 5 sh -c "kill -9 \$\$"; echo "killed $?"
timeout -- 5 echo said; echo "-- $?"
timeout -x 1 true 2>&1; echo "-x $?"
timeout --verbose=1 1 true 2>&1; echo "--verbose=1 $?"
timeout -s 2>&1; echo "-s $?"
timeout 1 nosuchcommand 2> err; echo "missing $?"
exit 0' "KILL 137
-k 137
TERM 124
-p 143
-ps INT 130
-ps QUIT 131
long 143
timeout: sending signal TERM to command 'sleep'
-v 124
timeout: sending signal TERM to command 'sh'
timeout: sending signal KILL to command 'sh'
-vk 137
own 7
killed 137
said
-- 0
timeout: unknown option '-x'
-x 125
timeout: unknown option '--verbose=1'
--verbose=1 125
timeout: option '-s' needs a value
-s 125
missing 127"

# What a script starts with & ignores INT. The time limit counts all the same, and what else is ignored stays so.
check timeout_where_a_signal_is_ignored '
(trap "" TERM; timeout 0.3 sleep 5); echo "TERM $?"
timeout -ps INT 0.3 sleep 5 & wait $!; echo "INT $?"
(trap "" USR1; timeout -ps USR1 0.3 sleep 5); echo "USR1 $(($? - 128 - $(kill -l USR1)))"
(trap "" HUP; timeout 5 sh -c "kill -HUP \$\$; exit 7"); echo "HUP $?"
(trap "" TERM; timeout 5 true; sh -c "kill \$\$; exit 8"); echo "after it $?"
exit 0' 'TERM 124
INT 130
USR1 0
HUP 7
after it 8'

# A stopped command takes the signal once it goes on, so timeout lets it. A shell that a tool had started went on in spite
# of the stop: only the first shell of a thread looked at its task.
check timeout_of_a_stopped_command '
timeout 0.5 sh -c "kill -STOP \$\$; echo went on"; echo "status $?"
env sh -c "kill -STOP \$\$; echo went on" > said &
sleep 0.4; [ -s said ] || echo "it stands still"
kill -CONT $!; wait $!; echo "status $? $(cat said)"
exit 0' 'status 124
it stands still
status 0 went on'

# A signal for the program that a tool runs reaches its trap. The program had a task of its own below the one that took
# the signal, and ended with that. timeout and nohup start a program as env does.
check a_signal_for_what_a_tool_runs '
cat > cleans.sh <<"END"
#!/bin/sh
trap "sleep 0.1; echo cleaned >> said; exit 3" TERM HUP
echo up > up
i=0; while [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
echo went on >> said
END
chmod +x cleans.sh
try() {
    rm -f up said
    "$@" > /dev/null 2>&1 &
    until [ -s up ]; do sleep 0.05; done
    kill -$signal $!; wait $!; echo "$1 $signal: $? $(cat said)"
}
signal=TERM
try env sh cleans.sh
try env ./cleans.sh
try nohup sh cleans.sh
try nohup ./cleans.sh
for signal in TERM HUP; do
    try timeout 60 sh cleans.sh
    try timeout 60 ./cleans.sh
done
exit 0' 'env TERM: 3 cleaned
env TERM: 3 cleaned
nohup TERM: 3 cleaned
nohup TERM: 3 cleaned
timeout TERM: 3 cleaned
timeout TERM: 3 cleaned
timeout HUP: 3 cleaned
timeout HUP: 3 cleaned'

# One that ignores it goes on until its time is up, and then for as long as -k says.
check timeout_of_what_ignores_a_signal '
timeout -k 0.3 1 sh -c "trap \"\" TERM; echo up > up; while :; do sleep 0.1; echo >> beats; done" &
until [ -s up ]; do sleep 0.05; done
kill $!; sleep 0.2; kill -0 $! && echo "goes on"; wait $!; echo "status $?"
before=$(wc -l < beats); sleep 0.4; after=$(wc -l < beats)
[ "$before" = "$after" ] && echo "the command is gone"
timeout 60 sh -c "while :; do sleep 0.1; echo >> beats2; done" &
until [ -s beats2 ]; do sleep 0.05; done
kill -9 $!; wait $!; echo "killed $?"; sleep 0.2
before=$(wc -l < beats2); sleep 0.4; after=$(wc -l < beats2)
[ "$before" = "$after" ] && echo "so is the other"
exit 0' 'goes on
status 137
the command is gone
killed 137
so is the other'

# On Linux the kernel starts what a script's first line names. A script whose program there is none does not run as the
# shell's, and a program that is a script has a first line of its own.
check first_line '
w() { printf "%s\n" "$2" "$3" > $1; chmod +x $1; }
w none "#!/usr/bin/no-such" "echo no"
w list "#!/usr/bin/awk -f" "{ print \$2 }"
w again "#!./list" "a b"
w loop "#!./loop" "echo no"
w plain "#!./words" "echo no"
echo x > words
./none; echo "$?"
./none | cat
env ./none; echo "$?"
./again; echo "$?"
./loop; echo "$?"
./plain; echo "$?"
exit 0' 't.sh: line 9: ./none: cannot execute: required file not found
127
t.sh: line 10: ./none: cannot execute: required file not found
exsh: line 1: ./none: cannot execute: required file not found
127

b
0
t.sh: line 13: ./loop: Too many levels of symbolic links
126
t.sh: line 14: ./plain: ./words: bad interpreter: Permission denied
126'

# The tools are in every bin directory, whoever starts them.
check programs_by_path '
env /bin/sh -c "echo env"
nohup /bin/sh -c "echo nohup"
timeout 5 /usr/bin/env /bin/sh -c "echo timeout"
echo x | xargs /bin/sh -c "echo \"xargs \$1\"" sh
find t.sh -exec /bin/echo find {} \;
(exec /bin/sh -c "echo exec")
(exec /usr/bin/awk "BEGIN { print \"awk\" }")
"$BASH" -c "echo \"\$BASH\""
env /bin/no-such 2> /dev/null; echo "$?"
exit 0' 'env
nohup
timeout
xargs x
find t.sh
exec
awk
/bin/exsh
127'

# An update of the app moves the folder it lies in. A repository that is the remote of another was kept by that
# folder's name, and could not be fetched from after the update.
n=$((n + 1))
mkdir -p "$BASE/installed/tmp"
in_installed() {
    local T="$BASE/$1"
    PATH_TRUNCATE="$T" HOME="$T" TMPDIR="$T" /usr/bin/perl "$HERE/within.pl" 20 "$EXE" --no-cache -c "$2" 2>&1 < /dev/null
}
said=$(in_installed installed 'cd /tmp && git init --bare far.git && git init work && cd work && git config user.name me &&
git config user.email me@example.com && echo one > one && git add one && git commit -m one &&
git remote add typed /tmp/far.git && git push typed HEAD:refs/heads/main && cd .. && git clone /tmp/far.git copy')
mv "$BASE/installed" "$BASE/updated"
got=$(in_installed updated 'cd /tmp/work && git fetch typed && git remote get-url typed && cd ../copy && git fetch && git remote get-url origin')
if [ "$got" = "/tmp/far.git
/tmp/far.git" ]; then
    echo "ok git_remote_after_an_update"
else
    printf 'FAIL git_remote_after_an_update: before: %s\nafter: %s\n' "$said" "$got"
    fails=$((fails + 1))
fi

echo "applets: $n cases, $fails failed"
[ "$fails" -eq 0 ]
