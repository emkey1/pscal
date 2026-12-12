# Build 35: which Free Pascal parity builtins each front end sees (proposal, revision 2)

Status: **approved by the owner on 2026-12-12 and implemented** (section 9).
The owner approved decisions 1 to 6 of section 8 as written, with Aether's four
builtins released as Aether 1.2.1, and asked for every new builtin to be
assessed for the effect table and for the critical-section routines to be
tested outside Pascal.

Revision 1 kept everything Pascal-only. The owner rejected that. This revision
asks, builtin by builtin, whether each one fills a real gap in each language.

Inventory taken at umbrella `origin/main` 4f1508769 (2026-12-12), where the
component pins equal their branch tips: pscal-core a35ce84, pascal 662cfd8,
clike f8427d1, rea 9013146, aether 75ba9a30, exsh e363eeb. The Pascal parity
session is still landing work, so anything after a35ce84 / 662cfd8 is not in
this list. Range covered: pscal-core `a885e26^..a35ce84` (2026-12-10 onward;
`builtin.c` saw no parity work between 2026-12-01 and 2026-12-09), umbrella
`lib/pascal` since 2026-12-09.

## 1. How exposure works today (checked in the code)

- `vmBuiltinDispatchTable` (pscal-core `src/backend_ast/builtin.c`) is
  append-only: the id is the index and is baked into bytecode. All 91 new
  entries were appended at the end.
- `languageOnlyBuiltins[]` gives a name a mask of `LANG_BIT(FRONTEND_KIND_*)`.
  `vmBuiltinHiddenFromFrontend(id)` hides an id from every front end kind
  (Pascal, Rea, Aether, CLike, **and the shell**) whose bit is not set.
  `isBuiltin`-style lookups and `getBuiltinIDForCompiler` return "no builtin"
  for a hidden id, and `getVmBuiltinHandlerById` returns NULL, so a hidden name
  is free for user identifiers in that language. A thread with no front end
  (a program's worker) sees all ids, which is harmless because ids are resolved
  at compile time.
- `registerBuiltinFunctionUnlocked("Name", decl, NULL)` puts the display name
  in the shared compile-time registry for every front end; the hiding above is
  what keeps it out of the others. (This is the trap in the
  `vm-builtin-display-name-namespace` note: a name that is *not* in
  `languageOnlyBuiltins` enters every language and can shadow a Pascal or CLike
  variable.)
- Effects: `kEffectClassifiedNames[]` seeds effect masks; an unlisted name is
  `FX_PURE`.

**Every one of the 91 new dispatch entries has a `LANG_BIT(FRONTEND_KIND_PASCAL)`
entry.** So today: callable from Pascal only; invisible to CLike, Rea, Aether and
exsh. The Pascal library units and predefined constants are Pascal source /
Pascal semantic-pass items and have never been visible elsewhere. None of the new
routines are ExtBuiltins, so `--dump-ext-builtins` output and Aether's generated
builtin appendix are unchanged (the parity session's notes say the same of Pred).

## 2. Inventory

### 2a. VM builtins (all Pascal-only today)

| Group | Names | What it does |
|---|---|---|
| Ordinal/string | `pred`, `frac`, `concat`, `lo`, `hi`, `hexstr`, `binstr` | FPC System routines |
| Program control | `runerror`, `assert` | run-time error N / assertion with message |
| Files/text | `seek`, `filepos`, `fileread`, `eoln`, `seekeof`, `seekeoln`, `settextbuf` | typed-file positioning, text-file line tests, buffer hint |
| Memory | `getmem`, `allocmem`, `freemem`, `fillchar` | raw blocks and byte fill over Pascal values |
| Clock | `gettickcount64` | ms tick, Int64 |
| Bits | `bsf{byte,word,dword,qword}`, `bsr{…}`, `rol{…}`, `ror{…}`, `sar{shortint,smallint,longint,int64}`, `popcnt`, `swapendian` | FPC bit routines, width in the name |
| Threads | `getcurrentthreadid`, `waitforthreadterminate`, `closethread`, `threadswitch` | FPC thread API over VM threads |
| Threads (compiler-lowered, no dispatch entry) | `beginthread`, `init/enter/leave/donecriticalsection` | compiled to spawn and mutex opcodes when the front end is Pascal; see 7b |
| Atomics | `interlocked{increment,decrement,exchange,exchangeadd,compareexchange}` and the same with `64` | atomic ops on a Pascal variable |
| PChar | `strpas`, `strlen`, `strcopy`, `strpcopy`, `strlcopy`, `strplcopy`, `strcat`, `strcomp`, `stricomp`, `strlcomp`, `strlicomp`, `strend`, `strscan`, `strpos`, `strupper`, `strlower`, `strnew`, `stralloc`, `strdispose` | Strings-unit routines over `^Char` C strings |
| Compiler-internal | `__pas_try_enter/leave`, `__pas_raise_check/unwind`, `__pas_format_field`, `__pas_md5_into`, `__pas_element_pointer`, `__pas_value_array`, `__pas_to_pointer`, `__pas_pointer_value`, `__pas_interior_refs`, `__pas_overflow_checks`, `__pas_addr_one_past`, `__pas_to_pchar`, `__pas_pchar_to_string` | emitted by the Pascal compiler only |

### 2a'. Landed after the inventory commit (pscal-core 9e2aedd, Pascal-only)

| Group | Names | What it does |
|---|---|---|
| String compare | `comparestr`, `comparetext`, `ansicomparestr`, `ansicomparetext` | SysUtils: <0/0/>0 over two plain strings, case-sensitive or not |
| Errors | `syserrormessage` | SysUtils: the text of an OS error number |

### 2b. Pascal library units (umbrella `lib/pascal`, copied to pascal's `lib/pascal`)

- **Math** (new): ArcTan2, Ceil64, Floor64, Cot/Cotan, Csc, Sec, angle
  conversions (DegToRad … RadToCycle), EnsureRange, InRange, Hypot, IntPower,
  Ldexp, Log2, LogN, Sign, RandomRange, Min/MaxValue, Min/MaxIntValue, Sum,
  SumInt, SumOfSquares, Mean, Variance, StdDev, PopnVariance, PopnStdDev,
  SquaredDeviations, Get/SetPrecisionMode (+ `TFPUPrecisionMode`).
- **SysUtils** (extended): StrToInt/Int64/Float/Curr (+Def, Try…), FloatToStr,
  CurrToStr, IntToHex, BoolToStr/StrToBool, SameText, SameValue, IsZero, IsNaN,
  IsInfinite, Now/Date/Time, Encode/DecodeDate/Time, DayOfWeek, DateToStr,
  TimeToStr, DateTimeToStr, FormatDateTime, GetLocalTime, GetTempDir,
  DeleteFile (+ `TDateTime`, `TSystemTime`).
- **StrUtils** (new): Numb2USA.
- **md5** (new): MD5String/File/Print/Match, MDString/File/Print/Match,
  CheckVersion (+ `TMDDigest`, `TMDVersion`).
- **Strings** (new, empty marker; the routines are the PChar builtins above).

### 2c. Predefined Pascal identifiers (pascal `src/Pascal/semantic.c`)

`LineEnding`, `sLineBreak`, `MaxInt`, `MaxLongint`, `ErrOutput`, `ExitCode`;
types `Currency`, `PChar`, `ShortString`, `Single`.

### 2d. Defect found while inventorying (needs fixing regardless)

These are unlisted in `kEffectClassifiedNames[]` and therefore `FX_PURE`, though
they touch files, process state, threads or shared memory: `seek`, `filepos`,
`settextbuf`, `runerror`, `assert`, `getcurrentthreadid`, `closethread`,
`threadswitch`, the ten `interlocked*`, `getmem`/`allocmem`/`freemem`,
`strnew`/`stralloc`/`strdispose`. Only `gettickcount64`, `fileread`, `eoln`,
`seekeof`, `seekeoln`, `waitforthreadterminate` and `__pas_md5_into` are
classified. Harmless while they are Pascal-only (effect checks are an Aether
feature), but wrong data and a precondition for exposing any of them elsewhere.
Proposed fix: add them (`FX_IO` for file ones, `FX_PROC` for runerror/assert and
threads, the concurrency mask for interlocked), with a unit test.

## 3. What the other front ends already have (checked)

- **CLike and Rea already use Pascal's general builtins by their VM names**:
  `succ`, `ord`, `chr`, `inc`/`dec`, `copy`, `pos`, `length`, `inttostr`,
  `trunc`/`round`, `assign`/`reset`/`eof`, `new`/`dispose`, `getticks`,
  `realtimeclock`, and `spawn`/`join`/`mutex`/`lock`. CLike's docs and Rea's docs
  say a program "can call any PSCAL VM builtin". They share the compiler's
  by-reference handling of builtin arguments in `compiler.c`, so `inc(x)` and
  `assign(f, ...)` work there. For CLike and Rea the starting question is
  therefore whether a builtin fits a C-like language, not whether to open
  Pascal's set at all.
  - CLike renames a few C names before lookup (`clikeCanonicalBuiltinName` in
    `clike/src/clike/builtins.c`: `strlen`→`length`, `itoa`→`str`,
    `exit`→`halt`, `remove`→`erase`, `toupper`→`upcase`). That is the existing
    place for "include under a C name".
  - Neither language has atomics, a current-thread id, a popcount or rotate
    routine, or binary or fixed-width hex text. CLike has `<<`, `>>`, `&`, `|`
    and `^`. Rea's lexer has shift tokens, but its reference documents no bit
    operators.
  - `pred` is hidden from CLike and Rea while `succ` is visible: an
    inconsistency.
- **Aether** names its builtins its own way (`aliasBuiltinName`, plus type and
  arity tables keyed on engine names).
  - It has `clock_ms`, which is wall-clock milliseconds since 1970. It has no
    monotonic clock, so a timing taken across a clock change is wrong.
  - It has `int_to_text`, which is decimal only: no hex or binary text.
  - It has bitwise operators on 64-bit `Int`, with no popcount.
  - `@pre`/`@post` contracts do the work of `assert`.
  - Tasks run builtins and share no mutable state, so threads and atomics have
    nothing to act on.
  - It has no pointers or Pascal file variables.
- **exsh**: a VM builtin the shell can see is a **bare command**.
  `shell_execution.inc` (around line 5209) calls `getVmBuiltinHandler(cmd_name)`
  before it runs anything from PATH. Exposing `hi`, `assert`, `seek` or `concat`
  to the shell would therefore shadow programs and scripts of those names, which
  breaks the bash-superset rule. The other route, `builtin NAME args`, reaches the
  same handlers. Bash already covers the useful ground with `$(( ))` bit
  arithmetic, `printf %x` and `$EPOCHREALTIME`.
- **Collision check.** None of the candidate names is used as a call in the
  tree's 116 `.cl`, 84 `.rea` or 3,403 `.aether` files, apart from one Rea test
  method `hi()`, and methods are namespaced. The memory note on display names
  records that CLike and Rea let a program's own routine win over a builtin of
  the same name (Pascal does too, per its reference). Section 6 adds a test for
  each included name to pin that down.
- **Mechanism.** Including a builtin for CLike or Rea means adding
  `LANG_BIT(FRONTEND_KIND_CLIKE)` and/or `LANG_BIT(FRONTEND_KIND_REA)` to its
  `languageOnlyBuiltins` entry. It needs no dispatch-table change and changes no
  bytecode ids. An Aether inclusion also needs the Aether alias, type and arity
  entries, and the engine name keeps Pascal's bit only.

## 4. Recommendation per front end

### Pascal: include everything (as now)

FPC parity is the owner's rule. `__pas_*` stay compiler-internal.

### CLike

| Builtins | Rec. | Reason |
|---|---|---|
| `pred` | **include** | `succ` is already there; hiding `pred` alone is an accident of history |
| `frac` | **include** | completes the `trunc`/`round` set CLike already has |
| `hexstr`, `binstr` | **include** | no fixed-width hex or any binary text today; `printf("%x")` does not zero-pad to a digit count or do base 2 |
| `popcnt`, `rol*`/`ror*`, `bsf*`/`bsr*`, `swapendian` | **include** | C has no popcount or rotate operator, and hash, checksum and bitboard code needs them. The width in the name matches CLike's sized ints |
| `assert` | **include** | C programmers expect `assert(cond)`, and no `.cl` file defines one. The handler takes only a `Boolean` today: confirm a CLike comparison yields one, or accept an integer condition |
| `interlocked*` (10) | **include** | CLike has threads and mutexes but no atomics. Call as `interlockedincrement(&n)` or through the by-ref argument path. The expression path in `compiler.c` (~line 14519) is limited to `frontendIsPascal()` and must be opened |
| `getcurrentthreadid`, `threadswitch` | **include** | thread id for logs; a yield. Neither has an equivalent |
| `sar*` | exclude | `>>` on a signed int already shifts arithmetically (to confirm in the tests) |
| `lo`, `hi` | exclude | `lo`/`hi` are the classic binary-search variable names; `x & 0xFF` and `>>` do the job |
| `concat` | exclude | `+` joins strings |
| `runerror` | exclude | Pascal's error-code model; CLike has `exit(n)` |
| `seek`, `filepos`, `fileread`, `settextbuf` | exclude | they act on Pascal typed or untyped files and FPC handles, which CLike cannot declare |
| `eoln`, `seekeof`, `seekeoln` | exclude | Pascal's `Read`-loop idioms; CLike reads with `scanf` |
| `getmem`, `allocmem`, `freemem`, `fillchar` | exclude | Pascal typed-pointer and var semantics: `GetMem(size)` gives one VM cell, not bytes, so it would mislead anyone expecting `malloc`/`memset` |
| `comparestr`, `comparetext` | **include under C names** | `strcmp` → `comparestr` and `strcasecmp` → `comparetext` in `clikeCanonicalBuiltinName`, as `strlen` → `length` already is. They take plain strings, so they fit CLike strings, and they fix the tutorial's `strcmp` (7c). Check that the sign convention matches C (<0/0/>0) |
| `syserrormessage` | **include under a C name** | `strerror(errno)` → `syserrormessage`; CLike has no error-text routine |
| `ansicomparestr`, `ansicomparetext` | exclude | the same as the two above for ASCII; one spelling is enough |
| `gettickcount64` | exclude | `getticks` and `realtimeclock` exist |
| `waitforthreadterminate`, `closethread` | exclude | `join` covers them |
| PChar `str*` (19) | exclude for build 35 | they take arrays of Char or pointers, not CLike string values; `strlen` is already mapped to `length`; C's names differ (`strcmp`, not `strcomp`). A C-string story for CLike is its own design (decision 4) |
| `__pas_*` | exclude | compiler plumbing |

Side finding: `clike/docs/clike_tutorial.md` line 152 calls `strcmp`, which CLike
does not have.

### Rea

| Builtins | Rec. | Reason |
|---|---|---|
| `pred`, `frac` | **include** | as CLike: `succ`/`trunc`/`round` are already there |
| `hexstr`, `binstr` | **include** | no hex or binary text builtin |
| `popcnt`, `rol*`/`ror*`, `bsf*`/`bsr*`, `swapendian` | **include** | no equivalents. Rea's reference should also document its bit operators, which the lexer has |
| `assert` | **include** | familiar from Java/C#; Rea has real `bool`s, so the handler fits as is |
| `interlocked*` (10) | **include** | Rea has `spawn`/`join`/`mutex` but no atomics. Rea has no `&`, so this needs the by-ref expression path opened for Rea (as for CLike) |
| `getcurrentthreadid`, `threadswitch` | **include** | as CLike |
| `comparestr`, `comparetext` | **include** | ordering of strings for sorting, case-sensitive or not; Rea has `==` only |
| everything else | exclude | the same reasons as CLike; PChar has no meaning in Rea at all |

### Aether: four builtins under Aether names, as one language release

| Builtins | Rec. | Reason |
|---|---|---|
| `gettickcount64` → `monotonic_ms()` | **include, renamed** | `clock_ms` is wall-clock time; timing needs a monotonic clock. Already `FX_CLOCK` |
| `hexstr`/`binstr` → `int_to_hex(n, digits)`, `int_to_bin(n, digits)` | **include, renamed** | text conversion today is decimal only. The names follow `int_to_text` |
| `popcnt` → `bit_count(n)` | **include, renamed** | Aether has bitwise operators but no popcount |
| `assert`, `runerror` | exclude | `@pre`/`@post` and run-time stops already do this |
| threads, atomics | exclude | tasks share no mutable state |
| `rol`/`ror`/`bsf`/`bsr`/`sar`/`swapendian`/`lo`/`hi` | exclude | `Int` is 64-bit only, so the width-named variants mostly lose their point; niche |
| `pred`, `frac`, `concat` | exclude | `n - 1`, `x - floor(x)` and `+` |
| PChar, memory, files | exclude | Aether has no such types |

Cost of the Aether set:
- a VERSION bump via `tools/bump_version.py` and a CHANGELOG entry;
- the alias, type and arity entries;
- the guide appendix regenerated from the standalone aether build;
- a check that the medium guide stays within its G1 cap (o200k ≤ 14,100).

The migration census is light: the change is additive, and no `.aether` file uses
these names.

### exsh: exclude all

| Builtins | Rec. | Reason |
|---|---|---|
| all | exclude | a visible VM builtin becomes a bare command ahead of PATH (section 3), so any of these names would shadow a program or script, against the bash-superset rule. Bash already has `$(( ))`, `printf %x` and `$EPOCHREALTIME`. If the bit or hex routines are wanted later, the safe form is a "reachable only through `builtin NAME`" visibility, which does not exist today |

### Units and predefined names (2b, 2c)

These are Pascal source and Pascal semantic-pass names, so they stay Pascal's.
Two exceptions are worth a later look:
- md5 has no value-returning builtin; the unit drives the internal
  `__pas_md5_into`. A shared `md5_text(s)` for CLike, Rea and Aether would be a
  new builtin, outside this list.
- CLike and Rea could take `lib/clike` / `lib/rea` ports of the Math helpers.
  That is library work, not exposure.

## 5. Documentation

### Done in this change (approved): Pascal

- `components/pascal/docs/pascal_language_reference.md`:
  - `Currency` and `PChar` rows in the type table;
  - integer overflow and `{$Q+}`;
  - a PChar paragraph with the 19 Str* routines;
  - `LineEnding`/`sLineBreak`;
  - the Math, StrUtils, md5 and Strings units, and the SysUtils date, time and
    Currency routines;
  - in the builtin list: `Eoln`/`SeekEof`/`SeekEoln`, `Input` redirection,
    `SetTextBuf`, `FileRead`, `GetMem`/`AllocMem`/`FreeMem`/`FillChar`, the bit
    routines and `GetTickCount`/`GetTickCount64`.

  Threads, `Interlocked*`, `Assert`, `RunError`, `Lo`/`Hi`, `HexStr`/`BinStr`
  and `Seek`/`FilePos` were already there. (Revision 1 understated this
  document's coverage.)
- `components/pascal/docs/pascal_overview.md`: the FPC System routines in the
  builtin list, the SysUtils additions, and a Math/StrUtils/md5/Strings
  section.
- `components/pscal-core/docs/pscal_vm_builtins.md`: a new "Language-only
  builtins" section listing every `languageOnlyBuiltins` entry by group, the
  CLike/Rea `strinsert`/`strdelete` included, and saying what hiding means.

Not changed:
- umbrella `Docs/threading.md`, which is about the worker pool; the FPC thread
  routines are covered in the Pascal reference.
- the comment above `languageOnlyBuiltins` in `builtin.c`, which is code and
  waits for the enabling change.

### Needed once section 4 is approved

| Front end | Files | What to add |
|---|---|---|
| CLike | `components/clike/docs/clike_language_reference.md` ("Built-in Functions", "Threading") | the included names, with C-flavoured examples; atomics under Threading. Also fix the `strcmp` call in `clike_tutorial.md` |
| Rea | `components/rea/docs/rea_language_reference.md` ("Built-in Routines", "Expressions and Operators"), `rea_programmers_guide.md` if it lists builtins | the included names; also document the bit operators the lexer already has |
| Aether | `components/aether/docs/aether_manual.md` (text, numbers, clock tables and the effect table), the appendix regenerated by `tools/gen_builtin_appendix.py` from the standalone build, `docs/guide_goldens.json` / `guide_stamps.json` if the guide changes, `CHANGELOG`, `VERSION` | `monotonic_ms`, `int_to_hex`, `int_to_bin`, `bit_count` |
| exsh | none | none |
| All | `components/pscal-core/docs/pscal_vm_builtins.md` | move the included names' language list from "Pascal only" to their new languages |
| Release | `RELEASE_NOTES_V.1R35.md` (to create) | the Pascal routines and units, and the per-language inclusions |

`--dump-ext-builtins` is unaffected, since none of these are ExtBuiltins.

## 6. Tests to add with the enabling change

- For each included name in CLike and Rea, one fixture: a call with the expected
  output, plus a program that defines its own routine of that name, to prove the
  program's own routine still wins (the `_own_sum` smoke rows are the pattern).
  CLike also checks that `assert` takes a comparison and that `>>` on a negative
  int keeps the sign (the reason `sar*` is left out).
- CLike and Rea `interlockedincrement` across two spawned threads (expected
  2×N), once the by-ref expression path is opened.
- Aether: suite cases for the four new names, and arity and type errors.
- Excluded names stay hidden: a CLike/Rea/Aether program that uses `hi`,
  `concat` and `strlen` as its own names, and an exsh function named `assert`.
- BeginThread and the critical-section names: a CLike program with its own
  `beginthread` routine (see 7b).
- An effect-mask unit test for the classifications in 2d.

## 7. Findings outside the per-language question

a. The effect table gap in 2d.

b. `beginthread` and the four `*criticalsection` entries in
`languageOnlyBuiltins` have no dispatch-table entry: the Pascal compiler lowers
them to opcodes, and only when `frontendIsPascal()`. The hiding check therefore
never applies to them. Their display names, registered for every front end,
may count as builtins in CLike, Rea and Aether. This is probably harmless,
because a program's own routine wins, but it is unverified; the test in
section 6 settles it.

c. `clike/docs/clike_tutorial.md` line 152 uses `strcmp`, which CLike lacks.

## 8. Decisions for the owner

1. **CLike and Rea get the same set:** `pred`, `frac`, `hexstr`, `binstr`, the
   bit routines except `sar*`, `assert`, the ten `interlocked*`,
   `getcurrentthreadid` and `threadswitch`, plus `comparestr`/`comparetext`.
   CLike additionally gets `strcmp`, `strcasecmp` and `strerror` as C names for
   `comparestr`, `comparetext` and `syserrormessage`. Recommend yes.
2. **Aether gets `monotonic_ms`, `int_to_hex`, `int_to_bin` and `bit_count`
   under those names, as one language release (VERSION bump) in build 35.**
   Recommend yes, if the medium guide stays within its G1 cap once the appendix
   is regenerated; otherwise the next Aether release.
3. **exsh gets none.** Recommend yes. A `builtin`-only visibility mode for exsh
   is a separate idea, for later if wanted.
4. **The rest of a C-string story for CLike** (`strncmp`, `strchr`, `strstr`
   over CLike strings, or the PChar routines over `char[]`): recommend after
   build 35, as its own design. `strcmp`/`strcasecmp` are covered by decision 1.
5. **C-style aliases for the atomics in CLike** (`atomic_fetch_add` …) through
   `clikeCanonicalBuiltinName`, as well as the FPC names: recommend no for now.
   The FPC names are descriptive, and an alias doubles what has to be
   documented.
6. **Fix 2d (effects) and verify 7b in build 35.** Recommend yes, under the "no
   release until issues are fixed" rule.

## 9. What was done (2026-12-12)

- **CLike and Rea** see the 37 names of decision 1 (`languageOnlyBuiltins` in
  pscal-core `builtin.c`); CLike also `syserrormessage` and the aliases
  `strcmp`, `strcasecmp`, `strerror`. A CLike program's own function of an
  aliased C name (`strcmp`, `strlen`, ...) now keeps its own definition.
  `assert` takes CLike's integer conditions. The `interlocked*` var-parameter
  rule in the shared compiler no longer requires Pascal.
- **BeginThread and the critical sections (7b)** are hidden by name from every
  front end but Pascal (they have no dispatch id to hide): Rea says "not in
  scope" and CLike "undefined function", tested in the Rea scope suite (`pascal_only_*`) and
  `FpcLoweredNames`. A language-only routine hidden from a front end also
  reports no effect there, so Aether's `assert(...)` keeps its SCOPE-001 hint.
- **Effect table (7a):** all 25 Pascal-only builtins were assessed. Effectful:
  `runerror`, `assert`, `getcurrentthreadid`, `closethread`, `threadswitch`,
  the ten `interlocked*` (FX_PROC), `seek`, `filepos`, `settextbuf` (FX_IO);
  the rest stay pure, listed in a comment by the table (heap, PChar, bit,
  radix and comparison routines). `FpcEffectClasses` pins each class.
- **Aether 1.2.1** (language 2026-12-12-1): `monotonic_ms` (FX_CLOCK),
  `int_to_hex`, `int_to_bin`, `bit_count`, with did-you-mean hints from the
  Pascal and C spellings; manual, CHANGELOG and builtin appendix updated.
- **Docs:** CLike and Rea language references, the per-language list in
  `pscal_vm_builtins.md`, and the rest of CLike's C-string work in the root
  `TODO` (decision 4).
