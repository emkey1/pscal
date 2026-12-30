# Building Custom Frontends for the Stand-alone VM

The stand-alone `pscalvm` runs programs that are already bytecode. A compiler that
writes such a file, in whatever language it is written itself, can use the VM and
all of its built-in routines without touching the C sources. For an overview of the
VM, see [`pscal_vm_overview.md`](../components/pscal-core/docs/pscal_vm_overview.md).

There are four ways to get there:

| Way | Good for |
| --- | --- |
| Write the bytecode file yourself | A compiler in another language. This page shows it with `tools/tiny`. |
| Write assembly text for [`pscalasm`](../components/pscal-core/docs/pscalasm.md) | A first version: the assembler writes the file, and labels save you from calculating jumps. |
| Write the program's tree as JSON for [`pscaljson2bc`](../components/pscal-core/docs/pscaljson2bc.md) | A language close to Pascal: PSCAL's own compiler makes the bytecode. |
| Build the tree in C and call the compiler | A front end that is part of PSCAL, as CLike is. See [below](#a-front-end-in-c-clike). |

## End-to-end workflow

1. **Load opcode definitions.** Opcode numbers and operands are in
   `components/pscal-core/src/compiler/opcodes.def`. A frontend must use the same
   values as the VM. [Chapter 3](pscal_vm_manual/pscal_vm_manual_ch3.md) of the VM
   manual says what each one does.
2. **Emit instructions and constants.** Build a bytecode stream and a table of
   typed constants referenced by index.
3. **Write the `.pbc` file.** Write the bytecode, the constants and the other
   sections as [Chapter 2](pscal_vm_manual/pscal_vm_manual_ch2.md) describes them.
4. **Say which conventions the chunk expects.** The PSB3 header's `flags` word
   carries a `FrontendKind` in its low byte (Chapter 2 §2.1 of the VM manual).
   It is what tells `pscalvm` whether your strings index from 0 or from 1, and
   which wording array-bounds errors use. Leaving it 0 (`UNKNOWN`) selects the
   Pascal-compatible defaults, which is what `tools/tiny` does. A frontend whose
   strings are 0-based *must* set it, or `pscalvm` will run its bytecode a
   character off: `s[0]` raises "String index 0 out of bounds" and
   `copy()`/`pos()` come back off by one with no error at all.
5. **Run with `pscalvm`.** Execute the resulting file just like bytecode
   produced by the main Pascal compiler.

## Step-by-step: the tiny compiler (Python)

`tools/tiny` is a compact Python compiler for an educational language. It
illustrates the entire pipeline for targeting the VM.

### Loading opcodes

<!-- from tools/tiny -->
```python
    opdef = pscal_core_root(root) / "src" / "compiler" / "opcodes.def"
    pattern = re.compile(r"^\s*OP\s*\(\s*([A-Z0-9_]+)\s*,\s*(0[xX][0-9A-Fa-f]+|\d+)\s*,")
    opcodes: Dict[str, int] = {}
    with open(opdef, "r", encoding="utf-8") as f:
        for line in f:
            stripped = line.strip()
            if stripped.startswith("//"):
                continue
            m = pattern.match(line)
            if m:
                opcodes[m.group(1)] = int(m.group(2), 0)
    return opcodes
```

The script reads `opcodes.def` each time it runs, so it always uses the VM's own
numbers. Every opcode has its number written beside it, and an opcode keeps its
number: new ones are added, old ones stay reserved.

### Preparing constants and builtins

<!-- from tools/tiny -->
```python
        self.read_idx = self.builder.add_constant(TYPE_STRING, "read")
        self.write_idx = self.builder.add_constant(TYPE_STRING, "write")
```

`BytecodeBuilder` stores both the instruction bytes and a table of typed
constants. Builtin routines such as `read` are inserted into this table as
strings.

### Compiling statements

When a `read` statement is compiled, the compiler puts the variable's address on the
stack and emits an instruction to call the builtin:

<!-- from tools/tiny -->
```python
        elif isinstance(stmt, Read):
            name_idx = self.var_name_idx[stmt.name]
            self.emit_global_addr(name_idx)
            self.builder.emit(self.opcodes["CALL_BUILTIN"])
            self.builder.emit_short(self.read_idx)
            self.builder.emit(1)  # argument count
```

Other statements translate into sequences of opcodes in the same fashion. Numbers of
more than one byte stand in the code with their highest byte first; a jump's
distance has four bytes and counts from the instruction after the jump.

### Writing `.pbc` bytecode

The file is a header, a directory and the sections, each at an offset that is a
multiple of 8:

<!-- from tools/tiny -->
```python
    sections = [
        (PSB3_SEC_CODE, _write_code_section(code)),
        (PSB3_SEC_LINE, _write_lines_section(len(code))),
        (PSB3_SEC_CONS, _write_const_section(builder.constants)),
        (PSB3_SEC_BMAP, _write_bmap_section()),
        (PSB3_SEC_PROC, _write_procs_section()),
        (PSB3_SEC_TYPE, _write_types_section()),
    ]
```

These six are needed even when they have nothing in them, as the last three have
here. Outside the code, numbers are written with their lowest byte first.

The header has two version numbers, and `tools/tiny` reads both from the sources:

- the format of the file (`PSB3_FORMAT_VERSION` in
  `components/pscal-core/src/core/cache.c`). The VM refuses a file with another one.
- the version of the bytecode (`PSCAL_VM_VERSION` in
  `components/pscal-core/src/core/version.h`). When a file has a higher one than the
  VM, the VM warns and runs it, or refuses it if `PSCAL_STRICT_VM=1` is set.

`pscalvm --version` prints both. A program can call `VMVersion` and `BytecodeVersion`
to decide for itself whether to go on; `components/pascal/examples/base/VMVersionDemo`
and `components/clike/examples/base/vm_version_demo` show how.

The VM checks a file when it loads it: every instruction, every operand and the depth
of the stack. A mistake in your compiler gives a message with the instruction's offset
instead of a crash.

### Trying it

The following program reads two numbers and prints their sum. A semicolon stands
between two statements, not behind the last one:

<!-- from Tests/tiny/Sum.tiny -->
```tiny
read a;
read b;
write a + b
```

```sh
python3 tools/tiny sum.tiny sum.pbc
printf "2\n3\n" | ./build/bin/pscalvm sum.pbc
# output: 5
```

`pscald sum.pbc` prints the bytecode. When a program ends with a run-time error,
`PSCAL_VM_DUMP=1 pscalvm sum.pbc` adds the VM's state: the instruction that failed, the
five before it and the stack.

## A front end in C: CLike

A front end that is built with PSCAL doesn't write bytecode itself. It makes the tree
that all of PSCAL's languages share and leaves the rest to the compiler in pscal-core,
which gives it the optimizer, the bytecode cache, the translation to C and the
debugging tools as well. CLike (`components/clike/src/clike`) is the smallest example:

1. `lexer.c` and `parser.c` read the program into a tree of CLike's own.
2. `semantics.c` checks types and scopes.
3. `translate.c` turns that tree into the shared one
   (`components/pscal-core/src/ast/ast.h`).
4. `main.c` calls `annotateTypes()` and `compileASTToBytecode()` and runs the result
   with `interpretBytecode()`.

## Calling VM builtins

The VM exposes a large catalog of routines, described in
[`pscal_vm_builtins.md`](../components/pscal-core/docs/pscal_vm_builtins.md). To add
your own, see [`extended_builtins.md`](extended_builtins.md).

Push the arguments from left to right and emit `CALL_BUILTIN` with the index of the
name in the table of constants (two bytes) and the number of arguments (one byte). The
arguments are gone afterwards. A function leaves its result on the stack, a procedure
leaves nothing. With the helpers of `tools/tiny`, a call of `random`, which gives a
number:

```python
rand_idx = builder.add_constant(TYPE_STRING, "random")
builder.emit(opcodes["CALL_BUILTIN"])
builder.emit_short(rand_idx)
builder.emit(0)  # no arguments; result left on stack
```

and of the procedure `halt`, which ends the program:

```python
halt_idx = builder.add_constant(TYPE_STRING, "halt")
builder.emit(opcodes["CALL_BUILTIN"])
builder.emit_short(halt_idx)
builder.emit(0)  # no arguments; no return value
```

`CALL_BUILTIN_PROC` is the variant that PSCAL's compiler uses for procedures. It has the
number of the routine in front of the name. These numbers can differ between builds of the
VM, so a compiler of your own is better off with `CALL_BUILTIN`: the VM looks a name up
once and remembers the answer.

Frontends can therefore expose console I/O, math utilities, graphics, networking
and many other features simply by referencing the builtin name and emitting the
proper call opcode. Builtins are resolved dynamically by name, so the VM does
not need recompilation when new frontends are introduced.
