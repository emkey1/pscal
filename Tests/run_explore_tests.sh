#!/usr/bin/env bash
# --explore: what each front end says its compile did, against the source, the disassembler and a run.
# --step: the same programs an instruction at a time.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="${PSCAL_BIN_DIR:-$ROOT/build/bin}"
python3 "$ROOT/Tests/explore/check.py" "$BIN"
python3 "$ROOT/Tests/explore/step.py" "$BIN/pascal" "$ROOT/Tests/explore/sample.pas"
python3 "$ROOT/Tests/explore/step.py" "$BIN/clike" "$ROOT/Tests/explore/sample.cl"
python3 "$ROOT/Tests/explore/step.py" "$BIN/rea" "$ROOT/Tests/explore/sample.rea"
python3 "$ROOT/Tests/explore/step.py" "$BIN/aether" "$ROOT/Tests/explore/sample.aether"
# Showing a value may not change it: this one's arms share their storage.
CASE="$ROOT/components/pascal/tests/compiler/pascal/cases/variant_record_untagged.pas"
[ "$("$BIN/pascal" --step=/dev/null "$CASE")" = "PASS: untagged variant record" ] || { echo "FAIL pascal: variant record, stepped"; exit 1; }
echo "step: all passed"
