# Virtual processes and terminals in the apps

An iPhone or iPad lets no app start another program, so in the apps every command runs in the app itself: on a thread,
with a *virtual process* (vproc) that stands for the process it would have on a computer. The Mac app is built the same
way. This page says how that layer works, what goes through it and where to look when something behaves oddly.
What the terminal does, and what still differs from Linux, is in [pty_limitations.md](pty_limitations.md).

The code is in `components/pscal-core/src/runtime/vproc/`: `vproc.c` has the processes, `tty/` the terminals.

## Virtual processes

A vproc has what a program expects of the system to be its own:

- a pid, a parent, a process group and a session, and the state that `wait`, `ps` and `jobs` ask for;
- a table of descriptors, a working directory, an environment and limits;
- its signals: which are blocked, ignored or caught, and which are waiting.

All of them are in one table (`gVProcTasks`), which `ps` and `/proc` read through `vprocSnapshot`.

Programs don't know about it. The build puts `vproc_shim.h` in front of every C file (`-include` in `CMakeLists.txt`),
and its macros turn `open`, `read`, `write`, `dup`, `poll`, `ioctl`, `kill`, `waitpid`, `getpid`, `exit` and the like
into functions of `vproc.c`. Such a function looks up the vproc of the thread it is on. If there is none, because the
thread belongs to the app's Swift part or to a library, it calls the system.

A few files are compiled without the macros (`VPROC_SHIM_DISABLED` in `CMakeLists.txt`): the layer itself, the files that
translate paths, and Objective-C. What they do doesn't show in a vproc.

## Who runs where

- **The shell.** A tab is one session with one shell on a thread of its own. `PSCALRuntime.mm` starts `exsh_main` there.
- **The languages** (Pascal, CLike, Rea, Aether) and `pscalvm`: each program gets a vproc and a thread, on which its
  front end and the VM run. The threads a program starts belong to the same vproc.
- **SmallCLUE's tools**: a command alone in front can run on the shell's own thread, with a vproc for as long as it lasts
  (`vprocCommandScopeBegin`). In a pipeline or in the background each has a thread.
- **The editors** `nextvi` and `micro` are commands like the others. What is special about them is in
  [ios_micro_nextvi_integration_contract.md](ios_micro_nextvi_integration_contract.md).

A tool's global variables are the app's, and two tabs may run the same tool at once. State that a tool keeps is therefore
`_Thread_local` or belongs to its vproc; `Tests/ios_host_statics.sh` finds what isn't.

## Files and devices

- Paths are those of the app's own small system: `/` is a folder of the app, and `~`, `/etc`, `/bin` and `/tmp` are below
  it (`path_truncate.c` and `path_virtualization.c` in `components/pscal-core/src/common`).
- `/dev/tty`, `/dev/console`, `/dev/ptmx` and `/dev/pts/N` are the layer's terminals, and `/proc` shows its table.
- `/dev/location` gives the device's position while that is on in the app's settings: a reader waits for the next one. The
  app asks the system for it only while someone reads.

## Terminals

Each session has a pseudo-terminal. The shell and what it starts have its slave side as descriptors 0, 1 and 2. A thread of
the session reads the master side and hands the output to the app, and what is typed goes in there
([ios_output_pipeline.md](ios_output_pipeline.md) follows the output to the screen). When the view changes its size,
`PSCALRuntimeUpdateWindowSize` sets that of the terminal, and the group in front gets `SIGWINCH`. A program can open more
terminals through `/dev/ptmx`, as `ssh`, `script` and `dvtm` do.

## Signals

A signal for a vproc is noted in its table and acted on by its own threads:

- **A handler** runs on the program's thread, the next time that is in one of the layer's functions. A wait there ends for
  it.
- **A signal that ends the program** sets the status that `wait` will see and cancels the program's threads
  (`pthread_cancel`). They end at the next place where a thread can be cancelled: a read, a write, a wait, and in the VM also
  between instructions. A tool that computes without any of that goes on until it reaches one. So a tool must give back what
  it holds in a `pthread_cleanup_push` handler, and code that must not be interrupted stands between `vprocKillsWait` and
  `vprocKillsAct`.
- **A stop** (`SIGSTOP`, `SIGTSTP`) makes the program's threads wait in the layer until `SIGCONT` comes. A tool on the
  shell's own thread can't wait there, or the shell would stand still. It is marked with `vprocSetStopUnsupported`, finds the
  signal waiting (`pscalRuntimeConsumeSigtstp`) and ends with the status 128 + `SIGTSTP`.

Nothing here sends a signal to the app's real process.

### Ctrl-C and Ctrl-Z

The app doesn't type these keys. It calls `PSCALRuntimeSendSignalForSession` with `SIGINT` or `SIGTSTP`, which goes to the
group in front in that tab's terminal (`vprocRequestControlSignalForSession`). It gets the answer "no" when the program in
front wants the key itself: `ssh`, which passes it on to the other computer, or an editor whose terminal is in raw mode. Then
the app types it after all. When a tab is closed, its session gets `SIGTERM` the same way and everything in it ends.

## Looking for a mistake

- `ps -ef` and `ls -l /proc/PID/fd` in the app show most of it: which groups there are, which one is in front, what is open.
- `PSCALI_VPROC_DEBUG=1` logs the layer's work ([ios_build.md](ios_build.md) says where the log is), and
  `PSCALI_LOCATION_DEBUG=1` that of `/dev/location`.
- In a debugger, a breakpoint on `vprocOpenShim` shows whether a file's calls come here at all.

## Tests

`Tests/run_ios_vproc_tests.sh` tests the layer by itself on a Mac: tasks, signals, descriptors, and the terminal against what
the same program does on Linux (`Tests/ios_vproc/tty_diff.c`). `Tests/run_exsh_ios_host_tests.sh` runs the shell, the tools
and the languages on it, and `ios/Tools/app_smoke_test.py` does so in the app. Run the first two after any change here.
