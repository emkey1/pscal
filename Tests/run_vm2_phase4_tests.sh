#!/usr/bin/env bash
# The word a Value is: packing and unpacking of pointers and scalars
# (core/obj_header.h), and the header of every object on the heap. Two C
# programs that need nothing else of PSCAL, compiled here.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/components/pscal-core/src"
OUT="$(mktemp -d "${TMPDIR:-/tmp}/vm2_phase4.XXXXXX")"
trap 'rm -rf "$OUT"' EXIT

for name in obj_header tagged_word; do
    "${CC:-cc}" -std=gnu11 -Wall -Wextra -Werror -I"$SRC" \
        "$ROOT/Tests/vm2_phase4/test_$name.c" "$SRC/core/obj_header.c" -lm -lpthread -o "$OUT/$name"
    "$OUT/$name"
done
