# PSCAL Virtual Machine Technical Manual

A production-grade reference for the PSCAL bytecode engine: the 64-bit
stack-based virtual machine (`components/pscal-core/src/vm/`) shared by the
Pascal, Rea, CLike, Aether, and exsh frontends. Every struct layout, opcode
encoding, constant, and worked example in this manual was taken from — and
where executable, verified against — the current source tree and `build/bin`
binaries, not reconstructed from generic VM lore.

## How the pieces fit

```mermaid
graph LR
    FE["Frontends\npascal · rea · clike · aether · exsh"]
    AST["AST\n(--dump-ast-json ⇄ pscaljson2bc)"]
    BC["PSB3 bytecode\n(.bc / cache)"]
    VM["interpretBytecode()\n108-opcode stack VM\n(+43 fused at load)"]
    NB["Builtin registry\nHTTP/TLS · sockets · SQLite · JSON · AI · Tasks ·\nChannels · dlopen plugins · custom"]

    FE --> AST --> BC --> VM --> NB
```

**VM 2.0 ([Docs/pscal_vm2_plan.md](https://github.com/emkey1/pscal/blob/main/Docs/pscal_vm2_plan.md)) is complete in
full as of Phase 7** (the core track: format/verifier/immutability/growable
stacks/Value re-representation; the concurrency track: Tasks and Channels;
the sandbox track: effect classes/`--deny`/record-replay; the extension
track: the `dlopen` plugin ABI). This manual documents the shipped result of
all seven phases, not a snapshot from partway through — where this manual
and the plan doc describe the same mechanism, this manual is the current
reference and the plan doc is the historical design/implementation record
(checkpoint-by-checkpoint rationale, gotchas, and the full VM 1.x vs VM 2.0
benchmark comparison live there, §11). Phase 8 (opportunistic quickening) is
the only item left unimplemented; its main payoff came another way, through
the load-time fused instructions of Chapter 3 §3.7 (2026-12).

Since VM 2.0, the VM has also been made faster without changing what a
program does, and all of it is on by default (`-O0` turns it off): the 43
fused instructions, fast paths for loops and element access, records of up
to eight fields and pointer targets from per-thread free lists, and builtins
resolved once at load, so cached bytecode runs as fast as a fresh compile.
A program can also be translated to C and compiled (`--native`, `--build`):
the design and its status are in
[Docs/c_backend_scope.md](https://github.com/emkey1/pscal/blob/main/Docs/c_backend_scope.md),
and the umbrella README's "Speed" section has the measured gains.

## Chapters

### [Chapter 1 — System Architecture & Runtime State](pscal_vm_manual_ch1.md)
The execution loop (`interpretBytecode()`, computed-goto dispatch, the
polymorphic `BINARY_OP` fetch-decode-execute path); the memory model —
**VM 2.0 Phase 4** collapsed `Value` from a ~176-byte tagged union to a
16-byte NaN-boxed tagged word (`{ VarType type; uint64_t bits; }`) with
`ObjHeader`-refcounted heap objects for every non-trivial type and
copy-on-write ownership (§1.2a); **Phase 3** made the operand stack a
growable `mmap(PROT_NONE)` reservation (default ceiling 1,048,576 Values)
and `CallFrame`s a `realloc`-grown heap array (default ceiling 131,072
frames); builtins as the side-effect gateway **and the VM's extension seam**
(§1.3); real pthreads multithreading — per-thread VM instances, the growable
worker pool, mutex opcodes, cooperative pause/cancel/kill (§1.4); **Phase
5a/5b** added `TYPE_TASK` (§1.4a-b, `TaskSpawn`/`TaskAwait`/`TaskDone`/
`TaskCancel`, plus `vmTaskCreateNative` unifying HTTP-async and future
native async work behind one abstraction) and `TYPE_CHANNEL` (§1.4c, a
bounded MPMC queue — `ChannelCreate`/`Send`/`Receive`/`TrySend`/
`TryReceive`/`Close`).

### [Chapter 2 — The Bytecode & Binary File Specification](pscal_vm_manual_ch2.md)
The **PSB3** container (VM 2.0 Phase 1b, a hard cutover from the retired
PSB2 format — no PSB2 reader exists anywhere in the VM): magic
`0x50534233`, format version 9 (an epoch counter that moves whenever an
older file would be misread, §2.1; distinct from `PSCAL_VM_VERSION`=9, the
semantic/AST-cache version), explicit little-endian fields throughout, an
8-byte-aligned section directory (`CODE`/`LINE`/`CONS`/`BMAP`/`PROC`/`TYPE`),
and a varint-run-length line table replacing PSB2's per-code-byte array;
the `pscaljson2bc` AST-JSON pipeline; a worked example run end-to-end
(Pascal source → JSON → `.bc` hexdump → disassembly → execution). Unaffected
by Phase 4-7: the container format doesn't encode `Value`'s in-memory
representation, only `writeValue`/`readValue`'s on-disk constant encoding,
which stayed stable across the Phase 4 collapse (accessor macros, not the
container, absorbed that change).

### [Chapter 3 — The Instruction Set Architecture Reference](pscal_vm_manual_ch3.md)
All 108 bytecode opcodes (`0x00`–`0x69`, `0x95`, `0x96`) in category tables, and the 43
load-time fused opcodes (`0x6A`–`0x94`, §3.7) that only the VM writes: hex, mnemonic, exact
operand encoding, Forth-style stack effect, and mechanics. Covers
**VM 2.0 Phase 2a**'s global-access cache side table (replacing the old
8-byte self-patching inline caches that used to live in the code stream —
CODE is now `mprotect(PROT_READ)`'d immutable after load) and **Phase 2b**'s
slot-addressed globals (`GET_GSLOT`/`SET_GSLOT`/`GET_GSLOT_ADDRESS`/
`DEFINE_GLOBAL_SLOT`, opcodes `0x64`-`0x67`, resolved from constant-pool
name indices to array slots by a load-time link step); **Phase 1c**'s
width changes (`JUMP`/`JUMP_IF_FALSE` i16→i32, `CALL`'s address and
`THREAD_CREATE`'s entry u16→u32); big-endian operand convention; the seven
call forms; JSON handle semantics (builtins, not opcodes); threading/mutex
opcodes; and a byte-for-byte validation against the Chapter 2 disassembly.
**No opcodes were added by Phase 4, 5, 6, or 7** — Tasks, Channels, effect
policies, and plugin loading are all builtins/host-API surface, not new
ISA entries. Since Phase 2b only `PUSH_TYPE_DEFAULT` (`0x68`),
`FORMAT_VALUE16` (`0x69`), `INIT_FIELD_ARRAY16` (`0x95`) and `WIDE_LOCAL`
(`0x96`) were added to the bytecode, for 108.

### [Chapter 4 — Built-in Subsystems & Native Bindings](pscal_vm_manual_ch4.md)
The extensibility model: `registerVmBuiltin()` (now carrying a Phase 6
`EffectMask`) and why one C registration is inherited by all five frontend
languages; **VM 2.0 Phase 7** extends that same seam out-of-process — a
frozen `PscalExtHostApi` vtable (`pscal_ext_register(host, host_abi)`) lets
a `dlopen`'d shared library register builtins exactly like an in-tree
category, with a `fork()`-isolated dry-run probe rejecting a malformed or
crashing plugin before it ever touches the live process (§4.0b); the
HTTP/TLS engine (32-session pool, secure-by-default TLS, the mirror-copy
async job layer with cancel/progress, sequence and state diagrams,
now returning `TYPE_TASK` per Phase 5a-iii instead of its own parallel job
pool); sockets/DNS; the SQLite and yyjson handle runtimes (SQLite is also
the Phase 7 plugin-ABI proof — the same builtins, loadable either way); the
OpenAI chat builtin as a composition case study; the four uniform rules
native subsystems follow.

## Errata guarded against

Facts in this manual that commonly circulate incorrectly, pinned here from
source: `Value` is **16 bytes** (`{ VarType type; uint64_t bits; }`), not
the ~176-byte tagged-union struct that predates VM 2.0 Phase 4 — every
non-trivial type is a refcounted `ObjHeader`-based heap object reached
through an accessor macro, never a raw struct field (Chapter 1 §1.2a); the
ISA has **108** bytecode opcodes (not 100, and not 150), and Tasks,
Channels and plugins, all shipped after Phase 2b, needed none of them; the
43 fused opcodes among them (`0x6A`–`0x94`) are written by the VM at load
and never appear in a file; instruction-stream operands are **big-endian** while the
**PSB3** container header and every section body are **explicit
little-endian by design** (not incidentally host-endian — PSB2, which was
host-endian and is now fully retired with no reader left anywhere in the
VM, is what the "host-little-endian" framing used to describe); the code
stream has been genuinely **immutable** (`mprotect(PROT_READ)`) since Phase
2a — there is no more self-patching inline-cache scheme (load-time fusion
writes its opcodes before the code is protected, and never after); there is **no**
`fx`/effect-boundary *language* construct (the VM-level `--deny`/effect-mask
sandbox from Phase 6 is dynamic policy enforcement, not a static `fx` type
system), no `@pre`/`@post` opcode, and no "TOON" handle system (the
structured-data layer is yyjson-backed JSON handles); SQLite bindings
**do** exist (`ENABLE_EXT_BUILTIN_SQLITE`) and are also loadable as a
standalone `dlopen` plugin as of Phase 7; `pscaljson2bc` **does** exist —
its sources live in the umbrella repo (`src/tools/`), not in pscal-core;
and the real, measured end-to-end VM 1.x → VM 2.0 speedup (all seven
phases combined, a true isolated-worktree comparison, not a per-phase
estimate) is **1.14x-1.62x for dispatch/scalar-traffic-bound code, and
~1.0x (no measurable win) for genuinely value-typed record/array-copy-heavy
code** — Phase 4j's copy-on-write elision applies only to dynamic arrays
(reference-typed by design in this language, matching Delphi/FPC), not to
the fixed-bounds arrays that actually get deep-copied on assignment; not
the much larger number an early, since-superseded Phase 4 design sketch
once floated — see `Docs/pscal_vm2_plan.md` §11 for the full comparison.
(Those figures are for VM 2.0 itself. The fusion and fast-path work of
2026-12 came after them and is measured in the README's "Speed" section.)
