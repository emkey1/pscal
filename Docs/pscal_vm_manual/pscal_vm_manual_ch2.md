# PSCAL Virtual Machine Technical Manual

## Chapter 2: The Bytecode & Binary File Specification

> Source of truth for this chapter: `components/pscal-core/src/core/cache.c`
> (serialization/deserialization), `components/pscal-core/src/compiler/bytecode.h`
> (`BytecodeChunk`), `components/pscal-core/src/compiler/opcodes.def` (opcode
> page and operand-width specs), `components/pscal-core/src/core/version.h`
> (VM version), and the umbrella repo's `src/tools/json2bc.c` +
> `src/tools/ast_json_loader.c` (the `pscaljson2bc` tool). The worked example
> at the end of this chapter was generated and executed against the current
> `build/bin` binaries, not mocked.
>
> This chapter documents **PSB3**, the container format introduced in VM 2.0
> Phase 1b (`Docs/pscal_vm2_plan.md` §5.2). It is a hard cutover: the PSB2
> reader/writer this chapter used to describe are gone from the source tree,
> not kept as a fallback. A PSB2 cache entry left over from before the
> upgrade simply misses the magic check below and recompiles — the cache's
> normal cold path, not an error.

### 2.0 One Format, Two Consumers

PSCAL has a single on-disk bytecode container format with two consumers:

1. **The bytecode cache** (`saveBytecodeToCache`) — every frontend
   transparently caches compiled chunks under a per-compiler cache directory,
   keyed by `<compiler_id>-<basename>-<path_hash>.bc`: one entry per compiler
   and source path, found with a single `open()` (no directory scan) and
   replaced in place when the source changes, so the directory does not grow
   with every edit. The source and combined hashes live in the `META` section,
   and an entry is written to `<entry>.tmp.<pid>` and renamed over the old one,
   in a 0700 directory. (Before 2026-10-20 the name also carried the source and
   combined hashes, every lookup scanned the whole directory, and stale
   versions were never removed; files in that old form are simply ignored.)
   Cache freshness requires the cache file's mtime to be *strictly newer*
   than the source (whole-second resolution, `isCacheFresh()`), plus hash
   verification on load via the `META` section (§2.2).
2. **Explicit `.bc` files** (`saveBytecodeToFile` / `pscalvm out.bc`) — the
   same container, minus the `META` section, written to a user-chosen path,
   executable directly by `pscalvm` and disassemblable by `pscald`. Omitting
   `META` means a distributable `.bc` no longer embeds the absolute local
   source path it was compiled from.

Both paths share one writer (`psb3Write()`) and one section-body-reader set
(`psb3ReadChunk()`/`readCodeSection()`/etc.), so there is exactly one format
to document.

### 2.1 Container Header and Section Directory

The header is written by `psb3Write()` (`cache.c`):

```
[magic   u32le]  0x50534233 ('PSB3'; little-endian bytes on disk read "3BSP")
[format_ver u16] container-format version (currently 9, up from 1;
                 independent of the VM semantic version below —
                 this axis can move without a VM version bump. The 1→2 bump
                 was CODE's cache_count field, §2.2 (the first section-shape
                 change since PSB3's introduction); 2→3 changed no section
                 shape at all -- it exists purely to invalidate stale
                 Phase-2a-vintage .bc entries whose CODE bytes use opcodes
                 (GET_GLOBAL/SET_GLOBAL/DEFINE_GLOBAL/...) that are
                 *structurally* still valid-looking under the new binary
                 (their opcodes.def entries are kept for legacy disassembly)
                 but are no longer executable -- see §2.2's CODE entry;
                 3→4 added pointer kind 4 to CONS, see §2.2's CONS entry;
                 4→5 gave `flags` its frontend field, below;
                 5→6 changed CreateThread's call layout to
                 [addr, arg, 1] and dropped the VM's reader for the old
                 [addr, arg], which an integer arg made ambiguous;
                 6→7 added parameter nodes to PROC entries and the
                 GVAR section, see cache.c;
                 7→8 added a second string to each AST token, the
                 identifier's source spelling, see §2.2's TYPE entry;
                 8→9 took the second slot for the methods' table out of
                 Rea's objects, so a field's number in an older file is
                 another field's, added INIT_FIELD_ARRAY16 and WIDE_LOCAL, and gave a PROC
                 entry the names of all the routines around it)
[vm_ver  u16]    chunk->version (PSCAL_VM_VERSION at compile time)
[flags   u32]    bits 0..7: the FrontendKind that compiled this chunk
                 (PSB3_FLAG_FRONTEND_MASK); bits 8..10: how Pascal lays out
                 sets and enumerations, below; bits 11..31 reserved, always 0
[section_count u32]
section_count × { id:u32  offset:u32  length:u32 }   ; the section directory
<pad to 8-byte boundary>
section bodies, each starting on an 8-byte boundary
```

**The frontend field** (`flags` bits 0..7, container format 5). Which
frontend's source-language conventions the chunk is to be *executed* under —
the numeric `FrontendKind` codes in `common/frontend_kind.h`, which are
on-disk format and append-only:

| Code | Kind | Strings index from |
|---|---|---|
| 0 | `FRONTEND_KIND_UNKNOWN` | 1 (the Pascal-compatible default) |
| 1 | `FRONTEND_KIND_PASCAL` | 1 |
| 2 | `FRONTEND_KIND_REA` | 1 |
| 3 | `FRONTEND_KIND_AETHER` | 0 |
| 4 | `FRONTEND_KIND_CLIKE` | 1 |
| 5 | `FRONTEND_KIND_SHELL` | 0 |

This exists for the one host that has no frontend of its own. A frontend
running its own program already knows its conventions and pushes them
(`frontendPushKind()`), but `pscalvm prog.bc` is handed a chunk and nothing
else, and used to assume Pascal. For a chunk an Aether or shell frontend
compiled, that assumption is wrong in three separate ways: `s[0]` raised
"String index 0 out of bounds" where the frontend printed the first
character, `copy()`/`pos()` returned answers off by one *with no error at
all*, and array-bounds failures printed the terse Pascal wording instead of
Aether's coded `ARR-003` diagnostic. `pscalvm` now reads this field and
adopts the recorded kind before executing (`vm_main.c`).

The field lives in the fixed header rather than in a section because `META`
— the obvious alternative home for provenance — is cache-only and absent
from the explicit `.bc` files `saveBytecodeToFile()` writes, which are
exactly the files `pscalvm` is handed.

`psb3ParseHeader()` rejects a code no `FrontendKind` claims, before any
section body is parsed, rather than rounding it down to Pascal: the value
decides how the chunk runs, so an unrecognised one is a file from a future
build, and guessing is the silent miscompile the field exists to prevent.
Code 0 is not a guess but a statement that the producer doesn't track the
axis — what a hand-written `.asm` or `tools/tiny` writes — and every
frontend predicate already treats `UNKNOWN` exactly like Pascal, so those
artifacts behave as they always have.

**The layout bits** (`flags` bits 8..10, container format 7). `SizeOf` is
calculated when the program runs, and Pascal's switches change its answer, so
the header keeps them as the compiler left them: bit 8 is set for packed sets
(`{$packset 1}`, `{$mode delphi}`), and bits 9..10 give the size of an
enumeration (`{$packenum N}`): 0 for 4 bytes, 1 for 1, 2 for 2. Other
frontends leave the three bits 0.

Producers: each frontend stamps `frontendGetKind()` onto the chunk in
`initBytecodeChunk()`, so the cache and `.bc` writers pick it up for free.
`pscalasm` is the exception — it assembles chunks that belong to no
frontend, so it defaults to `UNKNOWN` and takes an optional `frontend
<name>` directive instead; `pscald --emit-asm` emits that directive for any
chunk that names a frontend, which is what keeps a disassemble/reassemble
round trip from quietly turning an Aether chunk into a Pascal one. In the same
way a `file "<path>"` line among the instructions says which file those below
it come from, and `file` alone goes back to the program's own.
`pscaljson2bc` takes `--frontend <kind>`, because AST JSON does not record
which frontend produced it.

Every multi-byte integer in the container — the header, the directory, and
every section body — goes through explicit little-endian helpers
(`bufU16LE`/`bufU32LE`/`bufU64LE` on write, `curU16LE`/`curU32LE`/`curU64LE`
on read in `cache.c`), so the format is portable across host byte order and
host integer width. This replaces PSB2's raw `fwrite`/`fread` of
host-native ints, which was **not** portable (`components/pscal-core`'s
target fleet is little-endian everywhere PSCAL ships, so this was latent
until it wasn't — see `Docs/pscal_vm2_plan.md` §9 risk register).

Section ids are four ASCII bytes read in file order (a "FourCC"), matching
the sections there are:

| id (on disk) | Constant | Contents |
|---|---|---|
| `CODE` | `PSB3_SEC_CODE` | Raw instruction bytes (§2.2) |
| `LINE` | `PSB3_SEC_LINE` | Varint line-run table (§2.2) |
| `CONS` | `PSB3_SEC_CONS` | Constant pool (§2.2) |
| `BMAP` | `PSB3_SEC_BMAP` | Builtin lowercase-name map + fingerprint (§2.2) |
| `PROC` | `PSB3_SEC_PROC` | Procedure metadata + const-global symbols (§2.2) |
| `TYPE` | `PSB3_SEC_TYPE` | Named type table (§2.2) |
| `GVAR` | `PSB3_SEC_GVAR` | Optional (format 7): compiler-entered variable globals (§2.2); absent when there are none |
| `META` | `PSB3_SEC_META` | Cache-only: source path + integrity hashes (§2.2); absent from explicit `.bc` files |
| `FILE` | `PSB3_SEC_FILE` | Optional: which file each part of the code comes from (§2.2); absent when all of it is the program's own |

Unknown section ids are simply never looked up by the reader, so a section
can be added without another format break — a loader built before that
section existed just ignores it, as `FILE` was.

**Loader hardening (VM 2.0 Phase 1d).** Every read goes through a
bounds-checked `Cursor` (`cache.c`: `curU8`/`curU16LE`/`curVarint`/etc.) that
sticks a sticky `error` flag on the first out-of-bounds access instead of
reading past a buffer. Before any section body is parsed, `psb3ParseHeader()`
validates that every directory entry's `[offset, offset+length)` range is
fully inside the file and that no two sections overlap; a corrupt or
truncated `.bc` file fails the load cleanly (`INTERPRET_COMPILE_ERROR`-style
rejection, never undefined behavior). This has been fuzz-tested by flipping
every single byte and truncating at every 8-byte boundary of a real `.bc`
file against `pscalvm`: zero crashes, only clean errors or (when a flipped
byte happened not to matter) unchanged output.

### 2.2 Section Bodies

**CODE** (`writeCodeSection`/`readCodeSection`): `[varint byte_count]
[varint cache_count][byte_count raw bytes]`. The raw instruction stream —
opcode bytes and their operands, exactly as produced by the compiler (§2.3 is
unchanged: the compiler doesn't know or care about the container). This
section's own length prefix and the directory's recorded length are
redundant by construction (defense in depth): a reader can trust either, and
a mismatch between them is a corruption signal.

`cache_count` (VM 2.0 Phase 2a, `Docs/pscal_vm2_plan.md` §5.6) was the number
of `GET_GLOBAL`/`SET_GLOBAL`/`GET_GLOBAL16`/`SET_GLOBAL16` call sites the
compiler emitted, sizing the loader's `chunk->caches` array (`CacheSlot
caches[cache_count]`, `bytecode.h`) — a per-chunk, per-call-site runtime
side table holding the `Symbol*` each call site resolves to. Adding this
field to CODE's shape is the reason `PSB3_FORMAT_VERSION` bumped 1→2
(§2.1). **As of VM 2.0 Phase 2b, `cache_count` is always 0** for any freshly
compiled chunk: `GET_GLOBAL`/`SET_GLOBAL`/`GET_GLOBAL16`/`SET_GLOBAL16`, the
only opcodes that ever carried a `cache_id` operand, are themselves retired
(§3.0) — global access moved to slot-addressed `GET_GSLOT`/`SET_GSLOT`
instead (see below). The field, `chunk->caches`, and `CacheSlot` are *not*
removed: they remain live infrastructure reserved for a future Phase 8
quickening state machine (`bytecode.h`'s `CacheSlot` doc comment), just with
no current caller. Bounds: since a `cache_id` operand is `u16`, no chunk can
legitimately need more than 65536 slots; the reader rejects a `cache_count`
above that as corrupt.

**Slot-addressed globals (VM 2.0 Phase 2b, `Docs/pscal_vm2_plan.md` §5.7).**
Unlike `cache_count`, the global-slot table (`chunk->global_slots`,
`global_slot_count`, `global_slot_is_const`, `global_slot_names`, and the
three reserved-slot fields — see Chapter 1 §1.2 for what each holds) is
**not serialized at all**. It is entirely reconstructed at load time by a
new pass, `pscalLinkGlobalSlots()` (`compiler/bytecode_link.c`), that runs
on every chunk regardless of origin (fresh compile or `.bc` load) before
that chunk is verified or executed. Concretely, for the loader path
(`loadBytecodeFromCache()`/`loadBytecodeFromFile()`, `cache.c`):

```
psb3ReadChunk()            ; CODE/LINE/CONS/BMAP/PROC/TYPE sections, as before
pscalLinkGlobalSlots()     ; NEW: resolves GET_GSLOT/SET_GSLOT/GET_GSLOT_ADDRESS/
                           ; DEFINE_GLOBAL_SLOT name-index operands to slot indices,
                           ; rewriting CODE in place; builds global_slot_*
pscalVerifyBytecodeChunk() ; unchanged in spirit, but now validates the
                           ; *linked* (slot-indexed) form -- see below for why
```

**Why linking runs before verification, not after.** The compiler emits
these four opcodes with a *constant-pool name index* in the operand
position their `'s'` spec letter documents (Chapter 3) — the same position
and width the final slot index will occupy, so the link step's rewrite
never changes an instruction's length or shifts any later offset. The
verifier's job for a `'s'`-spec operand is to check `slot <
chunk->global_slot_count`; that check is meaningless before linking has
even established what `global_slot_count` is. So linking must complete
first, and by construction it only ever writes slot values in
`[0, global_slot_count)` that it assigned itself — the *only* way a
malformed `.bc` can attack this operand position is by supplying an
out-of-range *name* index before linking, which the link step itself
rejects defensively (bounds-checking against `constants_count`, since it
runs ahead of the verifier and cannot yet trust that index is in range).
This is exactly the same posture the section-directory validation in
§2.1 already takes for data consumed ahead of the verifier.

**Why this doesn't reopen the self-modifying-code question (Phase 2a,
goal G2).** The rewrite happens once, at load time, on a plain malloc'd
buffer, strictly before `pscalProtectChunkCode()` (§1.2/Chapter 4) ever
`mprotect`s it `PROT_READ` — that call happens later, in
`interpretBytecode()`'s prologue, after linking has already completed for
every path into it. It is a linker relocation pass over freshly loaded (or
freshly compiled) bytecode, not runtime self-modification of code that is
already executing.

**Fresh-compile path.** `compileASTToBytecode()` (`compiler.c`) deliberately
does **not** call `pscalLinkGlobalSlots()` before returning, even though its
output chunk needs linking before it can execute GET_GSLOT/SET_GSLOT
correctly. The reason is the cache: each frontend's `main.c` calls
`saveBytecodeToCache()` on `compileASTToBytecode()`'s direct output
immediately after compiling, and that saved `.bc` must hold the *pre-link*
(name-indexed) form — otherwise a later cache hit would run
`pscalLinkGlobalSlots()` a second time on already-linked bytecode,
misinterpreting resolved slot indices as fresh name indices (a real bug
caught during this phase's own testing: small in-range slot numbers are
frequently, but not always, valid-but-wrong constant-pool indices, so the
symptom was a confusing downstream failure, not an obvious load error).
Each frontend's `main.c` therefore calls `pscalLinkGlobalSlots()` itself,
exactly once, immediately after `saveBytecodeToCache()` and before
`interpretBytecode()` — safe to call unconditionally regardless of whether
the chunk came from a fresh compile or a cache hit, since the function is
idempotent (`chunk->globals_linked` short-circuits a second call).

**LINE** (`writeLinesSection`/`readLinesSection`): a **varint run-length
table**, replacing PSB2's per-code-byte `int[]` (4 bytes of debug info per
code byte, regardless of run length). Encoding is `[varint run_count]`
followed by `run_count × (pc_delta:uvarint, line_delta:svarint)` pairs: the
first run's `pc_delta` is its absolute pc (normally 0), the first run's
`line_delta` is its absolute line number, and every subsequent run is
relative to the previous run's `(pc, line)`. The reader expands this back
into the same flat per-code-byte `chunk->lines[]` array every other part of
the codebase already expects (the disassembler, runtime error reporting) —
only the on-disk shape changed, not the in-memory model.

**CONS** (`writeConstSection`/`readConstSection`): `[varint constants_count]`
followed by that many `Value` records via `writeValue()`/`readValue()`. Each
`Value` is tagged by its `VarType` (`u32le`) followed by a type-specific
payload, all little-endian:

| Type tag | Payload |
|----------|---------|
| `TYPE_INTEGER`/`WORD`/`BYTE`/`BOOLEAN`/`INT8`/`INT16`/`INT64` | `i_val` as `u64le` |
| `TYPE_UINT8`..`UINT64` | `u_val` as `u64le` |
| `TYPE_FLOAT` | `f32_val` as `u32le`-encoded IEEE754 bits |
| `TYPE_REAL` | `d_val` as `u64le`-encoded IEEE754 bits |
| `TYPE_LONG_DOUBLE` | its value in C's hexadecimal form (`0x1.8p+1`) as a varint-length-prefixed byte string (see below) |
| `TYPE_CHAR` | `c_val` as `u32le` |
| `TYPE_STRING` | presence byte (`0`/`1`; distinguishes NULL from empty), then if present a varint-length-prefixed byte string; `2` stands for a Pascal `string[N]` in an array, with N (`varint`, 1 to 255) in front of the byte string |
| `TYPE_NIL` | nothing |
| `TYPE_ENUM` | varint-length-prefixed name, then `ordinal` as `i32le` |
| `TYPE_SET` | `set_size` as `i32le`, then that many `u64le` members |
| `TYPE_ARRAY` | `dims` as `i32le`, `element_type` as `u32le`, per-dim `(lb, ub)` as `i32le` pairs, then elements recursively via `writeValue` |
| `TYPE_POINTER` | delegated to `writePointerValue`/`readPointerValue`, a kind byte: 0=no pointer object, 1=embedded `ShellCompiledFunction`, 2=owned C string, 3=opaque address, 4=nil pointer followed by its base type AST (`writeAst`, a single `0` byte when untyped) |
| `TYPE_CURRENCY` | its raw `bits` (a scaled Int64) as `u64le` |
| `TYPE_RECORD` | `writeRecordValue`/`readRecordValue`: presence byte, `field_count` `u32le`, `pack_align` `u8`, overlay flag `u8`; with an overlay its `active` `i32le`, `nbytes` and `nfields` `u32le`, `nfields` offsets and sizes (`i32le`) and the bytes; then per field a name (presence byte + varint string), `declared_type` `u32le`, `slot_index` `i32le`, `variant_shared` `u8`, `variant_section`/`variant_arm`/`overlay_index` `u16le`, its type (`writeAst`), and `owner` `i32le`: an earlier field whose storage it shares, or `-1` followed by the field's value |

An array stores as many elements as the product of its dimension spans, and
none when it has no dimensions: an empty dynamic array such as Aether's `[]`
(`makeEmptyArray`: `dims` 0, bounds `0..-1`). The writer, reader and
integrity hash share that count (`arrayCodecElementCount`). The reader used
to expect one element for a dimensionless array, so every later constant was
read one value late, the section ran out of bytes, and a chunk that pooled
`[]` never loaded from the cache. An array's `is_dynamic` flag and element
type are not stored.

Kind 3 reads back with `OPAQUE_POINTER_SENTINEL` as its base type, which the
VM dereferences as an AST when it reaches field access through the pointer.
Format 3 wrote every nil pointer that way, so an Aether array-of-records
literal crashed on its cached run. Kind 4 keeps a nil pointer's type as an
AST copy, as the TYPES section stores types; the copy lives for the process,
like the program AST in a fresh compile.

A reader that rejects a file records why: which section, which constant, and
the byte offset (`pscalCacheLastLoadError()`). `pscalvm` and `pscald` print
the reason. A frontend prints `Warning: rejecting unreadable cached bytecode`
when a cache entry's header and `META` parse but its body does not, since
that means the writer and reader disagree. With `--verbose` it prints
`Cache miss: <reason>` for every recompile.

A `long double` has 53, 64 or 113 bits of digits, by the machine: Apple's are
plain doubles, x86-64 Linux has 80-bit numbers and ARM Linux 128-bit ones.
`TYPE_LONG_DOUBLE` is therefore stored as text (`%La`), which keeps all of
them and is read on any machine, rounded where it has fewer. Up to format 8
it was stored as a `double`, so a constant lost digits on Linux.

Kind 1 of `writePointerValue` (an embedded `ShellCompiledFunction`, used by
exsh's compiled shell functions) recurses through the *same* six section
writers (`writeChunkCoreInline`) sequentially into the surrounding buffer,
with no directory of its own — it's never loaded standalone or randomly
addressed, so it doesn't need the top-level container's per-section
addressing. `readPointerValue()` runs `pscalLinkGlobalSlots()` then
`pscalVerifyBytecodeChunk()` (§5.5 of `Docs/pscal_vm2_plan.md`) on this
nested chunk immediately after deserializing it, exactly as the top-level
loaders do for the outer chunk — a malformed embedded closure fails the
whole load rather than surfacing as undefined behavior the first time the
closure is invoked (security fix, 2026-07-05). The link step here is
effectively a no-op walk in practice: exsh's own codegen never emits
`GET_GSLOT`/`SET_GSLOT`/`DEFINE_GLOBAL_SLOT` (shell variables go through
`CALL_HOST`/`CALL_BUILTIN` instead, being creatable at runtime), but running
it unconditionally keeps "every chunk is linked before it's verified" true
without a special case for this one nested path.

**BMAP** (`writeBmapSection`/`readBmapSection`): `[varint builtin_map_count]`,
then that many `(orig_idx:uvarint, lower_idx:uvarint)` pairs restoring
`chunk->builtin_lowercase_indices` (unchanged semantics from PSB2: pairs a
builtin-name string constant with its lowercased copy), then a `u64le`
fingerprint — an FNV-1a hash of the referenced lowercase names (plan §5.2/§9:
"ordered hash of the (name, id) pairs actually referenced by the chunk's
BMAP, not the whole registry"). **This phase computes and stores the
fingerprint but does not act on it**: an early prototype resolved each
builtin to its current numeric id at write time (`getVmBuiltinID()`) to
populate `chunk->builtin_resolved_ids` on a fingerprint match, skipping
per-call-site name resolution — but calling that resolver from
`saveBytecodeToCache()`, which runs before `interpretBytecode()` has
finished bringing up VM/extension-builtin state, was observed to corrupt
unrelated VM state (it surfaced as nil-valued upvalues in a Pascal
closure regression test). `chunk->builtin_resolved_ids` is therefore left
`NULL` after loading, exactly as PSB2 always left it, and vm.c's existing
per-call-site lazy resolve-by-name path runs unchanged for every loaded
chunk. A future phase can revisit the wholesale-trust optimization once the
id lookup can be made safe this early in the load path.

**PROC** (`writeProcsSection`/`readProcsSection`): `[varint proc_count]`
then `proc_count` procedure entries (recursing into nested-procedure scopes
exactly as PSB2 did, just with LE/varint primitives): varint-length-prefixed
name, `bytecode_address` (`i32le`), `locals_count` (`u16le`),
`upvalue_count` (`u8`), `type` (`u32le`), `arity` (`u8`), `has_enclosing`
(`u8`: 0 for a routine that stands alone, 1 for one declared inside another,
2 for one that belongs to another but is kept with those that stand alone)
plus, unless it is 0, the varint-length-prefixed names of the routines around
it, outermost first with a line feed between (since format 9: before, only the
name of the nearest one, and two routines `a` and `b` that each have an `x`
with a `y` in it got both `y` into the `x` of one of them), then
`upvalue_count × (index:u8, isLocal:u8, is_ref:u8)` (bit 0 of `isLocal` is
the flag; bits 1..7 are the high bits of the index, for a local slot behind
255), then (format 7) a
routine flags byte (bit 0: virtual method) and the routine's parameter
nodes: `[u8 count]` and per parameter `node type (u16le), var_type (u32le),
name count (u8), by_ref (u8)` and its type node by name (presence byte, node
type, var type, token, and for a pointer or array type its target the same
way). The CALL handlers coerce arguments by these, and a record's layout
gives it a vtable slot when one of its methods is virtual. Immediately after, in
the same section, `[varint const_sym_count]` then that many
`(name, type:u32le, value)` const-global-symbol entries. These two are
bundled into one section (rather than a standalone 8th section) since the
plan's PSB3 layout names exactly seven sections.

**TYPE** (`writeTypesSection`/`readTypesSection`): `[varint type_count]`
then that many `(name, typeAST)` pairs, where `typeAST` is a full AST
subtree via `writeAst`/`readAst` — unchanged shape from PSB2 (node type,
var type, a flags byte, token, `i_val`, left/right/extra, children; since
format 8 a token's text is followed by a second varint-length-prefixed
string, the identifier's source spelling or empty), just
re-expressed with LE/varint primitives instead of raw host-native `fwrite`.

**GVAR** (`writeGlobalVarsSection`/`readGlobalVarsSection`, format 7,
optional): `[varint count]` then that many `(name, type:u32le, typeAST)`
entries for the variables the compiler entered in the global table itself,
with no `DEFINE_GLOBAL_SLOT` in the code: a Pascal unit's interface variables
and the exception globals a raising unit adds. It is read after TYPE, so each
is re-entered with `insertGlobalSymbol` against resolvable types. A run
straight after the compile finds them already in the table; `pscalvm` and a
bundled executable (Docs/bundled_executables.md) need this section.

**META** (`writeMetaSection`/`readMetaSection`, cache-only): `source_hash`
and `combined_hash` as `u64le` (unchanged FNV-1a integrity hashes, computed
over the in-memory chunk — entirely unaffected by the container format
change), then a varint-length-prefixed absolute source path. Loading from
the cache reads this section first to validate the source hash and path
before trusting the rest of the file; `loadBytecodeFromFile` (explicit `.bc`
execution) never looks for `META` at all.

**FILE** (`writeFileSection`/`readFileSection`, optional): the files the code
comes from — units, imported modules, included files. `LINE` counts within
the file an instruction was written in, and this section tells which file that
is, so that a run-time error in a unit is reported with the unit's name and
line. `[varint path_count]` and that many varint-length-prefixed paths, then
`[varint span_count]` and that many `(start_delta:uvarint, file:uvarint)`
pairs in code order: how far the span starts behind the start of the one
before, and which path it belongs to, counted from 1; 0 is the program's own
file, as is the code in front of the first span. The cache keeps whole paths.
Explicit `.bc` files and bundled executables keep only each file's name, as
their directories are those of the machine that compiled them. The Code
Explorer reads the same table (`files` in its `code` record).

### 2.3 The Compilation Pipeline: `pscaljson2bc`

Unaffected by the PSB3 container change — the AST-JSON stage is the seam
between the thin frontends and the shared backend, entirely upstream of
serialization. Every frontend can emit its parsed+annotated AST as JSON
(`--dump-ast-json`, implemented by `dumpASTJSON()` in `ast.c`), and
`pscaljson2bc` — sources in the umbrella repo at `src/tools/json2bc.c` +
`src/tools/ast_json_loader.c`, linked against `pscal_core_static` — turns
that JSON back into bytecode using the same `compileASTToBytecode()` +
`finalizeBytecode()` pipeline every frontend uses, then writes it out
through the same `saveBytecodeToFile`/`psb3Write` path documented above. The
loader refuses a tree no frontend writes, with its line and column. The tree is
one source file's: the code of units and imported modules is not in it (see
`components/pscal-core/docs/pscaljson2bc.md` for what that rules out). For any
other language than Pascal pass `--frontend`.

```
build/bin/pascal --dump-ast-json prog.pas | build/bin/pscaljson2bc -o prog.bc
build/bin/pscalvm prog.bc
```

### 2.4 Worked Example: Source → JSON → Bytecode → Execution

Input (`add2.pas`):

```pascal
program Add2;
var a, b: integer;
begin
  a := 2;
  b := 40;
  writeln(a + b);
end.
```

Pipeline actually run against the current tree:

```
$ build/bin/pascal --dump-ast-json add2.pas > add2.json
$ build/bin/pscaljson2bc -o add2.bc add2.json               # 280-byte PSB3 file
$ build/bin/pscalvm add2.bc
42
```

Header + section directory (`xxd add2.bc`, first 96 bytes; regenerated post
VM 2.0 Phase 2b — `format_ver` 3, explained below. A current build writes
`0900` there, format 9, §2.1):

```
00000000: 3342 5350 0300 0900 0000 0000 0600 0000  3BSP............
          └magic┘ └fmt=3┘└vm=9┘└flags──┘└count=6┘
00000010: 434f 4445 5800 0000 3300 0000 4c49 4e45  CODE offset=0x58=88 len=0x33=51  LINE
00000020: 9000 0000 0300 0000 434f 4e53 9800 0000  offset=0x90=144 len=3            CONS offset=0x98=152
00000030: 6100 0000 424d 4150 0001 0000 0b00 0000  len=0x61=97                      BMAP offset=0x100=256 len=11
00000040: 5052 4f43 1001 0000 0200 0000 5459 5045  PROC offset=0x110=272 len=2      TYPE
00000050: 1801 0000 0100 0000 ...                  offset=0x118=280 len=1
```

Six sections (no `META` — this is an explicit `.bc` file written by
`saveBytecodeToFile`, not a cache entry). `format_ver` 3 (was 2) is the VM
2.0 Phase 2b bump: no section shape changed, but the opcode retirements
below make a stale Phase-2a-vintage `.bc`'s CODE bytes structurally
valid-looking yet no longer executable — see §2.1/§2.2 for why that alone
justifies a format bump with no shape change.

Disassembly (`pscaljson2bc --dump-bytecode-only add2.json`):

```
Offset Line Opcode           Operand  Value / Target (Args)
------ ---- ---------------- -------- --------------------------
0000    0 CONSTANT            1 'nil'
0002    | DEFINE_GLOBAL_SLOT Slot:0   'myself' Type:POINTER ('')
0008    | DEFINE_GLOBAL_SLOT Slot:1   'a' Type:INTEGER ('integer')
0014    | DEFINE_GLOBAL_SLOT Slot:2   'b' Type:INTEGER ('integer')
0020    | PUSH_IMM_I8         2
0022    | GET_GSLOT_ADDRESS    1 'a'
0025    | SWAP
0026    | SET_INDIRECT
0027    | PUSH_IMM_I8        40
0029    | GET_GSLOT_ADDRESS    2 'b'
0032    | SWAP
0033    | SET_INDIRECT
0034    | CONST_1
0035    | GET_GSLOT           1 'a'
0038    | GET_GSLOT           2 'b'
0041    | ADD
0042    | CALL_BUILTIN_PROC   181 'write' (2 args)
0048    | HALT

Constants (10):
  0000: STR   "myself"    0001: NIL          0002: STR   ""
  0003: STR   "a"         0004: STR   "integer"
  0005: STR   "b"         0006: INT   2      0007: INT   40
  0008: INT   1           0009: STR   "write"
```

`DEFINE_GLOBAL_SLOT` is one byte longer per declaration than the retired
`DEFINE_GLOBAL` was for these three names (always `slot:u16` now, where
`DEFINE_GLOBAL` used a narrow `name:u8` for name indices under 256, as all
three here were): `myself`/`a`/`b` cost 6/6/6 bytes instead of 5/5/5, +3
bytes total. `GET_GSLOT` is one byte *shorter* than the retired `GET_GLOBAL`
per occurrence (`op slot:u16` = 3 bytes vs. `op name:u8 cache_id:u16` = 4),
−2 bytes for the two occurrences of `a`/`b`. `GET_GSLOT_ADDRESS` is one byte
*longer* than the retired `GET_GLOBAL_ADDRESS` per occurrence (`op slot:u16`
= 3 bytes vs. `op name:u8` = 2, since the slot form has no narrow variant —
see Chapter 3 §3.0 for why), +2 bytes for its two occurrences. Net: CODE
grows by exactly 3 bytes (48→51) for this program, matching the section
directory above. See `Docs/pscal_vm2_plan.md` §5.7 and Chapter 3 §3.0/§3.3
for the full mechanism (the load-time link step that resolves each `slot`
operand, and why the compiler emits a name index there rather than ever
choosing a slot number itself).

This particular program has no jumps, so it doesn't show off VM 2.0 Phase
1c's widened operand encodings — see Chapter 3 for the current opcode page,
where `JUMP`/`JUMP_IF_FALSE` now carry a 4-byte (`i32`) relative
displacement (was `i16`) and `CALL`/`THREAD_CREATE` now carry a 4-byte
(`u32`) code address (was `u16`), so a single chunk's code section is no
longer capped at 64KB of addressable jump/call targets. Both changes ride
this format epoch because they alter the code-stream encoding itself, not
just the container around it.
