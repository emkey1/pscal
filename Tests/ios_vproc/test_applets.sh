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
