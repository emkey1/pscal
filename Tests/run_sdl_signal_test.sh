#!/bin/bash
# `kill` and Ctrl-C end a program that has a window or plays a sound. Left to itself SDL catches both, for a program
# that looks for its quit event, and one that does not went on. Nor did Ctrl-C end one that waited for a key.
#   run_sdl_signal_test.sh <pascal>
# Needs a build with SDL, a display (xvfb-run gives one) and a sound device (SDL_AUDIODRIVER=dummy).
set -u
PASCAL=${1:?usage: run_sdl_signal_test.sh <pascal>}
PASCAL=$(cd "$(dirname "$PASCAL")" && pwd)/$(basename "$PASCAL") # The test changes directory.
BASE=$(mktemp -d "${TMPDIR:-/tmp}/sdl-signal.XXXXXX") || exit 1
case "$BASE" in
    */sdl-signal.*) ;;
    *) echo "bad scratch directory: $BASE"; exit 1 ;;
esac
trap 'rm -rf "$BASE"' EXIT
cd "$BASE" || exit 1

cat > window.pas <<'P'
program Window;
begin
  InitGraph(200, 100, 'window');
  writeln('up');
  Flush(Output);
  repeat UpdateScreen; Delay(20) until false
end.
P
cat > key.pas <<'P'
program Key;
begin
  InitGraph(200, 100, 'key');
  writeln('up');
  Flush(Output);
  WaitKeyEvent;
  writeln('a key')
end.
P
cat > readkey.pas <<'P'
program OneKey;
var c: char;
begin
  InitGraph(200, 100, 'readkey');
  writeln('up');
  Flush(Output);
  c := ReadKey;
  writeln('a key')
end.
P
cat > loop.pas <<'P'
program Loop;
begin
  InitGraph(200, 100, 'loop');
  writeln('up');
  Flush(Output);
  GraphLoop(60000);
  writeln('a minute')
end.
P
cat > sound.pas <<'P'
program Sound;
begin
  InitSoundSystem;
  writeln('up');
  Flush(Output);
  repeat Delay(20) until false
end.
P

set -m # A job started without it ignores INT.
fails=0
for name in window key readkey loop sound; do
    for signal in INT:130 TERM:143; do
        want=${signal#*:} signal=${signal%:*}
        "$PASCAL" --no-cache "$name.pas" > "$name.out" 2>&1 < /dev/null &
        pid=$!
        for i in $(seq 300); do
            grep -q up "$name.out" && break
            kill -0 "$pid" 2> /dev/null || break
            sleep 0.1
        done
        sleep 0.3
        kill -s "$signal" "$pid"
        for i in $(seq 100); do
            kill -0 "$pid" 2> /dev/null || break
            sleep 0.1
        done
        kill -9 "$pid" 2> /dev/null && echo "$name.pas goes on after $signal"
        wait "$pid" 2> /dev/null
        got=$?
        if [ "$got" = "$want" ] && [ "$(cat "$name.out")" = up ]; then
            echo "ok $name $signal"
        else
            echo "FAIL $name $signal: status $got, not $want"
            cat "$name.out"
            fails=$((fails + 1))
        fi
    done
done
echo "programs with a window or sound: 10 cases, $fails failed"
[ "$fails" -eq 0 ]
