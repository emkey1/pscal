#!/usr/bin/env bash
# What one build of PSCAL saved is not run by another: the bytecode a compiler writes and what the VM
# expects of it change together. An entry ends its META section with the ID of the build that wrote it.
set -eu
export HOME="$(mktemp -d "${TMPDIR:-/tmp}/pscal_cache_build.XXXXXX")"
trap 'rm -rf "$HOME"' EXIT
cd "$HOME"
printf 'i=0\nwhile (( i < 3 )); do (( i++ )); done\necho "ends at $i"\n' > loop.sh
loaded() { "$EXSH_BIN" --verbose loop.sh 2>&1 | grep -q 'Loaded cached bytecode'; }

"$EXSH_BIN" loop.sh > /dev/null
entry=$(ls "$HOME"/.pscal/bc_cache/*loop.sh*.bc)
cp "$entry" kept
loaded || { echo "the build's own entry was not used"; exit 1; }

# The same entry from another build: only its ID differs.
python3 - "$entry" "$HOME/loop.sh" <<'PY'
import os, sys
entry, source = sys.argv[1:]
data = bytearray(open(entry, "rb").read())
path = os.path.realpath(source).encode()
at = data.rindex(path) + len(path)
data[at] ^= 0xff
with open(entry, "r+b") as f:
    f.write(data)
PY
if cmp -s "$entry" kept; then echo "the test changed nothing"; exit 1; fi
if loaded; then echo "another build's entry was used"; exit 1; fi
cmp "$entry" kept || { echo "the entry was not written again"; exit 1; }
[ "$("$EXSH_BIN" loop.sh)" = "ends at 3" ] || { echo "wrong output"; exit 1; }
