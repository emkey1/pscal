# PSCAL Project Overview

PSCAL is a bytecode VM and compiler suite written in C. Several language front
ends compile to one shared, stack-based virtual machine:

* **Aether**: a compact, statically typed language designed to be written
  correctly by LLMs and read by people, with explicit effects and contracts.
* **Pascal**: a large subset of classic Pascal and Free Pascal, without
  classes or generics.
* **CLike**: a C-style language with native strings, its own preprocessor
  and a REPL (`clike-repl`).
* **Rea**: an object-oriented language with classes, inheritance and
  modules. Aether is built on Rea's front end.
* **exsh**: a shell meant to run bash scripts unchanged, with the whole PSCAL
  builtin catalog on top.
* **tiny**: an educational front end written in Python (`tools/tiny`) that
  shows how to target the VM from outside.

Each front end has its own repository and docs: the
[Pascal overview](https://github.com/emkey1/pascal/blob/main/docs/pascal_overview.md),
the [CLike overview](https://github.com/emkey1/clike/blob/main/docs/clike_overview.md),
the [Rea overview](https://github.com/emkey1/rea/blob/main/docs/rea_overview.md),
the [Aether manual](https://github.com/emkey1/aether/blob/main/docs/aether_manual.md)
and the [exsh overview](https://github.com/emkey1/exsh/blob/main/docs/exsh_overview.md).
The VM is described in the [VM manual](pscal_vm_manual/pscal_vm_manual.md)
and, in summary, in pscal-core's
[VM overview](https://github.com/emkey1/pscal-core/blob/main/docs/pscal_vm_overview.md).
Building your own front end is covered in
[`standalone_vm_frontends.md`](standalone_vm_frontends.md), and adding
builtins in [`extended_builtins.md`](extended_builtins.md).

---

## Core Architecture

* **Front ends** parse their language into a shared abstract syntax tree
  (AST). Pascal, CLike, Rea and Aether run their own semantic checks; exsh
  builds the same AST from shell source.
* **The compiler** (`components/pscal-core/src/compiler`) turns the AST into
  bytecode for every front end.
* **The VM** (`components/pscal-core/src/vm`) loads the bytecode, links and
  verifies it, fuses common instruction runs into superinstructions, and runs
  it. Builtins are its only way to the outside world (files, the network,
  graphics, processes), and every front end shares them.
* **Translation to C** (`--native`, `--build`) writes a program's bytecode as
  C, compiles it with the system C compiler and runs that in place of the
  dispatch loop. See the README's "Speed" section and
  [`c_backend_scope.md`](c_backend_scope.md).

---

## Key Features and Capabilities

* **One VM for every language**: the front ends share the bytecode, the
  builtins and the runtime, so a feature added to the VM reaches all of them.
* **Rich type system**: signed and unsigned integers from 8 to 64 bits, Single,
  Double and Extended reals, records, sets, pointers, dynamic arrays and long
  strings.
* **Graphics and audio** through SDL2 or SDL3: windows, 2D drawing, text, sound,
  and OpenGL 3D.
* **Networking**: HTTP and HTTPS through libcurl (sessions, TLS controls,
  pinning, proxies, async requests) and TCP/UDP sockets with DNS.
* **Builtin library**: files, strings, math, JSON, SQLite, time, processes,
  `SystemInfo` (the machine's CPUs, memory and GPUs), and more; see
  pscal-core's
  [builtin catalog](https://github.com/emkey1/pscal-core/blob/main/docs/pscal_vm_builtins.md).
* **Concurrency**: threads (`spawn`/`join`, `CreateThread`), a worker pool,
  mutexes, Tasks and Channels. See [`threading.md`](threading.md).
* **Sandboxing**: `--deny io,net,proc,...` refuses whole classes of builtins,
  and `--fx-record`/`--fx-replay` make a run repeatable.
* **Bytecode cache**: a compiled program is cached in `~/.pscal/bc_cache` and
  reused while its source and imports are unchanged. Programs can read
  `VMVersion` and `BytecodeVersion`; `PSCAL_STRICT_VM=1` makes the VM refuse
  bytecode made for a newer VM. Examples:
  `components/pascal/examples/base/VMVersionDemo` and
  `components/clike/examples/base/vm_version_demo`.
* **Speed**: fused instructions, fast paths, per-thread free lists and builtins
  resolved at load, all on by default (`-O0` turns them off), plus
  translation to C.
* **One-file executables**: `--bundle` and `--build` write a program as a
  single executable. See [`bundled_executables.md`](bundled_executables.md).
* **Apps**: the PSCAL app for iOS and iPadOS runs every front end, with exsh
  as its shell, on a virtual process layer (see [`ios_build.md`](ios_build.md));
  a native Mac app shares its interface (see [`macos_app_plan.md`](macos_app_plan.md)).
  Both live under `ios/`.

---

## How It Works

1. **Parsing**: the front end's lexer and parser build the AST.
2. **Checking**: the front end's semantic pass checks names, types and, for
   Aether, effects and contracts.
3. **Compilation**: the shared compiler emits bytecode, which is cached.
4. **Loading**: the VM links globals to slots, verifies the bytecode and fuses
   common instruction runs.
5. **Execution**: the VM runs the bytecode on its value stack, or, with
   `--native`, the program's C translation runs instead.

---

## Requirements, building and testing

See the [README](../README.md#requirements): a C11 compiler, CMake 3.18 or
newer, Git, and optionally libcurl and SDL. In short:

```sh
git clone --recurse-submodules https://github.com/emkey1/pscal.git
cd pscal
cmake -S . -B build          # add -DSDL=ON for graphics and audio
cmake --build build -j
ctest --test-dir build --parallel 8 --output-on-failure
```

---

## Directory Layout

* `components/`: the shared core and the front ends, one git submodule each
  (`pscal-core`, `pascal`, `clike`, `rea`, `aether`, `exsh`). The README's
  "Repository layout" section has the table.
* `src/`: what only the umbrella builds: `smallclue` (the iOS applets),
  `tools` (`pscaljson2bc`), the disassembler and assembler (`pscald`,
  `pscalasm`), and platform glue.
* `lib/pascal/`, `lib/clike/`, `lib/rea/`: the library units, copied into each
  front end's own repository by `tools/sync_frontend_units.sh`.
* `lib/sounds/`, `fonts/`: shared assets.
* `Examples/`: example programs for each front end.
* `Docs/`: project documentation, including the VM manual.
* `Tests/`: the cross-component regression suites.
* `tools/`: build, release and maintenance scripts, and `tools/tiny`.
* `ios/`: the iOS, iPadOS and Mac apps.
* `third-party/`: vendored and submodule dependencies.

## License

PSCAL is released under the Apache License 2.0. Earlier releases were
distributed under the MIT License, and releases prior to 2.22 under the
Unlicense.
