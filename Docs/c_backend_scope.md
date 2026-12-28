# Translating PSCAL bytecode to C: scope

Status: shipped. `--native` and `--build` came out in V.1R35 (2026-12-18) in
every front end, with `--native` in `pscalvm` too; how to use them is in the
README's "Speed" and "One-file executables" sections. Levels 1 and 2 are
done and level 3 has had five landings; what is left is listed at the end
of the last one. This page began as the proposal of 2026-12-13 and keeps
the record of each step. The "Plan and effort" table and the "Decisions for
the owner" at the end are the original proposal's.

## Why

The fpc comparison suite (`Tests/vm_bench/fpc`) puts the PSCAL VM at a
geometric mean of 64x Free Pascal's time (4.5x for strings, 366x for
mandelbrot). Profiles show the cost is per bytecode, not per stall: about
160 machine instructions for each bytecode, at an IPC near 5, with almost no
mispredicted branches. Load-time fusion (43 fused instructions) has taken
the cheap wins. Each further fused form now gains a few percent on one or
two programs. A large step needs the dispatch, the operand decoding and
the trips through the value stack gone, which means compiling to native
code. C is the portable way to get there.

## What exists to build on

- **One bytecode for every language.** Pascal, CLike, Rea and Aether all
  compile through `pscal-core/src/compiler/compiler.c`, and exsh's code
  generator emits the same instruction set. A translator from bytecode
  covers all of them at once. A translator from one front end's syntax tree
  covers one.
- **The runtime is already a library.** `pscal_core_static` holds the VM,
  the value model, the builtins (`VmBuiltinFn`: `Value f(VM*, int, Value*)`)
  and the extension API. Generated code links against it unchanged.
- **The verifier knows the stack depth at every instruction**
  (`bytecode_verify.c` rejects a join where two paths disagree). So each
  stack slot can become a C local, and the C compiler can keep it in a
  register.
- **Code addresses are few and visible.** CALL, CALL_INDIRECT,
  THREAD_CREATE and closures name byte offsets into the chunk. A table from
  offset to C function covers them.
- **Exceptions are explicit.** `vmPascalTryEnter`/`vmPascalUnwindToTry`
  record and restore a resume point; no setjmp. Generated code can do the
  same with a status check after each call that can raise.
- **The test suites are the oracle.** About 430 Pascal fixtures and 800
  expected outputs across CLike, Rea and Aether, plus the 12-program fpc
  suite. Every one can run through the C path and must print the same.

## Three levels, in order

### Level 1: one C function per routine, using the VM's own handlers

Each routine's bytecode becomes a C function that works on the VM's frame
and value stack. Each instruction becomes a call to, or an inlined copy of,
the code its VM handler runs today. Jumps become `goto`s to labels, so there
is no dispatch and no operand decoding. Calls between translated routines
are direct C calls. A routine that uses an instruction the translator
doesn't handle yet stays in the VM, and calls cross between the two.

The work that matters here is moving the handler bodies out of the
19,000-line `interpretBytecode` switch into `static inline` functions in a
shared header (`vm_ops.h`). Then the VM and the generated code run the same
source and cannot drift apart. That refactor also helps the VM by itself.

Expected gain: 1.5x to 2.5x. The spike (below) gives the real number.

### Level 2: the operand stack in C locals

At each instruction the stack depth is fixed, so stack slot *n* becomes a
local `Value sN`. Pushes and pops become assignments, and the C optimiser
removes most of them. The type checks on constant operands fold away:
`i := i + 1` compiles to a tag test and an add.

Expected gain: another 1.5x or so over level 1.

### Level 3: typed code where the types are known

Pascal and CLike are statically typed, and the syntax tree carries those
types (`annotateTypes`). Where a local is an Integer or a Double and its
address is never taken, it becomes a C `int64_t` or `double`. A record whose
layout is fixed becomes a C struct, and its fields are reached by offset.
This is where the code approaches fpc: within a small multiple for numeric
loops. It needs the types carried from the syntax tree into the bytecode
(or a side table), and it is the largest part of the project.

## Phase 0 results (2026-12-13)

The spike is on pscal-core's `c-translation-spike` branch
(`src/vm/vm_native_spike.inc`, `tools/native_spike/`). It is level 1
with a shortcut: the whole program becomes one C function with a label per
instruction. Hot instructions are C with their operands as constants. The
VM's fused forms are called where the VM would fuse. Calls and returns use
the VM's own code (CALL_USER_PROC's body moved into a shared function).
Any other instruction runs as a single VM instruction, and control goes on
wherever the VM left the instruction pointer. Builtins, exceptions and rare
instructions are therefore exact from the first day, and every fast path is
an addition.

Same binary on the x86 build host, identical output in every case:

| Program | VM | Translated | Speed-up |
|---------|----|------------|----------|
| 06_fannkuch (default size) | 136.9 s | 84.4 s | 1.62x |
| 03_recursion (default size) | 46.4 s | 28.5 s | 1.63x |
| 10_spectral (N=400) | 1.54 s | 1.69 s | 0.91x |

What the numbers say:

- Level 1 gives about 1.6x where the hot instructions have fast paths, the
  low end of the estimate. It is not the 3-4x that removing dispatch
  alone might suggest: most of the remaining time is in the value model
  (tagged values on a memory stack, copies, type tests, element pointer
  objects), which level 1 keeps.
- An instruction left to the one-instruction path costs more than in the
  VM. Spectral-norm's `Int64(...)` casts are builtin calls and go that way,
  so it is slower. Phase 1 must cover builtin calls directly. Separately,
  the compiler should emit a conversion for a cast instead of a builtin
  call, which helps the VM as well.
- The C compiles in under a second for these programs (about 1,500
  lines each with gcc -O2).
- Levels 2 and 3 (stack slots in C locals, typed scalars and records) are
  where most of the remaining gap to fpc lies. The spike does not measure
  them.

## Phase 1 progress (2026-12-13)

On branches, not in a release: pscal-core `c-translation-spike`, and
`c-translation` in pascal, clike and rea (umbrella CMake change kept apart
until the gate).

- `--native` in the Pascal, CLike, Rea and Aether frontends. It translates the
  program, compiles it with `$PSCAL_CC`/`$CC`/`cc` and the flags the build
  wrote, caches the library in `~/.pscal/native_cache` by program and build,
  and loads it. Any failure runs the program in the VM, with a notice. `-O0`
  and tracing keep the VM. iOS gets stubs.
- A library carries the binary's build id and the program's hash, and any
  other binary or program refuses it.
- The library's file name is a hash of the code and of everything else the C
  depends on: the constants, the routines, and the types with their fields and
  bounds. (Until 2026-12-28 it covered the code and the constants' types only,
  so a program whose record field or array size had changed could run with the
  library of the version before. `Tests/native_cache` guards it.)
- `PSCAL_NATIVE_LOG=FILE` adds a line to the file for each program run with
  `--native`: `native`, `VM: not compiled` or `VM: not loaded`.
  `Tests/run_native_tests.sh` runs the five front ends' own suites translated,
  and fails if any program ran in the VM.
- The one-instruction path is a second compile of the dispatch function, so
  the VM itself pays nothing for it.
- Builtin calls go straight to the VM's own code (`vmCallBuiltinOp`, shared
  with the dispatch loop).
- Signals, Halt and stop requests are tested on backward jumps, after calls
  and at dispatch. A tight translated loop stops on ^C with status 130.
- Only code reachable from the entry is translated. Reachability follows
  jumps, code addresses and calls resolved through the procedure table; the
  rest runs in the VM until control comes back. A program that uses SysUtils
  went from 3,173 translated instructions and an 11 s first run to 501
  instructions and 0.68 s.
- Suites through a `--native` wrapper:
  - Pascal: 450 fixtures, 0 failures.
  - Aether: 2,395 fixtures, 0 failures.
  - CLike and Rea: 1 failure each, `cache_binary_staleness`. The test touches
    the wrapper script instead of the binary, the same artefact as under the
    `-O0` wrapper.

The 12 fpc-comparison programs, best of two, on one x86_64 Linux machine:

| Program | VM ms | native ms | first run ms | speed-up |
|---|---:|---:|---:|---:|
| strings | 5540 | 5331 | 5714 | 1.04 |
| trees | 19171 | 19474 | 20106 | 0.98 |
| recursion | 38744 | 25739 | 26025 | 1.51 |
| sets | 38906 | 31710 | 33961 | 1.23 |
| fileio | 1404 | 1363 | 1701 | 1.03 |
| fannkuch | 129565 | 82249 | 83950 | 1.58 |
| path tracer | 3977 | 4188 | 5013 | 0.95 |
| fluid | 7447 | 7114 | 9016 | 1.05 |
| nbody | 1276 | 999 | 1975 | 1.28 |
| spectral | 1414 | 1204 | 1526 | 1.17 |
| mandelbrot | 2525 | 2164 | 2715 | 1.17 |
| bigint | 449 | 413 | 747 | 1.09 |

All outputs are identical to the VM's. The "first run" column includes the C
compile (table of 2026-12-14, after the compile-time work below). On an Apple
Silicon Mac, trees is 1.16x, recursion 1.94x and the path tracer at parity, so
`--native` works on macOS too (the library links with
`-undefined dynamic_lookup`).

What got trees and the path tracer from 0.95x and 0.86x to parity:
- **Fusion kept.** The chunk keeps its load-time fusion. The C is made from
  the code before fusion, which changes only each run's first byte, so
  everything handed back to the VM runs fused, as in a VM run. The path
  tracer takes 7.0 s in the VM without fusion, 4.0 s with it.
- **Longer stretches in the VM.** Where a fast path's test fails, or an
  instruction has none, the VM runs on to the next instruction where
  translation gains (arithmetic, compares, branches, calls, local counters,
  fused forms). Loads, stores and record work cost the same in both, and
  each round trip costs a little.
- **Inline Double arithmetic and compares.**

The time left in those two programs is record copying and field lookup, the
same in both. Typed code (level 3) is what would remove it.

### `--build` (2026-12-14)

`pascal --build prog.pas -o prog` (and the same in clike, rea and aether)
writes one executable that runs the program translated to C, on a machine
with no C compiler:

- It is a `--bundle` (this frontend, then the program's bytecode) with the
  translated program after it, as a shared library built against this
  frontend. The bundle trailer becomes version 2, 96 bytes, with the
  library's offset and length, and the trailer's hash covers it too.
- When the executable runs, it writes the library into the native cache
  (`~/.pscal/native_cache/e<hash of its bytes>.so`, or `$TMPDIR` if that
  cannot be written) unless it is there already, loads it, and checks the
  build id and the program's hash as `--native` does. If anything fails, it
  says so on stderr and runs the bytecode in the VM.
- This is not the static link the plan above describes: that would need the
  frontend's own objects and libraries wherever `--build` runs. A shared
  library needs only the frontend that is already there, and it is the same
  code `--native` runs.
- `--build -O0` is refused for now (`--bundle` covers that case).
- Built executables give the same output and the same runtime errors as the
  VM. Recursion runs in 25.2 s built, 39.8 s in the VM, the same as
  `--native`. On macOS the first run of a new executable takes about 0.4 s
  longer, for the system's check of a new library; later runs don't.

Built executables were at first 15% to 46% slower than `--native`. The cause
was not the C: **every cached run, bytecode file and bundle looked each
builtin up by name on every call**, because a loaded chunk had no table of
resolved builtin ids. That is fixed in the VM (shipped to main on its own).
Spectral-norm from the cache went from 2.08 s to 1.44 s, the same as a fresh
compile.

### Compile time (2026-12-14)

The C for the path tracer took 7.4 s to compile with gcc -O2, fluid's 8.4 s:
one C function held the whole program, and every instruction's label was in
its dispatch table, so the compiler had to assume control could arrive at any
instruction from anywhere. Four changes, each measured:

| Path tracer / fluid, gcc -O2 | compile s |
|---|---:|
| one function | 7.4 / 8.4 |
| one function per routine | 3.3 / 7.2 |
| only real entry points in the tables | 2.5 / 5.9 |
| the C in up to 8 files, compiled at once | 0.9 / 4.5 |
| -O1 for a routine over 2,500 lines (gcc only) | 0.9 / 1.9 |

- **A function per routine.** A function runs while the pc stays inside it;
  a call, return or jump elsewhere goes back to `pscal_native_main`, which
  finds the function holding the new pc. A jump to another function goes
  through a small stub label that sets the pc.
- **Entries only.** A function's table holds the pcs control can reach from
  outside its own C: a routine's start, jump targets, the pc after a call or
  a fused run (the fuser now reports each run's length), and where each VM
  stretch ends. The VM runs on from any other pc to the next entry.
- **Parallel compiles.** The routines are spread over up to one file per core
  (8 at most, `PSCAL_NATIVE_JOBS` to choose), largest first, and compiled at
  the same time, then linked.
- **-O1 for one very large routine.** Fluid has a 4,362-line routine that
  takes 4.3 s at -O2 and 1.6 s at -O1; fluid runs about 4% slower for it.
  clang has no per-function level and gains little at -O1 (2.5 to 2.2 s), so
  on macOS fluid's compile stays about 3.4 s; the path tracer's is 0.8 s.

Run times are unchanged within noise, and the four suites still pass through
`--native` (Pascal 459, Aether 2,395, CLike and Rea apart from the one test
of the wrapper).

### Level 2 and more fast paths (2026-12-14)

The owner's ruling: a program's C is compiled once and cached until the
compiler or the source changes, so compile time is not a cost to weigh
against run time. Level 2 (a straight run's operand stack kept in C locals)
is therefore on by default; `PSCAL_NATIVE_LEVEL=1` turns it off.

What else moved into C, each step checked against the VM's output and the
four suites:
- pointer locals, `p^.f` reads and stores, `p^^.f` through var parameters,
  `GET_INDIRECT`, `INIT_LOCAL_POINTER` and nil compares (trees: VM fallbacks
  from 147 million to 9 million);
- builtin procedures (`CALL_BUILTIN_PROC`, the VM's case now a function both
  call), and after any builtin the C carries on at the next instruction
  instead of going back through the dispatch table;
- the logic operators, `NOT`, a byte string's characters read and written;
- sets: `IN`, singletons, set and string constants, and any `+ - * /` without
  a fast path runs the VM's own operator code in place;
- `LOAD_ELEMENT_VALUE` (the VM's case is a function shared with the C; the
  VM's speed is unchanged in an A/B) and every form of `GET_LOCAL_ADDRESS`;
- level-2 arithmetic no longer takes its operands' addresses, so they stay in
  registers (tak: 1.42x to 2.19x).

The VM itself got faster in the same work, on main since umbrella 04b0e75e
(pscal-core d843d68): calls and returns skip conversions that cannot apply,
constant-offset element ops borrow a local's address, and set union,
difference and intersection use a bitmap instead of rescanning. So the
"VM ms" column below is the faster VM.

The 12 programs again, best of two after a warm-up, same x86_64 Linux
machine:

| Program | VM ms | native ms | speed-up |
|---|---:|---:|---:|
| strings | 5327 | 4060 | 1.31 |
| trees | 18703 | 14900 | 1.26 |
| recursion | 36049 | 16746 | 2.15 |
| sets | 27154 | 24171 | 1.12 |
| fileio | 1403 | 1181 | 1.19 |
| fannkuch | 127947 | 70603 | 1.81 |
| path tracer | 3803 | 3432 | 1.11 |
| fluid | 6871 | 5167 | 1.33 |
| nbody | 1311 | 1110 | 1.18 |
| spectral | 1389 | 1180 | 1.18 |
| mandelbrot | 2434 | 1844 | 1.32 |
| bigint | 422 | 431 | 0.98 |

All outputs match the VM's. bigint's time is in builtins and value creation,
which the C shares with the VM. What remains in recursion is the call and
return themselves (about 30% of tak); direct C calls between routines, with
typed locals, are level 3.

Later the same day (spike pscal-core a5b7f14, merged with main's tip),
four more steps moved into C: `Inc(x)`/`Dec(x)` on a local works on the
slot instead of making a pointer object; `SET_INDIRECT` through a plain
pointer (record field and element stores, `p^ := v`) runs the VM's store in
C; a `GET_LOCAL p; SWAP; SET_INDIRECT` store skips copying the pointer; and
an element of an array constant is read without copying the whole array.
Same machine and method, at 95a346d (before the last two steps):

| Program | VM ms | native ms | speed-up |
|---|---:|---:|---:|
| strings | 3780 | 2090 | 1.81 |
| trees | 19303 | 14832 | 1.30 |
| recursion | 36950 | 14362 | 2.57 |
| sets | 28337 | 24979 | 1.13 |
| fileio | 1420 | 1016 | 1.40 |
| fannkuch | 131110 | 68201 | 1.92 |
| path tracer | 4004 | 3454 | 1.16 |
| fluid | 6932 | 5074 | 1.37 |
| nbody | 1321 | 1094 | 1.21 |
| spectral | 1404 | 983 | 1.43 |
| mandelbrot | 2480 | 1809 | 1.37 |
| bigint | 437 | 349 | 1.25 |

With the last two steps fluid is 6869 / 4759 ms (1.44x), its returns to the
VM down from 22.6 million to 22 thousand. strings gained from the VM's
string indexing measuring only as far as the index (on main, pscal-core
5827463). The machine had other load during these runs; differences under
about 3% are noise. All outputs match the VM's.

What is left is mostly shared with the VM: sets spend their time in the
unsorted-array set representation, nbody in fused record and element code,
recursion in the call frame itself. Each needs level 3 (typed locals,
direct C calls) or a change to the data representation, not more fast
paths.

### exsh, and the gate (2026-12-14): phase 1 done

exsh takes `--native` (a script, or the `-c` text; never what is typed at
the prompt or the startup files) and `--build` (the `--bundle` executable
with the translated script after it, as above). Its output matches the
VM's, and since the C calls host functions (`CALL_HOST`) itself, a shell
loop does not go back to the VM. It is not faster: a shell script's time is
in the shell's own commands and expansions, which are host functions both
ways. The first compile of a big script is slow: 20 to 90 seconds for the
largest bash-parity tests, more than the test harness's 20-second limit,
so those tests time out under `--native` until the C is cached; after that
they pass.

The full gate ran on pscal-core e0d96c0, pascal 99f0c07, clike 61aa17b, rea
d25acd7 and exsh 5e9dcf8, on macOS (build, every suite, thread stress,
`-O0`, the iOS build with the statics check and the vproc host tests,
ASan, every suite translated) and on x86_64 Linux (build, every suite,
`-O0`, every suite translated). Every failure was a known one: the `-O0`
cache tests, `cache_binary_staleness` in translated CLike and Rea (the
wrapper script, not the binary, is what the test touches), and bash-parity
tests where the reference bash crashes or times out. The exsh suite needs
no controlling terminal: under one, `ssh_keygen_forms_ios` stops on its
passphrase prompt and the harness waits for good. Phase 1 is on main.

### Level 3, first steps (2026-12-15)

Level 3 is on by default under `--native` and `--build`
(`PSCAL_NATIVE_LEVEL=2` turns it off). It needed no side table from the
syntax tree so far: the types come from the bytecode (a parameter's
declared type, a global's `DEFINE_GLOBAL_SLOT`, an array's element type)
and from what the instructions do, and every assumption is checked where
the typed code is entered. Where a check fails, the stack goes back to the
VM's form and the level-2 C for that instruction carries on, so nothing
runs twice and a failure costs time, not correctness.

- **Typed regions.** A stretch of instructions whose operands are all
  Integer, Int64, Double or Boolean runs on C `int64_t` and `double`
  variables: locals, scalar globals, elements of one-dimensional arrays
  (locals, `var` parameters, globals, array fields of a record, array
  constants, packed Byte arrays for reads), record fields, and the inline
  builtins (`Sqrt`, `Sin`, `Inc`, shifts, `Ord`). A region calls nothing.
- **Frameless routines.** A routine that fits in one region, with scalar or
  flat-record parameters by value and calls only to routines of the same
  kind, is one C function with no VM frame: `tak`, the vector helpers of a
  path tracer. A record of scalars is a C struct there, passed and returned
  by value.
- **Array checks once per entry.** That a local holds an unshared
  one-dimensional array of the expected element type cannot change inside
  a region, so it is checked where the region is entered and an access is a
  bounds check and the element.

The lesson of that last step: the first version made the fluid program
twice as fast with gcc on x86_64 and half as fast with clang on arm64,
because the kept facts stayed live across the routine's ordinary C and the
loop's variables left registers. Each is now a variable of its own, set at
every entry. A change to the generated C is timed on both before it is
pushed.

Level 3 against level 2, the 12 programs on the x86_64 Linux machine, best
of two, every output the VM's, and the same run against Free Pascal 3.2.2
`-O2`:

| Program | level 2 ms | level 3 ms | speed-up | times fpc |
|---|---:|---:|---:|---:|
| strings | 2005 | 1976 | 1.02 | 1.5 |
| trees | 14447 | 14225 | 1.02 | 50 |
| recursion | 13366 | 10461 | 1.28 | 22 |
| sets | 24356 | 23023 | 1.06 | 34 |
| fileio | 1008 | 974 | 1.04 | 13 |
| fannkuch | 66953 | 24907 | 2.69 | 18 |
| path tracer | 3196 | 1379 | 2.32 | 32 |
| fluid | 4720 | 404 | 11.7 | 5.2 |
| nbody | 1110 | 360 | 3.08 | 35 |
| spectral | 1002 | 443 | 2.26 | 15 |
| mandelbrot | 1786 | 1650 | 1.08 | 32 |
| bigint | 343 | 273 | 1.26 | 18 |

A lattice Boltzmann program of the owner's (480x180, 8000 steps) takes 88
seconds on an arm64 Mac, about 37 minutes in the VM.

The full gate ran on this (macOS and x86_64 Linux, as for phase 1). Its
failures were the known ones, a new `-O0` one of the same kind (a golden
that holds a bytecode offset), and one real bug in the phase 1 code: a
real division by zero inside `try`, EZeroDivide since the same day, went
on at the next statement in translated code before the handler ran. Fixed
with the landing.

What the table says is left, in the order it is being taken on
(pscal-core's `c-translation-phase2` branch until each step passes the
suites translated):

- Programs that use `SysUtils` or `try` got no typed code at all: the VM
  skips stores while an exception is pending, and the regions did not
  test for it. A test at each entry is enough.
- A scalar global's store (`SET_GSLOT`) ended the region: the whole of
  mandelbrot's inner loop, which is all globals.
- A field of an array's element (`Sys[I].X`) is found by name on every
  access: nbody.
- The path tracer's remaining time is records copied to pass them: nested
  records, `var` and `const` record parameters, arrays of records.
- recursion, trees, sets and strings are bounded by the call frame, the
  heap and the set and string representations, not by typing.

### Level 3, second landing (2026-12-16)

The first three items of that list are done, with more of what kept
ordinary Pascal out of typed code:

- **Programs with `SysUtils` or `try`** get typed regions (a test for a
  pending exception at each entry).
- **Globals:** a scalar global's store stays in the region.
- **Arrays:** a record found once per region for `Sys[I].X`; an element at
  a constant index; `Inc(x)` and `Dec(x)` on a local.
- **More types:** Cardinal/DWord (where the VM types a result by its
  value, the C carries the type beside the value), Byte locals, `and`,
  `or`, `xor`, and Free Pascal's Single arithmetic for a literal such as
  `1.0` with an integer. A `case` on a Byte no longer ends its region.
- **Recursion:** `Exit` in a frameless routine; the C stack a frameless
  recursion may use is the thread's own less a quarter, not 128 KB; the
  test for a signal, an abort or a pause runs once in 256 calls or loop
  turns of typed code (Ctrl-C still stops a tight loop within
  milliseconds).

x86_64 Linux, gcc, milliseconds, and the time as a multiple of
`fpc -O2`:

| Program | first landing | now | times fpc, before | times fpc, now |
|---|---:|---:|---:|---:|
| strings | 1976 | 1987 | 1.5 | 1.5 |
| trees | 14225 | 14353 | 50 | 50 |
| recursion | 10461 | 1871 | 22 | 3.9 |
| sets | 23023 | 10417 | 34 | 15 |
| fileio | 974 | 833 | 13 | 11 |
| fannkuch | 24907 | 13440 | 18 | 9.6 |
| path tracer | 1379 | 1352 | 32 | 32 |
| fluid | 404 | 387 | 5.2 | 5.5 |
| nbody | 360 | 147 | 35 | 11 |
| spectral | 443 | 287 | 15 | 9.0 |
| mandelbrot | 1650 | 361 | 32 | 6.7 |
| bigint | 273 | 283 | 18 | 14 |

(The fpc times of the short programs move by a millisecond or two between
runs, which is the whole of fluid's change in the last column.)

The full gate ran on this as before, on macOS and x86_64 Linux, with only
the known failures.

What is left needs a new representation in the translated code, not more
typing:

- **trees (50):** fields found by name, pointer objects allocated and
  freed per node.
- **path tracer (32):** records copied to pass them: nested records, `var`
  and `const` record parameters, arrays of records.
- **sets (15):** a set object allocated per operation.
- **bigint (14):** QWord arithmetic and Byte element stores are still the
  VM's.
- Word, SmallInt and ShortInt locals, Byte globals and Single variables
  are not typed yet.

### Level 3, third landing (2026-12-16)

The path tracer's and bigint's items of that list are done:

- **Records:** a record field of a flat record type is flat too (a ray's
  origin and direction). A `var` or `const` parameter of Integer, Int64,
  Double, Boolean, QWord or a flat record type, and a one-dimension array
  of flat records passed by value, no longer keep a routine in the VM.
- **QWord:** a typed scalar: bit operators, shifts, conversions, `+`, `-`
  and `*` with the VM's overflow rule, unsigned `div` and `mod`, compares,
  and arithmetic with another integer, a Double or a Single.
- **Loops:** a loop that a typed region held whole had no instruction
  through which the region was entered, so it ran untyped. It is now
  entered at its first instruction. This is for every program.
- A call stack overflow in translated code is reported at the call, as
  the VM reports it.

x86_64 Linux, gcc, milliseconds, and the time as a multiple of `fpc -O2`
(fpc's times as in the table above); the nine programs not listed did not
change:

| Program | second landing | now | times fpc, before | times fpc, now |
|---|---:|---:|---:|---:|
| path tracer | 1400 | 212 | 32 | 5.0 |
| bigint | 287 | 47 | 14 | 2.3 |
| fileio | 846 | 575 | 11 | 7.6 |

On an arm64 Mac the same three: 1050 to 150, 240 to 50, 1100 to 910.

Switches: `PSCAL_NATIVE_NO_NESTED_RECORDS`, `PSCAL_NATIVE_NO_REFS`,
`PSCAL_NATIVE_NO_U64`, `PSCAL_NATIVE_NO_LOOP_HEADS`.

Left from this: a global record passed by `var` still sends the call
through the VM, and the path tracer still copies records where translated
code meets the VM.


1. **First: standalone executables.**
   `pascal --emit-c prog.pas -o prog.c` writes the C, and
   `pascal --build prog.pas -o prog` also runs the system C compiler and
   links `pscal_core_static`. The executable embeds the bytecode as a
   fallback for any routine not yet translated.
2. **Later, if wanted: a native cache.** `pascal prog.pas` compiles the C
   in the background into a shared library beside the bytecode cache and
   uses it on the next run. Desktop only.
3. **iOS:** an App Store app cannot create and run native code at run
   time. Level 1-3 code can be compiled only when the app itself is built,
   for programs bundled with it. Scripts a user writes in the app stay on
   the VM. This also rules out the native cache on iOS.

### Level 3, fourth landing (2026-12-17)

pscal-core main ce96fb3c, aether d9916b82 (external pin).

- **Scalars:** Byte, Word, ShortInt, SmallInt, LongWord and Char locals and
  globals are typed; Single globals, and Single locals, parameters and
  results of framed routines. Byte element stores. Int64 `+ - *` wrap as
  the VM's do.
- **Builtins in regions:** Odd, Round, Trunc, Sqr, Chr, Ord, Low, High, and
  the `char(x)` cast.
- **Strings:** a string read by index is bounded once and scanned with
  memchr only when needed; a string constant indexed or measured is read
  in place.
- **Sets:** `x in S` of a constant set, a set global, or a set local is
  tested in place; `x in (A + B)`, `(A - B)`, `(A * B)` without building
  the set; `Include(S, x)` of a member already there costs nothing.
- **Calls:** the main program's calls into translated routines; a global
  record passed by value; Inc and Dec of Integer, Int64 and QWord locals of
  framed code.
- **Stores:** an element store's type cache is one atomic word per site,
  not `_Thread_local` (a call per store on macOS). A store through a
  pointer field (`Node^.Key := v`) resolves the field's type once per type
  node.
- **Wide products:** an Integer times an Integer constant of 65536 or more
  is an Integer-or-Int64 by its value (a TN), as the VM gives it, instead
  of an Integer that falls back to the VM past the range (05_fileio's
  binary loop fell back on every element).
- **Strings and sets in regions:** `s[i] := c` on a string local stays in
  the region, so a loop reading and writing characters measures each
  string once instead of once per character (it was quadratic).
  `Include(S, x)` appends x in place when S's set is its own, instead of
  building a new set through the VM's union. A `#0` stored into a string
  is now left to the VM in translated code too, which refuses it as the
  VM always has (translated code used to write it).
- **Files (VM):** Write to a file opened by name keeps its buffer, as
  fpc's files do; its bytes reach the file when the buffer fills, at Flush
  or Close, and at the program's end. Devices, the standard streams and the
  iOS app still flush every Write (owner's decision, 2026-12-17).
- **Frameless routines:** Single parameters, results and locals (a Double
  or Integer argument rounded to Single as the VM's call does); Low, High
  and Length of a var parameter's array, and a for loop's limit stored from
  them; Length of an array local or parameter in typed code generally.
- **Pointers:** `p = nil` and `p^ = nil` on a pointer local answer from the
  local, without the copy of the pointer (a new PointerObj) the comparison
  used to push.
- **Records:** an array element's flat-record layout check remembers the
  last four records that passed it.
- **Generated C:** TT_BOX and makeNil are always inlined (gcc stopped
  inlining them into very large routines).
- **ReadLn (VM):** the two fstat calls that ask whether a file is standard
  input run only where the answer is used.
- **New:** a record's pack alignment comes from its cached layout, not two
  strncasecmp on its type's token per New.

x86_64 Linux, gcc, seconds, and the time as a multiple of `fpc -O3`:

| Program | fpc | translated | times fpc | VM | VM times fpc |
|---|---:|---:|---:|---:|---:|
| strings | 1.340 | 0.389 | 0.29 | 3.73 | 2.8 |
| trees | 0.287 | 10.507 | 37 | 16.27 | 57 |
| recursion | 0.471 | 1.400 | 3.0 | 36.37 | 77 |
| sets | 0.683 | 0.756 | 1.1 | 23.99 | 35 |
| fileio | 0.075 | 0.267 | 3.6 | 1.32 | 18 |
| fannkuch | 1.414 | 1.678 | 1.2 | 130.07 | 92 |
| path tracer | 0.040 | 0.202 | 5.0 | 3.88 | 97 |
| fluid | 0.058 | 0.359 | 6.2 | 7.12 | 123 |
| nbody | 0.010 | 0.056 | 5.6 | 1.33 | 133 |
| spectral | 0.027 | 0.015 | 0.6 | 1.45 | 54 |
| mandelbrot | 0.018 | 0.061 | 3.4 | 2.49 | 138 |
| bigint | 0.015 | 0.027 | 1.8 | 0.44 | 29 |

Against the third landing: sets 6.1 to 0.77, recursion 1.87 to 1.39,
strings 2.02 to 0.40, fannkuch 13.9 to 1.69, spectral 0.29 to 0.015,
mandelbrot 0.37 to 0.061, nbody 0.14 to 0.056, fileio 0.59 to 0.27,
bigint 0.043 to 0.027. Every output equals the VM's.

Switches: PSCAL_NATIVE_NO_IN_VARS, _NO_IN_EXPR, _NO_SET_INCLUDE,
_NO_CONST_STRINGS, _NO_LOCAL_INC, _NO_CHAR_CAST, _NO_MAIN_CALLS,
_NO_GLOBAL_REC_ARGS, _NO_WIDE_MUL, _NO_CHAR_STORE, _NO_SET_APPEND,
_NO_REC_MEMO, _NO_FORCE_INLINE, _NO_NIL_TEST, _NO_FL_SINGLE,
_NO_REF_LOW_HIGH, _NO_ARR_LENGTH (and the earlier ones).

Tried and dropped: a 64-element record check cache (slower on both
machines); skipping fstat in ReadLn's stdin test (isatty costs the same);
reading the PointerObj free list through a `_Thread_local` instead of
pthread_getspecific (about 3% of trees, but a Darwin thread's exit could
reach that variable after its storage is gone); keeping a global's
stores in C until the region ends (mandelbrot: no gain on either machine,
its loop is bound by the floating-point chain); compiling very large
generated files at -O1 (slower to compile than -O2).

Left:
- trees: pointer objects are created and freed through the VM (create,
  free, alias nulling); needs a different pointer representation.
- fluid, nbody: elements are 16-byte boxed Values with a tag check per
  access; unboxed Double arrays would be a representation change.
- enum objects (heap objects through globals; a region type is needed).
- fluid's compile time: 16.8 s cold on x86, one 2.4 MB routine that is
  mostly typed-entry stubs.
- recursion: the remaining cost is the C call itself.

Also fixed on the way (in the VM, not translation): an escaping closure
binds a captured VAR parameter's referent, not the spawning routine's slot
(pscal-core 9306f5e3; a spawned worker writing through `var dst` raced the
spawner's return about 1 run in 10).

### Level 3, fifth landing (2026-12-17)

- **BlockRead and BlockWrite (VM):** a typed buffer of 1-, 2-, 4- or
  8-byte integers is copied cell by cell with fixed-size copies, without
  the per-cell type dispatch of the general encoder. This applies on
  little-endian hosts only; other cells and hosts take the general path.
  05_fileio translated: 0.265 to 0.241 s on x86.
- **Builtin procedure calls (VM):** whether a call site's builtin id
  agrees with its encoded name is checked once per site, not with two
  string compares on every call.
- **Element record memo:** the check that an array element is a record of
  the expected flat type is skipped for the last eight records that passed,
  not four. nbody's five bodies missed every time with four. nbody: 0.399
  to 0.356 s on x86, 0.254 to 0.222 s on arm64; other benchmarks
  unchanged. `PSCAL_NATIVE_REC_MEMO_N=4` restores four.
- **`-fno-math-errno`:** generated C never reads errno (a negative sqrt or
  non-positive ln is checked first), so gcc drops the errno branch after
  `sqrtsd`. nbody on x86 1.5% faster; clang on Apple already behaves this
  way. `PSCAL_NATIVE_MATH_ERRNO` keeps errno.

- **PointerObj free list (VM, Linux):** the thread's cache of freed
  pointer objects is found through a `_Thread_local`, not
  `pthread_getspecific` on every pointer copy and release. trees on x86:
  10.39 to 9.92 s translated, 3.67 to 3.50 s in the VM. Darwin keeps the
  key alone, because its TLS can be torn down before the key destructors run.

Tried and dropped:
- A second slot per element-record key (Sys[I] and Sys[J] each kept twice):
  nbody 50% slower on arm64, as the larger code cost more than the misses.
- A typed entry resetting only the array caches its region reaches. It
  cut fluid's C by 11% but not its compile time: gcc's time goes to
  expanding one very large function, and dead stores cost it nothing.
- Region constants as C literals: no difference on any benchmark.
- `-fno-stack-protector` for generated code: no difference on recursion.
- Dropping the attention counter from every call: about 2% on recursion.
  Generated C with no per-call depth, frame or stack checks ran no faster,
  so the remaining cost is the C call itself.

Left:
- A `ReadLn` from a file asks whether stdin is a terminal (`tcgetattr`)
  on every line, about 3% of fileio with the system call. Skipping it must
  keep a stream that aliases the terminal interruptible.
- `getVmBuiltinHandlerById` checks frontend visibility on every builtin
  call (about 2% of fileio). A per-site handler cache would remove it.
- trees needs a pointer representation that does not allocate a
PointerObj per copy. Copy-on-write (retain on copy, clone before an
in-place write) means auditing about 80 sites that write PointerObjs in
place.

## Compiler and language

- **Emit portable C11.** Build with the system `cc`: clang on macOS and
  iOS, clang or gcc on Linux. GNU extensions (computed goto, `__builtin`
  overflow checks, `__int128`) sit behind `#ifdef`s with portable fallbacks,
  as the VM does today. MSVC can come later if Windows ever becomes a target.
- **No embedded compiler.** TinyCC (libtcc) would compile fast in-process,
  but it is LGPL, which conflicts with the no-GPL rule. Calling the system
  compiler costs a second or two per program, which is acceptable for
  `--build`.
- **Why not C++ or Rust.** The runtime and value model are C, so
  generated C calls them with no glue. C compiles fastest and every target
  has a compiler. C++ would bring native exceptions for `try`/`except`, but
  that is not worth the slower builds. Rust would need `unsafe` everywhere
  Pascal aliases (`var` parameters, pointers), and rustc is a heavy, often
  missing dependency.

## What must keep working

Each item is a test the C path must pass, not a feature to drop:

- Runtime errors with the same message and source line. Keep a pc-to-line
  table and set the current pc only before instructions that can fail.
  `#line` directives give a debugger the Pascal source.
- Exceptions (`try`/`except`/`finally`, `raise`), `Halt`, `Exit`, and the
  uncaught-exception report.
- Threads and mutexes (THREAD_CREATE with a translated entry), and the
  thread-stress suites.
- Closures and upvalues, procedure variables (CALL_INDIRECT through the
  offset table), methods and vtables (Rea and Aether classes).
- Units and imports: the linker (`bytecode_link.c`) runs first, then the
  translator sees one chunk.
- `-O0`: the C path must have its own way off (`--build -O0` translates
  without fusion and builds the C without optimisation) so a miscompile can
  be told apart from a translator bug.
  Not done yet: `--build -O0` is refused with a pointer to `--bundle`.
- Builtins, extension builtins (SDL, sqlite, network) and CALL_HOST are
  ordinary calls into the runtime.
- The bytecode cache, the opcode profiler and the verifier need no change;
  the translator runs after verification.

## Plan and effort

Estimates are calendar time for one Claude session with the fleet for
builds and gates. They assume the current pace of verified, shipped steps.

| Phase | Work | Estimate | Exit test |
|-------|------|----------|-----------|
| 0. Spike | Translator for the instructions that fannkuch, recursion and spectral-norm use, level 1 only, from a prototype tool outside the main build | 2-3 days | Those three print fpc's output; a measured speed-up, which decides whether to go on |
| 1. Level 1 | Extract the handlers into `vm_ops.h` (VM unchanged in behaviour and speed). Cover every instruction with VM fallback per routine. Add `--emit-c` and `--build`, embed the chunk, cover threads, exceptions and closures. Add a suite mode that runs every fixture through `--build` | 1.5-2 weeks | Every suite passes through the C path; the fpc suite through `--build` |
| 2. Level 2 | Stack slots as C locals, folded constant operands, direct jumps and calls | about 1 week | Same suites; measured gain over phase 1 |
| 3. Level 3 | Static types into a side table; typed scalars, records as structs, by-offset fields, for Pascal and CLike first | 3-5 weeks | Same suites; fpc suite ratios |

Phases 0 to 2 are about a month of work. That makes PSCAL a compiler as
well as a VM for desktop programs, with the VM kept as the portable
fallback and the only path on iOS. Phase 3 is a separate decision once the
phase 2 numbers are in.

## Decisions for the owner

1. **Start with the spike?** It is cheap, and it settles the gain before any
   larger commitment.
2. **Product shape:** standalone executables first (recommended), or the
   native cache for `pascal prog.pas` first?
3. **Build-time dependency:** `--build` needs a C compiler on the machine.
   When there is none it falls back to the VM with a notice (recommended),
   or fails?
4. **Languages:** all four bytecode front ends from the start (they share
   the bytecode, so this costs little in phases 1-2), or Pascal only? exsh
   is mostly process and I/O work and gains little; leave it on the VM.
5. **Timing against releases:** the handler extraction touches all of
   `vm.c`. Land it between releases, behind the full gate, before any
   translator code.
