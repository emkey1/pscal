# PSCAL V.1R37 Release Notes

Base: `V.1R36`

Status: released 2026-12-31 as tag `V.1R37`. TestFlight has it as build 40, version 0.10, for iPad, iPhone and Mac, made from umbrella `6808e7639`. Build 39, uploaded first, is the same code with version 0.1.

This release fixes what a review of the whole project found. The review, with everything it brought up, is in [Docs/archive/project_review_2026-12-26.md](Docs/archive/project_review_2026-12-26.md). Some programs and scripts behave differently now: see [What behaves differently](#what-behaves-differently).

## Highlights
- **Wrong results without a message are fixed.** A program could change a variable that it never touched, exsh ignored the `!` in `while ! [ ... ]`, and CLike's `a = i++` stored the wrong value.
- **An update of the app keeps your work.** Earlier updates replaced the `Examples` folder, with everything you had changed or saved there.
- **One command no longer takes the other tabs with it.** Killing or stopping a command could freeze or close every tab of the app.
- **exsh runs far more bash scripts.** `select`, `declare -n`, `export -f`, `${x@E}` and its relatives, `globstar`, `lastpipe`, job control in scripts, and the options that other shells take. exsh is 2.2.0.
- **Pascal, CLike and Rea have what was missing most:** unit `initialization` and array functions, `enum`, `typedef`, `#define` and C's string functions, working `try`, `catch` and `throw`.
- **OpenSSH 10.7p2**, with upstream's security fixes.
- **Large programs compile about ten times faster**, and a routine can have 32,768 variables.

## Wrong results and lost data
- **Arrays, records and strings that were copied** could still share their storage, so that a write to one changed the other. This came in four forms. One is new in V.1R35, the others are in every release since V.1R31.
- **A set that two threads ask for the first time at the same moment** could lack members for one of them, on ARM processors.
- **Pascal:** `SetLength` cut pointers and `var` arguments off from the array. A `for` loop with a bound its variable can't hold never ended. A `with` went over to another record when its body moved the pointer. Two units that used one name shared it.
- **CLike:** `continue` in a `for` loop never ended, `a = i++` stored the new value, and `main`'s result wasn't the exit status.
- **exsh:** `while ! cmd` and `until ! cmd`; commands of 254 words or more, whose later words ran as commands; `$(<file)`, which was empty; `set -e` under `--native`; and a command hidden in the text of an array's key, which was run.
- **`readln` in CLike and Rea** dropped the blanks a line starts with. Typed input went missing on a Mac and on Linux.
- **`--deny io`** let programs create files and empty existing ones.
- **Numbers:** an integer beside a real gives the same result on every machine.

## The apps (iPad, iPhone and Mac)
- An update replaces only what you haven't changed in `Examples`, `Docs` and `etc`.
- Killing a command, Ctrl-C, Ctrl-Z and closing a tab no longer freeze or end other tabs. Two `ls` at the same time no longer crash the app.
- Each tab has its own functions, aliases, shell options, HTTP sessions and databases.
- A script that is killed, or whose tab is closed, runs its `EXIT` trap and gives back its memory.
- Programs in tight loops run 4 to 10 times faster than before.
- A long paste arrives in order. A terminal that was hidden in Workspace shows what came meanwhile.
- `micro` can be open in several tabs, and one that is killed no longer ends the app.
- `git` keeps its remotes when the app is updated.
- Folders mounted with `mount -p` come back after a restart. On Intel Macs `mount` and saving in `micro` work.
- Symbolic links to an absolute path lead there on iOS. There is a command `bash`, which is exsh.
- Links in a terminal open web pages and mail. The app asks before it opens any other kind.
- `curl --data-urlencode` no longer ends the app.
- The controls in Workspace have names for VoiceOver.

## Languages
- **Pascal:** `initialization` and `finalization`, `ReadStr`, `Insert`, `Delete`, `Concat` and `+` for dynamic arrays, array values such as `[1, 2, 3]`, `Default(T)`, `FillByte` and its relatives, `{$R+}` for letters, Booleans and enumerations, and text windows that wrap and scroll as in Free Pascal.
- **CLike:** `enum`, `typedef`, `union`, `static`, `goto`, `#define`, `{...}` initializers, function pointers in C's form, and C's string, memory and file functions. `#import "x.cl"` works.
- **Rea:** `try`, `catch` and `throw`, `static` members, `~`, `<<=` and the like, and loops over a list.
- **Aether:** `--max-steps N` stops a program that doesn't end. Better hints for lists of lists and maps. `aether --version` prints `2026-12-31-1 (1.22-dev)`; its [changelog](https://github.com/emkey1/aether/blob/main/CHANGELOG.md) has the rest.
- **Every language:** programs that are nested too deeply, enormous or malformed get an error where they crashed or hung the compiler. An error names the file it is in.

## Shell and tools
- exsh's [changelog](https://github.com/emkey1/exsh/blob/main/CHANGELOG.md) lists all its changes. Its manual says what bash has and exsh doesn't, and each line of that list is tested.
- A long loop in a script no longer grows in memory.
- New commands: `mktemp`, `truncate`, `xxd`, `hexdump`, `strings`, `join`, `shuf`, `column`, `sha512sum`, `nice`, `tsort`, `factor`, `nproc` and others. `patch` has `-R` and `--dry-run`.
- `--help` and `--version` work the same in every program.
- The smallclue program for Linux, one file without libraries, no longer crashes on Ubuntu 26.04 when an account isn't in the machine's own files.

## What behaves differently
A program or script that relied on the old behaviour needs a change. These are the changes most likely to matter; the review lists all of them in its [sections 2.7, 2.9 and 2.10](Docs/archive/project_review_2026-12-26.md).

**Every language**
- Bytecode saved by V.1R36 or earlier (`.bc`, `.pbc`) must be compiled again.
- A thread that fails makes the exit status 1, in Pascal the error's own number. It was 0.
- Ctrl-C ends a program at once, with status 130. `halt` in a thread ends the whole program.

**CLike**
- `switch` runs on into the next `case`, as in C. A program that leaves out a `break` behaves differently.
- What `main` returns is the exit status. A real isn't stored in an integer variable without a cast. `fopen` of a file that can't be opened ends the program, unless the program names `FILE`. `remove` and `rename` take paths.

**Pascal**
- A value of the wrong type is refused when the program is compiled, also a real for an integer variable and a number as a condition: `if PollKey() then` has to be `if PollKey() <> 0 then`.
- A declared string length holds everywhere. A whole number beyond 64 bits is a real.

**Rea**
- Malformed programs are refused. So are names outside their scope, wrong types, a function without its `return`, and a field without `my.`.
- `case 1: case 2:` share a body. A module's names are its own.

**exsh**
- `--native` has no effect, and `--build` does what `--bundle` does.
- An option that a built-in command doesn't know gives status 2. `.*` leaves out `.` and `..`. An unquoted `&` in `${x/a/<&>}` stands for what was found, as in bash 5.2. `{ echo a }` needs a `;` before the brace.
- A script that is killed runs its `EXIT` trap first.

**The apps**
- A file that isn't executable and has no `#!` line isn't run, and the first line of a script says what runs it.
- `INT` and `TERM` end a program with a window or a sound. Both close when their program ends.

**Examples:** the two web servers write no files, and refuse a folder that isn't there. Hangman picks from another list of words.

## Third-party updates
- [OpenSSH 10.7p2](https://www.openssh.org/txt/release-10.7), was 10.6p2, with upstream's security fixes. In the apps `lls` works in `sftp`. Upstream changed some behaviour too:
  - `ssh-keygen` without `-t` makes an ECDSA key of 384 bits. It made an Ed25519 key.
  - A host or user name on the command line of `ssh` can't contain `*`, `?`, `[` or `]`.
  - `%C` and `%j` in `ssh_config` give other values, so a `ControlPath` made with them changes.
  - A `KnownHostsCommand` that fails ends the connection.
- yyjson 0.13.0, was 0.9.0.
- OpenSSL 4.1.1, curl 8.24.0, libgit2 2.0.0, SDL2 2.32.10, SDL2_image 2.8.12, SDL2_mixer 2.8.2 and SDL2_ttf 2.24.0 are each upstream's latest of their line.

## Validation
- The host suites pass: 46 on Linux on ARM and 53 on a Mac. GitHub runs them on x86-64 as well, and every night with the sanitizers.
- The apps' shell passes its suite of 265 steps, also with threads that begin slowly.
- The app passes its smoke test of 1,386 checks three times in the iPad simulator and five times in the iPhone simulator, without a crash report. Two earlier iPad runs failed one check, which expected the size that `ssh-keygen` gave an ECDSA key before.
- The Mac app passes its smoke test of 1,385 checks, 376 checks of Workspace and 39 scripted cases.
- OpenSSH 10.7p2 in the apps' shell ran `ssh`, `scp`, `sftp` and `rsync` against an OpenSSH server.
- Not tested: a server that asks `scp` for a password, and build 40 on a physical iPad, iPhone or Intel Mac.

## Known Issues
- In the apps, a Pascal, CLike, Rea or Aether program that is killed keeps its memory until the app is closed.
- In the apps, Ctrl-Z doesn't stop a pipeline. Ctrl-C gives the prompt back.
- A subshell that gets `SIGINT` alone while it is in `$(...)` ends with status 130, where bash goes on.
- `rsync -c` with a GNU rsync at the other end doesn't work.
- An SDL program can make iOS log `Unbalanced calls to begin/end appearance transitions` into its tab. This is noise only.
- `scp`'s password prompt against a real server is untested.
