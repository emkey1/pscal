# Adding a tool to SmallCLUE

SmallCLUE's tools are the commands of the apps' shell that a computer has as programs of its own (`ls`, `grep`,
`tar`). In the apps they run inside the app, each on a thread of its own with a virtual process
([vproc_pty_overview.md](vproc_pty_overview.md)).

1. Write the tool in a file of its own, `src/smallclue/src/NAME_app.c` with a header, as `cmp_app.c` is.
2. In `src/smallclue/src/core.c`, name it in `kSmallclueApplets` with a few words on what it does, and in
   `kSmallclueAppletHelp` with its options. The shell of the apps finds it there by its name.
3. Name the new file wherever the others are listed: `CMakeLists.txt` of this repository, and in `src/smallclue`
   `CMakeLists.txt`, `build_smallclue.sh` and `setup_ish_env.sh`.
4. Add it to the list in `src/smallclue/README.md`.
5. Test it: SmallCLUE's own build on a computer first (`cmake -S src/smallclue -B build/smallclue`), then as the
   apps have it with `Tests/run_exsh_ios_host_tests.sh`, and in the app with a case in `ios/Tools/app_smoke_test.py`.

In the app a tool shares its process with every tab, so:

- What it keeps between two calls of its functions goes into `_Thread_local` variables, or two tabs that run the tool
  at once disturb each other. `Tests/ios_host_statics.sh` lists what isn't.
- `exit`, `getpid`, `kill`, `open`, `read` and the like are the virtual process's own there; the header that does it is
  included by the build. The tool needs no code for that.
- It can be ended at any place where a thread can be cancelled. Memory and descriptors that must not be lost are given
  back in a `pthread_cleanup_push` handler.

A wrapper in `src/smallclue/src/integration.c` is only for tools that programs of the languages call as built-in
routines. Tools that change the shell itself, such as `cd`, aren't tools: they are built into exsh.
