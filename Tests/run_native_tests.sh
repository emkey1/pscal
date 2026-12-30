#!/usr/bin/env bash
# The front ends' suites once more, with every program translated to C and
# compiled (--native) instead of run by the VM.
#
# usage: run_native_tests.sh [clike] [pascal] [rea] [aether] [exsh]    (all five without a name)
#
# Each suite gets a script in place of its front end that adds --native. A
# program that can't be translated runs in the VM all the same, with no more
# than a notice, so a suite could pass here and test nothing. $PSCAL_NATIVE_LOG
# counts what ran how: one program in the VM, or none at all, fails the suite.
#
# PSCAL_BIN_DIR: the front ends (default build/bin). EXSH_TEST_JOBS: shell
# scripts at a time. NATIVE_TESTS_CACHE: a folder for the compiled programs
# that is kept, for a second run without the compiling.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$(cd "${PSCAL_BIN_DIR:-$ROOT/build/bin}" && pwd)" || exit 1
WORK="$(mktemp -d "${TMPDIR:-/tmp}/native_tests.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir "$WORK/bin" "$WORK/home"
# On a Mac sh is bash, which takes PS1 out of the environment.
sh=/bin/sh
[ ! -x /bin/dash ] || sh=/bin/dash
for tool in "$BIN"/*; do
    name="$(basename "$tool")"
    case "$name" in
        clike|pascal|rea|aether|exsh)
            printf '#!%s\nexec "%s" --native "$@"\n' "$sh" "$tool" > "$WORK/bin/$name"
            chmod +x "$WORK/bin/$name" ;;
        *) ln -s "$tool" "$WORK/bin/$name" ;;
    esac
done

export HOME="$WORK/home"
export PSCAL_NATIVE_CACHE="${NATIVE_TESTS_CACHE:-$WORK/cache}"
# The first run of a program compiles it, which can take longer than a test may.
export TEST_TIMEOUT="${TEST_TIMEOUT:-300}" EXSH_TEST_TIMEOUT="${EXSH_TEST_TIMEOUT:-300}"
# Hundreds of scripts of one line would take minutes to compile and show nothing the others don't.
export EXSH_NO_SMALL_SCRIPTS=1

failed=""
[ $# -gt 0 ] || set -- clike pascal rea aether exsh
for name in "$@"; do
    upper="$(printf '%s' "$name" | tr '[:lower:]' '[:upper:]')"
    export PSCAL_NATIVE_LOG="$WORK/$name.log"
    : > "$PSCAL_NATIVE_LOG"
    echo "=== $name, translated ==="
    env "${upper}_BIN=$WORK/bin/$name" bash "$ROOT/components/$name/tests/run.sh" < /dev/null || failed="$failed $name(tests)"
    if [ "$name" = pascal ]; then
        python3 "$ROOT/Tests/value_copies/run.py" "$WORK/bin/pascal" --programs 40 || failed="$failed pascal(value copies)"
        python3 "$ROOT/Tests/value_places/run.py" "$WORK/bin/pascal" --native --every 30 || failed="$failed pascal(value places)"
    fi
    native="$(grep -c '^native' "$PSCAL_NATIVE_LOG")"
    vm="$(grep -c '^VM' "$PSCAL_NATIVE_LOG")"
    echo "$name: $native programs ran translated, $vm in the VM"
    [ "$native" -gt 0 ] && [ "$vm" -eq 0 ] || failed="$failed $name(in the VM)"
done
[ -z "$failed" ] || { echo "Failed:$failed"; exit 1; }
echo "All translated suites passed."
