#!/usr/bin/env python3
"""Generates the Phase 1e verifier's malformed-.bc test corpus
(Docs/pscal_vm2_plan.md §5.5). Compiles small fixtures with the real Pascal
compiler (and, for the embedded-closure case, exsh) to get well-formed PSB3
chunks, then splices in specific corruptions (truncation, bad jump targets,
bad constant indices, a stack-underflow instruction sequence, an
unknown-region runtime-backstop underflow, a control-flow join-point
depth-check bypass, a malformed embedded shell-closure chunk, a
self-attested trusted-skip-verify flag, an underflow in a Pascal main block,
and a top-level jump into a procedure body) so run_corpus_tests.py can assert
every one fails cleanly (no crash, nonzero exit) through pscalvm, and, where
a manifest entry names one, with the expected load-time diagnostic.

The runtime-backstop cases are chunks the verifier accepts or is told to
skip: stack faults behind a call whose effect it can't resolve, and
CALL_METHOD dispatch through a V-table (no compiler emits CALL_METHOD, so
those are assembled with pscalasm). They must stop with the runtime's own
diagnostic.

Usage: python3 generate_corpus.py [--pascal-bin PATH] [--exsh-bin PATH]
                                  [--pscalasm-bin PATH] [--out DIR]
"""

import argparse
import glob
import json
import os
import struct
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import psb3  # noqa: E402
import psb3_value  # noqa: E402

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

# Opcode values from components/pscal-core/src/compiler/opcodes.def -- keep
# in sync if that file's ordinals ever change (they are pinned by
# _Static_asserts there, so this is low-risk).
OP_CONSTANT = 0x01
OP_CONSTANT16 = 0x02
OP_CONST_0 = 0x03
OP_CONST_FALSE = 0x06
OP_ADD = 0x08
OP_JUMP_IF_FALSE = 0x1C
OP_JUMP = 0x1D
OP_GET_FIELD_ADDRESS = 0x39
OP_GET_FIELD_ADDRESS16 = 0x3A
OP_GET_FIELD_ADDRESS_KEEP = 0x3B
OP_GET_FIELD_ADDRESS_KEEP16 = 0x3C
OP_GET_CHAR_ADDRESS = 0x43
OP_GET_FIELD_OFFSET = 0x4C
OP_GET_FIELD_OFFSET16 = 0x4D
OP_CALL_USER_PROC = 0x52
OP_CALL_HOST = 0x53
OP_POP = 0x54
OP_HALT = 0x59
# VM 2.0 Phase 2b (plan §5.7): slot-addressed globals.
OP_DEFINE_GLOBAL_SLOT = 0x64  # variable-length ("?"), no fixed entry in find_first_opcode's table
OP_GET_GSLOT = 0x65
OP_SET_GSLOT = 0x66
OP_GET_GSLOT_ADDRESS = 0x67
HOST_FN_QUIT_REQUESTED = 0  # first entry of HostFunctionID (vm/vm.h); always
                            # registered by vmInit regardless of frontend, and
                            # its C implementation touches no VM stack slots
                            # (see vmHostQuitRequested), so its net runtime
                            # stack effect is exactly "push one result" --
                            # deterministic and frontend-independent.

HELLO_SRC = """program Hello;
var i: integer;
function Square(x: integer): integer;
begin
  Square := x * x;
end;
begin
  for i := 1 to 5 do
    if i > 0 then
      writeln('square(', i, ')=', Square(i));
end.
"""

TRIVIAL_SRC = """program Trivial;
begin
  writeln('hi');
end.
"""

# A shell function is compiled to a ShellCompiledFunction (a TYPE_POINTER
# constant, kind==1) embedded in the *enclosing* chunk's constant pool -- see
# core/compiled_function.h and cache.c's writePointerValue/readPointerValue.
# This fixture just needs one function definition so its cached .bc has an
# embedded closure to corrupt (finding 3: the nested chunk bypassed
# verification entirely before the fix).
SHELL_CLOSURE_SRC = """myfunc() {
  echo "hello from closure"
}
myfunc
"""

# Pascal lays a program out as prologue; JUMP over each routine; main block;
# HALT. The main block therefore sits after the last routine's start address,
# and the verifier used to bound each routine's walk at the next routine's
# address, so it never walked a main block at all. This fixture's main block
# has a loop calling a procedure, the shape that hid a wrong CALL_USER_PROC
# stack effect until CLike (whose main is a real routine) exercised it.
MAIN_BLOCK_LOOP_SRC = """program MainBlockLoop;
var i, n: integer;
procedure Tick;
begin
  n := n + 1;
end;
begin
  n := 0;
  for i := 1 to 3 do
    Tick;
  writeln('ticks=', n);
end.
"""

# VM 2.0 Phase 2b (plan §5.7): a fixture with both a mutable global (x, gets
# a real DEFINE_GLOBAL_SLOT + SET_GSLOT/GET_GSLOT) and a const global that is
# genuinely resolved through GET_GSLOT rather than compiler-inlined -- a
# plain `const` declaration is folded into a literal CONSTANT operand at
# compile time, so it never touches the slot mechanism at all, but an enum
# member is a real is_const=true global (see core/utils.c's
# exportEnumMembersFromNode/ensureEnumMemberExported), resolved via
# GET_GSLOT/GET_GSLOT_ADDRESS just like any mutable global. Used below to
# build a "write through SET_GSLOT to a const slot" adversarial case using
# only real compiler output (no hand-crafted PROCS-section Value bytes).
GSLOT_CONST_SRC = """program GSlotConstTest;
type
  TColor = (Red, Green, Blue);
var
  x: integer = 1;
begin
  writeln(x, Ord(Red));
end.
"""


def compile_to_bc(pascal_bin, source, cache_root):
    src_dir = tempfile.mkdtemp()
    src_path = os.path.join(src_dir, "prog.pas")
    with open(src_path, "w") as f:
        f.write(source)
    env = dict(os.environ)
    env["HOME"] = cache_root
    subprocess.run([pascal_bin, src_path], cwd=src_dir, env=env,
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
    matches = glob.glob(os.path.join(cache_root, ".pscal", "bc_cache", "*.bc"))
    if not matches:
        raise RuntimeError(f"no .bc produced for fixture under {cache_root}")
    # Freshest entry is ours; cache_root is a scratch dir used once per fixture.
    matches.sort(key=os.path.getmtime)
    with open(matches[-1], "rb") as f:
        return f.read()


def compile_shell_to_bc(exsh_bin, source, cache_root):
    src_dir = tempfile.mkdtemp()
    src_path = os.path.join(src_dir, "prog.exsh")
    with open(src_path, "w") as f:
        f.write(source)
    env = dict(os.environ)
    env["HOME"] = cache_root
    subprocess.run([exsh_bin, src_path], cwd=src_dir, env=env,
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
    matches = glob.glob(os.path.join(cache_root, ".pscal", "bc_cache", "*.bc"))
    if not matches:
        raise RuntimeError(f"no .bc produced for shell fixture under {cache_root}")
    matches.sort(key=os.path.getmtime)
    with open(matches[-1], "rb") as f:
        return f.read()


OP_DEFINE_GLOBAL_SLOT_VARTYPE_ARRAY = 11  # VarType ordinals from core/types.h
OP_DEFINE_GLOBAL_SLOT_VARTYPE_STRING = 4  # (0-indexed enum; see psb3_value.py's
OP_DEFINE_GLOBAL_SLOT_VARTYPE_FILE = 7    # own copy of this table)


def define_global_slot_length(code, pc):
    """Length of a DEFINE_GLOBAL_SLOT instruction at `pc` (opcode already
    known to be 0x64). Mirrors defineGlobalSlotPayloadLength() in
    compiler/bytecode_link.c -- keep in sync if that payload shape changes."""
    declared = code[pc + 3]
    cursor = pc + 4
    if declared == OP_DEFINE_GLOBAL_SLOT_VARTYPE_ARRAY:
        dims = code[cursor]
        cursor += 1 + dims * 4 + 3  # dims byte, per-dim bounds, elem type + elem name idx
    else:
        cursor += 2  # type name index
        if declared == OP_DEFINE_GLOBAL_SLOT_VARTYPE_STRING:
            cursor += 2
        elif declared == OP_DEFINE_GLOBAL_SLOT_VARTYPE_FILE:
            cursor += 3
    return cursor - pc


def find_first_opcode(code, wanted):
    """Walks `code` using each opcode's *fixed* operand length, with a
    special case for DEFINE_GLOBAL_SLOT (VM 2.0 Phase 2b's one
    variable-length opcode that these fixtures actually contain --
    compileASTToBytecode() unconditionally emits one for "myself" in every
    program, so this isn't a rare case to skip handling for). Returns the
    offset of the first occurrence of any opcode in `wanted`.

    Getting this wrong doesn't fail loudly: stepping the wrong length past
    a variable-length opcode desyncs every subsequent "boundary" this walk
    reports from the code's *real* instruction boundaries, and the search
    may still coincidentally land on a byte matching a wanted opcode
    value elsewhere in the stream (as happened here before this fix,
    silently corrupting the wrong instruction instead of the intended one
    -- caught by write_to_const_slot.bc's own runtime behavior not
    matching what its corruption was supposed to produce, not by an
    exception or a decode error). See _walk_opcode_positions() for the
    fixed-length table this shares with find_all_opcodes()."""
    for pc in _walk_opcode_positions(code):
        if code[pc] in wanted:
            return pc
    return None


def _walk_opcode_positions(code):
    """Yields the offset of every real instruction boundary in `code`,
    using the same fixed_len table + DEFINE_GLOBAL_SLOT special case as
    find_first_opcode(). Factored out so callers needing more than "the
    first match" (e.g. distinguishing two GET_GSLOT sites that reference
    different names) can filter on more than just the opcode byte."""
    fixed_len = {
        0x00: 1, 0x01: 2, 0x02: 3, 0x03: 1, 0x04: 1, 0x05: 1, 0x06: 1, 0x07: 2,
        0x08: 1, 0x09: 1, 0x0A: 1, 0x0B: 1, 0x0C: 1, 0x0D: 1, 0x0E: 1,
        0x0F: 1, 0x10: 1, 0x11: 1, 0x12: 1, 0x13: 1, 0x14: 1, 0x15: 1, 0x16: 1,
        0x17: 1, 0x18: 1, 0x19: 1, 0x1A: 1, 0x1B: 1, 0x1C: 5, 0x1D: 5, 0x1E: 1,
        0x1F: 1, 0x22: 10, 0x23: 10, 0x24: 2, 0x25: 11, 0x26: 11, 0x27: 3,
        0x28: 10, 0x29: 10, 0x2A: 11, 0x2B: 11, 0x2C: 2, 0x2D: 2, 0x2E: 2,
        0x2F: 2, 0x31: 4, 0x32: 3, 0x33: 2, 0x35: 2, 0x36: 2, 0x37: 2, 0x38: 2,
        0x39: 2, 0x3A: 3, 0x3B: 2, 0x3C: 3, 0x3D: 2, 0x3E: 3, 0x3F: 2, 0x40: 5,
        0x41: 2, 0x42: 5, 0x43: 1, 0x44: 1, 0x45: 1, 0x46: 1, 0x47: 1, 0x48: 1,
        0x49: 1, 0x4A: 2, 0x4B: 3, 0x4C: 2, 0x4D: 3, 0x4E: 2, 0x4F: 3,
        0x50: 4, 0x51: 5, 0x52: 4, 0x53: 2, 0x54: 1, 0x55: 8, 0x56: 2, 0x57: 3,
        0x58: 2, 0x59: 1, 0x5A: 1, 0x5B: 3, 0x5C: 5, 0x5D: 1, 0x5E: 1, 0x5F: 1,
        0x60: 1, 0x61: 1, 0x62: 1, 0x63: 2,
        0x65: 3, 0x66: 3, 0x67: 3, 0x68: 4,
    }
    pc = 0
    while pc < len(code):
        yield pc
        op = code[pc]
        if op == OP_DEFINE_GLOBAL_SLOT:
            pc += define_global_slot_length(code, pc)
        else:
            pc += fixed_len.get(op, 1)


def code_section_payload(code_section_bytes):
    """Returns (code_bytes, cache_count). The on-disk CODE section is
    [varint byte_count][varint cache_count][byte_count raw bytes] (VM 2.0
    Phase 2a added cache_count; this helper was originally written before
    that landed and, until fixed here, silently dropped it -- every prior
    corpus case built via this + rebuild_code_section() was round-tripping
    a code blob that started one byte early (the true first code byte
    replaced by cache_count's own leading varint byte) and one byte short,
    which readCodeSection() then rejected as a malformed section header
    before the intended corruption (a bad jump target, a bad constant
    index, ...) ever reached the verifier. Found while adding the Phase 2b
    GET_GSLOT/SET_GSLOT cases below, which surfaced it immediately: their
    corpus files failed to load for the wrong reason (this bug) instead of
    the reason they were designed to test."""
    byte_count, pos = psb3.decode_varint(code_section_bytes, 0)
    cache_count, pos = psb3.decode_varint(code_section_bytes, pos)
    return code_section_bytes[pos:pos + byte_count], cache_count


def rebuild_code_section(new_code, cache_count=0):
    return psb3.encode_varint(len(new_code)) + psb3.encode_varint(cache_count) + new_code


def write_corpus(out_dir, name, data, expect_ok, note, expect_stderr=None,
                 expect_stdout=None, env=None):
    """expect_stderr, when given, is a substring the rejection's stderr must
    contain -- for cases where the runtime would also fail the chunk, so a
    nonzero exit alone can't show that the verifier rejected it at load (or,
    for a runtime-backstop case, that the runtime check is what stopped it).
    expect_stdout is a substring a control's stdout must contain, and env
    holds extra environment variables for pscalvm."""
    path = os.path.join(out_dir, name)
    with open(path, "wb") as f:
        f.write(data)
    entry = {"file": name, "expect_ok": expect_ok, "note": note}
    if expect_stderr is not None:
        entry["expect_stderr"] = expect_stderr
    if expect_stdout is not None:
        entry["expect_stdout"] = expect_stdout
    if env:
        entry["env"] = env
    return entry


# Byte length of each instruction the hand-assembled fixtures use (operand
# specs from opcodes.def); pscalasm's `code` directive needs the exact total.
ASM_INSTRUCTION_LEN = {
    "ALLOC_OBJECT": 2, "CALL_BUILTIN_PROC": 6, "CALL_METHOD": 3, "CONST_1": 1,
    "CONSTANT": 2, "DEFINE_GLOBAL_SLOT": 6, "GET_FIELD_OFFSET": 2,
    "GET_GSLOT_ADDRESS": 3, "HALT": 1, "JUMP": 5, "RETURN": 1, "SET_INDIRECT": 1,
}


def asm_quote(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def asm_source(constants, insts, procedures=(), types=(), builtins=()):
    """PSCALASM2 source (format: src/disassembler/assembler_main.c). `insts`
    holds "MNEMONIC operands" strings and "label NAME" markers; multi-byte
    operands are written one byte per token, as pscald --emit-asm does."""
    code_len = sum(ASM_INSTRUCTION_LEN[i.split()[0]] for i in insts if not i.startswith("label "))
    lines = ["PSCALASM2", "version 9", f"constants {len(constants)}"]
    lines += [f"const {i} {c}" for i, c in enumerate(constants)]
    lines.append(f"builtin_map {len(builtins)}")
    lines += [f"builtin {a} {b}" for a, b in builtins]
    lines.append("const_symbols 0")
    if types:
        lines.append(f"types {len(types)}")
        lines += [f"type {asm_quote(name)} {asm_quote(body)}" for name, body in types]
    lines.append(f"procedures {len(procedures)}")
    lines += [f"proc {i} {p}" for i, p in enumerate(procedures)]
    lines.append(f"code {code_len}")
    lines += [i if i.startswith("label ") else f"inst 1 {i}" for i in insts]
    lines.append("end")
    return "\n".join(lines) + "\n"


def assemble(pscalasm_bin, source):
    with tempfile.TemporaryDirectory() as tmp:
        src_path = os.path.join(tmp, "prog.asm")
        out_path = os.path.join(tmp, "prog.pbc")
        with open(src_path, "w") as f:
            f.write(source)
        proc = subprocess.run([pscalasm_bin, src_path, out_path],
                              stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        if proc.returncode != 0:
            raise RuntimeError(f"pscalasm failed: {proc.stderr.decode(errors='replace')}")
        with open(out_path, "rb") as f:
            return f.read()


# A record type whose one field is named __vtable, the name CALL_METHOD looks
# the V-table up by (a class record type as rea's parser declares it).
# ALLOC_OBJECT's fields have no names, so a receiver has to be a global of
# this type, addressed with GET_GSLOT_ADDRESS.
VTABLE_RECORD_TYPE = json.dumps({
    "node_type": "RECORD_TYPE",
    "token": {"type": "IDENTIFIER", "value": "Obj"},
    "var_type_annotated": "VOID",
    "children": [{
        "node_type": "VAR_DECL",
        "var_type_annotated": "POINTER",
        "right": {"node_type": "POINTER_TYPE", "var_type_annotated": "POINTER"},
        "children": [{
            "node_type": "VARIABLE",
            "token": {"type": "IDENTIFIER", "value": "__vtable"},
            "var_type_annotated": "POINTER",
        }],
    }],
}, separators=(",", ":"))

CALL_METHOD_OUTPUT = "method ran"


def call_method_source(vtable_entry, method_index=0, filler=0, receiver="record"):
    """The main block stores a one-entry INT32 V-table in a record global's
    __vtable field and calls method `method_index` through it with no
    arguments. The chunk's only procedure prints CALL_METHOD_OUTPUT.
    `filler` unreachable HALTs sit in front of the procedure to push its
    address up; `vtable_entry(address)` gives the value stored in the
    V-table. receiver="alloc" uses an ALLOC_OBJECT object instead."""
    head = ["DEFINE_GLOBAL_SLOT 0 0 6 0 1",  # global "obj" of record type "Obj"
            "JUMP @main"]
    head += ["HALT"] * filler
    method_address = sum(ASM_INSTRUCTION_LEN[i.split()[0]] for i in head)
    # Builtin 181 is "write" today; if the registry moves, the VM goes by
    # the name constant instead (see CALL_BUILTIN_PROC in vm.c).
    method = ["label speak", "CONST_1", "CONSTANT 3", "CALL_BUILTIN_PROC 0 181 0 4 2", "RETURN"]
    if receiver == "record":
        main = ["GET_GSLOT_ADDRESS 0 0", "GET_FIELD_OFFSET 0", "CONSTANT 2", "SET_INDIRECT",
                "GET_GSLOT_ADDRESS 0 0"]
    else:
        main = ["ALLOC_OBJECT 1"]
    main = ["label main"] + main + [f"CALL_METHOD {method_index} 0", "HALT"]
    constants = ['4 "obj"', '4 "Obj"',
                 f"11 dims 1 elem 2 bounds 0 0 values 1 {vtable_entry(method_address)}",
                 f'4 "{CALL_METHOD_OUTPUT}"', '4 "write"']
    return asm_source(constants, head + method + main,
                      procedures=[f'"obj.speak" {method_address} 0 0 1 1 -1'],
                      types=[("Obj", VTABLE_RECORD_TYPE)], builtins=[(4, 4)])


# --- Loader/verifier operand invariants (VM audit, 2026-10-20) -------------

UPVALUE_SRC = """program Up;
procedure Outer;
var x: integer;
  procedure Inner;
  begin
    x := x + 1;
    writeln(x);
  end;
begin
  x := 41;
  Inner;
end;
begin
  Outer;
end.
"""

RECORD_SRC = """program Rec;
type T = record a: integer; b: integer; end;
var r: T;
begin
  r.a := 5;
  writeln(r.a);
end.
"""

LOCAL_STRING_SRC = """program LocalString;
procedure P;
var s: string[10];
begin
  s := 'hi';
  writeln(s);
end;
begin
  P;
end.
"""

ARRAY_SRC = """program Arr;
var a: array[1..3] of integer;
    i: integer;
begin
  i := 2;
  a[i] := 1;
  writeln(a[i]);
end.
"""

# Each branch of a par block runs show() on its own thread, started through
# CALL_HOST CreateThreadAddr with show's code address as an integer.
PAR_THREADS_SRC = """fn show(k: Int) -> Void {
    fx { println("branch ", k, " sq=", k * k); }
}
fn main() -> Void {
    par {
        show(1);
        show(2);
    }
    fx { println("joined"); }
}
"""

RECORD_LOCAL_SRC = """program RecLocal;
type T = record a: integer; end;
procedure P;
var r: T;
begin
  r.a := 1;
  writeln(r.a);
end;
begin
  P;
end.
"""

OP_PUSH_TYPE_DEFAULT = 0x68
VARTYPE_RECORD = 6
VARTYPE_FILE = 7
OP_CONST_1 = 0x04
OP_PUSH_IMMEDIATE_INT8 = 0x07
HOST_FN_CREATE_THREAD_ADDR = 1
OP_INIT_LOCAL_STRING = 0x33
OP_GET_ELEMENT_ADDRESS = 0x3F
OP_LOAD_ELEMENT_VALUE = 0x41

SKIP_VERIFY = {"PSCAL_VM_SKIP_VERIFY": "1"}


def parse_procs(data):
    """[(name, addr_offset, addr, [(index_offset, index, is_local)])] of a
    PROC section (cache.c's writeProcedureEntriesRecursive layout)."""
    pos = 0
    count, pos = psb3.decode_varint(data, pos)
    procs = []
    for _ in range(count):
        n, pos = psb3.decode_varint(data, pos)
        name = data[pos:pos + n].decode()
        pos += n
        addr_off = pos
        addr, _locals, upvals, _typ, _arity, _cc, _ce, has_enc = struct.unpack_from("<iHBIBBBB", data, pos)
        pos += struct.calcsize("<iHBIBBBB")
        if has_enc:
            n, pos = psb3.decode_varint(data, pos)
            pos += n
        uvs = []
        for _ in range(upvals):
            uvs.append((pos, data[pos], data[pos + 1]))
            pos += 3
        pos = skip_param_nodes(data, pos)
        procs.append((name, addr_off, addr, uvs))
    return procs


def skip_shallow_type(data, pos):
    """A parameter's type by name (cache.c writeShallowTypeAst): presence byte,
    node type u32, var type u32, token, then the same for a pointer's target."""
    while data[pos]:
        pos += 1 + 4 + 4
        if data[pos]:  # token: presence, type u32, varint length, bytes
            n, p = psb3.decode_varint(data, pos + 1 + 4)
            pos = p + n
        else:
            pos += 1
    return pos + 1


def skip_param_nodes(data, pos):
    """Format 7's tail of a PROC entry: routine flags u8, parameter count u8,
    and per parameter node type u16, var type u32, names u8, by-ref u8, type."""
    count = data[pos + 1]
    pos += 2
    for _ in range(count):
        pos = skip_shallow_type(data, pos + 2 + 4 + 1 + 1)
    return pos


def find_unique(code, pattern, what):
    """Offset of the one occurrence of byte pattern `pattern` (None = any
    byte) in `code`; raises if there is not exactly one."""
    hits = [i for i in range(len(code) - len(pattern) + 1)
            if all(b is None or code[i + k] == b for k, b in enumerate(pattern))]
    if len(hits) != 1:
        raise RuntimeError(f"expected one {what} in the fixture's code, found {len(hits)}")
    return hits[0]


def with_code(pf, code, cache_count):
    return pf.with_section(psb3.SEC_CODE, rebuild_code_section(bytes(code), cache_count))


def add_loader_audit_cases(args, manifest):
    def compile_fixture(src):
        with tempfile.TemporaryDirectory() as home:
            data = compile_to_bc(args.pascal_bin, src, home)
        path = os.path.join(args.out, "_fixture.bc")
        with open(path, "wb") as f:
            f.write(data)
        pf = psb3.read_psb3(path)
        os.remove(path)
        return data, pf

    # Upvalue descriptors come from the PROC section; the call opcodes turned
    # their index into a Value* unchecked (a wild read, or a NULL parent
    # upvalue array). The verifier bounds them by the enclosing routine, and
    # the VM checks them again when it binds (for a chunk that skipped it).
    data, pf = compile_fixture(UPVALUE_SRC)
    manifest.append(write_corpus(args.out, "golden_upvalue.bc", data, True,
                                  "control: a nested routine updates its parent's local through an upvalue",
                                  expect_stdout="42"))
    procs = parse_procs(pf.section(psb3.SEC_PROC))
    inner_uv = [p for p in procs if p[0] == "inner"][0][3][0]

    def upvalue_case(index, is_local):
        proc = bytearray(pf.section(psb3.SEC_PROC))
        proc[inner_uv[0]] = index
        proc[inner_uv[0] + 1] = is_local
        return pf.with_section(psb3.SEC_PROC, bytes(proc)).to_bytes()

    manifest.append(write_corpus(args.out, "upvalue_slot_out_of_range.bc", upvalue_case(200, 1), False,
                                  "inner's upvalue names slot 200 of outer, which has 1",
                                  expect_stderr="upvalue 0 refers to slot 200"))
    manifest.append(write_corpus(args.out, "upvalue_parent_upvalue_out_of_range.bc", upvalue_case(5, 0),
                                  False, "inner's upvalue names upvalue 5 of outer, which has none "
                                  "(its upvalue array is NULL)",
                                  expect_stderr="upvalue 0 refers to upvalue 5"))
    manifest.append(write_corpus(args.out, "upvalue_slot_out_of_range_unverified.bc", upvalue_case(200, 1),
                                  False, "as upvalue_slot_out_of_range, verifier skipped: the call must "
                                  "refuse to bind it", expect_stderr="outside its enclosing frame",
                                  env=SKIP_VERIFY))
    manifest.append(write_corpus(args.out, "upvalue_parent_upvalue_unverified.bc", upvalue_case(5, 0),
                                  False, "as upvalue_parent_upvalue_out_of_range, verifier skipped",
                                  expect_stderr="outside its enclosing frame", env=SKIP_VERIFY))

    # A routine whose address is inside an instruction: the verifier used to
    # drop it as stale metadata and the VM then entered it there anyway.
    data, pf = compile_fixture(HELLO_SRC)
    proc = bytearray(pf.section(psb3.SEC_PROC))
    name, addr_off, addr, _ = parse_procs(bytes(proc))[0]
    # The first address after the routine's own that is inside an instruction.
    # This was addr + 1 until a function began by clearing its result with a
    # one-byte CONST_0: addr + 1 was then the next instruction, and the case
    # failed on that instruction's stack depth instead.
    hello_code, _ = code_section_payload(pf.section(psb3.SEC_CODE))
    starts = set(_walk_opcode_positions(hello_code))
    if addr not in starts:
        raise RuntimeError(f"routine {name} at {addr} is not at an instruction this walk knows")
    inside = next((a for a in range(addr + 1, addr + 16) if a < len(hello_code) and a not in starts), None)
    if inside is None:
        raise RuntimeError(f"no multi-byte instruction near the start of routine {name}")
    struct.pack_into("<i", proc, addr_off, inside)
    manifest.append(write_corpus(args.out, "routine_starts_mid_instruction.bc",
                                  pf.with_section(psb3.SEC_PROC, bytes(proc)).to_bytes(), False,
                                  f"routine {name}'s address moved {inside - addr} bytes on, into an instruction",
                                  expect_stderr="which is not an instruction boundary"))

    # GET_FIELD_ADDRESS* read the field name with AS_STRING on whatever
    # constant the operand names. Point it at the program's NIL constant
    # (the operand of the leading CONSTANT that initialises `myself`).
    data, pf = compile_fixture(RECORD_SRC)
    code_bytes, cache_count = code_section_payload(pf.section(psb3.SEC_CODE))
    code = bytearray(code_bytes)
    if code[0] != OP_CONSTANT:
        raise RuntimeError("record fixture no longer starts with CONSTANT <nil>")
    at = find_unique(code, [OP_GET_GSLOT_ADDRESS, None, None, OP_GET_FIELD_ADDRESS], "r.a field address")
    code[at + 4] = code[1]
    bad_field = with_code(pf, code, cache_count).to_bytes()
    manifest.append(write_corpus(args.out, "get_field_address_non_string_name.bc", bad_field, False,
                                  "GET_FIELD_ADDRESS names a NIL constant as the field",
                                  expect_stderr="is not a string"))
    manifest.append(write_corpus(args.out, "get_field_address_non_string_name_unverified.bc", bad_field,
                                  False, "as get_field_address_non_string_name, verifier skipped",
                                  expect_stderr="Field name constant is invalid", env=SKIP_VERIFY))
    code = bytearray(code_bytes)
    code[at] = OP_GET_GSLOT  # same operands and stack effect: the record value, not its address
    manifest.append(write_corpus(args.out, "get_field_address_of_record_value.bc",
                                  with_code(pf, code, cache_count).to_bytes(), False,
                                  "GET_FIELD_ADDRESS on the record value instead of its address: popping "
                                  "the base freed the field the address pointed into",
                                  expect_stderr="needs a pointer to the record"))

    # PUSH_TYPE_DEFAULT builds one default per chunk and pushes shared copies;
    # compilers emit it only for records, interfaces and pointers. A file
    # default shared that way was freed twice.
    data, pf = compile_fixture(RECORD_LOCAL_SRC)
    code_bytes, cache_count = code_section_payload(pf.section(psb3.SEC_CODE))
    at = find_unique(code_bytes, [OP_PUSH_TYPE_DEFAULT, VARTYPE_RECORD], "PUSH_TYPE_DEFAULT RECORD")
    code = bytearray(code_bytes)
    code[at + 1] = VARTYPE_FILE
    file_default = with_code(pf, code, cache_count).to_bytes()
    manifest.append(write_corpus(args.out, "push_type_default_file.bc", file_default, False,
                                  "PUSH_TYPE_DEFAULT asks for a FILE default",
                                  expect_stderr="PUSH_TYPE_DEFAULT of type FILE"))
    manifest.append(write_corpus(args.out, "push_type_default_file_unverified.bc", file_default, False,
                                  "as push_type_default_file, verifier skipped",
                                  expect_stderr="VM Error: PUSH_TYPE_DEFAULT of type FILE", env=SKIP_VERIFY))

    # INIT_LOCAL_* indexed frame->slots[slot] with no window check (the
    # verifier does not check local slots).
    data, pf = compile_fixture(LOCAL_STRING_SRC)
    code_bytes, cache_count = code_section_payload(pf.section(psb3.SEC_CODE))
    code = bytearray(code_bytes)
    at = find_unique(code, [OP_INIT_LOCAL_STRING, 0, 10], "INIT_LOCAL_STRING 0 10")
    code[at + 1] = 200
    manifest.append(write_corpus(args.out, "init_local_string_slot_out_of_range.bc",
                                  with_code(pf, code, cache_count).to_bytes(), False,
                                  "INIT_LOCAL_STRING into slot 200 of a one-slot frame",
                                  expect_stderr="Local slot index 200 out of range"))

    # GET_ELEMENT_ADDRESS / LOAD_ELEMENT_VALUE operand shapes.
    data, pf = compile_fixture(ARRAY_SRC)
    code_bytes, cache_count = code_section_payload(pf.section(psb3.SEC_CODE))
    at = find_unique(code_bytes, [OP_GET_GSLOT_ADDRESS, None, None, OP_GET_ELEMENT_ADDRESS, 1],
                     "a[i] element address")
    code = bytearray(code_bytes)
    code[at] = OP_GET_GSLOT  # same operands and stack effect: the array value, not its address
    manifest.append(write_corpus(args.out, "get_element_address_of_array_value.bc",
                                  with_code(pf, code, cache_count).to_bytes(), False,
                                  "GET_ELEMENT_ADDRESS on the array value instead of its address "
                                  "(the copy used to leak, its storage handed out)",
                                  expect_stderr="needs a pointer to the array"))
    code = bytearray(code_bytes)
    code[at + 4] = 2
    manifest.append(write_corpus(args.out, "get_element_address_extra_index_unverified.bc",
                                  with_code(pf, code, cache_count).to_bytes(), False,
                                  "two indices into a one-dimensional array; the second used to be "
                                  "dropped (verifier skipped: the depth no longer balances)",
                                  expect_stderr="2 indices for an array of 1 dimension(s)", env=SKIP_VERIFY))
    at = find_unique(code_bytes, [OP_GET_GSLOT_ADDRESS, None, None, OP_LOAD_ELEMENT_VALUE, 1],
                     "a[i] element load")
    code = bytearray(code_bytes)
    code[at + 4] = 0
    manifest.append(write_corpus(args.out, "load_element_value_no_indices.bc",
                                  with_code(pf, code, cache_count).to_bytes(), False,
                                  "LOAD_ELEMENT_VALUE with a dimension count of 0",
                                  expect_stderr="LOAD_ELEMENT_VALUE has no indices"))

    # readAst recursed once per nesting level before verification: a deep
    # enough TYPE section ran the C stack out.
    data, pf = compile_fixture(TRIVIAL_SRC)
    depth = 100000
    node_head = b"\x01" + struct.pack("<IIB", 0, 0, 0) + b"\x00" + struct.pack("<i", 0)
    node_tail = b"\x00\x00" + struct.pack("<i", 0)
    deep = psb3.encode_varint(1) + psb3.encode_varint(1) + b"t" + node_head * depth + b"\x00" + node_tail * depth
    manifest.append(write_corpus(args.out, "type_section_nested_too_deep.bc",
                                  pf.with_section(psb3.SEC_TYPE, deep).to_bytes(), False,
                                  f"one type whose AST nests {depth} levels deep",
                                  expect_stderr="nested more than 1000 levels deep"))

    # A thread started from an integer code address (CreateThreadAddr) was
    # entered wherever the integer pointed; it now has to be a routine's entry,
    # the code the verifier walked.
    if os.path.exists(args.aether_bin):
        with tempfile.TemporaryDirectory() as home, tempfile.TemporaryDirectory() as src_dir:
            src_path = os.path.join(src_dir, "par.aether")
            with open(src_path, "w") as f:
                f.write(PAR_THREADS_SRC)
            env = dict(os.environ)
            env["HOME"] = home
            subprocess.run([args.aether_bin, "--no-run", src_path], cwd=src_dir, env=env,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
            matches = glob.glob(os.path.join(home, ".pscal", "bc_cache", "*.bc"))
            if len(matches) != 1:
                raise RuntimeError(f"expected one cache entry for the par fixture, found {len(matches)}")
            with open(matches[0], "rb") as f:
                data = f.read()
        path = os.path.join(args.out, "_fixture.bc")
        with open(path, "wb") as f:
            f.write(data)
        pf = psb3.read_psb3(path)
        os.remove(path)
        manifest.append(write_corpus(args.out, "golden_par_threads.bc", data, True,
                                      "control: two par branches each run show() on a thread",
                                      expect_stdout="joined"))
        show_addr = [p for p in parse_procs(pf.section(psb3.SEC_PROC)) if p[0] == "show"][0][2]
        code_bytes, cache_count = code_section_payload(pf.section(psb3.SEC_CODE))
        spawn = [OP_CONST_1, OP_CONST_1, OP_CALL_HOST, HOST_FN_CREATE_THREAD_ADDR]
        at = find_unique(code_bytes, spawn, "first par branch spawn") - 2
        if code_bytes[at] != OP_CONSTANT:
            raise RuntimeError("the par branch does not load show's address as a constant")
        code = bytearray(code_bytes)
        code[at:at + 2] = [OP_PUSH_IMMEDIATE_INT8, show_addr + 2]  # inside show's code, not its entry
        manifest.append(write_corpus(args.out, "thread_entry_not_a_routine.bc",
                                      with_code(pf, code, cache_count).to_bytes(), False,
                                      "CreateThreadAddr given show's address + 2 instead of show's entry",
                                      # Refused by the threads fix (thread-entry validation),
                                      # not by this branch on its own.
                                      expect_stderr="is not the address of a procedure"))
    else:
        print(f"warning: aether binary not found at {args.aether_bin}; skipping the par thread cases",
              file=sys.stderr)

    # A callee that pops below its own frame (past CALL_HOST, where the
    # verifier stops tracking depth) used to have returnFromCall raise
    # stackTop back over the caller's already-freed strings.
    if os.path.exists(args.pscalasm_bin):
        source = "\n".join([
            "PSCALASM2", "version 9", "constants 3",
            'const 0 4 "abc"', 'const 1 4 "def"', 'const 2 4 "p"',
            "builtin_map 0", "const_symbols 0", "procedures 1",
            'proc 0 "p" 5 0 0 1 0 -1',
            "code 22",
            "inst 1 JUMP 0 0 0 6",
            "label p",
            "inst 1 CALL_HOST 0", "inst 1 POP", "inst 1 ADD", "inst 1 POP", "inst 1 RETURN",
            "label main",
            "inst 1 CONSTANT 0", "inst 1 CONSTANT 1", "inst 1 CALL_USER_PROC 0 2 0",
            "inst 1 POP", "inst 1 POP", "inst 1 HALT",
            "end", ""])
        manifest.append(write_corpus(args.out, "callee_pops_into_caller.bc", assemble(args.pscalasm_bin, source),
                                      False, "after CALL_HOST the callee pops and frees two of its caller's "
                                      "strings, then returns",
                                      expect_stderr="Stack underflow into the caller's frame on return"))

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--pascal-bin", default=os.path.join(REPO_ROOT, "build", "bin", "pascal"))
    ap.add_argument("--exsh-bin", default=os.path.join(REPO_ROOT, "build", "bin", "exsh"))
    ap.add_argument("--pscalasm-bin", default=os.path.join(REPO_ROOT, "build", "bin", "pscalasm"))
    ap.add_argument("--aether-bin", default=os.path.join(REPO_ROOT, "build", "bin", "aether"))
    ap.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "corpus"))
    args = ap.parse_args()

    if not os.path.exists(args.pascal_bin):
        print(f"pascal binary not found at {args.pascal_bin}", file=sys.stderr)
        return 1

    os.makedirs(args.out, exist_ok=True)
    for f in glob.glob(os.path.join(args.out, "*.bc")):
        os.remove(f)

    with tempfile.TemporaryDirectory() as cache_a, tempfile.TemporaryDirectory() as cache_b:
        hello_bytes = compile_to_bc(args.pascal_bin, HELLO_SRC, cache_a)
        trivial_bytes = compile_to_bc(args.pascal_bin, TRIVIAL_SRC, cache_b)

    manifest = []

    # --- Controls: unmodified golden files must still load and run cleanly. ---
    manifest.append(write_corpus(args.out, "golden_hello.bc", hello_bytes, True,
                                  "unmodified control: must load and run"))
    manifest.append(write_corpus(args.out, "golden_trivial.bc", trivial_bytes, True,
                                  "unmodified control: must load and run"))

    # --- Truncation at several byte offsets. The container 8-byte-aligns
    # section bodies, so the file's own last few bytes can be pure padding
    # past every section's declared [offset, offset+length) -- truncating
    # only that padding is harmless and must still load cleanly. Compute the
    # true end of real content so the "cuts into real data" cases actually do. ---
    hdr_size = struct.calcsize("<IHHII")
    _, _, _, _, section_count = struct.unpack_from("<IHHII", hello_bytes, 0)
    content_end = 0
    p = hdr_size
    for _ in range(section_count):
        _sid, off, length = struct.unpack_from("<III", hello_bytes, p)
        p += 12
        content_end = max(content_end, off + length)

    for label, cut, expect_ok in [
        ("empty", 0, False),
        ("header_only", 8, False),
        ("mid_directory", 20, False),
        ("half", len(hello_bytes) // 2, False),
        ("last_content_byte", content_end - 1, False),
        ("trailing_padding_only", content_end, True),
    ]:
        cut = max(0, min(cut, len(hello_bytes)))
        note = (f"truncated to {cut}/{len(hello_bytes)} bytes"
                if not expect_ok else
                f"truncated to {cut}/{len(hello_bytes)} bytes (removes only trailing alignment padding)")
        manifest.append(write_corpus(args.out, f"truncated_{label}.bc", hello_bytes[:cut], expect_ok, note))

    # --- Bad jump target: patch a JUMP/JUMP_IF_FALSE displacement to point
    # far past the end of the code section. ---
    pf = psb3.read_psb3(os.path.join(args.out, "golden_hello.bc"))
    # Fail loudly here rather than generating a corpus of files the real
    # reader rejects on format grounds -- every "expected rejection" case
    # would then pass for the wrong reason.
    psb3.check_format_version(os.path.join(args.out, "golden_hello.bc"))
    code_bytes, code_cache_count = code_section_payload(pf.section(psb3.SEC_CODE))
    code = bytearray(code_bytes)
    jmp_pc = find_first_opcode(bytes(code), {OP_JUMP_IF_FALSE, OP_JUMP})
    if jmp_pc is not None:
        code[jmp_pc + 1:jmp_pc + 5] = (0x7FFFFFF0).to_bytes(4, "big")
        mutated = pf.with_section(psb3.SEC_CODE, rebuild_code_section(bytes(code), code_cache_count))
        manifest.append(write_corpus(args.out, "bad_jump_target.bc", mutated.to_bytes(), False,
                                      f"JUMP*/JUMP_IF_FALSE at code pc {jmp_pc} retargeted out of range"))
    else:
        print("warning: no JUMP/JUMP_IF_FALSE found in hello fixture; skipping bad_jump_target.bc",
              file=sys.stderr)

    # --- Bad constant index: patch a CONSTANT/CONSTANT16 operand out of range. ---
    code2 = bytearray(code_bytes)
    const_pc = find_first_opcode(bytes(code2), {OP_CONSTANT, OP_CONSTANT16})
    if const_pc is not None:
        if code2[const_pc] == OP_CONSTANT:
            code2[const_pc + 1] = 0xFF
        else:
            code2[const_pc + 1:const_pc + 3] = (0xFFFF).to_bytes(2, "big")
        mutated = pf.with_section(psb3.SEC_CODE, rebuild_code_section(bytes(code2), code_cache_count))
        manifest.append(write_corpus(args.out, "bad_const_index.bc", mutated.to_bytes(), False,
                                      f"CONSTANT*/at code pc {const_pc} index set out of range"))
    else:
        print("warning: no CONSTANT/CONSTANT16 found in hello fixture; skipping bad_const_index.bc",
              file=sys.stderr)

    # --- Stack underflow: replace the trivial fixture's whole program body
    # with ADD;HALT against an empty stack (ADD pops 2, nothing was pushed).
    # LINE is replaced to match the new 2-byte code length; trivial.pas has
    # no user procedures so PROC/CONS/BMAP/TYPE need no changes. ---
    tpf = psb3.read_psb3(os.path.join(args.out, "golden_trivial.bc"))
    new_code = bytes([OP_ADD, OP_HALT])
    new_lines = psb3.encode_varint(1) + psb3.encode_varint(0) + psb3.encode_svarint(1)
    mutated = tpf.with_section(psb3.SEC_CODE, rebuild_code_section(new_code))
    mutated = mutated.with_section(psb3.SEC_LINE, new_lines)
    manifest.append(write_corpus(args.out, "stack_underflow.bc", mutated.to_bytes(), False,
                                  "main body replaced with ADD;HALT against an empty stack"))

    # --- Finding 1 regression: unknown-region runtime backstop.
    # CALL_HOST taints the verifier's abstract depth to "unknown" (its net
    # stack effect can't be resolved statically), so the ADD right after it
    # is never checked at verify time -- by design; the runtime's own
    # bounds-checked push()/pop() are supposed to be the backstop for that
    # region. HOST_FN_QUIT_REQUESTED pushes exactly one result and touches no
    # other stack slots, so the real depth after CALL_HOST is deterministic
    # (1), one short of ADD's requirement (2): FAST_POP/FAST_PUSH used to have
    # no bounds check at all here, so the second pop walked vm->stackTop
    # below vm->stack -- real memory corruption, not just a wrong answer.
    # Must now fail cleanly (at runtime, since the verifier itself still
    # accepts this by design) instead of corrupting memory. ---
    host_underflow_code = bytes([OP_CALL_HOST, HOST_FN_QUIT_REQUESTED, OP_ADD, OP_HALT])
    host_underflow_lines = psb3.encode_varint(1) + psb3.encode_varint(0) + psb3.encode_svarint(1)
    mutated = tpf.with_section(psb3.SEC_CODE, rebuild_code_section(host_underflow_code))
    mutated = mutated.with_section(psb3.SEC_LINE, host_underflow_lines)
    manifest.append(write_corpus(args.out, "unknown_region_fast_pop_underflow.bc", mutated.to_bytes(), False,
                                  "CALL_HOST (taints depth unknown) then ADD; real depth after "
                                  "CALL_HOST is 1, short of ADD's required 2 -- must fail cleanly "
                                  "at runtime via the FAST_POP/FAST_PUSH bounds check, not corrupt "
                                  "memory below vm->stack"))

    # --- Finding 2 regression: control-flow join-point dataflow bug.
    # CONST_FALSE; JUMP_IF_FALSE -> L; CALL_HOST (taints unknown); falls
    # through to L: ADD; HALT. JUMP_IF_FALSE's own jump-target successor (L,
    # known depth 0) and CALL_HOST's fallthrough successor (L, unknown depth)
    # are both pushed to the verifier's worklist; LIFO popping visits the
    # fallthrough/unknown edge into L *first*. The old join-point logic only
    # ran req/underflow checks on a pc's first worklist visit, so the later,
    # perfectly checkable known-depth arrival (0, insufficient for ADD's
    # required 2) was silently accepted once L had already been marked
    # "seen" by the unknown arrival -- a join-point bypass independent of any
    # single opcode's own taint. Must now be rejected at verify time. ---
    jif_disp = (8 - 6).to_bytes(4, "big")  # target L=pc8 from (pc1+len5)=pc6
    join_code = bytes([OP_CONST_FALSE]) + bytes([OP_JUMP_IF_FALSE]) + jif_disp + \
        bytes([OP_CALL_HOST, HOST_FN_QUIT_REQUESTED]) + bytes([OP_ADD, OP_HALT])
    assert len(join_code) == 10 and join_code[8] == OP_ADD  # keep pc arithmetic honest
    join_lines = psb3.encode_varint(1) + psb3.encode_varint(0) + psb3.encode_svarint(1)
    mutated = tpf.with_section(psb3.SEC_CODE, rebuild_code_section(join_code))
    mutated = mutated.with_section(psb3.SEC_LINE, join_lines)
    manifest.append(write_corpus(args.out, "join_point_known_after_unknown.bc", mutated.to_bytes(), False,
                                  "known-depth-0 arrival at a join point reached first via an "
                                  "unknown-tainted edge must still be checked against ADD's "
                                  "required depth of 2, not silently accepted"))

    # --- Finding 4 regression: the self-attested trusted-skip-verify header
    # flag must no longer bypass verification. Reuses the stack_underflow
    # mutation (ADD;HALT against an empty stack) but also sets flags bit 0
    # (the old PSB3_FLAG_TRUSTED_SKIP_VERIFY) -- pre-fix this bit, read
    # straight out of the file's own bytes with no provenance binding, made
    # psb3VerificationSkipped() skip the verifier entirely, so this exact
    # malformed chunk would load and run (into finding 1's territory). Now
    # the bit is ignored outright: the malformed chunk must still be
    # rejected at verify time, identically to plain stack_underflow.bc. ---
    trusted_skip_mutated = tpf.with_section(psb3.SEC_CODE, rebuild_code_section(new_code))
    trusted_skip_mutated = trusted_skip_mutated.with_section(psb3.SEC_LINE, new_lines)
    # Bit 0 was PSB3_FLAG_TRUSTED_SKIP_VERIFY. It has since been reassigned as
    # the low bit of the header's frontend field, so setting it alone now just
    # spells FRONTEND_KIND_PASCAL. Set a still-reserved bit as well, so the
    # case keeps asserting what it was written to assert -- that no header flag
    # a file sets about itself buys it out of verification -- rather than
    # quietly degrading into "a chunk that says it is Pascal".
    trusted_skip_mutated = trusted_skip_mutated.with_flags(0x101)
    manifest.append(write_corpus(args.out, "trusted_skip_flag_bypass.bc", trusted_skip_mutated.to_bytes(), False,
                                  "same corruption as stack_underflow.bc, but with the file's own "
                                  "header flags bit 0 set (the removed self-attested "
                                  "PSB3_FLAG_TRUSTED_SKIP_VERIFY) -- must still be rejected, proving "
                                  "the bit is no longer honored"))

    # --- The header's frontend field (flags bits 0..7, cache.c's
    # PSB3_FLAG_FRONTEND_MASK). It decides how the chunk *executes* -- most
    # visibly whether strings index from 0 -- so a value this build has no
    # FrontendKind for cannot be quietly rounded down to Pascal and run;
    # that would be exactly the silent-miscompile the field exists to stop.
    # psb3ParseHeader() rejects it before a single section body is parsed. ---
    for label, code in [("out_of_range", psb3.FRONTEND_LAST + 1), ("max_byte", 0xFF)]:
        bogus = pf.with_frontend(code)
        manifest.append(write_corpus(args.out, f"bad_frontend_kind_{label}.bc", bogus.to_bytes(), False,
                                      f"header frontend field {code}, which no FrontendKind claims -- "
                                      "must be rejected at load, not run under Pascal's conventions",
                                      expect_stderr="unknown frontend kind"))

    # The control for those two: the same golden chunk relabelled as a
    # frontend that does exist still loads and runs. Without it, a reader that
    # rejected every nonzero frontend code would pass the pair above.
    manifest.append(write_corpus(args.out, "golden_hello_frontend_clike.bc",
                                  pf.with_frontend(psb3.FRONTEND_CLIKE).to_bytes(), True,
                                  "golden_hello relabelled FRONTEND_KIND_CLIKE -- a recognised "
                                  "frontend code must load and run like any other",
                                  expect_stdout="square("))

    # --- Finding 3 regression: an embedded shell-closure's nested chunk must
    # be verified too, not just the top-level chunk. Compiles a tiny exsh
    # function definition to get a real cached .bc whose constant pool
    # embeds a ShellCompiledFunction (TYPE_POINTER, kind==1) closure, then
    # patches the *nested* chunk's first CONSTANT operand out of range
    # in-place (same corruption class as bad_const_index.bc, just inside the
    # embedded chunk instead of the top-level one). Before the fix, nothing
    # ever called pscalVerifyBytecodeChunk() on this nested chunk, so it
    # loaded successfully and only failed (via CONSTANT's completely
    # unchecked `vm->chunk->constants[idx]` read -- no bounds check at all)
    # when the closure was actually invoked. ---
    if not os.path.exists(args.exsh_bin):
        print(f"warning: exsh binary not found at {args.exsh_bin}; skipping "
              "nested_closure_bad_const.bc", file=sys.stderr)
    else:
        with tempfile.TemporaryDirectory() as cache_c:
            closure_bytes = compile_shell_to_bc(args.exsh_bin, SHELL_CLOSURE_SRC, cache_c)
        # psb3.read_psb3() only takes a path; round-trip through a scratch file.
        closure_path = os.path.join(args.out, "_closure_fixture.bc")
        with open(closure_path, "wb") as f:
            f.write(closure_bytes)
        cpf = psb3.read_psb3(closure_path)
        os.remove(closure_path)
        cons_bytes = bytearray(cpf.section(psb3.SEC_CONS))
        nested_code_start, nested_code_len = psb3_value.find_first_embedded_closure_code(bytes(cons_bytes))
        nested_code = bytes(cons_bytes[nested_code_start:nested_code_start + nested_code_len])
        bad_pc = find_first_opcode(nested_code, {OP_CONSTANT, OP_CONSTANT16})
        if bad_pc is None:
            print("warning: no CONSTANT/CONSTANT16 found in embedded closure body; skipping "
                  "nested_closure_bad_const.bc", file=sys.stderr)
        else:
            if nested_code[bad_pc] == OP_CONSTANT:
                cons_bytes[nested_code_start + bad_pc + 1] = 0xFF
            else:
                cons_bytes[nested_code_start + bad_pc + 1:nested_code_start + bad_pc + 3] = \
                    (0xFFFF).to_bytes(2, "big")
            mutated = cpf.with_section(psb3.SEC_CONS, bytes(cons_bytes))
            manifest.append(write_corpus(args.out, "nested_closure_bad_const.bc", mutated.to_bytes(), False,
                                          f"embedded shell-closure's nested CONSTANT* at inner code pc "
                                          f"{bad_pc} index set out of range; the enclosing chunk is "
                                          "well-formed, only the nested chunk is corrupt"))

    # --- VM 2.0 Phase 2b (plan §5.7): slot-addressed globals adversarial
    # cases. GSLOT_CONST_SRC compiles with a real mutable global (x) and a
    # real const global resolved through the slot mechanism (the enum
    # member Red -- see the fixture's own comment for why a plain `const`
    # doesn't work for this). ---
    with tempfile.TemporaryDirectory() as cache_d:
        gslot_bytes = compile_to_bc(args.pascal_bin, GSLOT_CONST_SRC, cache_d)
    gslot_path = os.path.join(args.out, "_gslot_fixture.bc")
    with open(gslot_path, "wb") as f:
        f.write(gslot_bytes)
    gpf = psb3.read_psb3(gslot_path)
    os.remove(gslot_path)
    gslot_code, gslot_cache_count = code_section_payload(gpf.section(psb3.SEC_CODE))

    # --- Bad name index feeding the load-time link step (compiler/
    # bytecode_link.c): patches a GET_GSLOT's still-pre-link name-index
    # operand out of range, same corruption class as bad_const_index.bc but
    # for the opcode family this phase adds. This is deliberately NOT a test
    # of bytecode_verify.c's checkSlotIndex directly: by construction, the
    # link step always runs before the verifier and only ever writes
    # in-range slot values (0..count-1) it assigned itself, so a
    # corrupted-but-in-range slot index can never reach the verifier this
    # way -- the link step's own defensive bounds check (linkResolveName)
    # is the actual first (and only) line of defense against a malformed
    # pre-link name index in this operand position, which is exactly what
    # this case exercises. ---
    gslot_pc = find_first_opcode(gslot_code, {OP_GET_GSLOT, OP_SET_GSLOT, OP_GET_GSLOT_ADDRESS})
    if gslot_pc is None:
        print("warning: no GET_GSLOT/SET_GSLOT/GET_GSLOT_ADDRESS found in gslot fixture; "
              "skipping bad_gslot_name_index.bc", file=sys.stderr)
    else:
        code3 = bytearray(gslot_code)
        code3[gslot_pc + 1:gslot_pc + 3] = (0xFFFF).to_bytes(2, "big")
        mutated = gpf.with_section(psb3.SEC_CODE, rebuild_code_section(bytes(code3), gslot_cache_count))
        manifest.append(write_corpus(args.out, "bad_gslot_name_index.bc", mutated.to_bytes(), False,
                                      f"opcode at code pc {gslot_pc} (GET_GSLOT/SET_GSLOT/"
                                      "GET_GSLOT_ADDRESS) had its pre-link name-index operand set "
                                      "out of range -- must be rejected by the load-time link step "
                                      "(compiler/bytecode_link.c), before the verifier ever runs"))

    # --- Write through SET_GSLOT to a const slot: retargets the real
    # SET_GSLOT emitted for `x := 1` to reference the constant-pool name
    # "red" instead of "x" (found via the GET_GSLOT the compiler already
    # emitted for `Ord(Red)`, so this needs no hand-crafted PROCS-section
    # Value bytes -- both name indices already exist as real constant-pool
    # entries in this fixture). After linking, this SET_GSLOT resolves to
    # Red's slot, which the link step marked const because "red" is a real
    # is_const=true entry in globalSymbols (exportEnumMembersFromNode).
    # The file loads and verifies cleanly (structurally well-formed --
    # const-ness is a runtime bitmap check, not a load-time property the
    # verifier enforces), and must fail cleanly at runtime instead, via
    # SET_GSLOT's global_slot_is_const check. ---
    set_x_pc = find_first_opcode(gslot_code, {OP_SET_GSLOT})
    x_name_idx = gslot_code[set_x_pc + 1:set_x_pc + 3] if set_x_pc is not None else None
    # `writeln(x, Ord(Red))` emits a GET_GSLOT for 'x' *before* the one for
    # 'red' (it evaluates x first), so find_first_opcode() alone would find
    # x's, not red's -- walk all GET_GSLOT*/GET_GSLOT_ADDRESS sites and take
    # the first whose operand differs from x's own name index instead.
    get_red_pc = None
    if x_name_idx is not None:
        for pc in _walk_opcode_positions(gslot_code):
            if gslot_code[pc] in (OP_GET_GSLOT, OP_GET_GSLOT_ADDRESS) and \
               gslot_code[pc + 1:pc + 3] != x_name_idx:
                get_red_pc = pc
                break
    if get_red_pc is None or set_x_pc is None:
        print("warning: could not locate both a GET_GSLOT* (for Red) and a SET_GSLOT (for x) "
              "in gslot fixture; skipping write_to_const_slot.bc", file=sys.stderr)
    else:
        red_name_idx = gslot_code[get_red_pc + 1:get_red_pc + 3]
        code4 = bytearray(gslot_code)
        code4[set_x_pc + 1:set_x_pc + 3] = red_name_idx
        mutated = gpf.with_section(psb3.SEC_CODE, rebuild_code_section(bytes(code4), gslot_cache_count))
        manifest.append(write_corpus(args.out, "write_to_const_slot.bc", mutated.to_bytes(), False,
                                      f"SET_GSLOT at code pc {set_x_pc} (originally targeting mutable "
                                      "global 'x') retargeted to the same constant-pool name index as "
                                      "the enum member 'red' (a real const global); loads and verifies "
                                      "cleanly, must be rejected at runtime by SET_GSLOT's "
                                      "global_slot_is_const check"))

    # --- Pascal main block: code reached only through the top-level JUMP over
    # the procedures (MAIN_BLOCK_LOOP_SRC's comment has the layout). The
    # unmodified fixture is a control that the main-block walk accepts a real
    # loop around a procedure call. ---
    with tempfile.TemporaryDirectory() as cache_e:
        main_loop_bytes = compile_to_bc(args.pascal_bin, MAIN_BLOCK_LOOP_SRC, cache_e)
    manifest.append(write_corpus(args.out, "golden_main_block_loop.bc", main_loop_bytes, True,
                                  "unmodified control: a Pascal main block looping over a "
                                  "procedure call must load and run"))
    mpf = psb3.read_psb3(os.path.join(args.out, "golden_main_block_loop.bc"))
    main_code, main_cache_count = code_section_payload(mpf.section(psb3.SEC_CODE))

    # --- The loop body's CALL_USER_PROC (4 bytes) becomes four POPs on the empty
    # stack. Only the top-level walk reaches it, so the old verifier loaded
    # the chunk, and at runtime pop() reported the underflow but POP carried
    # on and the program exited 0 (main_block_underflow_no_verify.bc below
    # covers that runtime path). ---
    call_pc = find_first_opcode(main_code, {OP_CALL_USER_PROC})
    if call_pc is None:
        print("warning: no CALL_USER_PROC found in main-block fixture; skipping "
              "main_block_underflow.bc", file=sys.stderr)
    else:
        code5 = bytearray(main_code)
        code5[call_pc:call_pc + 4] = bytes([OP_POP] * 4)
        mutated = mpf.with_section(psb3.SEC_CODE, rebuild_code_section(bytes(code5), main_cache_count))
        manifest.append(write_corpus(args.out, "main_block_underflow.bc", mutated.to_bytes(), False,
                                      f"main block's CALL_USER_PROC at code pc {call_pc} replaced by "
                                      "POP x4 against an empty stack; must be rejected at load, "
                                      "not left to the runtime",
                                      expect_stderr="POP requires stack depth >= 1 but have 0"))
        manifest.append(write_corpus(args.out, "main_block_underflow_no_verify.bc", mutated.to_bytes(),
                                      False,
                                      "main_block_underflow.bc run with the verifier skipped: the "
                                      "runtime must stop at the failed pop, where it used to report "
                                      "the underflow and exit 0",
                                      expect_stderr="Stack underflow (pop from empty stack)",
                                      env={"PSCAL_VM_SKIP_VERIFY": "1"}))

    # --- The prologue's JUMP over the procedure retargeted to the procedure's
    # own first instruction, so the top level runs the body without a call
    # and leaves through its RETURN. The old verifier dropped the edge for
    # leaving the top-level segment and the program ran to exit 0. ---
    jump_pc = find_first_opcode(main_code, {OP_JUMP})
    if jump_pc is None:
        print("warning: no JUMP found in main-block fixture; skipping "
              "jump_into_procedure.bc", file=sys.stderr)
    else:
        code6 = bytearray(main_code)
        code6[jump_pc + 1:jump_pc + 5] = (0).to_bytes(4, "big")  # lands on the next instruction
        mutated = mpf.with_section(psb3.SEC_CODE, rebuild_code_section(bytes(code6), main_cache_count))
        manifest.append(write_corpus(args.out, "jump_into_procedure.bc", mutated.to_bytes(), False,
                                      f"top-level JUMP at code pc {jump_pc} retargeted onto procedure "
                                      "tick's first instruction; must be rejected as entering a "
                                      "routine without a call",
                                      expect_stderr="without a call"))

    # --- Runtime backstop for stack faults the verifier can't see. CALL_HOST
    # leaves the abstract depth unknown (see unknown_region_fast_pop_underflow.bc),
    # so nothing after it is depth-checked at load and the runtime has to
    # stop the program itself. push()/pop() report a fault without returning
    # one; the VM used to carry on, and at top level halt with exit 0. The
    # in-place operand handlers (GET_FIELD_*, GET_CHAR_ADDRESS) had no check
    # at all and read the Value below vm->stack. ---
    def host_tainted(tail):
        return tpf.with_section(psb3.SEC_CODE, rebuild_code_section(
            bytes([OP_CALL_HOST, HOST_FN_QUIT_REQUESTED]) + bytes(tail))).with_section(
            psb3.SEC_LINE, psb3.encode_varint(1) + psb3.encode_varint(0) + psb3.encode_svarint(1))

    manifest.append(write_corpus(args.out, "unknown_region_pop_underflow.bc",
                                  host_tainted([OP_POP, OP_POP, OP_HALT]).to_bytes(), False,
                                  "CALL_HOST (depth unknown, really 1) then POP;POP: the second pop "
                                  "underflows and must stop the program, not exit 0",
                                  expect_stderr="Stack underflow (pop from empty stack)"))
    loop_disp = (-1 - 5) & 0xFFFFFFFF  # JUMP back onto the CONST_0 just before it
    manifest.append(write_corpus(args.out, "unknown_region_push_overflow.bc",
                                  host_tainted([OP_CONST_0, OP_JUMP] + list(loop_disp.to_bytes(4, "big"))).to_bytes(),
                                  False,
                                  "CALL_HOST then CONST_0 in a loop: push() hits the (lowered) stack "
                                  "ceiling and must stop the program, not exit 0",
                                  expect_stderr="Stack overflow", env={"PSCAL_VM_MAX_STACK_VALUES": "64"}))
    for opname, opcode, operands, depth in [
        ("GET_FIELD_OFFSET", OP_GET_FIELD_OFFSET, [0], 1),
        ("GET_FIELD_OFFSET16", OP_GET_FIELD_OFFSET16, [0, 0], 1),
        ("GET_FIELD_ADDRESS", OP_GET_FIELD_ADDRESS, [0], 1),
        ("GET_FIELD_ADDRESS16", OP_GET_FIELD_ADDRESS16, [0, 0], 1),
        ("GET_FIELD_ADDRESS_KEEP", OP_GET_FIELD_ADDRESS_KEEP, [0], 1),
        ("GET_FIELD_ADDRESS_KEEP16", OP_GET_FIELD_ADDRESS_KEEP16, [0, 0], 1),
        ("GET_CHAR_ADDRESS", OP_GET_CHAR_ADDRESS, [], 2),
    ]:
        # Leave depth-1 values: none for the field ops, the index for GET_CHAR_ADDRESS.
        tail = ([OP_POP] if depth == 1 else []) + [opcode] + operands + [OP_HALT]
        manifest.append(write_corpus(args.out, f"unknown_region_{opname.lower()}_underflow.bc",
                                      host_tainted(tail).to_bytes(), False,
                                      f"CALL_HOST then {opname} with {depth - 1} value(s) on the "
                                      "stack: must be refused before it reads below vm->stack",
                                      expect_stderr=f"{opname} requires stack depth >= {depth} but have {depth - 1}"))

    # --- CALL_METHOD. Its target comes out of a V-table, which is program
    # data, so the verifier can't check it and the VM must: the target has
    # to be the entry of a procedure in the chunk. It used to be truncated
    # to 16 bits (a method at pc >= 65536 was unreachable, and a V-table
    # value 65536 above a real method ran that method), the method index
    # wasn't bounds-checked against the V-table, and an ALLOC_OBJECT receiver,
    # whose fields have no names, crashed the field lookup. No compiler emits
    # CALL_METHOD, so these are hand-assembled; call_method_source() has the
    # layout. ---
    if not os.path.exists(args.pscalasm_bin):
        print(f"warning: pscalasm binary not found at {args.pscalasm_bin}; skipping the "
              "CALL_METHOD cases", file=sys.stderr)
    else:
        def method_case(name, expect_ok, note, **kw):
            expect = {}
            if expect_ok:
                expect["expect_stdout"] = CALL_METHOD_OUTPUT
            else:
                expect["expect_stderr"] = kw.pop("expect_stderr")
            data = assemble(args.pscalasm_bin, call_method_source(**kw))
            manifest.append(write_corpus(args.out, name, data, expect_ok, note, **expect))

        method_case("golden_call_method.bc", True,
                    "control: CALL_METHOD through a one-entry V-table runs the method",
                    vtable_entry=lambda addr: addr)
        method_case("golden_call_method_above_64k.bc", True,
                    "control: the method's entry is past pc 65535 and must still be reached",
                    vtable_entry=lambda addr: addr, filler=65600)
        method_case("call_method_truncated_alias.bc", False,
                    "V-table entry is the method's address + 65536, past the end of the code; the "
                    "old 16-bit target ran the method anyway",
                    vtable_entry=lambda addr: addr + 65536,
                    expect_stderr="V-table entry 0 is not a code address")
        method_case("call_method_not_entry.bc", False,
                    "V-table entry is an instruction inside the method, not its entry",
                    vtable_entry=lambda addr: addr + 1,
                    expect_stderr="is not a procedure entry")
        method_case("call_method_index_out_of_range.bc", False,
                    "method index 7 against a one-entry V-table: must not read past the array",
                    vtable_entry=lambda addr: addr, method_index=7,
                    expect_stderr="Method index 7 is outside the 1-entry V-table")
        method_case("call_method_unnamed_fields.bc", False,
                    "receiver made by ALLOC_OBJECT, whose fields have no names; the lookup "
                    "used to crash on them",
                    vtable_entry=lambda addr: addr, receiver="alloc",
                    expect_stderr="Object missing V-table")

    # --- Loader/verifier operand invariants (VM audit, 2026-10-20). Each case
    # starts from a real compile and corrupts one thing the VM used to trust:
    # see add_loader_audit_cases(). ---
    add_loader_audit_cases(args, manifest)

    # Fixed reproducers that cannot be regenerated from source (mutation-fuzzer
    # finds): static/*.bc with their entries in static/manifest.json.
    static_dir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "static")
    static_manifest = os.path.join(static_dir, "manifest.json")
    if os.path.exists(static_manifest):
        with open(static_manifest) as f:
            for entry in json.load(f):
                with open(os.path.join(static_dir, entry["file"]), "rb") as src:
                    data = src.read()
                manifest.append(write_corpus(args.out, entry["file"], data, entry["expect_ok"],
                                             entry.get("note", ""), entry.get("expect_stderr")))

    manifest_path = os.path.join(args.out, "manifest.json")
    with open(manifest_path, "w") as f:
        json.dump(manifest, f, indent=2)

    print(f"wrote {len(manifest)} corpus files to {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
