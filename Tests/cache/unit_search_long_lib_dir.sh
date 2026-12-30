#!/bin/bash
# findUnitFile's "searched paths" message for a search directory longer than
# PATH_MAX used to copy snprintf's untruncated length out of its buffer (an
# ASan stack-buffer-overflow). A unit with no file is skipped with a warning
# (most of what a Free Pascal program takes from a unit is built in), which has
# the list too when PSCAL's own units aren't there, and PSCAL_UNIT_DEBUG prints
# it always: both must come out whole and the program must run.
# usage: PASCAL_BIN=... unit_search_long_lib_dir.sh   (exit 0 = pass)
set -u
BIN=${PASCAL_BIN:?set PASCAL_BIN}
dir=$(mktemp -d); trap 'rm -rf "$dir"' EXIT
printf 'program U;\nuses nosuchunit;\nbegin\n  writeln(%s);\nend.\n' "'ran'" > "$dir/U"
long=/tmp/$(python3 -c "print('d'*250 + ('/' + 'e'*250)*20)")
out=$(cd "$dir" && PSCAL_UNIT_DEBUG=1 PASCAL_LIB_DIR=$long HOME=$dir "$BIN" --no-cache U 2>&1); rc=$?
[ $rc -eq 0 ] || { echo "FAIL: exit $rc"; echo "$out" | head -3; exit 1; }
echo "$out" | grep -q "Pascal unit 'nosuchunit' not found. Searched paths:" || { echo "FAIL: no search list"; echo "$out" | head -3; exit 1; }
echo "$out" | grep -q "^Warning: unit 'nosuchunit' not found" || { echo "FAIL: no warning"; echo "$out" | head -3; exit 1; }
echo "$out" | grep -qxF -- "  - $long (directory not found)" || { echo "FAIL: the long folder is cut"; echo "$out" | head -3; exit 1; }
echo "$out" | grep -qx "ran" || { echo "FAIL: program did not run"; echo "$out" | head -3; exit 1; }
echo PASS
