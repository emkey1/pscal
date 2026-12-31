#!/bin/bash
# A script that a signal ends, or whose tab is closed, runs its EXIT trap and gives back its memory, whatever it is at.
# Its thread was cut off instead, which did neither.
#
# usage: test_script_ends.sh EXSH
set -u
EXSH="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
D="$(mktemp -d /tmp/script_ends.XXXXXX)"
trap 'rm -rf "$D"' EXIT
export HOME="$D" # which is its /
cd "$D" || exit 1
fails=0
check() { # name, wanted, got
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: want [$2], got [$3]"; fails=$((fails + 1)); fi
}
run() { perl -e 'alarm 90; exec @ARGV or die' "$EXSH" "$@" 2>/dev/null < /dev/null; }

cat > "$D/killed.sh" <<'S'
sig=$1
# Each is killed while it is at something. The trap's $? is as it was before, and it all takes no time.
mkfifo /pipe.$sig; exec 9<> /pipe.$sig
one() { # signal, wanted status, what the trap says, what it is at
  "$BASH" -c "trap 'echo bye \$? > /said.of.$sig' EXIT; $4; echo went on >> /said.of.$sig" < /pipe.$sig > /dev/null 2>&1 &
  local p=$! st from to
  : > /said.of.$sig
  sleep 0.4
  from=$EPOCHREALTIME
  kill -$1 $p
  wait $p; st=$?
  to=$EPOCHREALTIME
  echo "$1 $st $(</said.of.$sig) $(( (${to/./} - ${from/./}) / 1500000 ))"
  echo "$1 $2${3:+ $3} 0" >&8
}
exec 8> /want.$sig
while IFS= read -r at; do
  if [ $sig = TERM ]; then one TERM 143 'bye 0' "$at"; else one KILL 137 '' "$at"; fi
done <<'T'
sleep 9
sleep 9 | cat
while :; do :; done
while :; do x=$(echo a | cat); done
read x
cat
cat | wc -l
sleep 9 & wait
x=$(sleep 9; echo b)
(sleep 9; echo c); echo d
{ sleep 9; echo e; } | cat
f() { sleep 9; }; f
"$BASH" -c "sleep 9; echo inner"
eval "sleep 9"
yes > /dev/null
read x < <(sleep 9)
if sleep 9; then echo yes; fi
sleep 9 || echo or
timeout 9 sleep 9
T
[ $sig = KILL ] || { one HUP 129 'bye 0' 'sleep 9'; one ALRM 142 'bye 0' 'sleep 9'; }
S

cat > "$D/more.sh" <<'S'
start() { k=$((k + 1)); "$BASH" -c "$1" > /out.$k 2>&1 & p=$!; sleep 0.4; } # what one leaves running writes on
end() { local st; wait $p; st=$?; echo "$1: $st" $(</out.$k); }
start 'trap "echo bye" EXIT; trap "echo term" TERM; sleep 1; echo on'; kill $p; end trapped
start 'trap "echo bye" EXIT; trap "" TERM; sleep 0.8; echo on'; kill $p; end ignored
start 'trap "echo bye; sleep 9; echo late" EXIT; sleep 9'; kill $p; sleep 0.3; kill -9 $p; end killed in the trap
start 'trap "echo bye; exit 5" EXIT; sleep 9'; kill $p; end exit in the trap
start 'trap "echo bye" EXIT; (trap "echo sub" EXIT; sleep 0.8); echo on'; kill $p; end subshell
start 'trap "echo bye" EXIT; exec sleep 9'; kill $p; end exec
start 'sleep 9'; kill -STOP $p; sleep 0.1; kill $p; kill -CONT $p; end stopped
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  "$BASH" -c 'trap "echo x >> /many" EXIT; while :; do echo a | cat > /dev/null; sleep 0.01; done' & ps[i]=$!
done
sleep 0.5; kill ${ps[@]}; for i in ${ps[@]}; do wait $i; [ $? = 143 ] && ((n++)); done; echo "twenty: $n $(grep -c x /many)"
S
cat > "$D/tab.sh" <<'S'
for at in 'sleep 9' 'while :; do sleep 0.1; done' 'sleep 9 | cat'; do
  n=$((n + 1)); "$BASH" -c "trap 'echo bye > /said.$n' EXIT; $at" &
done
"$BASH" -c "trap 'echo hung up > /said.4; exit' HUP; while :; do sleep 0.1; done" &
"$BASH" -c "trap '' HUP; trap 'echo never > /said.5' EXIT; sleep 9" &
( trap 'echo sub > /said.6' EXIT; sleep 9 ) &
sleep 0.5
S
# What sixty of them held stayed in use until the app was closed: half a megabyte each.
cat > "$D/memory.sh" <<'S'
round() { local i; for ((i = 0; i < $1; i++)); do "$BASH" -c '{ sleep 9; echo a; } | cat' & sleep 0.03; kill $!; wait $!; done; }
round 30; echo half; read x < /go
round 60; echo whole; read x < /go
S
mkfifo "$D/go" "$D/told"
run killed.sh TERM > "$D/got.TERM" &
run killed.sh KILL > "$D/got.KILL" &
run more.sh > "$D/got.more" &
run tab.sh > /dev/null &
"$EXSH" memory.sh > "$D/told" 2>/dev/null &
shell=$!
exec 7< "$D/told"
read -r -t 60 _ <&7; before=$(ps -o rss= -p $shell); echo > "$D/go"
read -r -t 60 _ <&7; after=$(ps -o rss= -p $shell); echo > "$D/go"
wait
each=$(( (${after:-999999} - ${before:-0}) / 60 ))
[ "$each" -le 60 ] && kept="little" || kept="$each KB each"
check "memory of sixty killed scripts (${each} KB each)" little "$kept"

for sig in TERM KILL; do
  check "scripts killed by $sig and others" "$(cat "$D/want.$sig")" "$(sed 's/  */ /g' "$D/got.$sig")"
done
check "how many" 40 "$(cat "$D"/got.TERM "$D"/got.KILL | wc -l | tr -d ' ')"
check "traps, and signals that come again" "trapped: 0 term on bye
ignored: 0 on bye
killed: 137 bye
exit: 143 bye
subshell: 143 bye
exec: 143
stopped: 143
twenty: 20 20" "$(cat "$D/got.more")"

check "scripts left as their tab ends" "bye bye bye hung up sub" "$(cat "$D"/said.[1-9] | tr '\n' ' ' | sed 's/ $//')"

echo "$fails failure(s)"
[ "$fails" -eq 0 ]
