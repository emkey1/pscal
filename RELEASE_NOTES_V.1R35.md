# PSCAL V.1R35 Release Notes

Base: `V.1R34`

Status: released 2026-12-18 as tag `V.1R35` (umbrella `40261fac3`, validated at `a875a2031`); build 35 uploaded to TestFlight.

## Highlights
- **Aether 1.21**, the first Aether release after 1.2, bundled at its release commit. It adds `system_info`, a bug-hunting campaign's fixes and many clearer coded messages. See "Aether 1.21" below.
- **Programs translated to C.** `--native` runs a program translated to C. `--build` writes one executable that carries the translated program. Both work in every frontend: Pascal, CLike, Rea, Aether, exsh and `pscalvm`. Most of the 12 benchmark programs run faster than in the VM, some by about twice.
- **A faster VM, on by default.** Common instruction sequences are fused when a program loads, loops and element access take fast paths, and small records come from a per-thread free list. Measured gains include loops 1.4-1.5x, matrix 2x, sieve 1.65x and Pascal n-body 1.9x. `-O0` turns all of it off.
- **One-file executables.** `--bundle [-o OUT]` writes a program, with the files it uses, as one executable, in every frontend and in exsh.
- **SystemInfo**, in every language: the machine's CPUs (counts, kinds and speeds), memory, NUMA nodes and GPUs. A program can size its work to the machine. Each frontend has an example.
- **Pascal runs Free Pascal programs.** It now runs almost every non-OOP Free Pascal program the same way: units, I/O, strings, records, pointers, sets, exceptions and Free Pascal's own output formats. Every item build 34 listed as planned is in.
- **OpenSSL 4.1.1 and curl 8.24.0** replace OpenSSL 3.6, whose support has ended, and curl 8.17.0.

## New in every language
- `SystemInfo` (Aether `system_info`) reports the machine as `key=value` lines: `os`, `arch`, `cpu.logical`, `cpu.physical`, the performance and efficiency cores and their speeds, `memory.total.mb` and `memory.available.mb` (read at each call), `numa.*` nodes, and each GPU's name, cores and memory (`gpu.N.*`). Given a key, it returns that one value.
  - Examples: `examples/base/SystemInfoDemo` (Pascal, CLike), `examples/base/system_info` (Rea, Aether) and `examples/exsh/system_info`. Each prints the machine, then a plan for how many workers to run.
- `--deny sys` refuses `SystemInfo`, so a sandboxed run can't read the hardware. Aether's benchmark tools deny it by default.
- A `--deny` refusal prints one line in every frontend. Pascal used to follow it with its crash context and a stack dump.
- `--native` runs the program translated to C, compiled on first use and cached. `--build` writes an executable that carries the translated program. The compiler needs only a C compiler on the machine. An installed copy finds its headers in `<prefix>/lib/pscal-native`.
- `--bundle [-o OUT]` writes a program and its units or modules as one executable. A bundled program's run-time errors name the source's `file:line:`, as a run from source does.
- `-O0` turns off compiler and VM optimizations, and implies `--no-cache`.
- `-v` names the pscal-core commit too (`<frontend>-core<commit>`), because the VM and the bytecode compiler are part of every frontend.
- Cached runs, bytecode files and bundles run as fast as a fresh compile. Each builtin used to be looked up by name on every call, which made spectral-norm 46% slower from the cache.
- Enumeration values print as declared (`cGreen`, not `cgreen`).
- A string literal holding a NUL keeps its full length.
- A worker thread's run-time error no longer takes down an SDL program's window on macOS.
- A printable key in an SDL program is delivered once, and none is left behind for the next program.
- `PollKeyAny` works in every build.

## Aether 1.21
`aether --version` prints `Aether Compiler Version: 2026-12-17-3 (1.21)`. The full list is in Aether's [CHANGELOG](https://github.com/emkey1/aether/blob/1.21/CHANGELOG.md) and its [1.21 release](https://github.com/emkey1/aether/releases/tag/1.21).
- New builtins: `system_info`, JSON output, MStream bytes, checked writes, `search` and `unique`. Maps can have Int keys.
- `--check-cost` reports what a program's `par` loops would cost, with the machine's core count.
- **Thirteen forms that compiled under 1.2 are now compile errors** (decisions D127 to D138 and D149), because each was silently wrong. Examples: `0x` with no digits, `ret value;` in a `-> Void` function, `n += "a"` on an Int, a Bool used as an index, a record compared with a scalar, and the same map key written two ways. A program that contains one no longer compiles. Aether's release lists all thirteen.
- Nine behaviours now give the output their decision states (D139 to D148). Examples: `mkdir` on a path that is a regular file returns `EEXIST`, stdin keeps a lone `\r`, a constant `-0.0` keeps its sign, an empty TOON path segment names the empty key, and a map literal of 128 or more entries is built correctly.
- Over a hundred language versions of clearer messages. A run-time stop carries a code and a hint, a message names the file and line of the module it came from, and a name not in scope is reported once per line.

## Pascal
Pascal set out to run any non-OOP Free Pascal program unchanged. Rounds of generated programs ran under both Free Pascal and PSCAL, and every difference that turned up was fixed.
- Build 34's planned items are all in: default parameter values, `for x in` over arrays, sets and strings, `AnsiString`, `Pred`, the SysUtils conversions, and value typecasts such as `Integer('A')` and `Char(65)`.
- **Types and layout:**
  - `LongInt` is 32-bit and `Single` is single precision.
  - Added: `ShortString` (with `s[0]`), `Currency`, `PChar` and the `Str*` routines, typed pointers over bytes (`PWord(@b[k])^`), and `absolute` variables.
  - Records, variant records, bitpacked records and arrays are laid out as Free Pascal lays them out, and `SizeOf` agrees.
  - Typed files of records and strings, and untyped `BlockRead`/`BlockWrite`, use Free Pascal's byte layout.
- **Language:**
  - New: units with variables and initialisation blocks, `{$I}` includes, conditional compilation (`{$IFDEF}`, `{$IF}`), typed constants of every shape, `array of const`, untyped `var`/`const`/`out` parameters, `with` on pointer targets, type helpers, and `%binary` and `&octal` literals.
  - `for` loops evaluate their bounds once, as in Free Pascal.
  - `shl` and `shr` have Free Pascal's widths.
  - Integer overflow wraps unless `{$Q+}` is set.
- **Checks and errors:**
  - `{$R+}`, `{$Q+}` and `{$I+}` raise `ERangeError`, `EIntOverflow` and I/O errors.
  - Division by zero and a bad index can be caught with `try..except`.
  - Real division by zero raises `EZeroDivide`.
  - An uncaught `raise` ends the program with Free Pascal's exit status.
- **Output and input:**
  - Real numbers print as Free Pascal prints them.
  - `FloatToStrF`, `FormatFloat` and `Format` (`%e %f %g %n %m`, `%n:` indexes, `*` widths) work as in Free Pascal.
  - Reading past the end of a text file gives Free Pascal's values.
  - A write to a terminal appears when it is made.
  - Binary data on a piped stdout comes through as raw bytes.
- **Library:**
  - SysUtils, StrUtils, DateUtils, Types, Math, Dos, Strings, TypInfo (`GetEnumName`, `GetEnumValue`), md5, and Classes' `TStringList`.
  - `RandSeed`, `Random` and `Randomize` give Free Pascal 3.2.2's sequence.
  - Also: `BeginThread`, the `Interlocked*` routines, bit routines, `CompareText`/`CompareStr`, `SysErrorMessage`, `LineEnding`, `GetTickCount64` and `WriteStr`.
- **Closures and threads:** locals that an escaping closure captures live in a cell from the start, so a closure spawned on a thread is safe. A closure that writes through a captured `var` parameter writes to the caller's variable.
- `class`, `object`, generics, properties, operator overloading and routine overloading are still deliberately left out. They are refused with the reason, not with a parse error.

## CLike and Rea
- Both have the shared Free Pascal routines.
- CLike adds `strcmp`, `strcasecmp` and `strerror`. A program's own C names win over builtins, and `v[p->k]` and `v[s.k]` are accepted as indexes.
- Rea's `writeln("[", x, "]")` prints `[x]`, and `[]` for an empty `x`. It printed `[ x]` and `[ ]`: Rea adds a space between write arguments but now not after an opening bracket.
- Rea's `--help` lists `--version`, `--deny`, `--fx-record` and `--fx-replay`.

## exsh 2.1.0
- `exsh --bundle SCRIPT [-o OUT]` writes a script, with the scripts it sources, as one executable.
- `exsh --native` and `--build` translate a script to C, as the other frontends do.
- `builtin SystemInfo` prints the machine as `key=value` lines. `builtin SystemInfo KEY` prints one value.
- The prompt redraws only what changed. It used to redraw the prompt and the whole line on every key, which made typing lag in the iOS app.
- A typed line is no longer ended by an interrupt that arrived while the shell sat at its prompt.
- **`exsh --deny proc` means "builtins only".** The shell's own commands, functions, control flow and `$(...)` run. Starting a program ends with status 126 and `NAME: running a program is denied by --deny proc in this run`. It used to refuse every command, `echo` and `if` included.
- `builtin NAME` now honours `--deny`. Before, `exsh --deny net -c 'builtin DnsLookup host'` ran the lookup.
- A shell function can wait for threads the script started, so `examples/exsh/sierpinski_threads` works. Any key, Enter included, ends both Sierpinski examples.
- On iOS, a `#!` line naming `aether` runs the file with aether.

## New in the iOS app
- File Manager runs a program in a window of its own, with no shell prompt. Example programs have their execute bit again, so File Manager can run them.
- `w`, `last` and `finger`. `last` tells a crash from a shutdown.
- `ip` and `ifconfig` are in every build.
- `curl --cacert` and `wget --ca-certificate`.
- `sudo -p PROMPT`, with sudo's `%` escapes, and `sudo -S`.

## Fixed in the iOS app
- HTTPS responses compressed with gzip work. Every gzip response used to fail: `curl -I https://example.com` exited 61, and Aether's `http_request` returned -1. libgit2's bundled zlib had been built without gzip and served libcurl too. libgit2 now uses the system's zlib.
- `2>&1` in a pipeline no longer loses output.
- The terminal is told its true size.
- Location runs only while something reads `/dev/location`.
- `/proc` counts time from when PSCAL's system came up, not from the device's boot.
- `/proc/<pid>/stat` has each task's own terminal, groups, CPU time and start time, so `w` shows real JCPU, PCPU and WHAT.
- A thread's CPU time is counted once, for the task running on it.
- `/proc/<pid>/loginuid` is the login's uid.
- OpenSSH's `BatchMode` and authentication options are the user's to set, as on Linux.
- A command whose memory allocation fails ends with `out of memory` instead of crashing. This covers `awk`, `tar`, `du`, `env`, `split`, `od`, `gzip`, `nslookup` and every other command.
- `passwd` wipes the new password from memory when it cannot hash it.
- `od` is faster.
- `md`'s header and highlighted row span the terminal's width.
- `sh`'s `set -e` acts only on an AND-OR list whose last command failed, as POSIX says.
- A read of a shared variable while threads run takes a real copy. A by-value read of a static array could crash the app.

## Third-party updates
- OpenSSL 4.1.1, was 3.6.0. OpenSSL 3.6's support ended on 2026-11-01.
- libcurl 8.24.0, was 8.17.0.
- libgit2 2.0.0-rc.1 plus upstream fixes to 2026-12-07, was a January snapshot.
- SDL2_image 2.8.12 (was 2.8.8) and SDL2_mixer 2.8.2 (was 2.8.0).
- micro, merged with upstream as of 2026-12-09.
- openrsync, with two NULL guards from upstream.
- OpenSSH is 10.6p2, the latest portable release.

## Validation
Run on umbrella `a875a2031`, on macOS with the iOS simulators:
- Host builds and suites: exsh, Pascal, CLike, Rea, Aether, pscalvm, pscalasm, json2bc, the tiny compiler, scope tests, all suites, iOS vproc and iOS host tests, the iOS statics check and the interactive terminal tests (iOS-flavoured and plain) all pass. exsh's bash 3.2 comparison shows only its 4 known differences.
- iOS app: an upgrade from build 34 with its files kept, install from the UI, the dangerous-command checks, key handling, tabs, the `/proc` and terminal probes, and typing.
- App smoke test, 1,360 tests a pass: 30 passes on an iPad with iOS 26, 10 on an iPhone with iOS 26 and 10 on an iPad with iOS 27. Every pass passed every test, with no crash reports.
- CI passed on the same commit.

## Known Issues
- An SDL program makes iOS itself log `Unbalanced calls to begin/end appearance transitions` into the tab it was started from. This is UIKit noise only.
- `scp`'s password prompt against a real server is untested.
- **HTTPS certificate pins are not enforced.** The HTTP request calls ignore `pin_sha256`: a request with a wrong pin still succeeds. Plain `HttpRequest` also ignores the TLS version and cipher settings, setting a maximum TLS version cancels the minimum in the other calls, `HttpRequestAsyncToFile` drops the proxy login and `resolve_add`, and turning `alpn` off has no effect. Don't rely on pinning in this build. Fixed on `main` after V.1R35 (pscal-core `338147af`); the next build has the fix.
