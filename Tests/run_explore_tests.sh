#!/usr/bin/env bash
# --explore: what each front end says its compile did, against the source, the disassembler and a run.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
exec python3 "$ROOT/Tests/explore/check.py" "${PSCAL_BIN_DIR:-$ROOT/build/bin}"
