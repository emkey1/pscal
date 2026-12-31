# Project review, 26 December 2026

Reviewed: umbrella commit `40419687c` (tip of `main`, CI green) and the component
versions it pins. Line numbers below are for that commit.

**Update, 31 December: all six phases are done** and on `main` (umbrella commits `3d147e813`,
`bf05cd0ce`, `4ea92676c`, `c0b3614e5`, `35595d041` to `02551427`, and `1ba182519` for phase 6). B1 to B20 are fixed, each with a test that fails
without the fix, GitHub runs everything that phase 3 asked for, and the manuals say what the
programs do. The entries describe the state before, and say **Fixed** where that applies. No
release has the fixes yet: V.1R36, TestFlight build 37 and the Mac's build 38 still have these
bugs. The most serious of them is the first in section 2.8: a program could change a variable
that it never touched.

Every bug in section 2 was reproduced on a clean build unless its entry says
otherwise. Section 10 lists what was not covered. The tables shorten paths to the
component and file name.

## 1. Summary

The core is sound. The test suites pass, and they also pass under
AddressSanitizer and UndefinedBehaviorSanitizer apart from three Aether fixtures.
About 700 programs give the same output from the VM, from the bytecode cache and
as native code. The shell's parser took 54,000 fuzzed inputs and the bytecode
loader 2,200 damaged files without a crash. Vendored libraries are current.

The problems sit where no test looks. The ones to fix first:

1. **exsh ignores `!` in loop conditions**, so `while ! [ -e ready ]` tests the
   opposite.
2. **exsh runs an argument as the command** when a command has 254 or more words.
3. **An app update deletes the user's work** in the `Examples` folder.
4. **`--native` and `--build` ignore `set -e`** in shell scripts.
5. **CLike gives wrong results**: `continue` in a `for` loop never ends, and
   `a = i++` stores the wrong value.
6. **`--deny` lets programs create files and empty existing ones.**
7. **`$(<file)` is always empty** in exsh.
8. **Rea accepts `try` and `throw` but doesn't carry them out.**
9. **In the app, `command -v` doesn't find 46 built-in tools**, `mkdir` and `tar`
   among them.

Phase 1 has fixed all nine, `throw` by refusing it. Phase 2 has fixed the crashes,
hangs and races, and many more of the same kind that its tests brought up
(section 2.5). The worst were in the apps, where one stopped command could freeze or
close every tab. Phase 3 has put the tests that ran only by hand, or not at all, into CI,
and fixed the faults that they showed: section 2.6 has 74 entries, a few of them for several
faults and nine about the tests themselves. Three of the faults had come with phase 2.

Phase 4 has corrected the documentation, made Rea refuse malformed programs, and given every
program the same `--help` and `--version`. Reading each page against its program, and each
language's rules against its compiler, brought up about 200 more faults, most of them in Rea,
Pascal and exsh (section 2.8). The worst was in the virtual machine: four mistakes in how arrays,
records and strings share their storage changed another variable without a word. In others `rm ./*`
in the apps took a file named `-rf` for options, exsh ran a command that stood in the text of an
array's key, and two Pascal units that used the same name for something shared it.

Documentation was broad and mostly right. Its main faults were a CLike manual that
promised things the compiler refuses, an exsh manual that listed only some of the
differences from bash, and stale paths from when the components moved. They are
corrected (section 4), and CI now checks the paths, links, commands, examples and
commits that the pages name.

Phase 5 has added what was missing most (section 2.9), and phase 6 has cleaned up: large programs
compile about ten times faster, long shell loops don't grow, and a script that is killed in the apps, or
whose tab is closed, runs its `EXIT` trap and gives back its memory (section 2.10).

Section 8 is the plan, and all six phases are done. What is left to decide is in section 9.

## 2. Bugs

### 2.1 Wrong results and lost data, without a message

**B1. exsh ignores `!` in loop conditions.**
`while ! [ $i -ge 3 ]` never runs its body, and `while ! true` never stops. It
affects `while` and `until` when the condition is a single `[ ]`, `test`, `true`,
`:` or `(( ))`. A loop body that is only `! [ ... ]` leaves the wrong status.
`if ! ...`, external commands, functions, `[[ ]]`, pipelines and `&&` lists are
right. In every build since October 2025, and in the apps.
Cause: the fast path in `components/exsh/src/shell/codegen.c:267`
(`gatherLoopConditionSpec`, `gatherLoopBodySpec`) never looks at
`pipeline->negated`. The same path also ignores a user's function named `test` or
`true`, leaves the condition out of `set -x`, and skips the `DEBUG` trap.
**Fixed** in exsh 2.2.0.

**B2. exsh runs an argument as the command at 254 words or more.**
`echo a0 ... a4 touch ran b0 ... b250` created 252 files. Bash prints the words.
The same limit breaks `set --`, function calls, `for x in` (cut to 253 items),
`case` with 300 patterns, and 300 assignments or redirections.
Cause: `components/exsh/src/shell/codegen.c:1076` cuts the count to 255 but leaves
all the values on the stack, so the builtin gets the last 255.
**Fixed** in exsh 2.2.0, for lists of any length. A script with more than 65,536
different words is refused with a message.

**B3. An app update deletes the user's work in `Examples`.**
I ran the app's own installer code in a test bundle. After a new build number, an
edited example and a program saved in the folder were both gone. The same happens
when the sample `clike/base/simple_web_server` is deleted. There is no warning,
and the welcome screen invites people to change the examples.
Cause: `ios/Sources/App/RuntimeAssetInstaller.swift:154` removes the folder and
copies a new one. `mergeBundledEtc` in the same file already shows how to keep the
user's changes.
**Fixed.** An update now replaces only files the user hasn't changed, in `Examples`,
`Docs` and `etc`. After the first update from an older build, a file whose state
can't be told is kept.

**B4. `--native` and `--build` ignore `set -e` and `ERR` traps in shell scripts.**
`set -e; false; echo carried on` prints `carried on`. 24 of 33 cases went on where
bash and the VM stop, so a script that relies on `set -e` before `rm -rf` is not
safe. `--bundle` is right, and the other four languages handle errors correctly.
Cause: the VM applies the pending exit between instructions
(`components/pscal-core/src/vm/vm.c:15450`). The generated C
(`vm_native.inc:6302`, `ATTN()`) never asks.
**Fixed.** All 82 test cases give what bash gives in the VM, with `--native` and with
`--build`.

**B5. CLike gives wrong results for ordinary C.**

| Code | What happens | Where |
|---|---|---|
| `continue` in a `for` loop | the increment is skipped, so the loop never ends | `translate.c:477` |
| `a = i++`, `while (n--)`, `b[n++] = x` | the new value is used, not the old; `tests/IncDec.out` expects the wrong value | expression lowering |
| `switch` | no fall-through, and `case 1: case 2:` don't share a body | `translate.c:515` |
| `return 7` in `main` | exit status 0 | |
| `"\x41"`, `"\101"` | printed as written | |
| `9007199254740993 + 0` | 9007199254740992, folded in floating point | `opt.c:25` |

**Fixed** in CLike 2026-12-26-1. The front end now types every expression by C's
rules. `switch` runs on into the next case, so a program that leaves out a `break`
behaves differently from before.

**B6. `$(<file)` is always empty in exsh**, and so is `<(<file)`. No message.
**Fixed** in exsh 2.2.0.

**B7. Rea's `try`, `catch` and `throw` compile but don't work.**
A `throw` inside its own `try` ends the function silently and never reaches
`catch`. A `throw` in a called function reaches `catch` only after the rest of the
`try` block has run. An uncaught `throw` exits with status 0. No manual mentions
them. Three tests of variable scope use `throw`, in the one shape that worked by
luck: a `throw` in a called function, with nothing after the call. In since
September 2025
(`components/rea/src/rea/semantic.c:2334` and `:2384`).
**Fixed** by refusing it: `throw` is a compile error since Rea 2026-12-26-1, that one
working shape included. `try` and `catch` alone still compile.

**B8. `--deny io` and `--deny all` still let programs create and empty files.**
In Pascal, CLike and Rea, `assign` and `rewrite` emptied an existing file with
status 0. Reading and writing the contents is refused. Aether and exsh are right.
Cause: `assign`, `rewrite`, `reset`, `append` and `close` are missing from the
table at `components/pscal-core/src/backend_ast/builtin.c:4580`, and a name that is
missing counts as harmless.
**Fixed**, and a test now fails for any builtin that isn't classified.

**B9. In the app's shell, `type`, `command -v` and `which` miss 46 of 157 tools.**
`command -v mkdir` fails while `mkdir` works. Also `tar`, `awk`, `gzip`, `seq`,
`timeout`, `diff`, `readlink`, `md5sum`. A script that checks for a tool before
using it takes the wrong branch.
Cause: `components/pscal-core/src/backend_ast/shell/shell_builtins.inc:8683` also
asks a second, shorter list of names. Seen on the app-flavoured host build.
**Fixed**, for `hash` as well.

### 2.2 Crashes, hangs and thread races

| # | What happens | Where |
|---|---|---|
| B10 | **CLike compiler crashes** when an imported file imports another file, at about 240 functions, 300 globals, 260 locals or 300 nested blocks, and on `1 / 0` on x86. **Fixed** | `clike/semantics.c:1238` (table sized too early), `:135` (fixed tables of 256) |
| B11 | **Deep nesting crashes every compiler.** 10,000 parentheses in Pascal, CLike and Rea; 3,000 in Aether, or 1,000 nested `if`s; 1,000 nested `$(...)` in exsh. In the app a crash closes every tab. **Fixed:** each says that the program is nested too deeply | recursive parsers and tree walkers |
| B12 | **Compiler hangs.** Rea when classes inherit in a circle; Aether on one malformed 1 KB file; Pascal on a very long `a.a.a...` of an unknown name; CLike on a long run of `-`. **Fixed** | `rea/semantic.c:3631`, `aether/pascal_hints.c` |
| B13 | **Memory errors while compiling**, seen with sanitizers only. Ordinary C++-style `for (...) cout << ...` reaches one. **Fixed**, the first one in phase 1 | `aether/ast_parser.c:16768` and `:18752`, `py_hints.c` (`containerUse`, `:81`, `:123`, `:5793`), `diagnostics.c:1086`, `clike/semantics.c:196`, constant folding in `compiler.c:7819` |
| B14 | **Wrong `$?` in the app** with several shells busy: 16 to 29 of 4,000, on the app-flavoured host build. **Fixed** | `shell_runtime_state.inc:3249` |
| B15 | **`IOResult` is shared by threads** on macOS and Linux: 126 to 640 of 20,000 wrong. **Fixed** | `core/globals.c:14` |
| B16 | **Aether's `try_read_file` in `par`** reports the wrong `ok`: about 5 percent of calls for a file that exists, up to 20 percent for one that doesn't. **Fixed** | `core/utils.c:3963` |
| B17 | **Sockets used from two threads** damage the socket list, and a lookup can loop for ever. **Fixed:** there is no list any more | `builtin_network_api.c:51` and `:164` |
| B18 | **An error in a spawned thread** leaves exit status 0 in Pascal, CLike and Rea; Aether gives 1. **Fixed** (section 9) | |
| B19 | **The app's shell uses a stack variable after its scope**, reported by AddressSanitizer. **Fixed** | `shell_execution.inc:42` |
| B20 | **Terminal links open any address type.** A remote host can print a link that, when clicked, opens a local file or another app. Found by reading, not tried in the app. **Fixed:** web pages and mail open, for the rest the app asks first | `HtermTerminalController.swift:598`, `term.js:615` |

B15 and B16 share a cause: `PSCAL_THREAD_LOCAL` is empty on macOS and Linux. B17's
list and last-error values were plain globals without a lock, so the app had it too.

### 2.3 Smaller bugs

- Pascal's `Assign`, `Rename`, `MkDir`, `GetEnv` and `Pos` refuse a
  one-character string such as `'v'` (`builtin.c:13983`). **Fixed**, for about 40
  routines and in every language.
- Pascal can't compile a unit that has an `initialization` section (phase 5).
- When the unit library isn't found, `uses sysutils` gives only "undefined
  procedure" errors and never says the unit is missing. **Fixed:** the first message
  says so and lists the folders. It is a warning, as a program may not need the unit.
- CLike's documented `#import "x.cl"` is silently ignored. `import "x.cl";` works.
  **Fixed.**
- `make -C Examples threads-procptr-demo`, which the README offers, fails:
  spaces instead of a tab at `Examples/Makefile:13`. **Fixed.**
- `pscaljson2bc` crashes on odd JSON (`compiler.c:10908`) and hangs on a folder.
  `clike`, `rea`, `aether` and `exsh` exit without a message when given a folder.
  **Fixed.**
- Pascal prints a VM crash dump for an ordinary run-time error. CLike and Rea print
  one line. **Fixed:** so does Pascal, and `PSCAL_VM_DUMP=1` brings the dump back.
- Aether's hint for `List[List[Int]]` suggests `List[]`, which fails. `Int[][]` is
  right. **Fixed.**
- The example web server makes `$HOME/htdocs.<PID>` even when given a root, leaves
  it behind, follows symlinks out of the root, and answers bad requests with 200.
  **Fixed**, in Pascal's too, but for the symlinks: the servers still follow them, and
  the manual says so.
- **Fixed** in phase 6: exsh kept 64 to 130 bytes for each new value of a variable, so a long loop grew.
- **Fixed** in phase 6: compile time grew with the square of the program's size. 8,000 procedures took
  3.5 to 3.8 s, and 32,000 statements about 8 s in Pascal and Aether. Now 8,000 procedures take 0.2 to
  0.45 s, 16,000 twice that, and 16,000 statements 0.1 to 0.2 s. Shell scripts had been cured earlier:
  20,000 lines take 0.2 s instead of 2.4.
- **Fixed** in phase 6: the first `--native` compile of a 350-line shell script took 22 to 55 s, with no
  gain in speed. exsh accepts the option and runs the script in the VM.

### 2.4 Found while fixing phase 1

**Fixed along with it**

- **`readln` dropped the blanks a line starts with** in CLike and Rea. Their library's
  `readAllText` uses it, so reading a file and saving it back removed all indentation.
- **`eof()` was always true** in CLike and Rea when it isn't given a file, so
  `while (!eof())` read nothing.
- **Input typed at a Mac or Linux terminal went missing**, in Pascal too.
  `while not eof do readln(s)` skipped the first line and ignored Ctrl-D, and a
  `readln` after a `read` waited for another line. The apps had this right.
- **`rea --dump-bytecode-only` closed the whole app**, with every tab.
- exsh: `for (( ))` hid a failure in its body from `set -e`, `$PIPESTATUS` was wrong
  after `!`, and errors about redirections and missing programs didn't name the script
  and line.
- A Pascal program that names `RandSeed` got past `--deny random`.
- **An integer beside a real was rounded twice, or not the same everywhere.** It went by
  way of `long double`, which is a plain double on Apple's chips and wider on Linux. A
  Single times an integer could be off by one step on the Mac, a Double and an integer
  above 2^53 gave another result on Linux, and native code read a `QWord` above 2^63 as
  negative beside a Single. CLike did the same with whole-number constants.
- **Pascal's `Single(x)` didn't round**: it left a Double. `Single(...)`, `Double(...)`,
  `Char(...)` and `Boolean(...)` were refused in constants.
- **A typed constant in a Pascal routine had its value's type**: `x: Double = 3` printed
  `3`, and `s: Single = 0.1` was a Double.
- **Rea ignored a constant's type.** `const float DT = 1 / 60;` was 0, `const int N = 2.5`
  kept the 2.5, and an integer and a real in one constant were refused.
- CLike acted on `#include` and `#ifdef` lines inside a comment, or inside a string that
  runs over several lines.
- Native Rea programs with constants in a class printed compiler warnings.
- The first memory error of B13, in Aether's hint for a C++ `for` with `cout`. On the
  Linux build every suite passes under the sanitizers now.
- With Ninja, `-v` could name the previous commit for one build.
- The app's terminal tests failed when started from inside a terminal such as tmux, and
  two exsh tests in a clone of exsh alone. Each language's suite now passes in a clone
  of its own repository.
- Two test scripts didn't run on a plain Linux machine.

CLike's `float` arithmetic became C's in phase 1, which made it slower. It now takes
the shortcuts that `double` has. CLike loops with a `float` take 26 to 53 percent less
time than before phase 1 on ARM Linux, and 15 to 45 percent on x86-64. Pascal's Single
uses the same code; I didn't measure it.

**Still open**

- Aether prints `const X: Real = 3` as `3`, where `let` prints `3.0`. Changing that is a
  decision about the language (section 9).

**Fixed since**, in phases 2 to 4

- exsh refused a loop with braces, `for ((i=0; i<3; i++)) { ...; }`. Bash takes it.
- In the app, `type -t` answered "smallclue applet" for a tool where bash says "file".
- CLike's `remove` wanted a `text` variable where C's takes a path, and the error
  didn't say so.
- At a Mac or Linux terminal, a Ctrl-D typed before a `readln` had finished was lost,
  in the apps as well.
- After an `#include "file"`, CLike's error messages counted the included file's lines too,
  so an error on line 4 could say line 11.
- On Linux, a `long double` or `Extended` constant had only a double's digits.
- 54 of exsh's 76 interactive tests ran only when asked for.
- `Tests/tools/verify_workflow_example_paths.py` passed without checking any path.
- No automatic check compiled the graphics examples. The nightly run compiles them all now.
- V.1R36 had added `--explore` to exsh without raising exsh's version number.

### 2.5 Found while fixing phase 2

The tests for B11 to B20 brought up about 190 more faults of the same kind. Nearly all
are older than this review, and the ones listed first are fixed, with tests.

**The apps**

- **One stopped command could freeze or close every tab.** A tool killed while it read,
  wrote or walked through folders kept a lock that all tabs need. Killing a program with
  several threads freed memory they were still using. Two `md` or two `ls` at the same
  time crashed the app.
- **A paste of more than 4 KB arrived in the wrong order** when the program didn't read it
  fast enough: what didn't fit went behind the rest. Keys typed while a tab started were
  lost, and on the Mac the first one after Command-T could go to the tab before.
- **In Workspace a terminal that had been on another Desktop showed nothing more**, nor did
  one that had been behind another tab of its window. Its commands ran unseen. In the plain
  tab bar a tab in the background kept the first 512 KB of what came meanwhile and lost the
  rest, with the prompt.
- **A terminal's page that the system had ended came back empty** in a tab of ssh or of the
  Mac's shell, and in any tab that was behind another. iPadOS ends the pages of an app in the
  background to get memory.
- **A tab of ssh or of the Mac's shell showed its history once more** after each change of
  tabs, up to 400 rows a time.
- **One waiting program stopped the others.** A program that waited for a FIFO in `reset`
  held a lock that every program and shell in the app needed.
- **Ctrl-C ended a program in another tab**, or did nothing: of 77 command lines that wait
  or loop, 47 went on, and `kill -INT` never ended a program.
- **Killed commands went on.** `awk` loops kept a CPU busy, and by its code `rm -r` went on
  deleting. `sort -o f` broken off with Ctrl-C emptied the file.
- **The tabs shared what should be their own:** functions, aliases, `shopt` options, HTTP
  sessions, databases, `--fx-record` journals, and at times each other's pipes and files.
- **All commands together could have 256 files open**, and a killed tool's stayed open. Each
  command also got only 32 of its shell's files. The limit is now 10,240 for the app, and at
  most 1,000 commands run at a time.
- **Programs ran 5 to 12 times slower than outside the app** in tight loops, because the VM
  took a lock of the whole app before nearly every instruction. Loops are now 4 to 10 times
  faster, and programs that read or print much up to 8 times.
- Text from several threads came out in the wrong order, `flush` did nothing, and the last
  lines of a killed program were sometimes lost. What a program wrote to a file it hadn't
  closed before `halt` stayed in memory.
- A fatal error such as an array that is too large was reported, and the program went on.
- `/proc` showed commands that had ended, and `/proc/self` was often another command's. `$$`
  inside `$( )` was another number in a function, `eval` or a sourced file.
- A program or `awk` that read part of a shared input file took all of it.
- A program started with `exec` could ignore Ctrl-C and `kill`, and Ctrl-Z could close its
  tab.

**Programs, on every system**

- A program couldn't end while one of its threads waited for a file, a key or a connection,
  and `halt` in a thread hung or ended only that thread.
- Ctrl-C ended only the innermost call in CLike, Rea and Aether, and didn't end an HTTP
  request or a long database query.
- What was typed while a program worked was not shown and couldn't be corrected, and a
  Ctrl-D typed then was lost, so that the program waited for ever.
- `ReadKey` at the end of its input used all of a CPU.
- What a Pascal program writes to standard error appeared only when it ended.
- `printf` calls of several threads were mixed within a line.
- `--fx-replay` read files again instead of using the journal.

**Compilers**

- More than 256 globals or 128 constants, and units, loops, `{$ifdef}` or `case` nested
  beyond a fixed number, crashed the compiler, stopped it without a message or gave a wrong
  program.
- An error inside a Pascal unit, or a missing include file, was passed over, and the program
  ran without that part.
- Constants of large whole numbers were computed in floating point: wrong `mod`,
  comparisons and `Abs`, and on Intel a crash of the compiler for some divisions by 0 or -1.
- Long method chains hung Rea and Aether, and so did type aliases that stand for each other
  in Rea.
- A program from a pipe crashed four of the five compilers.
- Bytecode that one build had cached could be run by another.
- `pscaljson2bc` hung on types that are made of themselves, turned Pascal's `exit` into `halt`
  and knew no types or constants of the program. `pscalvm` printed Pascal and Aether output
  differently from their compilers.

**exsh**

- `${!x}` could run a command hidden in the value of `x`.
- Extended patterns took exponential time, and several gave wrong matches. `shopt extglob`
  had no effect.
- `x=...`, `read x`, `for x` and others on an array threw its other elements away, and
  assigning to a read-only variable ended the script.
- After Ctrl-C the rest of the line still ran, and `$?` was often 0. `wait`, `fg`, `read -t`
  and an open FIFO didn't end.
- `trap ... TERM; cmd & kill $!` left more than half of the jobs running.
- `break` in a function acted on its caller's loop, an `EXIT` trap in `$( )` never ran, and
  a trap changed `$?` and `PIPESTATUS`.
- A script with a NUL in it ended silently, and a binary file was run as a script.
- When no process could be started, exsh carried on with a wrong status. It now does what
  bash does.
- On Macs, functions could call one another only a quarter as deep as they can now.

**Still open**

In the apps:

- Ctrl-Z doesn't stop a pipeline, nor a tool that runs in the shell's own thread. Ctrl-C then gives
  the prompt back.
- **Fixed** in phase 6 for scripts, groups and pipelines: what a killed program had in memory stayed in use
  until the app was closed, half a megabyte for a pipeline with `{ ...; }` in it. It still does for a killed
  program in one of the other languages. Each running command takes about 2.9 MB, 2.6 MB of it tables that
  only the Aether compiler needs.
- `ps` knows neither `aux` nor `-ef`. SmallCLUE has a new `ps` that could take its place.
- A program in a tab out of sight that asks for the terminal's colors gets the answer only
  when the tab shows again.

exsh:

- `shopt -s extdebug` has no effect, and a failing `DEBUG` trap doesn't end a script under
  `set -e`.
- Bash's messages for a job that ends by a signal ("Terminated", "Killed") are missing, and
  so is "Stopped" in some cases.
- Hundreds of `<(...)` inside one another are far slower than in bash.

Speed:

- **Fixed** in phase 6: the time to compile grew with the square of the number of functions and types in
  Aether, and of a routine's statements in Pascal.

**Fixed since**, in phase 4

- **Rea accepted malformed programs.** 24 of 36 tries, such as `int a = (1 + ;`, compiled and
  ran with exit status 0, and a syntax error in an imported module was printed while the
  program ran. Such programs are refused now, with the line, and with the file's name for a module.
- Pascal's `read` into a `WideChar` failed at run time, and two units that use each other in
  their implementation parts didn't work.
- In exsh `declare x` and `local -i n` without a value counted as set, and `&` in `${x//b/[&]}`
  was a plain character. Since bash 5.2 it stands for the text that matched.
- An error in a Pascal unit gave the line but not the unit's file name, and an error in a constant
  was printed twice in Pascal and Rea.

### 2.6 Found while working on phase 3

These came up when suites ran that nobody had run, when every program ran translated to C,
on GitHub's slower machines, and with each language built from its own repository alone.
All of them are fixed, with tests.

**Came with phase 2**, and were on `main` for a day. The app-flavoured suite, which ran only
by hand then, found the first two. The third came up by chance, in a comparison with bash.

- `halt` in the apps ended with status 137 instead of 0.
- Ctrl-Z on `watch` in the apps left no job to go on with.
- **A function with `local -r x=1` had an empty `x` from its second call on**, with an error. Phase 2 had made
  `local` refuse a read-only name, and the mark of the first call was still there.

**Translated programs** (`--native`)

- **A program could run with another one's numbers.** The compiled program is kept for the
  next run under a name made from its code. Two programs that differed only in the value of a
  constant, or in what a type is, had the same name, and the second one ran as the first.
- Ctrl-C while the C compiler was at work ended the compiler only. The program then ran in the
  VM instead.

**The apps**

- **A program could be cut off as if by Ctrl-C when another one ended**, beside it or in another
  tab, and now and then the shell itself stopped with it. The end of a program was told to a helper
  thread by an interrupt signal, and macOS may hand that to any thread that waits for one.
- **Ctrl-C could make `yes`, `top`, `watch`, `curl` or `tail` hang for good**, when it came just as
  the tool looked whether there had been one.
- Every program in one of PSCAL's languages took 0.2 seconds longer to run than it needed. That was
  so since the first version for the iPad.
- `watch` of a script, of a compiler or of a line for the shell never worked, and
  `command time ./script` seldom did.
- `./notes.txt` was run as a script, although the file isn't executable. It is refused with
  status 126 now, unless it starts with `#!`.
- **`git` lost its remotes at an update of the app.** `clone` from a folder, `remote add` and
  `remote set-url` saved the device's own path, which changes with each update.
- `git clone name.git` was refused, a remote such as `../x.git` was looked for in the wrong
  folder, and `me@host:x/y.git` was taken for a file.
- **A kill could end the app, or another program.** It took the list of a program's threads and
  cancelled one after the other, also one that had just ended. macOS then writes to memory that is
  gone, or cancels the thread that has that place now. The test build died once in a way that fits; the
  old code does it within seconds when its threads are held up.
- A program that was killed just as it started ran all the same, although its end had been reported.
- **A pipeline that was killed, stopped or interrupted just as it began kept its first command running.**
  If `eval`, `source` or a function had started it, a kill could end the app as well. GitHub's nightly
  run found that on a slow Mac, after everything else had passed.
- **A trap could run one command late, and a script that signals its own group could end the app.** Any
  thread of a shell may take a signal for it. Until that thread had noted the signal the shell found
  nothing and went on. A kill of a group remembered the threads that it had to end, and some of them
  had ended by themselves before it came to that. The next nightly run found the first of the two.
- A script's trap for `INT` was lost when a subshell, a pipeline or another script was in front of it.
  Only a shell that runs a script by itself had that, as in the tests, and no script started in a tab.
  `kill -QUIT` didn't end a subshell.
- **`seq 9999999 | head -1` never ended.** That held for every tool that doesn't look at what its
  writes give back: it kept a processor busy for good.
- **The first line of a script was ignored.** `#!/bin/sh -e` went on after an error, and the text of a
  script for `awk` was read as shell commands.
- **A script that `env`, `nohup`, `timeout`, `xargs` or `find -exec` started never ran its traps**, and
  couldn't be stopped.
- `env /bin/sh`, `xargs /usr/bin/awk` and `exec /bin/ls` said that there was no such file.
- `kill` gave a wrong reason when there was no such process: "Bad file descriptor". Right behind the kill
  of a stopped job `wait` could still take it for stopped. GitHub's slow Mac showed that.
- `timeout` gave 124 after a `KILL`, where 137 says that the command had to be killed. A signal for
  `timeout` ended it without its command's cleaning up. It had no `-f`, `-p` and `-v`. Its limit didn't
  hold where that signal was ignored, as `INT` is for what a script starts with `&`.
- A file that `vi` had open when it was killed, or when its tab was closed, counted as open for
  good. `vi` or `ssh` killed just as it started could end the app.
- **A kill ended the app if the system was loading a library for the tool just then**, as in the first
  moments of `md5sum` or `ssh`. The system's loader opens files by itself, and a thread that is cancelled
  in there takes the whole process with it.
- **`$( )` lost what was written late**, by the command of a `>( )` or by a job that a subshell had left
  behind. bash waits for everything that can still write into it.
- **Windows and sounds belonged to nobody.** The window of a program that was killed stayed in front of the
  terminal, and so did one that a CLike program hadn't closed. The end of any Pascal program closed another
  one's window and sounds, a runtime error in any language closed the window, and `ReadKey` in one program
  took the keys typed in another one's window.
- **Neither `kill` nor Ctrl-C ended a program with a window or a sound**, unless it looked for the quit event
  itself. The library for both (SDL) catches these signals for its own purpose. It's told not to now.
- **A program that was ended while its window waited for a key left the iPad app waiting for that key.** No
  program could open a window again until the app was started anew.
- **`wait` didn't wait.** In a sourced file, an `eval` or a trap, as in `trap 'kill $p; wait $p' EXIT`, and in
  `command wait`, it gave 0 at once while the job went on. `wait -n` never came back, and `fg` failed. Every
  release has that. The same happened anywhere once `timeout`, `xargs` or `nohup` had run a script beside the job:
  the second shell took the job for its own.
- What a `trap ''` in a sourced file, an `eval` or a trap said wasn't known to the programs started there.
- What `RenderCopy` had to say about a wrong call was lost.
- `echo` and `declare -p` looked for their output anew for each character: 0.7 seconds for a million of them,
  where 3 to 17 milliseconds will do. A script that prints line by line takes less than half the time now.

**`micro` in the apps.** All open editors share one process, and micro takes a process for its own.

- **Killed by a signal, or with its tab closed, it ended the app with all its tabs.** So did leaving
  it in two tabs, one after the other.
- **A file with a backup of unsaved text hung it for good**, with a processor busy. The question what
  to do with the backup went where nobody could see or answer it.
- **With two of them open, a new file was saved into the other one's folder**, and with its
  permissions.
- Ctrl-b, which runs a command, threw the user out of the editor. No message was ever seen, nor what
  `micro -version` prints, and an unknown option was passed over.
- The first Ctrl-q in one tab was lost after another had been left. There was one timer for all to save
  by. Commands ran in the app's folder instead of the tab's.
- Text typed in the last seconds before its tab was closed wasn't in the backup.

**exsh on a Mac and on Linux**

- **exsh refused the options that other shells take.** `exsh -e script`, `-x`, `-o pipefail`, `-s`,
  `-n`, `-i`, `--norc` and the rest ended in "Unknown option", so a line such as `#!/usr/bin/env -S exsh -eu`
  couldn't work. `$BASH` wasn't set.
- **A command that was killed or stopped while it had the terminal set up for itself left it that
  way.** What was typed next didn't show, and Ctrl-C did nothing. That was the same in the apps.
- A script without `#!` that was started without arguments saw those of whatever had started it.
- `bind` in a script started the machine's own bash, to find out whether that one would warn.
- **A signal that ended a shell skipped its `EXIT` trap**, so a script that was killed left its
  temporary files. The trap runs now, once, and then the shell ends.
- **An endless loop into `head` never ended**, as in `while :; do echo y; done | head -1`, and
  what the script started had `PIPE` ignored.
- A signal was lost, or left until the next key, when it came just as `exec`, `read` or the
  prompt began.
- `TERM` ended a shell at its prompt. Ctrl-C sent to it, not typed, left the terminal in a state
  where keys did nothing until Return. A trap for `INT` didn't run there, and `trap '' INT` had
  no effect.
- `ERR`, `DEBUG`, `RETURN` and `EXIT` traps didn't run inside the text of another trap.
- **A program that sets up the terminal at once could be stopped for it**, such as `stty`, `less`
  or `vi`: the shell gave it the terminal only after it had started. That was the same in the apps,
  where one of the new jobs met it on a slow Mac.
- **A script with `set -m`, started with `&`, ended the shell at the prompt.** It took the terminal, and
  the prompt read the end of its input. In a pipeline, or with its input from a file, such a script's
  own commands were stopped for using the terminal. What a subshell of it ran took the terminal from
  the command in front, or was stopped for good, and `kill -- -$!` didn't reach a pipeline.
- **`wait` never ended when a job had stopped**, `kill -CONT %1` waited until the job had ended, and
  `kill %1` took a job that ignores or handles `TERM` for one that had died of it. All that in the
  apps, too. No test had ever stopped a job by its number.
- **The shell didn't say that a job had stopped.** After Ctrl-Z on a Mac or on Linux the prompt came back
  without a word, and `cat &` stopped unseen, there and in the apps.
- What a script ignores by `trap '' TSTP` wasn't ignored by the programs it started. They stopped, and
  the script waited for them. That was the same in the apps.
- **After `trap '' CHLD` a script lost every status and could hang.** All its commands gave 0, and `wait -n`
  never came back. A script that was started with `CHLD` ignored had the same trouble, and so had the apps.
- `trap` listed some traps twice, and none in the order of the signals. `kill -l 143` failed, and the
  signals from `RTMIN` on couldn't be named.
- When a pipeline began, each stage took the terminal once more, also from a command that an earlier
  stage had put in front. In the apps one of two such commands was stopped for it when the machine was
  slow. There a pipeline's stages could in theory end up in two groups, too, so that Ctrl-C reached
  only some of them.
- **`local -r x` in a function locked `x` for good**: nothing outside could set it any more. `readonly x`
  emptied a local `x`. `readonly -p` printed arrays as text, so that its list couldn't be read back, and
  `readonly -a` was refused.
- Built from its own repository on a Mac, the shell mishandled a lone `[` in a pattern, and a
  tool in `$( )` could have no output.

**Every language**

- **Ctrl-C didn't end a program that waited for a key in its window** (`WaitKeyEvent`, `ReadKey`), nor a
  `GraphLoop` before its time was up.
- `SocketSend` to a peer that had left ended the program on Linux and on a Mac. It gives -1, as
  the manual says.
- `SocketAccept` and `SocketReceive` waited all the same on a socket that `SocketSetBlocking` had told
  not to. They give -1 or nil at once now, and no error.
- CLike couldn't call `socketsetblocking` or `setalphablend` at all. Both insisted on a boolean, which
  CLike doesn't have.
- **A pause could last longer than asked.** `Delay` counted short naps instead of looking at the clock,
  and naps last longer on a slow or throttled machine: 40 percent on a Mac's slow cores. `top` did the
  same, and in the apps one second took it 1.4 even on a fast one.
- `GLSetSwapInterval` ended the program on a display that has no refresh to wait for, such as a
  virtual or remote one. It does nothing there now, as in the apps.
- A Pascal or Rea program that is nested too deeply was blamed for something else when the stack
  ran out while the compiler worked out an array's bound. Rea said it once for every level.

**Tests that tested nothing**

- `Tests/run_vm2_phase4_tests.sh` didn't compile. The suites for `git`, `rsync` and `scp`, and
  four for the apps, had wrong paths or waited for another tool's words.
- Six of Rea's tests were skipped for a reason that no longer held. The test of `watch` passed
  although `watch` failed.
- Five tests of sockets and HTTP were left out by every job. Three of them would have hung on a machine
  where something else held their port. Three tests that draw were left out as well.
- GitHub's job for the graphics build hadn't run since August, and what it checked was out of
  date. Two of the examples failed in it.
- Many tests took it for granted that the machine is fast, a Mac, an ARM or set to English. Sixteen more
  that gave a job a few tenths of a second failed when threads were held up on purpose. They wait for a
  sign now.
- In the app-flavoured suite, tests that ran side by side wrote to the same files, and one read another
  shell's `/proc`: `$$` is the same number in every shell of the apps.
- Nothing stopped a program that never ends in Pascal's suite. One would have kept a job on GitHub
  busy for six hours. Each program has 25 seconds now, and each job with tests has a limit.
- Two builds of the apps at once could leave an empty file in the cache of micro's libraries. After
  that every build failed until somebody deleted the cache.
- The Mac app's test clicked before its window was on the screen, and so missed the Undo now and then
  on GitHub's Macs. It waits for the window now.

**New gaps, still open**

- **Fixed** in phase 6: in the apps a script didn't run its `EXIT` trap when it was killed or its tab was
  closed, so its temporary files stayed. Nor did a script that it had started.
- A substitution goes on after a signal that its script has a trap for: `x=$(sleep 1; echo a)` still
  gives `a`, where bash ends it with status 143. Ctrl-C does end it.
- exsh has no `$BASH_COMMAND` and no `$SHLVL`. A `DEBUG` trap doesn't run once more on entering a
  function under `set -T`, nor for each round of a `for`.
- `exsh -c 'command'` keeps a shell around the command, where bash becomes the command. A kill of that
  shell leaves the command running on a Mac and on Linux. An unset variable under `exsh -uc` gives
  status 1, where bash gives 127. In the apps `$0` is `exsh` in `sh -c`.
- `$!` isn't set by a `<( )` or `>( )`, so `wait $!` can't wait for one, as it can in bash (phase 5).
- All programs of the apps share one window. The one that opens it last takes it over.
- In the apps a trap for `CHLD` hears of jobs and subshells, but not of a plain command in front.
- `$(kill $BASHPID)` reaches the shell itself. With `shopt -s lastpipe`, `seq 100000 | read a`
  leaves `a` empty. In a script with `set -m` a job inside `$( )` gets a group of its own.
- `bind` doesn't take `-l` or `-v`. In the text of a trap, `$(false; exit)` gives the status of its
  last command, where bash gives the one from before the trap.
- A simple command with `&` at a prompt in the apps finds its input empty. bash stops one that reads the
  terminal. What `jobs` shows for a command that was in front is made from its words: it has no quotes,
  and of a pipeline it's the last command only.
- `cat file | micro` opens an empty editor in the apps. All open editors have the colours that the
  last one asked for.
- The apps have no `mktemp`, `nice`, `setsid`, `stdbuf` or `ps -o` (phase 5).
- `git pull` in the tools merges a branch that has moved on both sides. Today's git refuses until
  it is told how.
- `rsync -c` with a GNU rsync at the other end doesn't work. Between two of our own it does.
- `Tests/rea_negatives` holds old programs that no longer say anything about Rea. Removed in phase 6, but for the one that does.

### 2.7 What behaves differently now

For the next release's notes. Phases 1 to 4 changed the following on purpose.

**Every program**

- `--help` and `-h`, `--version` and `-v` work in all of them, in the apps as well. An option that a
  program doesn't know gives two lines and an error status, where some took it for a file's name. Rea no
  longer accepts Aether's options.
- Bytecode saved by V.1R36 (`.bc`, `.pbc`) must be compiled again.
- An error names the file it is in, also a unit, an import or an included file, and lines after an
  include are the file's own.
- One letter is a text wherever a string is wanted. `%c` and field widths count a letter beyond ASCII as
  one. On Linux a `long double` has all its digits.
- `and`, `or`, `not`, and Rea's `&` and `|`, work on bits when a built-in function gives the number.
- `paramstr(0)` is the program's path. `reset` of a folder fails. `chdir` to a folder that isn't there
  gives `ioresult()` 2 in CLike and Rea too.
- `SocketPeerAddr` gives an empty text when the other end has gone.
- `ClrScr`, `ClrEol` and new lines keep to a text window. After the program the whole terminal scrolls
  again. `WhereX` right after `GotoXY` gives the new place.
- HTTP requests introduce themselves as `PSCAL/1.0`.
- The two example web servers write no files, refuse a folder that isn't there, and answer bad requests
  with 400 or 405.

**Programs, from phases 1 to 3**

- An error in a thread shows in the exit status: 1, and in Pascal the error's own number,
  such as 200 for a division by zero. `halt(n)`, `exit(n)`, `ExitCode` and a number returned
  by CLike's `main` still count first.
- Ctrl-C ends a program at once wherever it is, with status 130. `halt` in a thread ends the
  whole program.
- What is typed while a program works is shown and can be corrected, and Ctrl-D counts,
  unless the program reads single keys or places its text on the screen.
- `ReadKey` gives `#0` at the end of its input. What a Pascal program writes to standard
  error appears at once.
- A program whose thread still writes to a pipe waits at its end for the reader.
- `SocketSend` to a peer that has left gives -1, and `GLSetSwapInterval` does nothing on a display
  without a refresh. Both ended the program.
- `SocketAccept` and `SocketReceive` come back at once on a socket that was told not to wait.
- `readln` in CLike and Rea keeps leading blanks.

**Compilers**

- CLike's `switch` falls through, as in C.
- These are errors now, and were passed over or crashed: `throw` in Rea, Rea classes that
  inherit from each other in a circle or have more than 256 ancestors, type aliases that
  stand for each other, wrong arguments to thread and mutex calls, constants that overflow or
  divide by zero, an error in a Pascal unit, a missing include file, and code nested too
  deeply. A program with an error gives status 1 with a tree dump too.
- A Rea constant has the type it was declared with. `Single(x)` in Pascal gives a Single, and
  constants beyond Int64 are QWords. Arrays inside one another hold at most 134,217,728
  elements in all.
- CLike's tree dump shows the tree that gets compiled. `pscalvm` prints Pascal and Aether
  output, and ends, as their compilers do. Cached bytecode of another build is compiled anew.
- CLike's `remove` and `rename` take paths and give 0 or -1, as in C.

**Rea**

- Malformed programs are refused. So are a name declared twice in a scope, an unknown type, a name used
  outside its scope or above its declaration, a wrong number of arguments, a field of something that
  isn't an object, a field declared again with another type, a function used as a value, an alias for an
  array, a constant that is assigned to or whose value doesn't fit its type, and two modules in one file.
- `case 1: case 2:` share a body, and a `case` with a constant's name compares with it. `match` takes
  values of any type. Default values of parameters work.
- A module's names are its own. The program sees the exported ones only, and can set exported variables.
  A module's statements run in the order in which they stand.
- A class's constants are seen in the class, or as `A.K`. `new` gives the object, whatever its constructor
  returns. A field without `my.` is refused.
- Global arrays take any values, and arrays of several dimensions take rows. `a.f().x` and `new A().x` work.
- The blank between two printed values depends on the text alone: `str s = "x="; writeln(s, 3);` prints
  `x=3`. Before, it did so only when the text stood in the call.

**Pascal**

- The names of units and of the program no longer share their storage. A unit's private names can't be
  seen outside, its switches end with it, and a routine's own types end with the routine. `unit.name`
  works everywhere, and units may use each other.
- A string holds as many characters as its type says, also in arrays, records, constants and after `new`.
- A whole number beyond 64 bits is a real. With `$`, `%` or `&` it is an error, and so are characters that
  Pascal has no use for and an exponent without digits.
- A typed constant takes only values of its type. One that is out of range gives a warning and wraps.
- `Read` takes the names of an enumeration, and a `WideChar`. `TextAttr` changes the colours.
- In a `with` and in a record's method a field hides everything outside that has its name. A `with` stays
  with the record it has opened when the pointer or the index moves on.
- `{$R+}` checks letters, Booleans and enumerations too, `Succ` and `Pred`, the bounds of a `for` loop and
  what `for..in` assigns. A written loop bound that the variable can't hold draws a warning.
- `for..in` takes a string or a set once, before the first round. An array is read as the loop goes.
- `SetLength` keeps pointers into the array good where it can find them. A pointer kept in a record, in an
  array or on the heap goes on with the old elements.
- A run-time error prints one or two lines. `PSCAL_VM_DUMP=1` adds the state of the VM, as before.
- A routine's body may leave out the parameters that its `forward` header has.

**exsh 2.2.0** (its changelog has the whole list)

- Arrays are bash's: a key is kept as it is written, `m=()` keeps the kind of array, `declare -A` in a
  function is local, `a[010]` is octal, and `declare x` leaves `x` unset.
- An `&` without quotes in `${x//b/[&]}` stands for what matched. Letters beyond ASCII change their case.
- Loops may have braces for `do` and `done`. `{ echo a }` needs a `;` before the brace.
- `[[ ]]` expands only what it needs, heeds `set -u`, and gives status 2 for a mistake.
- An option that a built-in command doesn't know gives status 2. `exit 1 2` doesn't exit, `trap INT` alone
  resets, `.*` leaves out `.` and `..`, and `kill ''` is refused.
- `printf` takes 64-bit numbers. `read -t` ends on time, and `read -p` prompts only at a terminal.
- `set -x` prints what bash prints. `set -n`, `set -P` and `local -` work.
- `exsh testjobs` runs the file of that name.
- `${!x}` takes only a name, `shopt extglob` counts, and an assignment to an array's name
  keeps the other elements. A script goes on after it assigns to a read-only variable.
- After Ctrl-C nothing more of the line runs, and `$?` is 130. Background jobs ignore Ctrl-C.
- `exec` of a folder, or of a file without the execute bit, gives 126 and the reason. When no
  process can be started the script ends with 254, and without a pipe with 129.
- A function, or a construct, can only nest so deep. `FUNCNEST` and `TMOUT` work.
- On a Mac and on Linux a script that is killed runs its `EXIT` trap first, and one whose reader
  has gone ends. A shell at its prompt outlives `TERM`.
- A subshell of a script with `set -m` has no job control of its own until it asks for it.
- With job control `wait` is done with a job that has stopped, and `wait -f` waits for its end.
  `kill %1` reaches everything the job has started. The shell says when a job stops, in the apps in
  bash's words.
- `exsh -v script` shows the lines as they are read, as in other shells. `-v` alone still prints the
  version.
- `local x=1` or `declare x=1` for a local that is read-only is an error, as in bash. `readonly -p` prints
  `declare -r` lines, as bash does.

**The apps**

- Each tab has its own functions, aliases, shell options, HTTP sessions and databases, and
  Ctrl-C reaches only its own tab.
- At most 1,000 commands run at a time, with 10,240 open files in all.
- A link that isn't a web page or mail asks before it opens.
- `su` has util-linux's options, and `cp -a` and `mv` keep extended attributes.
- A file that isn't executable and has no `#!` line isn't run.
- In the apps the first line of a script says what runs it. A program that isn't there is an error
  with status 127, where the text ran as a shell script before.
- `timeout` gives 137 when the command had to be killed, and its limit counts where the signal is ignored.
- `INT` and `TERM` end a program with a window or a sound. Before, they only set `QuitRequested`.
- A window and sounds close when their program ends, however it does. `$( )` waits for everything that can
  still write into it, as it does on a Mac and on Linux.
- A pattern keeps what stands in front of it, as in `./*`, and looks only in the current folder.
  `cd -P`, `pwd -P` and `set -P` resolve links. `type -t` prints `file` for a tool.
- Tab works behind `~/`, and behind `cd` it offers only folders. Links between the manual's pages stay in
  the app.
- `umask` counts for its own shell only.

### 2.8 Found while working on phase 4

These came up when Rea's parser became strict, when 290 and then 685 small scripts were compared with
bash, and when each page was read against the program that it describes. All are fixed, with tests, but
for the list at the end.

**Dangerous, and without a word**

- **A program could change a variable that it never touched, or use memory that was already free.** Arrays,
  records and strings share their storage until somebody writes to them, and that went wrong in four ways:
  - `x[i].f := v` wrote into the array that `x` had been copied from. This one is in V.1R35, V.1R36,
    TestFlight build 37 and the Mac's build 38.
  - An address inside a variable (a pointer, a `var` argument, an open `with`) still led to the old storage
    after the variable had got its own.
  - A struct that a CLike function took by value changed through a pointer that was made before the call.
  - A thread that held the address of an element crashed when another thread wrote to that array.

  The last three are in every release since V.1R31 and every TestFlight build since then. Random programs
  found them, checked against a model of what they must print. They are a suite now (`value_copies`).
- **`SetLength` cut pointers, `var` arguments and an open `with` off from a Pascal array**, in a routine
  that changed the array's length, even to the same one. What was written through them afterwards was lost.
  They go along with the elements now. In every release.
- **On Macs and in the apps a right program could stop with "past the end of its array".** The address of
  something inside an element was compared with the array's end, and Apple's memory manager puts the two at
  the same place now and then. In V.1R35, V.1R36, TestFlight build 37 and the Mac's build 38.
- **`BlockRead` and `BlockWrite` through a stored pointer (`p^`) had no limit** and went past the end of the
  array, in memory that belonged to others. They stop at the array's end now, and a pointer that was moved
  out of its array is an error everywhere.
- **A Pascal `for` loop with a bound that its variable can't hold never ended** (`for b := 0 to 300` for a
  `byte`). It goes through the values that the variable can hold; a written number draws a warning, and
  under `{$R+}` the bound is an error.
- **A Pascal `with` went over to another record when its body moved the pointer or the index**, or when a
  routine that it called gave the array another value:
  `with p^ do begin p := next; n := 0 end` cleared the next record's `n`. It stays with the one that it
  opened now, as in Free Pascal.
- **A Pascal routine marked `inline` lost its `try`**, and its variables were the caller's when the names
  were the same.
- **In the apps `rm ./*` took a file named `-rf` for options.** The pattern lost its `./`. `dd/.*`
  found `dd` itself, and patterns also looked in the folder that `$PWD` names.
- **exsh ran a command that stood in the text of an array's key**, in `(( m[$k]++ ))`, `$((m[$k]))` and
  `[[ -v m[$k] ]]`. `kill ''` sent the signal to the shell's own group.
- **Two Pascal units that both had a routine, variable or constant of one name shared it.** Which of the
  two a program got depended on their order, and a unit could lose its own routine to another's.
- **On a Mac a client that hung up before the first answer ended a server program.** Both example web
  servers died of that.
- **An array that was a record's 256th field, or a later one, landed in another field**, in Rea and Aether.
- `umask` in one tab of the apps changed all of them.

**Rea**

- A class with methods whose parent has none got wrong fields, or stopped with a nil pointer. Constants of
  classes and modules overwrote others of the same name. `new Shape` failed when class and module were
  both called that, and `new C(3)` gave nil when the constructor was written with the class as its result.
- A function named like a method of some class couldn't be called. `spawn a.go()` ran the free function
  `go()`. A class with a method `length()` broke the built-in `length("abc")`.
- A module's statements ran before its variables had their values. A function inside a module's function
  never had a body. A module that used a name it doesn't have ended the program with status 1 and no
  message, in Aether as well.
- A program with a function inside a method of a module's class couldn't be read back from the file that
  `--bundle` writes.
- Functions inside a method became methods of the class. Nested functions couldn't call their neighbours,
  and two blocks with a function of the same name failed at run time.
- Constants kept their value, or changed their type, without a message under `inc(K)`, `val(..., K, ...)`
  or `S[1] = 'X'`. A parameter named like a constant couldn't be assigned.
- A local that was read above its declaration printed nil. An array's size took a constant that another
  one hid, or one of the importing program.
- Global arrays with values that aren't constants, large whole numbers and `my.v` as a default value failed.
- The checker freed types that it still needed, seen with the sanitizers.

**Pascal**

- One name taken for another: a field in a `with` or a method lost to a constant, type or routine of the
  same name outside, and a variable named like a standard type or a built-in lost to that in `SizeOf`,
  `High`, `Low`, casts and calls. Another suite holds that now: it runs 271 uses of a value in each of
  80 places where the value may be (`value_places`).
- Routines inside others: a `var` or array parameter of the outer one, used whole, ended the program.
  Inside a method they knew no fields. When two routines of one name each had routines of their own, the
  second run of the program, from the cache, ended with "has no compiled body".
- Arrays: a row of an array of arrays could be another row (since July). `High`, `Length`, `for..in` and
  `array of const` failed with elements, fields and rows, and an array of `Char` was a text in few of the
  places where Pascal has it as one.
- `{$R+}` checked neither letters, Booleans and enumerations nor what `Succ` and `Pred` give, and a program
  made with `--bundle` or `--build` didn't notice the end of an enumeration at all.
- `Move` and `FillChar` refused a pointer (`p^`, `p[i]`), and a body that changed the string or set of its
  `for..in` changed the loop.
- `New` with a global pointer to an enumeration ended the program. `+x` and `'0123456789ABCDEF'[n + 1]`
  were refused.
- Units: private names could be used from outside, a unit's `{$...}` switches stayed on in the file that
  used it, a routine's own types could be used outside it, a local named like a unit's variable was that
  variable, and `unit.name` failed in half of the places where it may stand.
- Strings: constants of `string[3]`, elements of `array of string[N]` and strings made by `new` held more than
  they may, and a length given by a unit's constant or a sum was ignored.
- Numbers: a whole number beyond 64 bits became 9223372036854775807, and `$1FFFFFFFFFFFFFFFF` became -1.
  `1.5e` was 1.5. `const b: byte = 300` printed 300, and `const c: int64 = 2.5` printed 2.5.
- A character that Pascal has no use for was skipped, and a text or comment without an end didn't say
  where it began.
- `TextAttr := x` did nothing. `ClrScr` in a `Window` erased the whole screen, a new line began at the
  screen's left edge, and the terminal went on scrolling only the window's rows after the program's end.
  No test had used `Window`.
- `getfattr(x) and 16` was true or false, not a number, so that `DirectoryExists` was true for a file
  that can't be written.
- A field named like a constant read the constant, `Read` refused enumerations, `SizeOf` didn't know nine
  types, and the example `OOWebServer` no longer started.

**Every language**

- About 40 built-in routines refused a text of one letter: `'a'` in Pascal, `"ä"` in CLike and Rea. In a
  Pascal routine `s := 'ä'` left `s` empty, and `writeln('ä':4)` printed 228.
- A run-time error in a unit or an import had a line but no file, and bytecode saved to a file had no
  names of files at all. `pscald --emit-asm` lost them, and digits of real numbers.
- `long double` values lost digits on Linux wherever a constant was their first value.
- A folder that was opened as a file counted as an empty one, and `paramstr(0)` was empty in CLike and Rea.
- No automatic check compiled the graphics examples.

**exsh:** about 90 differences from bash, all in its changelog. Beside those above:

- `a[${#a[@]}]=z`, `a[i + 1]=x` and `m[$k]=...` were taken for commands that don't exist. Keys with quotes
  or backslashes were stored under another name. `unset 'a[1]'` was undone when a function returned.
- `printf '%d' 5000000000` printed 705032704. `read -u 77 x` waited for ever on Linux, and `read -t` didn't
  end while input kept coming.
- `enable -a` and `help` named commands that aren't built in and left out some that are. Nine programs had
  a wrong help text.
- Tab behind `~/` offered nothing in the apps, and behind a lone `~` it wrote `~* ` on Linux.

**Documents and tools**

- `--help` and `--version` differed or failed in half of the programs, and ten manuals left out options.
- An example in `Docs/extended_builtins.md` didn't compile, and the Tiny program in
  `Docs/standalone_vm_frontends.md` was refused by both Tiny compilers. `tools/tiny` ended with a Python
  traceback on a mistake.
- `rsync` on Linux printed "reallocarray: Success", and a plain `make` of the openrsync fork failed.
- Each run of a program in the apps lost the memory of one small table.
- In the apps the manual's links led to GitHub.

**Still open**

- Rea's `char` holds one byte and prints it by an old code page: above 127 it isn't the letter that was meant.
- A script made into one file with `exsh --bundle` finds that file in `$BASH`. When it starts
  `"$BASH" -c ...`, it starts itself, again and again. The page about bundled programs says so now.

### 2.9 Found while working on phase 5

All of these are fixed, each with a test.

**exsh**

- An exported function could send the shell into an endless loop.
- The `EXIT` trap was lost after an `exit` in a `DEBUG` trap.
- On computers `USER` was overwritten at the start.
- A command could be run from the place where it was found first, although `PATH` had changed since. This
  one came with phase 5, and the sanitizer and GitHub both caught it before it reached `main`.
- Only in the apps: output in the wrong order, `lastpipe` that stayed on or hung, no effect of `TZ`, the
  `DEBUG` trap in subshells, exported variables of the shell, and a history that wasn't written.

**Tools**: the order of `id -Gn`, the time zone in `diff`'s heads, `xxd -c 0`, `ls` with an empty sort key, and
several limits of `patch`.

The smallclue program for Linux (one file, without libraries) ended with a memory fault on Ubuntu 26.04 whenever a
user or a group wasn't in the machine's files, also for `ls -l`. It reads the files only now, so accounts from LDAP,
SSSD or systemd show as numbers. GitHub's new machines found it.

**Pascal**

- A pointer into bytes or characters lost its type after `New` or `GetMem`.
- A row of an array passed as a `var` parameter pointed at freed memory.
- Array constants lost the type of their elements when the program came from the bytecode cache.
- `not` of a whole number in a unit gave a truth value.
- A unit's nested routine passed as a parameter could crash the program after the optimiser had removed code
  before it, and numbers equal to a routine's address could change.
- `MaxInt` in an array's bounds, `Low`, `High`, `Min`, `Max` and fields named like functions had wrong types; a
  unit's variable was taken for a field of the same name; a unit's own constants had no type inside it.
- `DelLine` was missing, and `ClrScr` ignored the background colour.

**Rea**: an imported array of strings couldn't be indexed by its module's name (`P3.b[1]`).

**Apps**

- About 25 controls in Workspace had no name for VoiceOver, and `ls -l` gave links the wrong length.
- `micro` took the user's real home for its own. `~` in a file name meant that one, and an empty
  `Users/NAME/.config/micro` appeared in the app's own tree. A Mac test found it: with that folder there, a
  path it expected to be refused by `mount` led into the app's own folder. `mount` itself was right.

**What behaves differently since phase 5** (for the release notes)

- Pascal and Rea refuse a value of the wrong type when the program is compiled. In Pascal that includes a real
  for a whole-number variable and a number as a condition: `if PollKey() then` has to be `if PollKey() <> 0 then`.
- Rea refuses a function with a result and no `return`, and a `void` function that returns a value.
- Pascal: `SizeOf` of an array of `string` and of a `WideChar`, text windows that wrap and scroll in their own
  columns, and `ClrScr` in the background colour in force are as in Free Pascal now. `finalization` is a word
  inside units.
- CLike: `sizeof` is unsigned, and `#define` replaces text.

### 2.10 Found while working on phase 6

All of these are fixed, each with a test.

- Aether counted each variable of a function twice, so the limit was 128 where 256 was meant.
- In the apps, a Pascal, CLike, Rea or Aether program that a script had started went on after the script was
  killed. So did the stages of a pipeline that hadn't begun yet.
- In the apps, a stopped script that was killed could stop again as it ended, and the prompt then waited for
  it for ever. This one came with phase 6, and the suite caught it before it reached `main`. So did two more:
  a job that was killed inside `$(...)` ran on in the apps (the smoke test found it), and Pascal's compiler read
  a freed `for ... in` statement (the sanitizers did).
- In the apps a kill that came while a script was starting something was missed. A job went on to the last stage of
  its pipeline, and a script to its next command, which ran for up to two seconds more, or the script ended as if
  nothing had come. On a busy Mac that was 22 of 19,720 kills; with the fix it is none of 20,064.
- In the apps a large script took long to end: 18 seconds for one line of 200,000 words, 0.1 on a Mac or Linux.
  Every word was looked up in one list as it was freed.
- The check that nothing is shared between the app's tabs by accident looked at no file of the shell on GitHub.
  It does now.
- In the apps' terminal a program that waits for several keys with a time limit between them (`VMIN` and `VTIME`)
  could return too early on a busy machine. Linux starts the timer again for a key that has come meanwhile.
- Three tests failed for reasons outside PSCAL: one took a file that another part of the app opened for a leak, one compared the exit status of the system's `cat`, which is left to
  chance in the Rust coreutils, and the app's test gave up when a simulator that had just booted didn't answer.
- CLike's own repository had a second copy of the word list with the unknown origin.
- Faults of the tests: one expected `time` to report exactly 0.000 s, one gave a slow machine too little time to
  begin.

Still open, and small: a subshell that gets `SIGINT` alone while it is in `$(...)` ends with 130 in exsh, where
bash goes on once the substitution is done.

**What behaves differently since phase 6** (for the release notes)

- exsh: `--native` has no effect, and `--build` does what `--bundle` does.
- Apps: a killed script runs its `EXIT` trap, and one whose tab is closed gets `SIGHUP` first and up to a second
  for its traps. `SIGKILL` runs no trap, as on Linux.
- The hangman examples pick from another list of words.

## 3. Missing functionality

This section describes the state before phase 5. What is still missing:

- **exsh**: `coproc`, `compgen`, `complete`, `compopt`, `fc`, `suspend`, `set -v`, `-k` and `-t`, `enable -f` and
  `-d`, `cd -@`, and the options of `bind` other than `-p`.
- **Tools**: `bc`, `csplit`, `numfmt` and `getconf`; `patch` doesn't read context diffs or ed scripts.
- **CLike**: bit-fields, functions with `...`, looking at one type's memory as another's, and `localtime` and what
  goes with it.
- **Rea**: `interface`, `finally` and a `catch` for run-time errors. `main`'s return value is ignored (section 9).

**exsh.** 66 of 290 small scripts differed from bash 5.2, and 50 did after phase 1. After phase 4
it is 28 of the 247 that I kept, nearly all for something in this list. The manual has it
in full, under "What bash has and exsh doesn't", and a script for each line of it runs in CI.

- Accepted but without effect: `declare -n`, `export -f`, `shopt -s globstar`, `lastpipe`, `CDPATH`,
  `BASH_ENV`, `PROMPT_COMMAND` and the variables for the history.
- End the script or fail to parse: `select`, `coproc`, `${x@E}`, `${x@P}`,
  `${a@A}`, `${s~}`.
- Missing: `printf '%(...)T'`, `compgen`, `complete`, `fc`, the options of `dirs`, `pushd` and `popd`,
  and the variables `BASH_COMMAND`, `BASH_SUBSHELL`, `SHLVL`, `SRANDOM` and `DIRSTACK`.

**Built-in tools.** Most of 42 groups match GNU exactly. Missing: `mktemp`,
`truncate`, `join`, `xxd`, `hexdump`, `strings`, `shuf`, `column`, `nice`, `sync`,
`sha512sum`, `cksum`, `expand`, `unexpand`, `csplit`, `tsort`, `factor`, `numfmt`,
`nproc`, `getconf`, `groups`, `arch`, `uuidgen`, `bc`. `patch` lacks `-R` and
`--dry-run`, and `paste -sd' '` isn't understood.

**CLike.** Of 68 small C programs, 49 differed. After phase 1, 34 are refused, each
with a message that says why, and one differs only in the address that
`%p` prints. Missing: `enum`, `typedef`, `union`, `static`, `goto`, `short`,
`unsigned` (there are `uint8` to `uint64`), `#define` with a value, `{...}`
initializers, the comma operator, pointers to pointers, C's function pointer types,
and most of C's library, such as `strcpy`, `strncmp`, `strchr`, `strstr`, `sprintf`,
`malloc`, `atof`, `time` and `FILE`.

**Rea.** Missing: `<<=`, `&=`, `~`, `for (x : list)`, `static` methods,
`interface` and `enum`. `main`'s return value is ignored. Field access on a call result
(`a.f().x`) and `case 1: case 2:` came with phase 4.

**Pascal and Aether.** No important gaps found within their stated scope, but for Pascal's
`initialization` sections and what section 2.8 lists at its end. Objects in Aether and Rea are
never freed unless the program calls `dispose`, which both manuals say now.

**Limits.** Since phase 2 a program may have any number of global variables and
constants (5,000 tried; the limits were 256 and 128), and since phase 6 a routine 32,768
locals (it was 255, or 128 when each was declared with its value). What is left: 256 MB for a
static array, 65,536 different words in a shell script, 256 structs or classes inside or above
one another, and a depth of nesting that depends on the stack. Each has a message.

## 4. Documentation

**All of this is corrected** since phase 4, and the commands' `--help` with it. CI checks from now on
that the paths, links, commands and examples in the pages are right (`Tests/docs/run.py`, 523 pages),
that the commits they name exist, in all repositories (`Tests/docs/commits.py`), and that each program's
`--help`, `--version` and manual agree (`Tests/cli_options/run.py`). Finished plans and old notes are in
`Docs/archive`. The list below is as it was on 26 December.

**Says something that isn't so**

- The CLike manual promises hexadecimal literals, `#import`, and `++`/`--` as
  postfix operators. It describes `for`, `switch` and `continue` without B5.
- The exsh manual says "all of `${...}`" works, which isn't so, and its list of
  differences from bash leaves out most of those in section 3.
- The README and the exsh README offer `--native` for scripts without the `set -e`
  problem (B4).
- README, "Repository layout": `third-party/SDL` isn't a submodule (SDL2 is
  vendored), `third-party/nextvi` isn't there (it is under `src/smallclue`), and
  SmallCLUE's third-party folder does hold submodules.
- README, "Extending built-ins": `src/ext_builtins` is now
  `components/pscal-core/src/ext_builtins`. The SDL examples call
  `./run_all_tests`; it is `./Tests/run_all_tests`.
- `Docs/simple_web_server.md` gives the wrong default root.
- SmallCLUE's README says `rsync -c` can hang. It works between two of our own.

**Leaves something out**

- `--deny io` alone doesn't stop a program from running commands; that takes `proc`
  or `all`. In exsh, `--deny io` refuses nearly everything, even `echo`.
- Rea's manuals don't mention `try` or `match`, which the compiler accepts.

**Stale**

- `AGENTS.md` still puts the front ends under `src/`. `Docs/ios_build.md` and
  `ios/README.md` name `ios/PscalApp.xcodeproj` (now `ios/PSCAL.xcodeproj`).
- Old paths in the VM manual chapters 3 and 4, `ipados_scope.md`,
  `standalone_vm_frontends.md`, `extended_builtins.md`, `vproc_pty_overview.md` and
  `exsh_overview.md`. Seven relative links are broken: two in
  `standalone_vm_frontends.md`, one in `extended_builtins.md`, two in
  `pscal_vm_builtins.md` and two in `aether_guided_benchmark.md`.
- `ROADMAP_iPadOS.md` (2024) and `ios/IOS_AUDIT_STATUS.md` (January 2026) read as
  current but are history. The root `TODO` is mostly finished items.

**Help text.** `--help` leaves out `--deny`, `--fx-record` and `--fx-replay` in
`pascal`, `clike`, `exsh` and `pscalvm`, and `--ext` in every program. `--version`
fails in `pascal` and `clike`, and `pscalvm` and `pscald` treat it as a file name.

## 5. Tests, CI and build

**Since phases 3 and 4.** The findings below it are those of 26 December.

- **`ctest` runs every suite**: 45 on Linux and 51 on a Mac, where there were 15. Each has a home
  folder of its own, so they run side by side.
- **Every push to the umbrella runs**: all suites; the suites of the five languages once more with
  every program translated to C; the unit tests of the apps' process layer; the app-flavoured suite
  (261 steps); micro's tests as the app has it; and a Release build of the iOS app with its smoke
  test in a simulator (1,386 checks). The app jobs start when anything has changed that an app is
  made of.
- **Every night**, if `main` has moved: all suites and the saved fuzz inputs with AddressSanitizer
  and UndefinedBehaviorSanitizer; the graphics build with the suites of Pascal and CLike on it and
  every example compiled; and
  the app-flavoured suite with its threads held up now and then, as on a busy machine. Run by hand,
  that one had already found the worst faults in the apps.
- **pscal-core, exsh, pascal, clike and rea have a CI of their own.** Each is built from its own
  repository alone and runs its suite, exsh on a Mac too. pscal-core has no tests of its own, so
  each language's suite runs on it. A change that needs two repositories can be tried on branches
  of the same name.
- **Each new job was shown to find a fault**: these were put in on purpose, on branches, and each
  failed the tests that should see it. A wrong comparison in the translator failed the translated
  runs, one byte read too far the sanitizers, a wrong exit status of `halt` the app-flavoured suite, a
  wrong parent process both app jobs, a script without its execute bit the check, and wrong loops,
  operators and calls the components' own CI. Lines that don't compile in one variant only failed
  that variant of pscal-core. An old race, put back, failed the run with held threads while a plain
  one passed. The graphics job had found real faults by then.
- Actions are pinned by commit. The bot that would move them forward (Dependabot) isn't set up.
- **ThreadSanitizer isn't in CI.** It needs a change to the sources to run at all, and what it
  reports on the test programs is the variables that they share on purpose.
- Built with GCC 13 or 14, the sanitized shell can hang in a subshell now and then: that compiler's
  AddressSanitizer takes a lock before a fork and never gives it back. The nightly job has GCC 15.
- **GitHub is short of Macs.** A job that finds none in 15 minutes is cancelled, and almost half of them
  were. On `main` such jobs are now started again by themselves, up to four times.
- After a change to how programs start, end or take signals, the run with held threads is worth
  having by hand (`IOS_HOST_TEST_HELD=1`).
- micro's own repository, a fork, has never run a job: GitHub leaves a fork's workflows off until its
  owner turns them on in the "Actions" tab.
- About 56 MB of build products were still tracked (removed in phase 6).

**As it was on 26 December.**

- **Results on this commit.** `ctest` passes in full. In the shell suite one case
  timed out in the reference bash, not in exsh. In the app-flavoured suite 195 of
  196 steps pass. The other, tilde expansion, probably failed because of how I set
  `$HOME`, and needs a rerun.
- **No test covers** `while !`, 254 words, `$(<file)`, `continue` in `for`, `throw`,
  nested CLike imports or `--native` for any language, and none checks that every
  builtin is in the `--deny` table. That is why section 2.1 went unseen. Phase 1
  added tests for all of these, `--native` for exsh only.
- **No sanitizer job.** Three Aether fixtures failed under one. They pass since phase 1.
  By hand, everything is clean since phase 2: all suites, the saved fuzz inputs and the
  app-flavoured shell under AddressSanitizer, and 1.4 million new fuzz inputs. ThreadSanitizer
  reports only the test programs' own shared variables and one harmless look at an open
  file's kind.
- **New with phase 2, and in CI:** `Tests/robustness` (841 programs that are wrong,
  enormous or unlucky), keys typed at a prompt and at programs that are at work, and the
  about 240 unit tests of the apps' process and terminal layer. Those had been failing unseen
  for weeks.
- **The app-flavoured suite ran only by hand** (231 steps, all passing). It is the only test of
  most of what section 2.5 lists for the apps.
- **The iOS job builds the app and runs those unit tests, no more.** The simulator smoke
  test (`ios/Tools/app_smoke_test.py`) never runs in CI. A push that changes only `exsh`,
  `aether`, `pascal`, `clike` or `rea` doesn't trigger the job, though all five are
  compiled into the app.
- **Fixed:** the Mac app's scripted tests used the real clipboard, though their comments
  said otherwise, so each full run replaced what the user of that Mac had copied. A test
  run has a clipboard of its own now (`2e5dc7d75`).
- **Five components have no CI of their own** (`pscal-core`, `exsh`, `pascal`,
  `clike`, `rea`), so a mistake shows only when the umbrella's pin moves. Aether and
  SmallCLUE have one.
- 12 of the last 40 CI runs failed, all in one step, "Work the Mac app". The latest
  runs are green.
- Both Apple jobs need a free Mac at GitHub. On 26 December it had none for hours, so
  runs went red with nothing wrong in the code.
- `Tests/run_vm2_phase4_tests.sh` no longer compiles, and nothing runs it. Eight
  other test scripts aren't marked executable.
- Third-party Actions are pinned by tag, not by commit.
- **Removed** in phase 6: about 56 MB of build products were tracked, `.clang-module-cache/` (94 files),
  `ios/Tools/pscal_tool_runner.deflate` and `ios/Tools/micro.deflate`, both unused. Also `.tmp_tests/`,
  `build.app`, `extract-dryrun/` and Xcode user files. `rea-obj` was a plan, now in `Docs/archive`. The history
  still has them, so a full clone is no smaller.

## 6. Apps

The app code is careful: safe file saving, read-only files respected, a browser
limited to local pages, privacy manifest present. Besides B3, B9, B14, B19 and B20:

- No text is localized. (The Mac-only windows had no accessibility labels: **Fixed**.)
- **Fixed.** The folder picker's wait and `runOnMainBlocking` had no timeout.
- Still open in the App Store plan: screenshots, validating a 1.35 archive, and the
  restricted fallback build.
- Known and not rechecked: keys typed while `vi` or `micro` is opening are lost.
- Not checked on an iPad with a keyboard: the first keys typed right after a new tab is
  opened. On the Mac they went astray until phase 2.
- **Removed** in phase 6: `SshTerminalView.swift` and `SshRuntimeSession.swift` (800 lines) were built into
  both apps, and nothing used them.

## 7. Security and licences

Good overall. The example web server stopped all 20 attempts to reach files by
`../`. Temporary files and caches are private to the user. No secrets are tracked,
and the public hygiene check is clean. OpenSSL, OpenSSH, curl, libgit2 and SDL2 are
recent, and each vendored library has its licence file.

Everything to act on is done: B8, B20 and the Actions pinned by tag earlier, and in phase 6 yyjson (0.9.0 to
0.13.0, with the same answers on 300,000 random texts) and `etc/words`. Nobody could say where that list came
from, so `tools/make_word_list.py` makes a new one from the words of our own documentation that are also in
Webster's dictionary of 1934, whose copyright has lapsed. It has 2,747 words where there were 3,135.

## 8. Remediation plan

Size: **S** is one place plus a test, **M** is several places in one component,
**L** needs a design first. Every fix comes with a test that fails without it.

### Phase 1: wrong results and lost data (done)

Every row meets its "Done when".

| Group | Work | Size | Done when |
|---|---|---|---|
| exsh | B1: leave the fast path for `!` and for user functions | S | every condition form, with and without `!`, matches bash in `while`, `until` and `if` |
| exsh | B2: pass long word lists whole; until then refuse them at compile time | M | 254, 300 and 5,000 words match bash in all seven places |
| pscal-core | B4: native code applies the pending exit after each shell call; until then, run scripts with `set -e` or an `ERR` trap in the VM | M | the 33 cases match bash with `--native` and `--build` |
| pscal-core | B6: `$(<file)` | S | matches bash, also for a missing file |
| pscal-core | B8: add the file routines to the table, and a test that fails for any unlisted builtin | S | no file appears or changes under `--deny io` |
| pscal-core | B9: ask only the real tool table | S | `command -v` finds every tool that runs |
| CLike | B5, B10, `#import` | M | the 68-program set has no wrong answers and no crashes, only clear "not supported" errors |
| Rea | B7: make `throw` a compile error now, build it properly later | S | no program with `throw` runs wrongly |
| App | B3: replace only files the user hasn't changed, and keep the rest | M | an edited example and a new file survive an update |

### Phase 2: crashes, hangs and races (done)

Every row meets its "Done when". Section 2.5 has what else came up.

| Work | Size | Done when |
|---|---|---|
| B11: one nesting limit with a clear error in all five compilers | M | 100,000 levels give an error, also on the app's smaller stacks |
| B12: detect inheritance circles; bound the other three loops | S | each reproducer ends in under a second |
| B13: fix the memory errors | M | suites and saved fuzz inputs are clean under sanitizers |
| B14 to B17: true thread-local state, and a lock on the socket list | M | the race tests give 0 wrong results |
| B18: decide the exit status, then make the languages agree | S | documented and tested |
| B19: move one declaration | S | app-flavoured suite clean under AddressSanitizer |
| B20: open `http`, `https` and `mailto`; ask before anything else | S | tried in both apps |
| `pscaljson2bc`'s crash and hang, and a folder given as a program (section 2.3) | S | each gives a clear error |

### Phase 3: tests and CI (done)

Section 5 has what runs where, and section 2.6 what it brought up.

| Work | Size | Done when |
|---|---|---|
| Each language's suite with `--native` too | M | all five pass with every program translated, and a program that ran in the VM after all fails the run |
| A sanitizer job with the saved fuzz inputs | M | nightly, over all suites |
| The app-flavoured suite and the smoke test in CI, and all components start the app jobs | M | both pass on GitHub's Macs |
| A small CI for each of the five components | M | each builds alone and passes its suite |
| `run_vm2_phase4_tests.sh`, the execute bits, Actions pinned by commit | S | repaired; a check in CI finds a script without its bit |

### Phase 4: documentation and small bugs (done)

Section 2.8 has what else came up.

1. Correct the wrong statements in section 4, each in the same change as the code
   it describes, and add what is left out, `dispose` included. (S)
2. Rewrite the exsh list of differences from the 290-script comparison. (S)
3. Bring the README layout section, `AGENTS.md` and the iOS build pages up to date;
   move the old roadmaps to `Docs/archive`. (S)
4. Make `--help` and `--version` work the same in every program. (S)
5. Run Aether's document reference checker on every repository in CI. (S)
6. **Rea's parser: refuse malformed programs** (section 2.5). (M)
7. The rest of section 2.3: the README's `make` example, the missing-unit message,
   Pascal's crash dump, Aether's `List[]` hint and the example web server. (S)

### Phase 5: missing functionality, most useful first (done)

All six items are done. Section 2.9 has what else came up, and section 3 begins with what is still missing.

1. exsh: `declare -n`, `${x@...}`, `select`, `globstar`, `printf %()T`, `export -f`, the missing
   variables and those that have no effect, the options of `dirs`, `pushd` and `popd`, `$!` for a process
   substitution, and arrays that don't get slow as they fill. (L)
2. Tools: `mktemp`, `truncate`, `xxd`, `strings`, `join`, `shuf`, `column`,
   `sha512sum`, `patch -R` and `--dry-run`. (M)
3. Pascal: `initialization` sections, `ReadStr`, `WideChar` in files and records with variants, dynamic
   arrays (`[1, 2, 3]`, `Insert`, `Delete`, `Concat`, `+`), `Default(T)`, rows of larger arrays as
   arguments, `FillByte` and its relatives, memory from `GetMem` for a `PChar`, and what text windows still
   lack. (M)
4. CLike: `enum`, `#define`, `typedef`, string functions. (L)
5. Rea: working exceptions, `static`, the missing operators, and the checks of types that are missing
   (section 2.8). (L)
6. Apps: accessibility labels in the Mac windows, a timeout on the two waits, symbolic links with an
   absolute target on iOS, and a command `bash`. (M)

### Phase 6: cleanup and speed (done)

All five items are done. Section 2.10 has what else came up.

1. Stop tracking the 56 MB of build products and the leftovers, and remove the unused
   ssh view. (S)
2. Compile time on large programs, and the 256-entry limits. (L)
3. Skip native compilation for shell scripts, where it gains nothing. (S)
4. exsh's memory growth in long loops. In the apps a killed script's thread is cut off, which keeps its
   memory and skips its `EXIT` trap (sections 2.5 and 2.6). A script that ends by itself would cure
   both. (M)
5. Update yyjson, and settle where `etc/words` came from. (S)

## 9. Decisions for the owner

1. **CLike `switch`:** done in phase 1, with C's fall-through. The next release notes
   must say so; section 2.7 lists everything they should name.
2. **Rea exceptions:** done in phase 5. `try`, `catch` and `throw` work, built on Pascal's
   exceptions.
3. **An error in a spawned thread:** done in phase 2 as recommended, with one difference.
   CLike and Rea end with status 1, as Aether does. Pascal ends with the error's own number,
   200 for a division by zero, because that is what the same error gives in the main program.
   A program that sets its own status with `halt(n)` or `exit(n)` keeps it. Say so if you
   prefer 1 in Pascal too.
4. **Tracked build products:** done in phase 6, from the tip only. Rewriting history would break every
   clone.
5. **Free Pascal:** may it be installed on a test machine for a side-by-side check?
6. **Aether's real constants:** should `const X: Real = 3` print `3.0`, as `let` does?
   Recommended. It changes what a program prints, so it needs a version of its own.
7. **Rea's `main`:** should the number it returns be the program's exit status, as in CLike
   and Aether? It is ignored today, and the manual now says so.

## 10. What was not covered

- **Pascal against Free Pascal.** No machine I could reach has it. `Lo`, `Hi` and
  `Swap` on a literal such as `$1234` need that comparison.
- **The apps on a device.** Phases 2 and 3 were tried in the Mac app, in the iPad simulator and in
  the app's shell on a host build, not on an iPad or iPhone. Phases 4 to 6 were tried in the simulator and on the
  host build, phase 5 also in the Mac app.
- **System shell scripts.** The session's permission check blocked a syntax check of
  the scripts under system folders.
- **`rsync -c` over a real connection.** Phase 4 tried it with a stand-in for ssh, between two of our own.
  With a GNU rsync at the other end it is known not to work (section 2.6).
- **Speed** against other languages wasn't measured again. Against the build before phase 2,
  programs take the same time on Linux within 3 percent, and a shell command 0 to 4 percent
  longer. In the apps' shell they are several times faster (section 2.5).
- **ThreadSanitizer.** It gave 65 kinds of report on Linux. All were followed up in phase 2.
  It has not run on the app's shell.
- **Static analysis.** Of 335 warnings I read the use-after-free, stack-address and
  leak reports. One led to a real bug (nested imports in B10). The null-pointer,
  allocation-size and out-of-bounds groups were not read one by one.
