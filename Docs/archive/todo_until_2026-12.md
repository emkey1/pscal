# The TODO file until December 2026

As it was when a short new [TODO](../../TODO) replaced it.

---
Support goto? (done)

---
Plan to add CreateThread/WaitForThread and @ procedure pointers (Done)

Lexical support for @
Extend the lexer to recognize @ as a token representing the address-of operator.
Ensure it does not conflict with existing tokens.
Parser and AST updates
Modify the grammar to allow @Identifier as a primary expression that yields a pointer to a routine.
Add an AST node for addr-of expressions and ensure semantic checks confirm the identifier refers to a procedure/function.
Procedure-pointer type system
Introduce procedure/function pointer types (e.g., PHandler = function(data: Pointer): Integer).
Update type-checking logic so variables of these types can store and pass procedure addresses.
Symbol table & semantic analysis
Treat procedure declarations as first-class entities whose addresses can be taken.
Enforce matching signatures when assigning or passing procedure pointers.
Thread handle type
Define a built-in Thread type holding a runtime thread ID or handle.
Ensure thread handles can be stored in variables and passed around.
Built-in thread functions
Implement CreateThread(procPtr, argPtr) and WaitForThread(threadHandle) in the runtime VM.
CreateThread spawns a thread executing the provided routine with the supplied data pointer and returns a Thread handle.
WaitForThread blocks until the given handle completes.
Code generation adjustments
Emit bytecode or IR for addr-of expressions and procedure-pointer calls.
Support passing a pointer argument to threads and returning a result if needed.
Backward compatibility
Keep existing spawn/join APIs functional, possibly by internally mapping them onto the new primitives or leaving them untouched.
Testing
Add unit tests for @ operator semantics, procedure pointer assignments, and calls.
Write end-to-end tests demonstrating CreateThread/WaitForThread with data passing and synchronization.
Verify existing spawn/join tests still pass.
Documentation & examples
Update language reference to describe procedure pointers, @, and new threading functions.
Provide examples mirroring the sample SDLThreadedMandelbrot program to showcase usage.
This staged approach introduces address-of and procedure pointers, then layers a richer thread API atop the existing runtime without disrupting current programs.
---
Provide ability to query threads and thread states

---
Networking additions: (Done)

- Phase 1: Solid HTTP sync API (libcurl easy)
    - Sessions with keep-alive, headers map, redirects, timeouts.
    - Bodies to/from MStream or file; status + headers; basic auth.
    - Map curl errors to stable VM error codes.
- Phase 2: Async execution
    - Option A: Use threads under the hood (CreateThread/WaitForThread) returning Thread or HttpFuture handle.
    - Option B: libcurl multi + poll/select integration for true non-blocking; if chosen, add a simple event loop
(NetRunLoopStart/Stop, NetPoll) and Futures.
- Phase 3: TLS/security knobs
    - CA bundle/custom CA, client cert/key, hostname verification, pinning, proxies, HTTP/2.
- Phase 4: Reliability and ergonomics
    - Retry/backoff, rate-limiting, cookie jar, compressed responses, streaming uploads, progress callbacks,
cancellation.
- Phase 5: Sockets
    - TCP/UDP sockets, non-blocking, poll, DNS helpers; straightforward thin wrappers over BSD sockets.
- Phase 6: Higher protocols (optional)
    - WebSocket client (upgrade from HTTP), SSE streaming; consider libwebsockets for WS.
    - MQTT via libmosquitto (optional module).
- Phase 7: Tooling and docs
    - Unit tests with a tiny embedded HTTP server (or testcontainers) and golden-cases.
    - Examples: JSON API fetcher, file uploader, WebSocket echo, TCP echo client.
    - Troubleshooting guide for TLS/CA issues.
---
Add += and similar to Pascal Front End

---
New OOP front end.

### Rea: An Object-Oriented Language Specification

This document outlines a plan for implementing **Rea**, a new, object-oriented front end for the PSCAL Virtual Machine (VM). The language is designed for readability and ease of use while leveraging the VM's stack-based architecture and existing capabilities. The design builds upon concepts found in the existing C-Like and Pascal front ends to introduce a class-based programming paradigm.

***

### 1. Language Semantics and Features

The Rea language is a strongly typed, class-based, object-oriented language.

#### 1.1. Lexical Structure

* **Comments:** Supports single-line comments with `//` (contextually distinguished from integer division) and multi-line comments with `/* ... */`.
* **Identifiers:** Identifiers for variables, classes, and methods are case-sensitive. They must begin with a letter or an underscore and can be followed by any number of letters, digits, or underscores.
* **Keywords:**
    * **Data Types:** `int`, `int64`, `int32`, `int16`, `int8`, `float`, `float32`, `long double`, `char`, `byte`, `str`, `text`, `mstream`, `void`, `bool`.
    * **Class & Object:** `class`, `new`, `extends`, `this`, `super`.
    * **Control Flow:** `if`, `else`, `while`, `for`, `do`, `switch`, `case`, `default`, `break`, `continue`, `return`.
    * **Other:** `const`, `#import`.
* **Literals:** Integer, floating-point, character, and string literals will follow the C-Like language specification.

#### 1.2. Data Types

Rea uses the VM's primitive types but standardizes on 64-bit integer and floating-point types as the default for new development.

| Rea Keyword | VM Type | Description |
| :--- | :--- | :--- |
| `int` | `TYPE_INT64` | 64-bit signed integer. |
| `int32` | `TYPE_INT32` | 32-bit signed integer. |
| `int16` | `TYPE_INT16` | 16-bit signed integer. |
| `int8` | `TYPE_INT8` | 8-bit signed integer. |
| `float` | `TYPE_DOUBLE` | 64-bit floating-point number. |
| `float32` | `TYPE_FLOAT` | 32-bit floating-point number. |
| `long double` | `TYPE_LONG_DOUBLE` | Extended precision floating-point number. |
| `str` | `TYPE_STRING` | Dynamic-length string. |
| `bool` | `TYPE_BOOLEAN` | Boolean values (`true` and `false`). |
| `void` | `TYPE_VOID` | Absence of value (for procedures). |

#### 1.3. Object-Oriented Programming

* **Class Definition:** The `class` keyword defines a new type that can contain data fields and methods. Fields are declared like variables, and methods are defined like functions. A class is a pointer type, so a variable of a class type will hold a pointer to an object instance.
* **Constructors:** A special method with the same name as the class will serve as the constructor. It initializes the object's fields. A constructor will not have a return type.
* **Object Instantiation:** The `new` keyword will allocate memory for a new object on the heap and call the class's constructor. This will translate to a sequence of opcodes that handle memory allocation and initialization, leveraging the existing VM memory management.
* **Field and Method Access:** The dot `.` operator is used to access an object's fields and methods.
* **`this` and `super`:** The `this` keyword provides a reference to the current object instance within a method. The `super` keyword provides a reference to the parent class's constructor and methods, allowing for proper initialization and method overriding.
* **Inheritance:** The `extends` keyword will be used to create a subclass that inherits fields and methods from a parent class.
* **Polymorphism:** Method overriding will be supported. To implement this on the PSCAL VM, the compiler will generate a virtual method table (V-table) for each class. This table would be a constant array of function pointers. When a method is called, the bytecode will look up the correct function pointer in the V-table based on the object's dynamic type, enabling polymorphic behavior.
* **No Overloading:** As specified, method overloading will not be supported. Each method within a class, and each top-level function, must have a unique name.
* **Built-in Routines:** Rea will have access to the VM's built-in functions and procedures. This includes core built-ins like `writeln` and `printf`, as well as extended built-ins for I/O, string manipulation, mathematics, and threading.

***

### 2. Implementation Plan

The implementation will focus on creating a compiler for Rea that translates source code into PSCAL VM bytecode. The process involves a front-end component (parser, semantic analyzer) and a back-end component (code generator).

#### 2.1. Front End (Rea Compiler)

* **Lexical Analysis:** A new lexer will be created to parse the Rea syntax, including new keywords and literals, and produce a stream of tokens.
* **Parsing:** A new parser will build an Abstract Syntax Tree (AST) for Rea code. It must be able to handle class definitions, method declarations, inheritance relationships, and method calls.
* **Semantic Analysis:** This phase will perform type checking and resolve symbols (variables, methods, class names). The compiler will need a symbol table that can manage class-scoped symbols and handle inheritance, ensuring that field and method lookups are correct.

#### 2.2. Back End (Code Generation)

This is where the translation to PSCAL VM opcodes occurs.

* **Class Representation:** A class will be represented in the bytecode as a type definition with a list of its fields and methods. An object instance will be a structured block of memory similar to a Pascal `record` or C `struct`.
* **Object & Field Opcodes:**
    * `new ClassName(...)` → A call to a runtime built-in function that allocates a block of memory for the object and initializes it. This could use the `INIT_LOCAL_ARRAY` opcode with a new type for objects.
    * `obj.field = value` → `GET_GLOBAL_ADDRESS` (or `GET_LOCAL_ADDRESS`) to get a pointer to the object, followed by `GET_FIELD_ADDRESS` to get a pointer to the field. Finally, `SET_INDIRECT` to write the value to the field.
* **Method Dispatch Opcodes:**
    * `obj.method()` → The compiler will determine if `method` is a virtual method (i.e., overridden). If it is, the compiler will emit opcodes to:
        1. Push the object reference onto the stack.
        2. Push arguments.
        3. Look up the correct function pointer from the object's V-table based on its type.
        4. Call the function using a modified `CALL`.
    * **VM Extension:** The VM's `CallFrame` and `procedureTable` will be extended to store and look up class and method information to support the V-table mechanism.

***

### 3. Summary of Rea Implementation Details (Done)

* **Compiler:** A new compiler will be developed to translate Rea source code into PSCAL VM bytecode.
* **Virtual Machine:** The existing PSCAL VM will be extended with minimal changes, primarily in the symbol table and `CallFrame` to support object-oriented constructs like V-tables for dynamic method dispatch.
* **Opcodes:** The implementation will reuse many existing opcodes for arithmetic and control flow. New bytecode opcodes may be introduced to simplify object and method handling.

### 4. Add additional write/writeln formatting.  Enable the following
program ZeroPaddingExample;

uses SysUtils; // Required for the Format function

var
  i: Integer;
begin
  for i := 1 to 10 do
  begin
    // Pad with leading zeros to a total width of 3
    WriteLn(Format('%.*d', [3, i]));
  end;

  // Example with a larger number
  WriteLn(Format('%.*d', [5, 123])); // Output: 00123
  WriteLn(Format('%.*d', [2, 123])); // Output: 123 (width ignored if too small)
end.

------
Fix the following...

Yes. The VM’s numeric repertoire stops at 64‑bit integers (signed and unsigned) and long double floats, so GCC-only scalars such as __int128/unsigned __int128 and _Float128 have no representation in PSCAL today.

On the front-end side:

The CLike lexer and parser only recognise int, long, long long, float, double, long double, char, and byte; there is no keyword for short or any unsigned form, so types like unsigned int, unsigned long, or unsigned long long can’t be expressed even though the VM defines unsigned variants.

The Pascal type specifier exposes integer, longint, cardinal, shortint, smallint, int64, single, double, extended, etc., but it never maps anything to TYPE_UINT64, leaving GCC’s unsigned long long without a direct analogue.

The Rea front end likewise restricts its type keywords to signed integer widths plus float, float32, and long double; no uint8/16/32/64 or general unsigned keywords are recognised or supplied by its type stubs, so GCC-style unsigned integers are unavailable there as well.

In short, GCC’s extended 128-bit scalars and the family of unsigned C integers are not currently supported by the PSCAL VM or its shipped front ends.

Testing: not run (QA review only).

---
VM speed: register-style and wider instructions

Owner 2026-12-12: do it now, not after the release ("useful work that would
be better done now", and it helps Aether). First step landed 2026-12-12:
17 load-time fused opcodes (VM manual §3.7): local op local/constant, the
compare-and-branch and store-to-local forms of it, and stores to a local.
Loops 1.4-1.5x in Pascal, CLike and Aether, fib 1.17-1.38x, sieve 1.3x.
Second step, same day: element load and store by one or two local indices,
the array in a local or global or reached through a typed pointer (4 more
opcodes): matrix 2x, sieve 1.65x, orm8 and pairs 1.28x, ot7 1.23x.
Third step: Double operands and `/` in the arithmetic forms, `OP; SET_LOCAL`
stores, and two forms whose left operand is on the stack (`x OP local`,
`x OP constant`): Aether float loop 1.75x, Pascal n-body 1.1x, loops 1.1x;
fib about 2% slower (the bigger fused runners), accepted.
Fourth step: element fields (`a[i].f`, `a[i].f := v`, what `with a[i] do`
compiles to) and element forms through a pointer local (a `var` array
parameter): Pascal n-body 1.9x, the Ruth-Aaron program 1.25x; also undoes
orm8's 1.28x loss from sending every view pointer unfused.
Fifth step: element-field addresses (`a[i].f op= v`, `a[i].arr[j] := v`),
`GET_LOCAL_ADDRESS; GET_INDIRECT` as one load, field types remembered by the
fused stores: Ruth-Aaron 1.27x more (sieve), pairs 1.1x.
Sixth step: set literals of literal members compile to one constant
(`n mod 9 in [0, 1]` built three heap sets per run), and a routine's local
initialisation is one fused store: Kaprekar 1.34x, dis10 1.1x.
Seventh step (the path tracer benchmark, 2026-12-13): fields of a local
record read and stored without the pointer GET_LOCAL_ADDRESS made, push
inlined with its grow check out of line (7% of the time out of line), two
Doubles added, multiplied and divided ahead of the other operand kinds, and
SET_LOCAL of the slot's own scalar type stored as it is: 1.6x (5.11 s to
3.24 s on the x86 host, 1.26 s to 0.78 s on a build Mac). Still far behind
fpc: record results and record assignments copy, and each call costs a
frame of record locals.
Eighth step (the lattice Boltzmann benchmark, 2026-12-13): elements of an
array field of a VAR record parameter or a local record (`Sim.F[Base + K]`)
with any index expression, and elements of typed constant arrays read in
place instead of copying the whole array to the stack: 1.46x (42.2 s to
28.9 s on the x86 host, 120x45, 500 steps). The image is fpc's, byte for
byte; fpc takes 0.05 s for the same run on a build Mac, where PSCAL took
10.5 s before this step: still well over 100x behind.
Ninth step (2026-12-13): makeInt, makeBoolean, makeNil, makeVoid and
makeByte inline (recursion benchmark 97.6 s to 81.0 s). An fpc comparison
suite now lives in Tests/vm_bench/fpc (12 programs, run_fpc_compare.py);
first same-machine run, x86 host, fpc 3.2.2 -O3: geometric mean 64x, from
4.5x (strings) to 366x (mandelbrot). Profiles of the suite point next at:
pscalPointerObjCreate on every address taken (p^.f, element stores; 4-13%),
returnFromCall and frame set-up in call-heavy code, and the Double escape
loop of mandelbrot.
Not done yet from the list below: global scalar forms, record fields by
offset (the by-name lookup still runs per access, through its hint), string
concatenation into a local, a FOR-step instruction, element indices that
are not plain locals.

Owner 2026-12-11: worth doing, but one more release goes out first. Gathering
data before then is fine (opcode counts, benchmarks, profiles); changing the
VM is not. Direction from the owner: use the frame's local slots as registers
wherever that helps, and add wider (CISC-style) instructions wherever they
pay; a bytecode VM gains from doing more per dispatch.

The 2026-11-05 profile found almost no mispredicted branches and 22 to 35
cycles per bytecode, so the gain is in instructions that drop work (stack
traffic, tag checks, value copies), not only dispatches.

Measured 2026-12-11 (opcode, pair and triple counts from a scratch counting
build; the patch and per-program results are in the parity work area): over
ErdoesNumb, drystone, whetstone, n_body, spectralnorm, matrix, nestloop and
fibo, the same few shapes dominate.
- Every store to a local is GET_LOCAL_ADDRESS, SWAP, SET_INDIRECT: 9 to 15%
  of all executed instructions (drystone 26% counting the three). Only the
  `x := x + 1` shape is rewritten (INC_LOCAL). SET_LOCAL exists but the
  Pascal compiler rarely uses it. First target: store to a typed local in
  one instruction, with the declared-type conversion decided at compile time.
- GET_LOCAL is 18 to 31% of instructions, and GET_LOCAL GET_LOCAL the top
  pair (5 to 14%). Wanted: local op local, local op constant, and
  local op local -> local forms (ADD, SUB, MUL, compares).
- Compare and branch: LESS/GREATER/... then JUMP_IF_FALSE, often with a
  TO_BOOL and a JUMP between them (ErdoesNumb line 276). Wanted: compare
  local with local or constant and branch, in one instruction, and a FOR
  loop step (add, compare with the limit, branch back).
- Array element reads: GET_LOCAL (index), GET_LOCAL_ADDRESS (array),
  LOAD_ELEMENT_VALUE (matrix 26%, ErdoesNumb 8%); writes go through
  GET_ELEMENT_ADDRESS, SWAP, SET_INDIRECT. Wanted: load and store element
  of a local array by a local index.
- Globals: nestloop and whetstone run on GET_GSLOT/GET_GSLOT_ADDRESS the same
  way; the global forms of the above.
- Records: GET_LOCAL then LOAD_FIELD_VALUE_BY_NAME is 12% of n_body: field
  access by a compile-time offset, not by name.
- Typed forms when the compiler knows the operand types, so the handler
  checks no tags.
Then: measure each new instruction on Apple hardware and on Linux, keep the
verifier and the bytecode cache version in step, and recount. It does not
help shell speed.
---
CLike: the rest of C's string functions (owner, 2026-12-12; after build 35)

Build 35 gives CLike `strcmp`, `strcasecmp` and `strerror` (over the VM's
CompareStr, CompareText and SysErrorMessage), and `strlen` was already
`length`. Still missing, as its own design:
- `strncmp`/`strncasecmp`, `strchr`/`strrchr`, `strstr`, `strspn`/`strcspn`
  over CLike's string values, returning positions or substrings rather than
  pointers (CLike strings are VM strings, not char arrays).
- `strcpy`/`strncpy`/`strcat` on `char[]` buffers: either over the Pascal PChar
  routines (StrCopy, StrLCopy, StrCat take arrays of Char today, but not a
  string literal as the source) or a C-style family of their own.
- `memset`/`memcpy`: the Pascal FillChar/Move work on VM cells, not bytes.
- Docs: `components/clike/docs/clike_language_reference.md`, and the
  per-language list in `components/pscal-core/docs/pscal_vm_builtins.md`.
