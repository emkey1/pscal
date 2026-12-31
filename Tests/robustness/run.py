#!/usr/bin/env python3
"""Programs that are wrong, enormous or unlucky.

Whatever a program is, its compiler and the VM have to end by themselves, soon, with the right exit
status and a few lines that say what is the matter. The tables beside this file hold the programs:
nesting.py (100,000 levels of everything that nests), broken.py, limits.py, constants.py,
threads.py, waits.py, sources.py and shell.py.

  run.py [--bin DIR] [--app-shell EXSH] [--jobs N] [--list] [NAME...]

NAME is part of a case's name, such as `pascal/` or `threads`. --app-shell runs each program as the
app does, as a tool inside that shell's own process: an exsh of the app's kind, from
Tests/run_exsh_ios_host_tests.sh. Exit status 0 when every case passed.

Most of what the files in inputs/ once broke shows only with a build whose compiler checks memory
(-fsanitize=address,undefined): give its folder with --bin, and ASAN_OPTIONS=detect_leaks=0, as the
front ends leave their tree to the end of the process.
"""
import argparse
import concurrent.futures
import importlib
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

from cases import ENDS, LATE, NOBODY, SILENT

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
TABLES = ("nesting", "broken", "limits", "constants", "threads", "waits", "sources", "shell")
# What each tool is given so that no saved bytecode answers for it.
FRESH = {"pascal", "clike", "rea", "aether", "exsh"}
# A tool in the app's shell, and one that gets a signal there. `set -m`, as a background job ignores Ctrl-C else.
INSIDE = '"$@" %s'
SIGNALLED = '''set -m; "$@" %s & job=$!
until [ -e ready ] || ! kill -0 $job 2> /dev/null; do sleep 0.05; done
sleep 0.3; kill -%s $job; wait $job'''


def write(folder, name, text):
    path = os.path.join(folder, name)
    if name.endswith("/"):
        os.makedirs(path, exist_ok=True)
        return
    text, mode = text if isinstance(text, tuple) else (text, None)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as handle:
        handle.write(text if isinstance(text, bytes) else text.encode())
    if mode is not None:
        os.chmod(path, mode)


def pipe(path, kind, texts):
    """Makes a pipe. Returns the descriptor that keeps it open, if any; what a late reader gets goes to TEXTS."""
    os.mkfifo(path)
    if kind is NOBODY:
        return None
    handle = os.open(path, (os.O_RDWR if kind is SILENT else os.O_RDONLY) | os.O_NONBLOCK)
    if kind is SILENT:
        return handle

    def read():
        # Until a writer is there a read gives the end at once, and a compiler with sanitizers can take a while.
        first, until = b"", time.monotonic() + 60
        while not first and time.monotonic() < until:
            try:
                first = os.read(handle, 1)
            except BlockingIOError:
                break
            time.sleep(0.02)
        time.sleep(1)
        os.set_blocking(handle, True)
        with os.fdopen(handle, "rb") as stream:
            texts.append((first + stream.read()).decode(errors="replace"))
    texts.append(threading.Thread(target=read, daemon=True))
    texts[0].start()
    return None


def poke(process, folder, number):
    """Sends a signal to a program once it has said that it is ready."""
    while process.poll() is None:
        if os.path.exists(os.path.join(folder, "ready")):
            time.sleep(0.3)
            process.send_signal(number)
            return
        time.sleep(0.02)


def start(command, folder, case, options):
    """Runs one command to its end. Returns its exit status, or a text for one that was stopped."""
    target = None
    if ">" in command:
        command, target = command[:command.index(">")], command[-1]
    tool = command[0]
    command = [tool] + (["--no-cache"] if tool in FRESH else []) + list(command[1:])
    inside = options.app_shell and not tool.startswith("./")
    if inside:
        text = SIGNALLED % (case.redirect, case.signal) if case.signal else INSIDE % case.redirect
        command = [options.app_shell, "-c", text, "sh"] + command
    elif not tool.startswith("./"):
        command[0] = os.path.join(options.bin, tool)
    # The shell sets the limits and becomes the program: no core files, and the stack a case asks for.
    limits = "ulimit -c 0; "
    if case.stack and not inside:
        limits += "ulimit -s %d; " % case.stack
    environment = dict(os.environ, HOME=folder, TMPDIR=folder, PASCAL_LIB_DIR=os.path.join(ROOT, "lib", "pascal"),
                       CLIKE_LIB_DIR=os.path.join(ROOT, "lib", "clike"), REA_IMPORT_PATH=os.path.join(ROOT, "lib", "rea"))
    environment.pop("FUNCNEST", None)
    redirect = "" if inside else case.redirect
    process = subprocess.Popen(["/bin/sh", "-c", limits + 'exec "$@" ' + redirect, "sh"] + command, cwd=folder, env=environment,
                               stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
    if case.signal and not inside:
        threading.Thread(target=poke, args=(process, folder, getattr(signal, "SIG" + case.signal)), daemon=True).start()
    typed = case.stdin.encode() if isinstance(case.stdin, str) else case.stdin
    try:
        out, err = process.communicate(typed or b"", timeout=case.limit * options.patience)
        status = process.returncode
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        out, err = process.communicate()
        status = "still running after %g seconds" % (case.limit * options.patience)
    if target:
        write(folder, target, out)
        out = b""
    return status, out.decode(errors="replace"), err.decode(errors="replace")


def ended_by_signal(status):
    """A program's own end by a signal, or what a shell makes of one."""
    return isinstance(status, str) or status < 0 or status in (132, 133, 134, 135, 136, 138, 139)


def judge(case, options):
    """What is wrong with how a case went, and its output."""
    folder = tempfile.mkdtemp(prefix="robust")
    held, late = [], []
    try:
        for name, text in case.files.items():
            if text in (NOBODY, SILENT, LATE):
                held.append(pipe(os.path.join(folder, name), text, late))
            else:
                write(folder, name, text)
        if case.text is not None:
            write(folder, case.file, case.text() if callable(case.text) else case.text)
        commands = case.commands or [[case.tool] + case.args + [case.arg or case.file]]
        for command in commands:
            status, out, err = start(command, folder, case, options)
            if command is not commands[-1] and status != 0:
                return ["%s: %s" % (" ".join(command), status)], out + err
        both = out + err
        wrong = []
        if ended_by_signal(status):
            wrong.append(status if isinstance(status, str) else "ended by a signal (status %d)" % status)
        elif case.status != ENDS and status != case.status:
            wrong.append("exit status %d, not %d" % (status, case.status))
        if case.out is not None and out != case.out:
            wrong.append("its output is not %r" % case.out[:300])
        wrong += ["does not say %r" % text for text in case.says if text not in both]
        wrong += ["says %r %d times" % (text, both.count(text)) for text in case.once if both.count(text) != 1]
        wrong += ["says %r" % text for text in case.never if text in both]
        if both.count("\n") > case.lines:
            wrong.append("prints %d lines" % both.count("\n"))
        wrong += case.also(status, both)
        if late:
            late[0].join()
            wrong += case.late(late[1])
        return wrong, both
    finally:
        for handle in held:
            if handle is not None:
                os.close(handle)
        # One that was stopped can have left a file it may not delete.
        shutil.rmtree(folder, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--bin", default=os.environ.get("PSCAL_BIN_DIR") or os.path.join(ROOT, "build", "bin"))
    parser.add_argument("--app-shell")
    parser.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    parser.add_argument("--patience", type=float, default=1,
                        help="times the time limits, for a slow build (or $ROBUSTNESS_PATIENCE, whichever is more)")
    parser.add_argument("--list", action="store_true")
    parser.add_argument("names", nargs="*")
    options = parser.parse_args()
    options.patience = max(options.patience, float(os.environ.get("ROBUSTNESS_PATIENCE") or 0))
    # A script's background job, which ignores Ctrl-C, hands that on to all it starts.
    signal.signal(signal.SIGINT, signal.default_int_handler)
    options.bin = os.path.abspath(options.bin)
    if options.app_shell:
        options.app_shell = os.path.abspath(options.app_shell)

    cases = [case for table in TABLES for case in importlib.import_module(table).CASES]
    names = [case.name for case in cases]
    twice = {name for name in names if names.count(name) > 1}
    assert not twice, twice
    if options.names:
        cases = [case for case in cases if any(name in case.name for name in options.names)]
    if options.app_shell:
        cases = [case for case in cases if not case.apart]
    if options.list:
        print("\n".join(case.name for case in cases))
        return 0

    # With --app-shell the tools are the shell's own.
    tools = set() if options.app_shell else {command[0] for case in cases for command in case.commands or [[case.tool]] if not command[0].startswith("./")}
    absent = sorted(tool for tool in tools if not os.path.exists(os.path.join(options.bin, tool)))
    if absent:
        print("robustness: %s has no %s. Build what is missing, or name the cases to run." % (options.bin, ", ".join(absent)))
        return 1

    failed = 0
    with concurrent.futures.ThreadPoolExecutor(options.jobs) as pool:
        for case, (wrong, output) in zip(cases, pool.map(lambda case: judge(case, options), cases)):
            if wrong:
                failed += 1
                print("FAIL %s: %s" % (case.name, "; ".join(wrong)))
                for line in output.strip().split("\n")[:8]:
                    print("    " + line[:200])
    print("robustness: %d programs, %d failed" % (len(cases), failed))
    return 1 if failed or not cases else 0


if __name__ == "__main__":
    sys.exit(main())
