#!/usr/bin/env bash
# Every suite on a build whose compiler checks memory and undefined behaviour,
# the saved fuzz inputs among them (Tests/robustness/inputs), most of which
# show nothing on an ordinary build.
#
# usage: run_sanitized_tests.sh [ctest options]
#
# The suites run build/bin, so that has to be such a build:
#   F="-fsanitize=address,undefined -fno-omit-frame-pointer -O1"
#   cmake -S . -B build -DCMAKE_C_FLAGS="$F" -DCMAKE_CXX_FLAGS="$F" -DCMAKE_EXE_LINKER_FLAGS="$F" \
#     -DPSCAL_SUITE_TIMEOUT=7200
#   ASAN_OPTIONS=detect_leaks=0 cmake --build build --parallel      (the build runs clike once)
# GCC 13 and 14 have an AddressSanitizer whose allocator can stay locked in a child that was forked while another thread was
# allocating. A subshell of exsh hangs then, now and then, and its test runs out of time. CI has GCC 15.
#
# A test can expect its program to fail, or not look at what it wrote to
# stderr, so every report goes to a file of its own, and any file is a failure.
# SANITIZER_REPORTS: a folder for them (default build/sanitizer-reports).
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if ! grep -q '^CMAKE_C_FLAGS:.*-fsanitize=address,undefined' "$ROOT/build/CMakeCache.txt" 2>/dev/null; then
    echo "build/ is not a build with -fsanitize=address,undefined: see the top of this script." >&2
    exit 2
fi
REPORTS="${SANITIZER_REPORTS:-$ROOT/build/sanitizer-reports}"
mkdir -p "$REPORTS"
if [ -n "$(ls -A "$REPORTS")" ]; then
    echo "$REPORTS holds the reports of an earlier run." >&2
    exit 2
fi

# The front ends leave their trees to the end of the process, which is no leak.
export ASAN_OPTIONS="detect_leaks=0:halt_on_error=1:detect_stack_use_after_return=1:strict_string_checks=1"
ASAN_OPTIONS+=":allocator_may_return_null=1:log_path=$REPORTS/address:log_exe_name=1"
export UBSAN_OPTIONS="print_stacktrace=1:log_path=$REPORTS/undefined:log_exe_name=1"
# The checks take their time.
export TEST_TIMEOUT="${TEST_TIMEOUT:-300}" EXSH_TEST_TIMEOUT="${EXSH_TEST_TIMEOUT:-120}"
export ROBUSTNESS_PATIENCE="${ROBUSTNESS_PATIENCE:-10}"

status=0
ctest --test-dir "$ROOT/build" --output-on-failure --no-tests=error "$@" || status=$?

count=0
for report in "$REPORTS"/*; do
    [ -e "$report" ] || continue
    count=$((count + 1))
    echo "=== $(basename "$report")"
    head -60 "$report"
done
echo "$count sanitizer report(s)"
[ "$count" -eq 0 ] && [ "$status" -eq 0 ]
