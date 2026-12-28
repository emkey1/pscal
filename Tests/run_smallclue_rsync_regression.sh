#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SMALLCLUE="${SMALLCLUE:-${ROOT}/build/bin/smallclue}"

if [[ ! -x "${SMALLCLUE}" ]]; then
  echo "Missing ${SMALLCLUE}. Build with: cmake --build build --target smallclue" >&2
  exit 1
fi

echo "Running smallclue rsync regression test..."

TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/rsync-regression.XXXXXX")"
trap 'rm -rf "${TEST_ROOT}"' EXIT

# The other half of a local copy is a program of its own, except in the apps: the first rsync on the PATH. Here that is
# the same tool, as there. (It can't do -c with GNU rsync.)
if [[ -z "${APP_SHELL:-}" ]]; then
  mkdir "${TEST_ROOT}/bin"
  printf '#!/bin/sh\nexec "%s" rsync "$@"\n' "${SMALLCLUE}" > "${TEST_ROOT}/bin/rsync"
  chmod +x "${TEST_ROOT}/bin/rsync"
  export PATH="${TEST_ROOT}/bin:${PATH}"
fi

# sync_run N ARGUMENTS: what it says goes to runN.out, and is shown if it fails.
sync_run() {
  local out="${TEST_ROOT}/run$1.out" status=0
  shift
  "${SMALLCLUE}" rsync "$@" > "${out}" 2>&1 || status=$?
  if [[ "${status}" != 0 ]]; then
    echo "FAIL: rsync $* ended with ${status}" >&2
    cat "${out}" >&2
    exit 1
  fi
}

version="$("${SMALLCLUE}" rsync --version 2>&1)" || true
if [[ "${version}" != "openrsync: protocol version "* ]]; then
  echo "FAIL: rsync --version doesn't name openrsync and its protocol: ${version}" >&2
  exit 1
fi

mkdir -p "${TEST_ROOT}/src/sub" "${TEST_ROOT}/dst"
printf "alpha\n" > "${TEST_ROOT}/src/sub/file.txt"
printf "root\n" > "${TEST_ROOT}/src/root.txt"
chmod 600 "${TEST_ROOT}/src/root.txt"
printf "stale\n" > "${TEST_ROOT}/dst/stale.txt"

sync_run 1 -av --delete "${TEST_ROOT}/src/" "${TEST_ROOT}/dst/"

if [[ ! -f "${TEST_ROOT}/dst/sub/file.txt" ]]; then
  echo "FAIL: missing synced file ${TEST_ROOT}/dst/sub/file.txt" >&2
  cat "${TEST_ROOT}/run1.out" >&2 || true
  exit 1
fi

if [[ -e "${TEST_ROOT}/dst/stale.txt" ]]; then
  echo "FAIL: --delete did not remove stale destination file" >&2
  cat "${TEST_ROOT}/run1.out" >&2 || true
  exit 1
fi

# GNU form first: GNU stat -f prints filesystem data to stdout before it fails.
dst_mode="$(stat -c %a "${TEST_ROOT}/dst/root.txt" 2>/dev/null || stat -f %Lp "${TEST_ROOT}/dst/root.txt")"
if [[ "${dst_mode}" != "600" ]]; then
  echo "FAIL: mode preservation mismatch (expected 600, got ${dst_mode})" >&2
  cat "${TEST_ROOT}/run1.out" >&2 || true
  exit 1
fi

printf "new\n" > "${TEST_ROOT}/src/new.txt"
sync_run 2 -avn --delete "${TEST_ROOT}/src/" "${TEST_ROOT}/dst/"

if [[ -e "${TEST_ROOT}/dst/new.txt" ]]; then
  echo "FAIL: dry-run unexpectedly created ${TEST_ROOT}/dst/new.txt" >&2
  cat "${TEST_ROOT}/run2.out" >&2 || true
  exit 1
fi

printf "source-older\n" > "${TEST_ROOT}/src/update.txt"
sleep 1
printf "destination-newer\n" > "${TEST_ROOT}/dst/update.txt"
sync_run 3 -au "${TEST_ROOT}/src/update.txt" "${TEST_ROOT}/dst/update.txt"
if [[ "$(cat "${TEST_ROOT}/dst/update.txt")" != "destination-newer" ]]; then
  echo "FAIL: -u should have kept newer destination file" >&2
  cat "${TEST_ROOT}/run3.out" >&2 || true
  exit 1
fi

printf "AAAA\n" > "${TEST_ROOT}/src/checksum.txt"
printf "BBBB\n" > "${TEST_ROOT}/dst/checksum.txt"
touch -r "${TEST_ROOT}/src/checksum.txt" "${TEST_ROOT}/dst/checksum.txt"
sync_run 4 -a "${TEST_ROOT}/src/checksum.txt" "${TEST_ROOT}/dst/checksum.txt"
if [[ "$(cat "${TEST_ROOT}/dst/checksum.txt")" != "BBBB" ]]; then
  echo "FAIL: baseline non-checksum sync should have skipped same size+mtime file" >&2
  cat "${TEST_ROOT}/run4.out" >&2 || true
  exit 1
fi
sync_run 5 -ac "${TEST_ROOT}/src/checksum.txt" "${TEST_ROOT}/dst/checksum.txt"
if [[ "$(cat "${TEST_ROOT}/dst/checksum.txt")" != "AAAA" ]]; then
  echo "FAIL: -c should have detected content mismatch and copied file" >&2
  cat "${TEST_ROOT}/run5.out" >&2 || true
  exit 1
fi

mkdir -p "${TEST_ROOT}/src/filter/nested" "${TEST_ROOT}/dst/filter"
printf "keep-one\n" > "${TEST_ROOT}/src/filter/keep.txt"
printf "drop-one\n" > "${TEST_ROOT}/src/filter/drop.log"
printf "keep-two\n" > "${TEST_ROOT}/src/filter/nested/keep2.txt"
printf "drop-two\n" > "${TEST_ROOT}/src/filter/nested/drop2.log"
sync_run 6 -av \
   --include="*/" \
   --include="*.txt" \
   --exclude="*" \
   "${TEST_ROOT}/src/filter/" "${TEST_ROOT}/dst/filter/"
if [[ ! -f "${TEST_ROOT}/dst/filter/keep.txt" || ! -f "${TEST_ROOT}/dst/filter/nested/keep2.txt" ]]; then
  echo "FAIL: --include did not preserve expected *.txt files" >&2
  cat "${TEST_ROOT}/run6.out" >&2 || true
  exit 1
fi
if [[ -e "${TEST_ROOT}/dst/filter/drop.log" || -e "${TEST_ROOT}/dst/filter/nested/drop2.log" ]]; then
  echo "FAIL: --include should have omitted non-matching files" >&2
  cat "${TEST_ROOT}/run6.out" >&2 || true
  exit 1
fi

echo "smallclue rsync regression: passed"
