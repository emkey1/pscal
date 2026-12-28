#!/bin/bash
# A password asked for by what scp starts, at the prompt of a shell as a tab has one: what is typed isn't
# shown and reaches the prompt whole, and Ctrl-C ends the transfer that then hangs.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXSH="${1:-${ROOT}/build/ios-host/bin/exsh}"
if [ ! -x "${EXSH}" ]; then
  echo "Missing ${EXSH}. Build with: cmake --build build/ios-host --target exsh" >&2
  exit 1
fi

TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/ios-scp-authprompt.XXXXXX")"
trap 'rm -rf "${TEST_ROOT}"' EXIT
mkdir "${TEST_ROOT}/etc" "${TEST_ROOT}/tmp"
echo "tester:x:$(id -u):$(id -g):Tester:/home:/bin/sh" > "${TEST_ROOT}/etc/passwd"
echo "tester:x:$(id -g):" > "${TEST_ROOT}/etc/group"

EXSH="${EXSH}" TEST_ROOT="${TEST_ROOT}" python3 - <<'PYTHON'
import os, pty, select, signal, sys, time

exsh, root = os.environ["EXSH"], os.environ["TEST_ROOT"]
pid, fd = pty.fork()
if pid == 0:
    os.chdir(root)
    os.execve(exsh, [exsh], dict(os.environ, PATH_TRUNCATE=root, HOME=root, TMPDIR=root + "/tmp", TERM="xterm",
                                 PSCALI_ETC_ROOT=root + "/etc", PSCAL_VPROC_TEST_CHILD_MODE="authprompt_hold"))
seen = b""


def fail(what):
    print("FAIL: %s" % what)
    os.kill(pid, signal.SIGKILL)
    sys.exit(1)


def wait(text, what, seconds=20):
    """Reads on until text comes, and gives what came before it."""
    global seen
    end = time.time() + seconds
    while text not in seen:
        if time.time() > end:
            fail("%s; the terminal shows %r" % (what, seen[-300:]))
        if select.select([fd], [], [], 0.2)[0]:
            try:
                seen += os.read(fd, 4096)
            except OSError:
                time.sleep(0.2)
    before, seen = seen.split(text, 1)
    return before


# The prompt is typed in two halves, so that the echo of this line isn't taken for it.
os.write(fd, b"PS1='re''ady> '\r")
wait(b"ready> ", "no prompt")
os.write(fd, b"scp -S pscal-vproc-test-child tester@local:/tmp/none /tmp\r")
wait(b"password:", "scp's helper asks for no password")
time.sleep(0.3)
os.write(fd, b"secret\r")
shown = wait(b"accepted len=6", "the password didn't arrive whole")
if b"secret" in shown:
    fail("the password was shown: %r" % shown)
time.sleep(0.5)
if select.select([fd], [], [], 0)[0]:
    seen += os.read(fd, 4096)
if b"ready> " in seen:
    fail("scp ended by itself: %r" % seen)
os.write(fd, b"\x03")
wait(b"ready> ", "Ctrl-C doesn't end the transfer", 5)
os.kill(pid, signal.SIGKILL)
os.waitpid(pid, 0)
PYTHON
echo "scp authprompt regression: passed"
