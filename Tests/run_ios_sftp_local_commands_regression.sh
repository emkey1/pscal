#!/bin/bash
# sftp's commands for this side (lls, lcd, lpwd, lmkdir), with a stand-in for the server. OpenSSH 10.7 runs
# `ls` itself where it used to hand the line to a shell, which the apps don't have.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXSH="${ROOT}/build/ios-host/bin/exsh"
if [ ! -x "${EXSH}" ]; then
  echo "Missing ${EXSH}. Build with: cmake --build build/ios-host --target exsh" >&2
  exit 1
fi

T="$(mktemp -d "${TMPDIR:-/tmp}/ios-sftp-local.XXXXXX")" || exit 1
trap 'rm -rf "${T}"' EXIT
mkdir -p "${T}/etc" "${T}/home/loc/sub"
echo "tester:x:$(id -u):$(id -g):Tester:/tmp:/bin/sh" > "${T}/etc/passwd"
echo "tester:x:$(id -g):" > "${T}/etc/group"
echo one > "${T}/home/loc/a.txt"
echo two > "${T}/home/loc/sub/b.txt"
echo three > "${T}/home/loc/c d.txt"
printf '%s\n' lls 'lcd sub' lpwd lls 'lls nosuch' 'lcd ..' 'lls *.txt' 'lls "c d.txt"' 'lmkdir made' 'lls -d made' \
  "lls $(printf '%0200d' 0)" '!echo no' lpwd bye > "${T}/home/batch"

OUTPUT="$(PATH_TRUNCATE="${T}" PSCALI_ETC_ROOT="${T}/etc" HOME="${T}/home" PSCAL_VPROC_TEST_CHILD_MODE=sftpserver \
  perl -e 'alarm 60; exec @ARGV' "${EXSH}" -c \
  'cd /home/loc; for i in 1 2 3; do sftp -D pscal-vproc-test-child < /home/batch 2>&1; echo "status $?"; done; echo "shell in $(pwd)"' \
  < /dev/null | tr -d "\r")"

ONE="$(cat <<EOF
Attached to pscal-vproc-test-child.
sftp> lls
a.txt
c d.txt
sub
sftp> lcd sub
sftp> lpwd
Local working directory: /home/loc/sub
sftp> lls
b.txt
sftp> lls nosuch
ls: cannot access 'nosuch': No such file or directory
ls exited with status 2
sftp> lcd ..
sftp> lls *.txt
a.txt
c d.txt
sftp> lls "c d.txt"
c d.txt
sftp> lmkdir made
sftp> lls -d made
made
sftp> lls $(printf '%0200d' 0)
ls: cannot access '$(printf '%0200d' 0)': No such file or directory
ls exited with status 2
sftp> !echo no
! command not supported on iOS/iPadOS
sftp> lpwd
Local working directory: /home/loc
sftp> bye
status 0
EOF
)"
# The folder is there the second and third time.
AGAIN="$(awk '{ if ($0 == "sub") print "made"; print }' <<< "${ONE}" |
  awk '{ print; if ($0 == "sftp> lmkdir made") print "Couldn'\''t create local directory \"made\": File exists" }')"
EXPECTED="${ONE}
${AGAIN}
${AGAIN}
shell in /home/loc"

if [ "${OUTPUT}" != "${EXPECTED}" ]; then
  echo "FAIL: sftp's local commands (expected on the left)" >&2
  diff <(echo "${EXPECTED}") <(echo "${OUTPUT}") >&2
  exit 1
fi
echo "sftp local commands regression: passed"
