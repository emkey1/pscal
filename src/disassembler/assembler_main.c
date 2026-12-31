/*
 * Licensed under the Apache License, Version 2.0; see LICENSE.
 *
 * Earlier versions were released under the MIT License, and versions prior
 * to 2.22 under the Unlicense.
 */

#include <ctype.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "core/globals.h"
#include "core/type_registry.h"
#include "ast/ast.h"
#include "common/cli_help.h"
#include "common/frontend_kind.h"
#include "compiler/bytecode.h"
#include "core/cache.h"
#include "core/utils.h"
#include "core/version.h"
#include "disassembler/opcode_meta.h"
#include "shell/function.h"
#include "symbol/symbol.h"
#include "tools/ast_json_loader.h"
#include "lexer/lexer.h"
#include "vm/string_sentinels.h"

/* The highest VarType a .asm may name. var_type.h keeps TYPE_CHANNEL last
 * (its note there says why); move this with it when a type is appended. The
 * bound used to be TYPE_THREAD, which rejected every type after it, so an
 * Aether function returning Text failed as "proc values out of range". */
#define ASM_LAST_VAR_TYPE TYPE_CURRENCY  /* the last VarType (core/var_type.h) */

static const char PSCALASM_USAGE[] =
    "Usage: pscalasm program.asm program.bc\n"
    "Make a bytecode file of a program's text, which pscald writes:\n"
    "\n"
    "  pscald --emit-asm program.bc > program.asm\n"
    "  pscalasm program.asm rebuilt.bc\n"
    "\n"
    "A \"-\" in place of program.asm reads standard input. The output of pscald --asm\n"
    "is taken as well.\n"
    "\n"
    "Options:\n"
    PSCAL_HELP_ABOUT;

typedef struct {
    int original_idx;
    int lowercase_idx;
} BuiltinMapEntry;

typedef struct {
    uint16_t index;
    bool is_local;
    bool is_ref;
    bool is_set;
} ParsedUpvalue;

/* One node of a parameter's type as PSB3 format 7 keeps it (pscald's
 * `param` line): a pointer's or array's target follows in the next node. */
typedef struct {
    int node_type;
    int var_type;
    int token_type; /* -1: no token */
    char *text;
    char *display;  /* the name as declared, or NULL */
} ParsedTypeLink;

typedef struct {
    int node_type;
    int var_type;
    int names;
    bool by_ref;
    int chain_len;
    ParsedTypeLink chain[5];
    bool is_set;
} ParsedParam;

typedef struct {
    char *name;
    int bytecode_address;
    uint16_t locals_count;
    uint8_t upvalue_count;
    VarType type;
    uint8_t arity;
    int enclosing_index;
    bool closure_captures;
    bool closure_escapes;
    bool is_set;
    ParsedUpvalue upvalues[256];
    bool has_params;
    bool is_virtual;
    int param_count;
    ParsedParam *params;
} ParsedProcedure;

typedef struct {
    char *name;
    VarType type;
    char *json; /* "" when the variable has no type definition */
} ParsedGlobalVar;

typedef struct {
    char *name;
    VarType type;
    Value value;
    bool is_set;
} ParsedConstSymbol;

typedef struct {
    char *name;
    char *json;
    bool is_set;
} ParsedTypeEntry;

typedef struct {
    bool has_header;
    bool has_version;
    uint32_t version;

    bool has_cache_count;
    int cache_count;

    bool has_frontend;
    FrontendKind frontend_kind;

    bool has_constants;
    int constants_count;
    Value *constants;
    uint8_t *constant_set;

    bool has_builtin_map;
    int expected_builtin_entries;
    BuiltinMapEntry *builtin_entries;
    int builtin_entry_count;
    int builtin_entry_capacity;

    bool has_procedures;
    int procedures_count;
    ParsedProcedure *procedures;
    uint8_t *procedure_set;

    bool has_const_symbols;
    int expected_const_symbol_count;
    ParsedConstSymbol *const_symbols;
    int const_symbol_count;
    int const_symbol_capacity;

    bool has_layout;
    bool layout_packed_sets;
    int layout_pack_enum;

    ParsedGlobalVar *global_vars;
    int global_var_count;
    int global_var_capacity;

    bool has_types;
    int expected_type_count;
    ParsedTypeEntry *types;
    int type_count;
    int type_capacity;

    bool has_code;
    int expected_code_count;
    uint8_t *code;
    int *lines;
    const char **files; /* interned; NULL: the program's own */
    int code_count;
    int code_capacity;
} ParsedAsmProgram;

typedef struct {
    int asm_line_number;
    int line;
    const char *file;
    uint8_t opcode;
    char **operands;
    int operand_count;
    int operand_capacity;
} ParsedInstruction;

typedef struct {
    char *name;
    int asm_line_number;
    int instruction_index;
} ParsedLabel;

static int parsePscalasm2(const char *input_text, ParsedAsmProgram *program);
static int assembleAndWritePscalasm2(const ParsedAsmProgram *program,
                                     const char *source_hint,
                                     const char *output_path);
static int ensureAssemblerSymbolTables(void);
static void cleanupAssemblerSymbolTables(void);

static void initParsedAsmProgram(ParsedAsmProgram *program) {
    memset(program, 0, sizeof(*program));
}

static void freeParsedAsmProgram(ParsedAsmProgram *program) {
    if (!program) {
        return;
    }

    if (program->constants) {
        for (int i = 0; i < program->constants_count; ++i) {
            freeValue(&program->constants[i]);
        }
    }
    free(program->constants);
    free(program->constant_set);

    if (program->procedures) {
        for (int i = 0; i < program->procedures_count; ++i) {
            free(program->procedures[i].name);
            ParsedProcedure *proc = &program->procedures[i];
            for (int p = 0; proc->params && p < proc->param_count; ++p) {
                for (int k = 0; k < proc->params[p].chain_len; ++k) {
                    free(proc->params[p].chain[k].text);
                    free(proc->params[p].chain[k].display);
                }
            }
            free(proc->params);
        }
    }
    free(program->procedures);
    for (int i = 0; i < program->global_var_count; ++i) {
        free(program->global_vars[i].name);
        free(program->global_vars[i].json);
    }
    free(program->global_vars);
    free(program->procedure_set);

    if (program->const_symbols) {
        for (int i = 0; i < program->const_symbol_count; ++i) {
            free(program->const_symbols[i].name);
            freeValue(&program->const_symbols[i].value);
        }
    }
    free(program->const_symbols);

    if (program->types) {
        for (int i = 0; i < program->type_count; ++i) {
            free(program->types[i].name);
            free(program->types[i].json);
        }
    }
    free(program->types);

    free(program->builtin_entries);
    free(program->code);
    free(program->lines);
    free(program->files);

    initParsedAsmProgram(program);
}

static char *trimInPlace(char *line) {
    while (*line && isspace((unsigned char)*line)) {
        ++line;
    }
    size_t len = strlen(line);
    while (len > 0 && isspace((unsigned char)line[len - 1])) {
        line[--len] = '\0';
    }
    return line;
}

static void skipSpaces(const char **cursor) {
    while (**cursor && isspace((unsigned char)**cursor)) {
        ++(*cursor);
    }
}

static int parseWordToken(const char **cursor, char *buffer, size_t buffer_size) {
    skipSpaces(cursor);
    if (**cursor == '\0') {
        return 0;
    }
    size_t out = 0;
    while (**cursor && !isspace((unsigned char)**cursor)) {
        if (out + 1 < buffer_size) {
            buffer[out++] = **cursor;
        }
        ++(*cursor);
    }
    if (out == 0) {
        return 0;
    }
    buffer[out] = '\0';
    return 1;
}

static int parseLongLongToken(const char **cursor, long long *value_out) {
    skipSpaces(cursor);
    if (**cursor == '\0') {
        return 0;
    }
    char *end = NULL;
    errno = 0;
    long long value = strtoll(*cursor, &end, 0);
    if (errno != 0 || end == *cursor) {
        return 0;
    }
    *cursor = end;
    *value_out = value;
    return 1;
}

/* For the unsigned types, whose values above LLONG_MAX strtoll cannot read. */
static int parseUnsignedLongLongToken(const char **cursor, unsigned long long *value_out) {
    skipSpaces(cursor);
    if (**cursor == '\0' || **cursor == '-') {
        return 0;
    }
    char *end = NULL;
    errno = 0;
    unsigned long long value = strtoull(*cursor, &end, 0);
    if (errno != 0 || end == *cursor) {
        return 0;
    }
    *cursor = end;
    *value_out = value;
    return 1;
}

/* Consumes the next token only if it is exactly `word`. */
static int consumeWordIf(const char **cursor, const char *word) {
    skipSpaces(cursor);
    size_t len = strlen(word);
    if (strncmp(*cursor, word, len) != 0 ||
        ((*cursor)[len] != '\0' && !isspace((unsigned char)(*cursor)[len]))) {
        return 0;
    }
    *cursor += len;
    return 1;
}

static int parseLongDoubleToken(const char **cursor, long double *value_out) {
    skipSpaces(cursor);
    if (**cursor == '\0') {
        return 0;
    }
    char *end = NULL;
    errno = 0;
    long double value = strtold(*cursor, &end);
    if (errno != 0 || end == *cursor) {
        return 0;
    }
    *cursor = end;
    *value_out = value;
    return 1;
}

static int parseQuotedStringToken(const char **cursor, char **value_out) {
    skipSpaces(cursor);
    if (**cursor != '"') {
        return 0;
    }
    ++(*cursor);

    size_t capacity = 32;
    size_t count = 0;
    char *result = (char *)malloc(capacity);
    if (!result) {
        return 0;
    }

    while (**cursor && **cursor != '"') {
        char ch = **cursor;
        ++(*cursor);
        if (ch == '\\') {
            char esc = **cursor;
            if (!esc) {
                free(result);
                return 0;
            }
            ++(*cursor);
            switch (esc) {
                case 'n': ch = '\n'; break;
                case 'r': ch = '\r'; break;
                case 't': ch = '\t'; break;
                case '\\': ch = '\\'; break;
                case '"': ch = '"'; break;
                default: ch = esc; break;
            }
        }

        if (count + 1 >= capacity) {
            size_t new_capacity = capacity * 2u;
            char *new_result = (char *)realloc(result, new_capacity);
            if (!new_result) {
                free(result);
                return 0;
            }
            result = new_result;
            capacity = new_capacity;
        }
        result[count++] = ch;
    }

    if (**cursor != '"') {
        free(result);
        return 0;
    }
    ++(*cursor);

    result[count] = '\0';
    *value_out = result;
    return 1;
}

static int appendBuiltinEntry(ParsedAsmProgram *program, int original_idx, int lowercase_idx) {
    if (program->builtin_entry_count >= program->builtin_entry_capacity) {
        int new_capacity = program->builtin_entry_capacity == 0 ? 16 : program->builtin_entry_capacity * 2;
        BuiltinMapEntry *new_entries =
            (BuiltinMapEntry *)realloc(program->builtin_entries, sizeof(BuiltinMapEntry) * (size_t)new_capacity);
        if (!new_entries) {
            return 0;
        }
        program->builtin_entries = new_entries;
        program->builtin_entry_capacity = new_capacity;
    }
    program->builtin_entries[program->builtin_entry_count].original_idx = original_idx;
    program->builtin_entries[program->builtin_entry_count].lowercase_idx = lowercase_idx;
    program->builtin_entry_count++;
    return 1;
}

static int appendConstSymbol(ParsedAsmProgram *program,
                             const char *name,
                             VarType type,
                             const Value *value) {
    if (!program || !name || !value) {
        return 0;
    }
    if (program->const_symbol_count >= program->const_symbol_capacity) {
        int new_capacity = program->const_symbol_capacity == 0 ? 8 : program->const_symbol_capacity * 2;
        ParsedConstSymbol *new_symbols =
            (ParsedConstSymbol *)realloc(program->const_symbols,
                                         sizeof(ParsedConstSymbol) * (size_t)new_capacity);
        if (!new_symbols) {
            return 0;
        }
        program->const_symbols = new_symbols;
        program->const_symbol_capacity = new_capacity;
    }

    ParsedConstSymbol *slot = &program->const_symbols[program->const_symbol_count];
    memset(slot, 0, sizeof(*slot));
    slot->name = strdup(name);
    if (!slot->name) {
        return 0;
    }
    slot->type = type;
    slot->value = makeCopyOfValue(value);
    slot->is_set = true;
    program->const_symbol_count++;
    return 1;
}

static int appendTypeEntry(ParsedAsmProgram *program,
                           const char *name,
                           const char *json) {
    if (!program || !name || !json) {
        return 0;
    }
    if (program->type_count >= program->type_capacity) {
        int new_capacity = program->type_capacity == 0 ? 8 : program->type_capacity * 2;
        ParsedTypeEntry *new_types =
            (ParsedTypeEntry *)realloc(program->types, sizeof(ParsedTypeEntry) * (size_t)new_capacity);
        if (!new_types) {
            return 0;
        }
        program->types = new_types;
        program->type_capacity = new_capacity;
    }

    ParsedTypeEntry *slot = &program->types[program->type_count];
    memset(slot, 0, sizeof(*slot));
    slot->name = strdup(name);
    slot->json = strdup(json);
    if (!slot->name || !slot->json) {
        free(slot->name);
        free(slot->json);
        memset(slot, 0, sizeof(*slot));
        return 0;
    }
    slot->is_set = true;
    program->type_count++;
    return 1;
}

static int appendCodeByte(ParsedAsmProgram *program, uint8_t byte, const ParsedInstruction *inst) {
    if (program->code_count >= program->code_capacity) {
        int new_capacity = program->code_capacity == 0 ? 256 : program->code_capacity * 2;
        uint8_t *new_code = (uint8_t *)realloc(program->code, sizeof(uint8_t) * (size_t)new_capacity);
        if (!new_code) {
            return 0;
        }
        program->code = new_code;

        int *new_lines = (int *)realloc(program->lines, sizeof(int) * (size_t)new_capacity);
        if (!new_lines) {
            return 0;
        }
        program->lines = new_lines;

        const char **new_files = (const char **)realloc(program->files, sizeof(*new_files) * (size_t)new_capacity);
        if (!new_files) {
            return 0;
        }
        program->files = new_files;
        program->code_capacity = new_capacity;
    }
    program->code[program->code_count] = byte;
    program->lines[program->code_count] = inst->line;
    program->files[program->code_count] = inst->file;
    program->code_count++;
    return 1;
}

static void freeParsedInstruction(ParsedInstruction *inst) {
    if (!inst) {
        return;
    }
    for (int i = 0; i < inst->operand_count; ++i) {
        free(inst->operands[i]);
    }
    free(inst->operands);
    memset(inst, 0, sizeof(*inst));
}

static int appendInstructionOperand(ParsedInstruction *inst, const char *token) {
    if (!inst || !token) {
        return 0;
    }
    if (inst->operand_count >= inst->operand_capacity) {
        int new_capacity = inst->operand_capacity == 0 ? 4 : inst->operand_capacity * 2;
        char **new_operands = (char **)realloc(inst->operands, sizeof(char *) * (size_t)new_capacity);
        if (!new_operands) {
            return 0;
        }
        inst->operands = new_operands;
        inst->operand_capacity = new_capacity;
    }
    char *copy = strdup(token);
    if (!copy) {
        return 0;
    }
    inst->operands[inst->operand_count++] = copy;
    return 1;
}

static int appendInstruction(ParsedInstruction **items,
                             int *count,
                             int *capacity,
                             ParsedInstruction *inst) {
    if (!items || !count || !capacity || !inst) {
        return 0;
    }
    if (*count >= *capacity) {
        int new_capacity = *capacity == 0 ? 64 : (*capacity * 2);
        ParsedInstruction *new_items =
            (ParsedInstruction *)realloc(*items, sizeof(ParsedInstruction) * (size_t)new_capacity);
        if (!new_items) {
            return 0;
        }
        *items = new_items;
        *capacity = new_capacity;
    }
    (*items)[*count] = *inst;
    (*count)++;
    memset(inst, 0, sizeof(*inst));
    return 1;
}

static int appendLabel(ParsedLabel **items,
                       int *count,
                       int *capacity,
                       const char *name,
                       int asm_line_number,
                       int instruction_index) {
    if (!items || !count || !capacity || !name) {
        return 0;
    }
    if (*count >= *capacity) {
        int new_capacity = *capacity == 0 ? 32 : (*capacity * 2);
        ParsedLabel *new_items = (ParsedLabel *)realloc(*items, sizeof(ParsedLabel) * (size_t)new_capacity);
        if (!new_items) {
            return 0;
        }
        *items = new_items;
        *capacity = new_capacity;
    }
    (*items)[*count].name = strdup(name);
    if (!(*items)[*count].name) {
        return 0;
    }
    (*items)[*count].asm_line_number = asm_line_number;
    (*items)[*count].instruction_index = instruction_index;
    (*count)++;
    return 1;
}

static void freeLabels(ParsedLabel *labels, int count) {
    if (!labels) {
        return;
    }
    for (int i = 0; i < count; ++i) {
        free(labels[i].name);
    }
    free(labels);
}

static int parseInt64Exact(const char *text, long long *out) {
    if (!text || !*text || !out) {
        return 0;
    }
    char *end = NULL;
    errno = 0;
    long long value = strtoll(text, &end, 0);
    if (errno != 0 || end == text || *end != '\0') {
        return 0;
    }
    *out = value;
    return 1;
}

static int parseByteExact(const char *text, uint8_t *out) {
    long long value = 0;
    if (!parseInt64Exact(text, &value) || value < 0 || value > 255) {
        return 0;
    }
    *out = (uint8_t)value;
    return 1;
}

static const ParsedLabel *findLabelByName(const ParsedLabel *labels, int label_count, const char *name) {
    if (!labels || !name) {
        return NULL;
    }
    for (int i = 0; i < label_count; ++i) {
        if (labels[i].name && strcmp(labels[i].name, name) == 0) {
            return &labels[i];
        }
    }
    return NULL;
}

static int instructionLengthForAsm(const ParsedInstruction *inst, int *out_length) {
    if (!inst || !out_length) {
        return 0;
    }
    int length = 1;
    if (inst->opcode == JUMP || inst->opcode == JUMP_IF_FALSE) {
        if (inst->operand_count == 1 || inst->operand_count == 4) {
            length = 5;
        } else {
            return 0;
        }
    } else {
        int exact_operands = -1;
        int minimum_operands = 0;
        if (!pscalOpcodeOperandInfo(inst->opcode, &exact_operands, &minimum_operands)) {
            return 0;
        }
        if (exact_operands >= 0) {
            if (inst->operand_count != exact_operands) {
                return 0;
            }
            length = 1 + exact_operands;
        } else {
            if (inst->operand_count < minimum_operands) {
                return 0;
            }
            length = 1 + inst->operand_count;
        }
    }
    *out_length = length;
    return 1;
}

static int buildCodeFromInstructions(ParsedAsmProgram *program,
                                     const ParsedInstruction *instructions,
                                     int instruction_count,
                                     const ParsedLabel *labels,
                                     int label_count) {
    if (!program) {
        return 0;
    }

    int *offsets = NULL;
    if (instruction_count > 0) {
        offsets = (int *)malloc(sizeof(int) * (size_t)(instruction_count + 1));
        if (!offsets) {
            return 0;
        }
    }

    int running_offset = 0;
    for (int i = 0; i < instruction_count; ++i) {
        offsets[i] = running_offset;
        int inst_len = 0;
        if (!instructionLengthForAsm(&instructions[i], &inst_len)) {
            fprintf(stderr, "pscalasm:%d: invalid operand count for opcode '%s'.\n",
                    instructions[i].asm_line_number,
                    pscalOpcodeName(instructions[i].opcode) ? pscalOpcodeName(instructions[i].opcode) : "<unknown>");
            free(offsets);
            return 0;
        }
        running_offset += inst_len;
    }
    if (instruction_count > 0) {
        offsets[instruction_count] = running_offset;
    }

    for (int i = 0; i < label_count; ++i) {
        if (labels[i].instruction_index < 0 || labels[i].instruction_index > instruction_count) {
            fprintf(stderr, "pscalasm:%d: label '%s' has invalid position.\n",
                    labels[i].asm_line_number, labels[i].name ? labels[i].name : "<unnamed>");
            free(offsets);
            return 0;
        }
    }

    for (int i = 0; i < instruction_count; ++i) {
        const ParsedInstruction *inst = &instructions[i];
        if (!appendCodeByte(program, inst->opcode, inst)) {
            free(offsets);
            return 0;
        }

        if (inst->opcode == JUMP || inst->opcode == JUMP_IF_FALSE) {
            int32_t distance = 0;
            if (inst->operand_count == 4) {
                uint8_t b0 = 0, b1 = 0, b2 = 0, b3 = 0;
                if (!parseByteExact(inst->operands[0], &b0) ||
                    !parseByteExact(inst->operands[1], &b1) ||
                    !parseByteExact(inst->operands[2], &b2) ||
                    !parseByteExact(inst->operands[3], &b3)) {
                    fprintf(stderr, "pscalasm:%d: jump with four operands requires byte values.\n",
                            inst->asm_line_number);
                    free(offsets);
                    return 0;
                }
                distance = (int32_t)(((uint32_t)b0 << 24) | ((uint32_t)b1 << 16) |
                                     ((uint32_t)b2 << 8) | (uint32_t)b3);
            } else if (inst->operand_count == 1) {
                const char *op = inst->operands[0];
                long long numeric_distance = 0;
                if (parseInt64Exact(op, &numeric_distance)) {
                    if (numeric_distance < INT32_MIN || numeric_distance > INT32_MAX) {
                        fprintf(stderr, "pscalasm:%d: jump distance out of range: %lld.\n",
                                inst->asm_line_number, numeric_distance);
                        free(offsets);
                        return 0;
                    }
                    distance = (int32_t)numeric_distance;
                } else {
                    const char *label_name = op;
                    if (*label_name == '@') {
                        ++label_name;
                    }
                    const ParsedLabel *target = findLabelByName(labels, label_count, label_name);
                    if (!target) {
                        fprintf(stderr, "pscalasm:%d: unknown label '%s'.\n",
                                inst->asm_line_number, label_name);
                        free(offsets);
                        return 0;
                    }
                    int target_offset = offsets[target->instruction_index];
                    int origin_after_inst = offsets[i] + 5;
                    long long delta = (long long)target_offset - (long long)origin_after_inst;
                    if (delta < INT32_MIN || delta > INT32_MAX) {
                        fprintf(stderr, "pscalasm:%d: jump to label '%s' out of int32 range.\n",
                                inst->asm_line_number, label_name);
                        free(offsets);
                        return 0;
                    }
                    distance = (int32_t)delta;
                }
            } else {
                fprintf(stderr, "pscalasm:%d: jump opcode requires 1 label/offset operand or 4 raw bytes.\n",
                        inst->asm_line_number);
                free(offsets);
                return 0;
            }

            uint32_t encoded = (uint32_t)distance;
            if (!appendCodeByte(program, (uint8_t)((encoded >> 24) & 0xFF), inst) ||
                !appendCodeByte(program, (uint8_t)((encoded >> 16) & 0xFF), inst) ||
                !appendCodeByte(program, (uint8_t)((encoded >> 8) & 0xFF), inst) ||
                !appendCodeByte(program, (uint8_t)(encoded & 0xFF), inst)) {
                free(offsets);
                return 0;
            }
            continue;
        }

        for (int opi = 0; opi < inst->operand_count; ++opi) {
            uint8_t byte = 0;
            if (!parseByteExact(inst->operands[opi], &byte)) {
                fprintf(stderr, "pscalasm:%d: operand '%s' is not a byte value.\n",
                        inst->asm_line_number, inst->operands[opi]);
                free(offsets);
                return 0;
            }
            if (!appendCodeByte(program, byte, inst)) {
                free(offsets);
                return 0;
            }
        }
    }

    free(offsets);
    return 1;
}

static int hex_nibble(char c) {
    if (c >= '0' && c <= '9') {
        return c - '0';
    }
    if (c >= 'a' && c <= 'f') {
        return 10 + (c - 'a');
    }
    if (c >= 'A' && c <= 'F') {
        return 10 + (c - 'A');
    }
    return -1;
}

static int appendRawByte(uint8_t **buffer, size_t *count, size_t *capacity, uint8_t value) {
    if (*count >= *capacity) {
        size_t new_capacity = (*capacity == 0) ? 4096u : (*capacity * 2u);
        uint8_t *new_buffer = (uint8_t *)realloc(*buffer, new_capacity);
        if (!new_buffer) {
            return 0;
        }
        *buffer = new_buffer;
        *capacity = new_capacity;
    }
    (*buffer)[(*count)++] = value;
    return 1;
}

static int parseLegacyPscalasmBlock(const char *input_text, uint8_t **out_bytes, size_t *out_len) {
    if (!input_text) {
        return 0;
    }

    char *copy = strdup(input_text);
    if (!copy) {
        return 0;
    }

    int in_block = 0;
    int in_hex = 0;
    int found_block = 0;
    long long expected_bytes = -1;
    uint8_t *bytes = NULL;
    size_t count = 0;
    size_t capacity = 0;

    char *saveptr = NULL;
    for (char *line = strtok_r(copy, "\n", &saveptr); line; line = strtok_r(NULL, "\n", &saveptr)) {
        if (!in_block) {
            if (strstr(line, "== PSCALASM BEGIN v1 ==") != NULL) {
                in_block = 1;
                found_block = 1;
            }
            continue;
        }

        if (strstr(line, "== PSCALASM END ==") != NULL) {
            break;
        }

        if (strncmp(line, "bytes:", 6) == 0) {
            const char *p = line + 6;
            while (*p != '\0' && isspace((unsigned char)*p)) {
                ++p;
            }
            if (*p != '\0') {
                char *end = NULL;
                errno = 0;
                long long parsed = strtoll(p, &end, 10);
                if (errno == 0 && end != p && parsed >= 0) {
                    expected_bytes = parsed;
                }
            }
            continue;
        }

        if (strncmp(line, "hex:", 4) == 0) {
            in_hex = 1;
            continue;
        }

        if (!in_hex) {
            continue;
        }

        for (const char *p = line; *p != '\0'; ) {
            while (*p != '\0' && !isxdigit((unsigned char)*p)) {
                ++p;
            }
            if (*p == '\0') {
                break;
            }

            int hi = hex_nibble(*p++);
            while (*p != '\0' && !isxdigit((unsigned char)*p)) {
                ++p;
            }
            if (*p == '\0') {
                break;
            }
            int lo = hex_nibble(*p++);

            if (hi < 0 || lo < 0) {
                continue;
            }
            if (!appendRawByte(&bytes, &count, &capacity, (uint8_t)((hi << 4) | lo))) {
                free(bytes);
                free(copy);
                return 0;
            }
        }
    }

    free(copy);

    if (!found_block) {
        return 0;
    }
    if (expected_bytes >= 0 && (size_t)expected_bytes != count) {
        fprintf(stderr,
                "pscalasm: byte count mismatch (header=%lld parsed=%zu).\n",
                expected_bytes, count);
        free(bytes);
        return -1;
    }

    *out_bytes = bytes;
    *out_len = count;
    return 1;
}

static int parseShellFunctionPointerPayload(const char *asm_text, Value *value_out) {
    if (!asm_text || !value_out) {
        return 0;
    }

    ParsedAsmProgram nested;
    initParsedAsmProgram(&nested);
    int parse_status = parsePscalasm2(asm_text, &nested);
    if (parse_status <= 0) {
        freeParsedAsmProgram(&nested);
        return 0;
    }

    char tmp_path[] = "/tmp/pscalasm-shellfn-XXXXXX";
    int fd = mkstemp(tmp_path);
    if (fd < 0) {
        freeParsedAsmProgram(&nested);
        return 0;
    }
    close(fd);

    int ok = assembleAndWritePscalasm2(&nested, "<inline-shellfn>", tmp_path);
    freeParsedAsmProgram(&nested);
    if (!ok) {
        unlink(tmp_path);
        return 0;
    }

    if (!ensureAssemblerSymbolTables()) {
        unlink(tmp_path);
        return 0;
    }

    ShellCompiledFunction *compiled =
        (ShellCompiledFunction *)calloc(1, sizeof(ShellCompiledFunction));
    if (!compiled) {
        cleanupAssemblerSymbolTables();
        unlink(tmp_path);
        return 0;
    }

    compiled->magic = SHELL_COMPILED_FUNCTION_MAGIC;
    initBytecodeChunk(&compiled->chunk);
    if (!loadBytecodeFromFile(tmp_path, &compiled->chunk)) {
        free(compiled);
        cleanupAssemblerSymbolTables();
        unlink(tmp_path);
        return 0;
    }

    cleanupAssemblerSymbolTables();
    unlink(tmp_path);

    value_out->type = TYPE_POINTER;
    pscalPointerEnsureObj(value_out);
    AS_POINTER(*value_out) = (Value *)compiled;
    PTR_BASE_TYPE_NODE(*value_out) = SHELL_FUNCTION_PTR_SENTINEL;
    return 1;
}

/* A string constant's payload: a quoted string, or the word null for a string
 * with no buffer at all, which the cache keeps apart from "". */
static int parseAsmStringPayload(VarType type, const char **cursor, Value *value_out) {
    char *text = NULL;
    if (!consumeWordIf(cursor, "null") && !parseQuotedStringToken(cursor, &text)) {
        return 0;
    }
    StringObj *str_obj = pscalStringObjCreate(-1, type);
    if (!str_obj) {
        free(text);
        return 0;
    }
    Value v = {0};
    v.type = type;
    pscalValueSetHeapPtrBits(&v, str_obj);
    str_obj->buffer = text;
    *value_out = v;
    return 1;
}

static int parseAsmConstantValue(VarType type, const char **cursor, Value *value_out);

/* `dims D elem T bounds <lb ub>... values N <element>...`. The elements are
 * untyped and read as T, or, after `typed_values N` instead, each is spelled
 * `<type> <payload>` (pscald writes that form for any element the untyped list
 * cannot carry). D is 0, with no bounds and no values, for an empty dynamic
 * array such as Aether's `[]`. */
static int parseAsmArrayValue(const char **cursor, Value *value_out) {
    char keyword[32];
    long long dims_ll = 0;
    long long elem_type_ll = 0;
    long long declared_total_ll = 0;

    if (!parseWordToken(cursor, keyword, sizeof(keyword)) || strcmp(keyword, "dims") != 0 ||
        !parseLongLongToken(cursor, &dims_ll) || dims_ll < 0 || dims_ll > 32 ||
        !parseWordToken(cursor, keyword, sizeof(keyword)) || strcmp(keyword, "elem") != 0 ||
        !parseLongLongToken(cursor, &elem_type_ll) ||
        elem_type_ll < TYPE_UNKNOWN || elem_type_ll > ASM_LAST_VAR_TYPE ||
        !parseWordToken(cursor, keyword, sizeof(keyword)) || strcmp(keyword, "bounds") != 0) {
        return 0;
    }

    int dims = (int)dims_ll;
    VarType elem_type = (VarType)elem_type_ll;
    if (dims == 0) {
        // makeEmptyArray builds just what the cache reads back for one.
        if (!consumeWordIf(cursor, "values") ||
            !parseLongLongToken(cursor, &declared_total_ll) || declared_total_ll != 0) {
            return 0;
        }
        *value_out = makeEmptyArray(elem_type, NULL);
        return 1;
    }

    int *lower_bounds = (int *)calloc((size_t)dims, sizeof(int));
    int *upper_bounds = (int *)calloc((size_t)dims, sizeof(int));
    if (!lower_bounds || !upper_bounds) {
        free(lower_bounds);
        free(upper_bounds);
        return 0;
    }
    for (int i = 0; i < dims; ++i) {
        long long lb = 0;
        long long ub = 0;
        if (!parseLongLongToken(cursor, &lb) || !parseLongLongToken(cursor, &ub) ||
            lb < INT32_MIN || lb > INT32_MAX || ub < INT32_MIN || ub > INT32_MAX ||
            ub < lb) {
            free(lower_bounds);
            free(upper_bounds);
            return 0;
        }
        lower_bounds[i] = (int)lb;
        upper_bounds[i] = (int)ub;
    }

    bool typed = false;
    if (!parseWordToken(cursor, keyword, sizeof(keyword))) {
        free(lower_bounds);
        free(upper_bounds);
        return 0;
    }
    if (strcmp(keyword, "typed_values") == 0) {
        typed = true;
    } else if (strcmp(keyword, "values") != 0) {
        free(lower_bounds);
        free(upper_bounds);
        return 0;
    }
    if (!parseLongLongToken(cursor, &declared_total_ll) ||
        declared_total_ll < 0 || declared_total_ll > INT32_MAX) {
        free(lower_bounds);
        free(upper_bounds);
        return 0;
    }

    Value arr = makeEmptyArray(elem_type, NULL);
    ARRAY_DIMENSIONS(arr) = dims;
    ARRAY_LOWER_BOUNDS(arr) = lower_bounds;
    ARRAY_UPPER_BOUNDS(arr) = upper_bounds;
    ARRAY_LOWER_BOUND(arr) = lower_bounds[0];
    ARRAY_UPPER_BOUND(arr) = upper_bounds[0];
    ARRAY_IS_PACKED(arr) = isPackedByteElementType(elem_type);

    int total = calculateArrayTotalSize(&arr);
    if (total < 0 || declared_total_ll != total) {
        freeValue(&arr);
        return 0;
    }
    if (total == 0) {
        *value_out = arr;
        return 1;
    }

    if (ARRAY_IS_PACKED(arr)) {
        AS_ARRAY_RAW(arr) = (uint8_t *)calloc((size_t)total, sizeof(uint8_t));
        if (!AS_ARRAY_RAW(arr)) {
            freeValue(&arr);
            return 0;
        }
    } else {
        AS_ARRAY(arr) = (Value *)calloc((size_t)total, sizeof(Value));
        if (!AS_ARRAY(arr)) {
            freeValue(&arr);
            return 0;
        }
    }

    for (int i = 0; i < total; ++i) {
        if (typed) {
            long long tag = -1;
            Value elem = {0};
            if (!parseLongLongToken(cursor, &tag) ||
                tag < TYPE_UNKNOWN || tag > ASM_LAST_VAR_TYPE ||
                !parseAsmConstantValue((VarType)tag, cursor, &elem)) {
                freeValue(&arr);
                return 0;
            }
            if (ARRAY_IS_PACKED(arr)) {
                // As the cache's readValue does: a packed array keeps each
                // element's low byte.
                AS_ARRAY_RAW(arr)[i] = (uint8_t)AS_INTEGER(elem);
                freeValue(&elem);
            } else {
                AS_ARRAY(arr)[i] = elem;
            }
            continue;
        }

        if (ARRAY_IS_PACKED(arr)) {
            long long n = 0;
            if (!parseLongLongToken(cursor, &n) || n < 0 || n > 255) {
                freeValue(&arr);
                return 0;
            }
            AS_ARRAY_RAW(arr)[i] = (uint8_t)n;
            continue;
        }

        Value elem = {0};
        elem.type = elem_type;
        switch (elem_type) {
            case TYPE_INT32:
            case TYPE_WORD:
            case TYPE_BYTE:
            case TYPE_BOOLEAN:
            case TYPE_INT8:
            case TYPE_INT16:
            case TYPE_INT64:
            case TYPE_UINT8:
            case TYPE_UINT16:
            case TYPE_UINT32:
            case TYPE_UINT64:
            case TYPE_FLOAT:
            case TYPE_DOUBLE:
            case TYPE_LONG_DOUBLE:
            case TYPE_STRING:
            case TYPE_CHAR:
                // Each of these is spelled exactly like the scalar constant.
                if (!parseAsmConstantValue(elem_type, cursor, &elem)) {
                    freeValue(&arr);
                    return 0;
                }
                break;
            case TYPE_NIL:
                if (!consumeWordIf(cursor, "nil")) {
                    freeValue(&arr);
                    return 0;
                }
                elem = makeNil();
                break;
            default:
                freeValue(&arr);
                return 0;
        }
        AS_ARRAY(arr)[i] = elem;
    }

    *value_out = arr;
    return 1;
}

/* A type's AST as pscald writes it, or NULL with the reason printed. */
static AST *typeFromJson(const char *json, const char *of) {
    char problem[200];
    AST *type = loadASTFromJSON(json, problem, sizeof(problem));
    if (!type) fprintf(stderr, "pscalasm: the type JSON of %s: %s.\n", of, problem);
    return type;
}

/* `fields N pack P overlay O [overlay data] (field ...)*`, as pscald's
 * emitAsmV2ValuePayload writes a TYPE_RECORD constant. */
static int parseAsmRecordValue(const char **cursor, Value *value_out) {
    Value v = {0};
    v.type = TYPE_RECORD;
    if (consumeWordIf(cursor, "null")) {
        pscalValueSetHeapPtrBits(&v, NULL);
        *value_out = v;
        return 1;
    }
    long long count = 0, pack = 0, has_ov = 0;
    if (!consumeWordIf(cursor, "fields") || !parseLongLongToken(cursor, &count) ||
        !consumeWordIf(cursor, "pack") || !parseLongLongToken(cursor, &pack) ||
        !consumeWordIf(cursor, "overlay") || !parseLongLongToken(cursor, &has_ov) ||
        count < 0 || count > 1000000 || pack < 0 || pack > 255) {
        return 0;
    }
    long long active = -1, nbytes = 0, nfields = 0;
    if (has_ov) {
        if (!parseLongLongToken(cursor, &active) || !parseLongLongToken(cursor, &nbytes) ||
            !parseLongLongToken(cursor, &nfields) || nfields < 0 || nfields > count ||
            nbytes < 0 || nbytes > (1LL << 30) || active >= count) {
            return 0;
        }
    }
    size_t extra = has_ov ? recordOverlayAllocSize((uint32_t)nfields, (uint32_t)nbytes) : 0;
    RecordObj *r = pscalRecordObjAllocateRaw((uint32_t)count, extra);
    r->pack_align = (uint8_t)pack;
    pscalValueSetHeapPtrBits(&v, r);
    int ok = 1;
    if (has_ov) {
        r->has_overlay = 1;
        RecordOverlay *ov = recordOverlayOf(r);
        ov->active = (int32_t)active;
        ov->nbytes = (uint32_t)nbytes;
        ov->nfields = (uint32_t)nfields;
        int32_t *offs = recordOverlayOffsets(ov);
        int32_t *sizes = recordOverlaySizes(ov);
        uint8_t *bytes = recordOverlayBytes(ov);
        long long n = 0;
        for (long long k = 0; ok && k < nfields; ++k) { ok = parseLongLongToken(cursor, &n); offs[k] = (int32_t)n; }
        for (long long k = 0; ok && k < nfields; ++k) { ok = parseLongLongToken(cursor, &n); sizes[k] = (int32_t)n; }
        for (long long k = 0; ok && k < nbytes; ++k) {
            ok = parseLongLongToken(cursor, &n) && n >= 0 && n <= 255;
            bytes[k] = (uint8_t)n;
        }
    }
    for (long long i = 0; ok && i < count; ++i) {
        FieldValue *d = &r->field_block[i];
        d->storage = &d->value;
        d->value.type = TYPE_VOID;
        if (!consumeWordIf(cursor, "field")) { ok = 0; break; }
        if (!consumeWordIf(cursor, "none")) {
            char *name = NULL;
            if (!parseQuotedStringToken(cursor, &name)) { ok = 0; break; }
            d->name = pscalInternName(name);
            free(name);
        }
        long long decl = 0, slot = 0, vshared = 0, vsec = 0, varm = 0, ovidx = 0, owner = -1;
        if (!parseLongLongToken(cursor, &decl) || !parseLongLongToken(cursor, &slot) ||
            !parseLongLongToken(cursor, &vshared) || !parseLongLongToken(cursor, &vsec) ||
            !parseLongLongToken(cursor, &varm) || !parseLongLongToken(cursor, &ovidx) ||
            ovidx < 0 || ovidx > nfields) {
            ok = 0;
            break;
        }
        d->declared_type = (VarType)decl;
        d->slot_index = (int)slot;
        d->variant_shared = vshared != 0;
        d->variant_section = (uint16_t)vsec;
        d->variant_arm = (uint16_t)varm;
        d->overlay_index = (uint16_t)ovidx;
        if (!consumeWordIf(cursor, "none")) {
            char *json = NULL;
            if (!parseQuotedStringToken(cursor, &json)) { ok = 0; break; }
            /* Like the cache's copy, it lives for the process. */
            d->type_def = typeFromJson(json, d->name ? d->name : "a field");
            free(json);
            if (!d->type_def) { ok = 0; break; }
        }
        if (!parseLongLongToken(cursor, &owner)) { ok = 0; break; }
        if (owner >= 0) {
            if (owner >= i || !r->field_block[owner].owns_storage) { ok = 0; break; }
            d->storage = &r->field_block[owner].value;
            d->owns_storage = false;
            continue;
        }
        long long vt = 0;
        if (!parseLongLongToken(cursor, &vt) || !parseAsmConstantValue((VarType)vt, cursor, &d->value)) {
            ok = 0;
            break;
        }
        d->owns_storage = true;
    }
    if (!ok) {
        freeValue(&v);
        return 0;
    }
    *value_out = v;
    return 1;
}

/* One case per type core/cache.c's writeValue() serializes: the payloads
 * pscald's emitAsmV2ValuePayload() writes for each. */
static int parseAsmConstantValue(VarType type, const char **cursor, Value *value_out) {
    if (type == TYPE_ARRAY) {
        return parseAsmArrayValue(cursor, value_out);
    }
    if (type == TYPE_RECORD) {
        return parseAsmRecordValue(cursor, value_out);
    }

    Value v = {0};
    v.type = type;

    switch (type) {
        case TYPE_INT32:
        case TYPE_WORD:
        case TYPE_BYTE:
        case TYPE_BOOLEAN:
        case TYPE_INT8:
        case TYPE_INT16:
        case TYPE_INT64:
        case TYPE_THREAD: {
            long long n = 0;
            if (!parseLongLongToken(cursor, &n)) {
                return 0;
            }
            SET_INT_VALUE(&v, n);
            break;
        }
        case TYPE_CURRENCY: {
            long long n = 0;
            if (!parseLongLongToken(cursor, &n)) {
                return 0;
            }
            v.bits = (uint64_t)n;
            break;
        }
        case TYPE_UINT8:
        case TYPE_UINT16:
        case TYPE_UINT32:
        case TYPE_UINT64: {
            unsigned long long n = 0;
            if (!parseUnsignedLongLongToken(cursor, &n)) {
                return 0;
            }
            // SET_INT_VALUE stores the exact 64-bit pattern (VAL_UINT
            // reinterprets it), same as cache.c's readValue for this family.
            SET_INT_VALUE(&v, (long long)n);
            break;
        }
        case TYPE_FLOAT:
        case TYPE_DOUBLE:
        case TYPE_LONG_DOUBLE: {
            long double n = 0.0;
            if (!parseLongDoubleToken(cursor, &n)) {
                return 0;
            }
            SET_REAL_VALUE(&v, n);
            break;
        }
        case TYPE_STRING:
        case TYPE_UNICODE_STRING:
            return parseAsmStringPayload(type, cursor, value_out);
        case TYPE_CHAR: {
            // The cache reads a char back through a plain `char`, which is
            // signed on macOS, so pscald can print one as -128..-1.
            long long n = 0;
            if (!parseLongLongToken(cursor, &n) || n < -128 || n > 255) {
                return 0;
            }
            SET_INT_VALUE(&v, n);
            break;
        }
        case TYPE_WIDECHAR: {
            long long n = 0;
            if (!parseLongLongToken(cursor, &n) || n < INT32_MIN || n > INT32_MAX) {
                return 0;
            }
            v = makeWideChar((int)n);
            break;
        }
        case TYPE_NIL:
            break;
        case TYPE_VOID:
            v = makeVoid();
            break;
        case TYPE_TASK:
        case TYPE_CHANNEL:
            // Only ever the unset handle; see pscald.
            pscalValueSetHeapPtrBits(&v, NULL);
            break;
        case TYPE_MEMORYSTREAM: {
            if (consumeWordIf(cursor, "null")) {
                pscalValueSetHeapPtrBits(&v, NULL);
                break;
            }
            long long size = 0;
            if (!consumeWordIf(cursor, "bytes") ||
                !parseLongLongToken(cursor, &size) || size < 0 || size >= INT32_MAX) {
                return 0;
            }
            unsigned char *bytes = NULL;
            if (size > 0) {
                // NUL-terminated with capacity size+1, as the cache builds it.
                bytes = (unsigned char *)malloc((size_t)size + 1u);
                if (!bytes) {
                    return 0;
                }
                for (long long i = 0; i < size; ++i) {
                    long long n = 0;
                    if (!parseLongLongToken(cursor, &n) || n < 0 || n > 255) {
                        free(bytes);
                        return 0;
                    }
                    bytes[i] = (unsigned char)n;
                }
                bytes[size] = '\0';
            }
            MStream *ms = createMStream();
            pscalValueSetHeapPtrBits(&v, ms);
            if (bytes) {
                ms->buffer = bytes;
                ms->size = (int)size;
                ms->capacity = (int)size + 1;
            }
            break;
        }
        case TYPE_ENUM: {
            char *enum_name = NULL;
            long long ordinal = 0;
            if (!parseQuotedStringToken(cursor, &enum_name) ||
                !parseLongLongToken(cursor, &ordinal) ||
                ordinal < INT32_MIN || ordinal > INT32_MAX) {
                free(enum_name);
                return 0;
            }
            v = makeEnum(enum_name, (int)ordinal);
            free(enum_name);
            break;
        }
        case TYPE_SET: {
            long long set_size = 0;
            if (!parseLongLongToken(cursor, &set_size) ||
                set_size < 0 || set_size > INT32_MAX) {
                return 0;
            }
            SetObj *set_obj = pscalSetObjCreate();
            pscalValueSetHeapPtrBits(&v, set_obj);
            set_obj->set_size = (int)set_size;
            if (set_obj->set_size > 0) {
                set_obj->set_values =
                    (long long *)calloc((size_t)set_obj->set_size, sizeof(long long));
                if (!set_obj->set_values) {
                    return 0;
                }
                for (int i = 0; i < set_obj->set_size; ++i) {
                    if (!parseLongLongToken(cursor, &set_obj->set_values[i])) {
                        free(set_obj->set_values);
                        set_obj->set_values = NULL;
                        set_obj->set_size = 0;
                        return 0;
                    }
                }
            }
            break;
        }
        case TYPE_POINTER: {
            char keyword[32];
            if (!parseWordToken(cursor, keyword, sizeof(keyword))) {
                return 0;
            }
            if (strcmp(keyword, "null") == 0) {
                pscalValueSetHeapPtrBits(&v, NULL);
                break;
            }
            if (strcmp(keyword, "shellfn_asm") == 0) {
                char *nested_asm = NULL;
                if (!parseQuotedStringToken(cursor, &nested_asm)) {
                    return 0;
                }
                int ok = parseShellFunctionPointerPayload(nested_asm, &v);
                free(nested_asm);
                if (!ok) {
                    return 0;
                }
                break;
            }
            if (strcmp(keyword, "charptr") == 0) {
                char *text = NULL;
                if (!parseQuotedStringToken(cursor, &text)) {
                    return 0;
                }
                pscalPointerEnsureObj(&v);
                AS_POINTER(v) = (Value *)text;
                PTR_BASE_TYPE_NODE(v) = SERIALIZED_CHAR_PTR_SENTINEL;
                break;
            }
            if (strcmp(keyword, "typed_nil") == 0) {
                // A nil pointer that keeps its base type (cache pointer kind
                // 4), given as that type's AST JSON, or `none`.
                AST *base = NULL;
                if (!consumeWordIf(cursor, "none")) {
                    char *json = NULL;
                    if (!parseQuotedStringToken(cursor, &json)) {
                        return 0;
                    }
                    base = typeFromJson(json, "a nil pointer");
                    free(json);
                    if (!base) {
                        return 0;
                    }
                }
                // Like the cache's copy, it lives for the process: a pointer
                // borrows its base type and never frees it.
                pscalPointerEnsureObj(&v);
                AS_POINTER(v) = NULL;
                PTR_BASE_TYPE_NODE(v) = base;
                break;
            }
            if (strcmp(keyword, "opaque_addr") == 0) {
                char addr_token[64];
                if (!parseWordToken(cursor, addr_token, sizeof(addr_token))) {
                    return 0;
                }
                char *end = NULL;
                errno = 0;
                unsigned long long addr = strtoull(addr_token, &end, 0);
                if (errno != 0 || end == addr_token || *end != '\0') {
                    return 0;
                }
                pscalPointerEnsureObj(&v);
                AS_POINTER(v) = (Value *)(uintptr_t)addr;
                PTR_BASE_TYPE_NODE(v) = OPAQUE_POINTER_SENTINEL;
                break;
            }
            return 0;
        }
        default:
            return 0;
    }

    *value_out = v;
    return 1;
}

static int parsePscalasm2(const char *input_text, ParsedAsmProgram *program) {
    if (!input_text || !program) {
        return -1;
    }

    char *copy = strdup(input_text);
    if (!copy) {
        return -1;
    }

    int line_number = 0;
    char *saveptr = NULL;
    ParsedInstruction *instructions = NULL;
    int instruction_count = 0;
    int instruction_capacity = 0;
    const char *file = NULL;
    ParsedLabel *labels = NULL;
    int label_count = 0;
    int label_capacity = 0;

    for (char *line = strtok_r(copy, "\n", &saveptr); line; line = strtok_r(NULL, "\n", &saveptr)) {
        line_number++;
        size_t line_len = strlen(line);
        if (line_len > 0 && line[line_len - 1] == '\r') {
            line[line_len - 1] = '\0';
        }

        char *trimmed = trimInPlace(line);
        if (*trimmed == '\0' || *trimmed == ';' || *trimmed == '#') {
            continue;
        }

        if (!program->has_header) {
            if (strcmp(trimmed, "PSCALASM2") != 0) {
                free(copy);
                return 0;
            }
            program->has_header = true;
            continue;
        }

        const char *cursor = trimmed;
        char directive[64];
        if (!parseWordToken(&cursor, directive, sizeof(directive))) {
            continue;
        }

        if (strcmp(directive, "version") == 0) {
            long long v = 0;
            if (!parseLongLongToken(&cursor, &v) || v < 0 || v > UINT32_MAX) {
                fprintf(stderr, "pscalasm:%d: invalid version directive.\n", line_number);
                free(copy);
                return -1;
            }
            program->version = (uint32_t)v;
            program->has_version = true;
            continue;
        }

        // VM 2.0 Phase 2a: optional directive sizing the global-access cache
        // side table (chunk.caches) for hand-assembled programs that use
        // GET_GLOBAL/SET_GLOBAL/GET_GLOBAL16/SET_GLOBAL16 (whose cache_id
        // operand is a raw byte pair the .asm author supplies directly, like
        // any other operand). Defaults to 0 (no cache sites) when omitted --
        // fine for programs that don't touch those opcodes.
        /* Which frontend's conventions the assembled chunk runs under (the
         * PSB3 header's frontend field; see common/frontend_kind.h). Optional,
         * and omitted means FRONTEND_KIND_UNKNOWN -- what a hand-written .asm
         * implies and what every .asm meant before this directive existed, so
         * leaving it out keeps the Pascal-compatible defaults. pscald emits it
         * only for a chunk that does name a frontend, which is what makes
         * `pscald --emit-asm | pscalasm` round-trip an Aether or shell chunk
         * without quietly turning it into a Pascal one. */
        if (strcmp(directive, "frontend") == 0) {
            char name[32];
            if (!parseWordToken(&cursor, name, sizeof(name)) ||
                !frontendKindFromName(name, &program->frontend_kind)) {
                fprintf(stderr, "pscalasm:%d: invalid frontend directive.\n", line_number);
                free(copy);
                return -1;
            }
            program->has_frontend = true;
            continue;
        }

        if (strcmp(directive, "cache_count") == 0) {
            long long v = 0;
            if (!parseLongLongToken(&cursor, &v) || v < 0 || v > 0xFFFF) {
                fprintf(stderr, "pscalasm:%d: invalid cache_count directive.\n", line_number);
                free(copy);
                return -1;
            }
            program->cache_count = (int)v;
            program->has_cache_count = true;
            continue;
        }

        if (strcmp(directive, "constants") == 0) {
            long long count = 0;
            if (!parseLongLongToken(&cursor, &count) || count < 0 || count > INT32_MAX) {
                fprintf(stderr, "pscalasm:%d: invalid constants directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (program->has_constants) {
                fprintf(stderr, "pscalasm:%d: duplicate constants directive.\n", line_number);
                free(copy);
                return -1;
            }
            program->has_constants = true;
            program->constants_count = (int)count;
            if (program->constants_count > 0) {
                program->constants = (Value *)calloc((size_t)program->constants_count, sizeof(Value));
                program->constant_set = (uint8_t *)calloc((size_t)program->constants_count, sizeof(uint8_t));
                if (!program->constants || !program->constant_set) {
                    fprintf(stderr, "pscalasm:%d: out of memory allocating constants.\n", line_number);
                    free(copy);
                    return -1;
                }
            }
            continue;
        }

        if (strcmp(directive, "const") == 0) {
            long long idx_ll = -1;
            long long type_ll = -1;
            if (!program->has_constants) {
                fprintf(stderr, "pscalasm:%d: const before constants directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (!parseLongLongToken(&cursor, &idx_ll) ||
                !parseLongLongToken(&cursor, &type_ll) ||
                idx_ll < 0 || idx_ll >= program->constants_count ||
                type_ll < TYPE_UNKNOWN || type_ll > ASM_LAST_VAR_TYPE) {
                fprintf(stderr, "pscalasm:%d: invalid const directive header.\n", line_number);
                free(copy);
                return -1;
            }

            int idx = (int)idx_ll;
            if (program->constant_set[idx]) {
                fprintf(stderr, "pscalasm:%d: duplicate const index %d.\n", line_number, idx);
                free(copy);
                return -1;
            }

            VarType type = (VarType)type_ll;
            Value parsed = {0};
            if (!parseAsmConstantValue(type, &cursor, &parsed)) {
                fprintf(stderr, "pscalasm:%d: invalid constant payload for type %s.\n",
                        line_number, varTypeToString(type));
                free(copy);
                return -1;
            }

            skipSpaces(&cursor);
            if (*cursor != '\0') {
                freeValue(&parsed);
                fprintf(stderr, "pscalasm:%d: trailing text in const directive.\n", line_number);
                free(copy);
                return -1;
            }

            program->constants[idx] = parsed;
            program->constant_set[idx] = 1;
            continue;
        }

        if (strcmp(directive, "builtin_map") == 0) {
            long long count = 0;
            if (!parseLongLongToken(&cursor, &count) || count < 0 || count > INT32_MAX) {
                fprintf(stderr, "pscalasm:%d: invalid builtin_map directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (program->has_builtin_map) {
                fprintf(stderr, "pscalasm:%d: duplicate builtin_map directive.\n", line_number);
                free(copy);
                return -1;
            }
            program->has_builtin_map = true;
            program->expected_builtin_entries = (int)count;
            continue;
        }

        if (strcmp(directive, "builtin") == 0) {
            long long original = -1;
            long long lower = -1;
            if (!program->has_builtin_map) {
                fprintf(stderr, "pscalasm:%d: builtin before builtin_map.\n", line_number);
                free(copy);
                return -1;
            }
            if (!parseLongLongToken(&cursor, &original) ||
                !parseLongLongToken(&cursor, &lower) ||
                original < 0 || lower < 0 ||
                original > INT32_MAX || lower > INT32_MAX) {
                fprintf(stderr, "pscalasm:%d: invalid builtin directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (!appendBuiltinEntry(program, (int)original, (int)lower)) {
                fprintf(stderr, "pscalasm:%d: out of memory adding builtin map entry.\n", line_number);
                free(copy);
                return -1;
            }
            continue;
        }

        if (strcmp(directive, "const_symbols") == 0) {
            long long count = 0;
            if (!parseLongLongToken(&cursor, &count) || count < 0 || count > INT32_MAX) {
                fprintf(stderr, "pscalasm:%d: invalid const_symbols directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (program->has_const_symbols) {
                fprintf(stderr, "pscalasm:%d: duplicate const_symbols directive.\n", line_number);
                free(copy);
                return -1;
            }
            program->has_const_symbols = true;
            program->expected_const_symbol_count = (int)count;
            continue;
        }

        if (strcmp(directive, "const_symbol") == 0) {
            char *name = NULL;
            long long type_ll = -1;
            Value parsed_value = {0};
            if (!program->has_const_symbols) {
                fprintf(stderr, "pscalasm:%d: const_symbol before const_symbols.\n", line_number);
                free(copy);
                return -1;
            }
            if (!parseQuotedStringToken(&cursor, &name) ||
                !parseLongLongToken(&cursor, &type_ll) ||
                type_ll < TYPE_UNKNOWN || type_ll > ASM_LAST_VAR_TYPE) {
                free(name);
                fprintf(stderr, "pscalasm:%d: invalid const_symbol header.\n", line_number);
                free(copy);
                return -1;
            }

            VarType type = (VarType)type_ll;
            if (!parseAsmConstantValue(type, &cursor, &parsed_value)) {
                free(name);
                fprintf(stderr, "pscalasm:%d: invalid const_symbol payload.\n", line_number);
                free(copy);
                return -1;
            }

            if (!appendConstSymbol(program, name, type, &parsed_value)) {
                freeValue(&parsed_value);
                free(name);
                fprintf(stderr, "pscalasm:%d: out of memory appending const_symbol.\n", line_number);
                free(copy);
                return -1;
            }

            freeValue(&parsed_value);
            free(name);
            continue;
        }

        if (strcmp(directive, "types") == 0) {
            long long count = 0;
            if (!parseLongLongToken(&cursor, &count) || count < 0 || count > INT32_MAX) {
                fprintf(stderr, "pscalasm:%d: invalid types directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (program->has_types) {
                fprintf(stderr, "pscalasm:%d: duplicate types directive.\n", line_number);
                free(copy);
                return -1;
            }
            program->has_types = true;
            program->expected_type_count = (int)count;
            continue;
        }

        if (strcmp(directive, "type") == 0) {
            char *name = NULL;
            char *json = NULL;
            if (!program->has_types) {
                fprintf(stderr, "pscalasm:%d: type before types directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (!parseQuotedStringToken(&cursor, &name) ||
                !parseQuotedStringToken(&cursor, &json)) {
                free(name);
                free(json);
                fprintf(stderr, "pscalasm:%d: invalid type directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (!appendTypeEntry(program, name, json)) {
                free(name);
                free(json);
                fprintf(stderr, "pscalasm:%d: out of memory appending type entry.\n", line_number);
                free(copy);
                return -1;
            }
            skipSpaces(&cursor);
            if (*cursor != '\0') {
                free(name);
                free(json);
                fprintf(stderr, "pscalasm:%d: trailing text in type directive.\n", line_number);
                free(copy);
                return -1;
            }
            free(name);
            free(json);
            continue;
        }

        if (strcmp(directive, "procedures") == 0) {
            long long count = 0;
            if (!parseLongLongToken(&cursor, &count) || count < 0 || count > INT32_MAX) {
                fprintf(stderr, "pscalasm:%d: invalid procedures directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (program->has_procedures) {
                fprintf(stderr, "pscalasm:%d: duplicate procedures directive.\n", line_number);
                free(copy);
                return -1;
            }
            program->has_procedures = true;
            program->procedures_count = (int)count;
            if (program->procedures_count > 0) {
                program->procedures =
                    (ParsedProcedure *)calloc((size_t)program->procedures_count, sizeof(ParsedProcedure));
                program->procedure_set = (uint8_t *)calloc((size_t)program->procedures_count, sizeof(uint8_t));
                if (!program->procedures || !program->procedure_set) {
                    fprintf(stderr, "pscalasm:%d: out of memory allocating procedures.\n", line_number);
                    free(copy);
                    return -1;
                }
            }
            continue;
        }

        if (strcmp(directive, "proc") == 0) {
            long long idx_ll = -1;
            long long addr = 0;
            long long locals = 0;
            long long upvalues = 0;
            long long type_ll = 0;
            long long arity = 0;
            long long enclosing = -1;
            char *name = NULL;

            if (!program->has_procedures) {
                fprintf(stderr, "pscalasm:%d: proc before procedures directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (!parseLongLongToken(&cursor, &idx_ll) ||
                idx_ll < 0 || idx_ll >= program->procedures_count) {
                fprintf(stderr, "pscalasm:%d: invalid proc index.\n", line_number);
                free(copy);
                return -1;
            }
            int idx = (int)idx_ll;
            if (program->procedure_set[idx]) {
                fprintf(stderr, "pscalasm:%d: duplicate proc index %d.\n", line_number, idx);
                free(copy);
                return -1;
            }

            if (!parseQuotedStringToken(&cursor, &name) ||
                !parseLongLongToken(&cursor, &addr) ||
                !parseLongLongToken(&cursor, &locals) ||
                !parseLongLongToken(&cursor, &upvalues) ||
                !parseLongLongToken(&cursor, &type_ll) ||
                !parseLongLongToken(&cursor, &arity) ||
                !parseLongLongToken(&cursor, &enclosing)) {
                free(name);
                fprintf(stderr, "pscalasm:%d: invalid proc directive.\n", line_number);
                free(copy);
                return -1;
            }

            if (locals < 0 || locals > UINT16_MAX ||
                upvalues < 0 || upvalues > 255 ||
                type_ll < TYPE_UNKNOWN || type_ll > ASM_LAST_VAR_TYPE ||
                arity < 0 || arity > 255 ||
                enclosing < -1 || enclosing >= program->procedures_count) {
                free(name);
                fprintf(stderr, "pscalasm:%d: proc values out of range.\n", line_number);
                free(copy);
                return -1;
            }

            /* Optional trailing words, one per closure flag the PROC section
             * stores, as pscald writes them. Without them an escaping
             * closure's routine came back as one that does not escape. */
            bool captures = false;
            bool escapes = false;
            char flag[32];
            while (parseWordToken(&cursor, flag, sizeof(flag))) {
                if (strcmp(flag, "captures") == 0) {
                    captures = true;
                } else if (strcmp(flag, "escapes") == 0) {
                    escapes = true;
                } else {
                    free(name);
                    fprintf(stderr, "pscalasm:%d: unknown proc flag '%s'.\n", line_number, flag);
                    free(copy);
                    return -1;
                }
            }

            ParsedProcedure *proc = &program->procedures[idx];
            proc->name = name;
            proc->bytecode_address = (int)addr;
            proc->locals_count = (uint16_t)locals;
            proc->upvalue_count = (uint8_t)upvalues;
            proc->type = (VarType)type_ll;
            proc->arity = (uint8_t)arity;
            proc->enclosing_index = (int)enclosing;
            proc->closure_captures = captures;
            proc->closure_escapes = escapes;
            proc->is_set = true;
            program->procedure_set[idx] = 1;
            continue;
        }

        if (strcmp(directive, "layout") == 0) {
            long long packed = -1;
            long long pack_enum = -1;
            if (!parseLongLongToken(&cursor, &packed) || !parseLongLongToken(&cursor, &pack_enum) ||
                (packed != 0 && packed != 1) ||
                (pack_enum != 1 && pack_enum != 2 && pack_enum != 4)) {
                fprintf(stderr, "pscalasm:%d: invalid layout directive.\n", line_number);
                free(copy);
                return -1;
            }
            program->has_layout = true;
            program->layout_packed_sets = packed != 0;
            program->layout_pack_enum = (int)pack_enum;
            continue;
        }

        if (strcmp(directive, "global_var") == 0) {
            char *name = NULL;
            char *json = NULL;
            long long type_ll = -1;
            if (!parseQuotedStringToken(&cursor, &name) ||
                !parseLongLongToken(&cursor, &type_ll) ||
                !parseQuotedStringToken(&cursor, &json) ||
                type_ll < 0 || type_ll > INT32_MAX) {
                free(name);
                free(json);
                fprintf(stderr, "pscalasm:%d: invalid global_var directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (program->global_var_count == program->global_var_capacity) {
                int cap = program->global_var_capacity ? program->global_var_capacity * 2 : 8;
                ParsedGlobalVar *grown = (ParsedGlobalVar *)realloc(program->global_vars,
                                                                    sizeof(ParsedGlobalVar) * (size_t)cap);
                if (!grown) {
                    free(name);
                    free(json);
                    fprintf(stderr, "pscalasm:%d: out of memory appending global_var.\n", line_number);
                    free(copy);
                    return -1;
                }
                program->global_vars = grown;
                program->global_var_capacity = cap;
            }
            ParsedGlobalVar *gv = &program->global_vars[program->global_var_count++];
            gv->name = name;
            gv->type = (VarType)type_ll;
            gv->json = json;
            continue;
        }

        if (strcmp(directive, "params") == 0) {
            long long proc_idx = -1;
            long long flags = -1;
            long long count = -1;
            if (!parseLongLongToken(&cursor, &proc_idx) ||
                !parseLongLongToken(&cursor, &flags) ||
                !parseLongLongToken(&cursor, &count) ||
                proc_idx < 0 || proc_idx >= program->procedures_count ||
                flags < 0 || flags > 1 || count < 0 || count > 255) {
                fprintf(stderr, "pscalasm:%d: invalid params directive.\n", line_number);
                free(copy);
                return -1;
            }
            ParsedProcedure *proc = &program->procedures[proc_idx];
            if (!proc->is_set || proc->has_params) {
                fprintf(stderr, "pscalasm:%d: params for an unknown or already described proc.\n",
                        line_number);
                free(copy);
                return -1;
            }
            proc->has_params = true;
            proc->is_virtual = flags != 0;
            proc->param_count = (int)count;
            if (count > 0) {
                proc->params = (ParsedParam *)calloc((size_t)count, sizeof(ParsedParam));
                if (!proc->params) {
                    fprintf(stderr, "pscalasm:%d: out of memory allocating params.\n", line_number);
                    free(copy);
                    return -1;
                }
            }
            continue;
        }

        if (strcmp(directive, "param") == 0) {
            long long proc_idx = -1, p_idx = -1, node_type = -1, var_type = -1;
            long long names = -1, by_ref = -1, chain_len = -1;
            if (!parseLongLongToken(&cursor, &proc_idx) ||
                !parseLongLongToken(&cursor, &p_idx) ||
                !parseLongLongToken(&cursor, &node_type) ||
                !parseLongLongToken(&cursor, &var_type) ||
                !parseLongLongToken(&cursor, &names) ||
                !parseLongLongToken(&cursor, &by_ref) ||
                !parseLongLongToken(&cursor, &chain_len) ||
                proc_idx < 0 || proc_idx >= program->procedures_count ||
                node_type < 0 || node_type > 0xFFFF || var_type < 0 || var_type > INT32_MAX ||
                names < 0 || names > 255 || (by_ref != 0 && by_ref != 1) ||
                chain_len < 0 || chain_len > 5) {
                fprintf(stderr, "pscalasm:%d: invalid param directive.\n", line_number);
                free(copy);
                return -1;
            }
            ParsedProcedure *proc = &program->procedures[proc_idx];
            if (!proc->has_params || p_idx < 0 || p_idx >= proc->param_count ||
                proc->params[p_idx].is_set) {
                fprintf(stderr, "pscalasm:%d: param index out of range.\n", line_number);
                free(copy);
                return -1;
            }
            ParsedParam *param = &proc->params[p_idx];
            param->node_type = (int)node_type;
            param->var_type = (int)var_type;
            param->names = (int)names;
            param->by_ref = by_ref != 0;
            for (int k = 0; k < (int)chain_len; ++k) {
                long long lt = -1, lv = -1, tt = -2;
                char *text = NULL;
                if (!parseLongLongToken(&cursor, &lt) ||
                    !parseLongLongToken(&cursor, &lv) ||
                    !parseLongLongToken(&cursor, &tt) ||
                    !parseQuotedStringToken(&cursor, &text) ||
                    lt < 0 || lt > INT32_MAX || lv < 0 || lv > INT32_MAX || tt < -1 || tt > INT32_MAX) {
                    free(text);
                    fprintf(stderr, "pscalasm:%d: invalid param type.\n", line_number);
                    free(copy);
                    return -1;
                }
                param->chain[k].node_type = (int)lt;
                param->chain[k].var_type = (int)lv;
                param->chain[k].token_type = (int)tt;
                param->chain[k].text = text;
                param->chain_len = k + 1;
                if (consumeWordIf(&cursor, "display") &&
                    !parseQuotedStringToken(&cursor, &param->chain[k].display)) {
                    fprintf(stderr, "pscalasm:%d: invalid param type display name.\n", line_number);
                    free(copy);
                    return -1;
                }
            }
            param->is_set = true;
            continue;
        }

        if (strcmp(directive, "upvalue") == 0) {
            long long proc_idx = -1;
            long long uv_idx = -1;
            long long slot_idx = -1;
            long long is_local = -1;
            long long is_ref = -1;
            if (!parseLongLongToken(&cursor, &proc_idx) ||
                !parseLongLongToken(&cursor, &uv_idx) ||
                !parseLongLongToken(&cursor, &slot_idx) ||
                !parseLongLongToken(&cursor, &is_local) ||
                !parseLongLongToken(&cursor, &is_ref)) {
                fprintf(stderr, "pscalasm:%d: invalid upvalue directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (proc_idx < 0 || proc_idx >= program->procedures_count) {
                fprintf(stderr, "pscalasm:%d: upvalue proc index out of range.\n", line_number);
                free(copy);
                return -1;
            }
            ParsedProcedure *proc = &program->procedures[proc_idx];
            if (!proc->is_set || uv_idx < 0 || uv_idx >= proc->upvalue_count || uv_idx >= 256 ||
                slot_idx < 0 || slot_idx > (is_local ? 32767 : 255) ||
                (is_local != 0 && is_local != 1) ||
                (is_ref != 0 && is_ref != 1)) {
                fprintf(stderr, "pscalasm:%d: upvalue values out of range.\n", line_number);
                free(copy);
                return -1;
            }
            ParsedUpvalue *uv = &proc->upvalues[uv_idx];
            uv->index = (uint16_t)slot_idx;
            uv->is_local = is_local != 0;
            uv->is_ref = is_ref != 0;
            uv->is_set = true;
            continue;
        }

        if (strcmp(directive, "code") == 0) {
            long long count = 0;
            if (!parseLongLongToken(&cursor, &count) || count < 0 || count > INT32_MAX) {
                fprintf(stderr, "pscalasm:%d: invalid code directive.\n", line_number);
                free(copy);
                return -1;
            }
            program->has_code = true;
            program->expected_code_count = (int)count;
            continue;
        }

        if (strcmp(directive, "label") == 0) {
            char label_name[256];
            if (!program->has_code) {
                fprintf(stderr, "pscalasm:%d: label before code directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (!parseWordToken(&cursor, label_name, sizeof(label_name))) {
                fprintf(stderr, "pscalasm:%d: invalid label directive.\n", line_number);
                free(copy);
                return -1;
            }
            if (findLabelByName(labels, label_count, label_name)) {
                fprintf(stderr, "pscalasm:%d: duplicate label '%s'.\n", line_number, label_name);
                free(copy);
                return -1;
            }
            if (!appendLabel(&labels, &label_count, &label_capacity,
                             label_name, line_number, instruction_count)) {
                fprintf(stderr, "pscalasm:%d: out of memory adding label.\n", line_number);
                free(copy);
                return -1;
            }
            continue;
        }

        /* The instructions below come from this file (a unit, an import), or without a name from the program's own. */
        if (strcmp(directive, "file") == 0) {
            char *path = NULL;
            while (*cursor && isspace((unsigned char)*cursor)) cursor++;
            if (*cursor && !parseQuotedStringToken(&cursor, &path)) {
                fprintf(stderr, "pscalasm:%d: invalid file directive.\n", line_number);
                free(copy);
                return -1;
            }
            file = path ? pscalInternName(path) : NULL;
            free(path);
            continue;
        }

        if (strcmp(directive, "inst") == 0) {
            long long line_no = 0;
            char mnemonic[64];
            ParsedInstruction inst;
            memset(&inst, 0, sizeof(inst));
            inst.asm_line_number = line_number;
            if (!parseLongLongToken(&cursor, &line_no) ||
                !parseWordToken(&cursor, mnemonic, sizeof(mnemonic))) {
                fprintf(stderr, "pscalasm:%d: invalid inst directive header.\n", line_number);
                free(copy);
                return -1;
            }
            int opcode = pscalOpcodeFromName(mnemonic);
            if (opcode < 0 || opcode > UINT8_MAX) {
                fprintf(stderr, "pscalasm:%d: unknown opcode '%s'.\n", line_number, mnemonic);
                free(copy);
                return -1;
            }
            inst.line = (int)line_no;
            inst.file = file;
            inst.opcode = (uint8_t)opcode;

            for (;;) {
                char operand_token[256];
                const char *before = cursor;
                if (!parseWordToken(&cursor, operand_token, sizeof(operand_token))) {
                    cursor = before;
                    break;
                }
                if (!appendInstructionOperand(&inst, operand_token)) {
                    fprintf(stderr, "pscalasm:%d: out of memory appending operand token.\n", line_number);
                    freeParsedInstruction(&inst);
                    free(copy);
                    return -1;
                }
            }

            if (!appendInstruction(&instructions, &instruction_count, &instruction_capacity, &inst)) {
                fprintf(stderr, "pscalasm:%d: out of memory appending instruction.\n", line_number);
                freeParsedInstruction(&inst);
                free(copy);
                return -1;
            }
            continue;
        }

        if (strcmp(directive, "end") == 0) {
            break;
        }

        fprintf(stderr, "pscalasm:%d: unknown directive '%s'.\n", line_number, directive);
        free(copy);
        return -1;
    }

    free(copy);

    if (!program->has_header) {
        return 0;
    }

    if (!program->has_constants || !program->has_procedures || !program->has_code) {
        fprintf(stderr, "pscalasm: PSCALASM2 input is missing required directives.\n");
        return -1;
    }

    for (int i = 0; i < program->constants_count; ++i) {
        if (!program->constant_set[i]) {
            fprintf(stderr, "pscalasm: missing const entry for index %d.\n", i);
            return -1;
        }
    }
    for (int i = 0; i < program->procedures_count; ++i) {
        if (!program->procedure_set[i]) {
            fprintf(stderr, "pscalasm: missing proc entry for index %d.\n", i);
            return -1;
        }
        for (int uv = 0; uv < program->procedures[i].upvalue_count; ++uv) {
            if (!program->procedures[i].upvalues[uv].is_set) {
                fprintf(stderr, "pscalasm: missing upvalue %d for proc index %d.\n", uv, i);
                return -1;
            }
        }
    }
    if (program->has_builtin_map &&
        program->builtin_entry_count != program->expected_builtin_entries) {
        fprintf(stderr, "pscalasm: builtin entry count mismatch (declared=%d actual=%d).\n",
                program->expected_builtin_entries, program->builtin_entry_count);
        for (int i = 0; i < instruction_count; ++i) {
            freeParsedInstruction(&instructions[i]);
        }
        free(instructions);
        freeLabels(labels, label_count);
        return -1;
    }
    if (program->has_const_symbols &&
        program->const_symbol_count != program->expected_const_symbol_count) {
        fprintf(stderr, "pscalasm: const_symbol entry count mismatch (declared=%d actual=%d).\n",
                program->expected_const_symbol_count, program->const_symbol_count);
        for (int i = 0; i < instruction_count; ++i) {
            freeParsedInstruction(&instructions[i]);
        }
        free(instructions);
        freeLabels(labels, label_count);
        return -1;
    }
    if (program->has_types &&
        program->type_count != program->expected_type_count) {
        fprintf(stderr, "pscalasm: type entry count mismatch (declared=%d actual=%d).\n",
                program->expected_type_count, program->type_count);
        for (int i = 0; i < instruction_count; ++i) {
            freeParsedInstruction(&instructions[i]);
        }
        free(instructions);
        freeLabels(labels, label_count);
        return -1;
    }

    if (!buildCodeFromInstructions(program, instructions, instruction_count, labels, label_count)) {
        for (int i = 0; i < instruction_count; ++i) {
            freeParsedInstruction(&instructions[i]);
        }
        free(instructions);
        freeLabels(labels, label_count);
        return -1;
    }

    for (int i = 0; i < instruction_count; ++i) {
        freeParsedInstruction(&instructions[i]);
    }
    free(instructions);
    freeLabels(labels, label_count);

    if (program->expected_code_count != program->code_count) {
        fprintf(stderr, "pscalasm: code byte count mismatch (declared=%d actual=%d).\n",
                program->expected_code_count, program->code_count);
        return -1;
    }
    return 1;
}

static int writeOutputFile(const char *path, const uint8_t *bytes, size_t len) {
    FILE *out = fopen(path, "wb");
    if (!out) {
        fprintf(stderr, "pscalasm: cannot open output '%s': %s\n", path, strerror(errno));
        return 0;
    }

    if (len > 0 && fwrite(bytes, 1, len, out) != len) {
        fprintf(stderr, "pscalasm: short write to '%s'.\n", path);
        fclose(out);
        return 0;
    }

    if (fclose(out) != 0) {
        fprintf(stderr, "pscalasm: failed to close '%s': %s\n", path, strerror(errno));
        return 0;
    }
    return 1;
}

static int ensureAssemblerSymbolTables(void) {
    globalSymbols = createHashTable();
    constGlobalSymbols = createHashTable();
    procedure_table = createHashTable();
    current_procedure_table = procedure_table;
    return globalSymbols && constGlobalSymbols && procedure_table;
}

static void cleanupAssemblerSymbolTables(void) {
    if (globalSymbols) {
        freeHashTable(globalSymbols);
        globalSymbols = NULL;
    }
    if (constGlobalSymbols) {
        freeHashTable(constGlobalSymbols);
        constGlobalSymbols = NULL;
    }
    if (procedure_table) {
        freeHashTable(procedure_table);
        procedure_table = NULL;
    }
    current_procedure_table = NULL;
}

static Symbol *makeProcedureSymbol(const ParsedProcedure *parsed) {
    if (!parsed || !parsed->name) {
        return NULL;
    }
    Symbol *sym = (Symbol *)calloc(1, sizeof(Symbol));
    if (!sym) {
        return NULL;
    }

    sym->name = strdup(parsed->name);
    if (!sym->name) {
        free(sym);
        return NULL;
    }
    toLowerString(sym->name);
    sym->type = parsed->type;
    sym->is_defined = true;
    sym->bytecode_address = parsed->bytecode_address;
    sym->locals_count = parsed->locals_count;
    sym->upvalue_count = parsed->upvalue_count;
    sym->arity = parsed->arity;
    sym->closure_captures = parsed->closure_captures;
    sym->closure_escapes = parsed->closure_escapes;
    for (int i = 0; i < parsed->upvalue_count; ++i) {
        sym->upvalues[i].index = parsed->upvalues[i].index;
        sym->upvalues[i].isLocal = parsed->upvalues[i].is_local;
        sym->upvalues[i].is_ref = parsed->upvalues[i].is_ref;
    }
    if (parsed->has_params) {
        /* The routine's parameter nodes, as the PSB3 loader rebuilds them. */
        sym->type_def = newASTNode(parsed->type == TYPE_VOID ? AST_PROCEDURE_DECL : AST_FUNCTION_DECL, NULL);
        if (!sym->type_def) {
            free(sym->name);
            free(sym);
            return NULL;
        }
        sym->type_def->is_virtual = parsed->is_virtual;
        for (int p = 0; p < parsed->param_count; ++p) {
            const ParsedParam *pp = &parsed->params[p];
            AST *param = newASTNode((ASTNodeType)pp->node_type, NULL);
            if (!param) continue;
            setTypeAST(param, (VarType)pp->var_type);
            param->by_ref = pp->by_ref;
            for (int n = 0; n < pp->names; ++n) {
                AST *name_node = newASTNode(AST_VARIABLE, NULL);
                if (name_node) addChild(param, name_node);
            }
            AST *attach = param;
            for (int k = 0; k < pp->chain_len; ++k) {
                const ParsedTypeLink *link = &pp->chain[k];
                Token *tok = NULL;
                if (link->token_type >= 0) {
                    tok = newToken((TokenType)link->token_type, link->text ? link->text : "", 0, 0);
                    if (tok && link->display && link->display[0]) tok->display = pscalInternName(link->display);
                }
                AST *node = newASTNode((ASTNodeType)link->node_type, tok);
                if (tok) freeToken(tok);
                if (!node) break;
                setTypeAST(node, (VarType)link->var_type);
                setRight(attach, node);
                attach = node;
            }
            addChild(sym->type_def, param);
        }
    }
    return sym;
}

static int validateProcedureEnclosingGraph(const ParsedAsmProgram *program) {
    if (!program || program->procedures_count <= 0) {
        return 1;
    }

    for (int i = 0; i < program->procedures_count; ++i) {
        int current = i;
        int hop_count = 0;
        while (current >= 0) {
            int enclosing = program->procedures[current].enclosing_index;
            if (enclosing < 0) {
                break;
            }
            if (enclosing >= program->procedures_count) {
                fprintf(stderr,
                        "pscalasm: proc %d has out-of-range enclosing index %d.\n",
                        i, enclosing);
                return 0;
            }
            if (enclosing == current) {
                fprintf(stderr,
                        "pscalasm: proc %d cannot enclose itself.\n",
                        i);
                return 0;
            }
            current = enclosing;
            hop_count++;
            if (hop_count > program->procedures_count) {
                fprintf(stderr,
                        "pscalasm: cyclic enclosing relationship detected at proc %d.\n",
                        i);
                return 0;
            }
        }
    }

    return 1;
}

static HashTable *ensureProcedureScopeTable(Symbol *parent) {
    if (!parent) {
        return NULL;
    }
    if (!parent->type_def) {
        parent->type_def = newASTNode(AST_PROCEDURE_DECL, NULL);
        if (!parent->type_def) {
            return NULL;
        }
    }
    if (!parent->type_def->symbol_table) {
        HashTable *nested = createHashTable();
        if (!nested) {
            return NULL;
        }
        parent->type_def->symbol_table = (Symbol *)nested;
    }
    return (HashTable *)parent->type_def->symbol_table;
}

static int assembleAndWritePscalasm2(const ParsedAsmProgram *program,
                                     const char *source_hint,
                                     const char *output_path) {
    if (!program || !output_path || !source_hint) {
        return 0;
    }

    int ok = 0;
    Symbol **symbols_by_index = NULL;

    if (!ensureAssemblerSymbolTables()) {
        fprintf(stderr, "pscalasm: failed to initialize symbol tables.\n");
        cleanupAssemblerSymbolTables();
        return 0;
    }

    BytecodeChunk chunk;
    initBytecodeChunk(&chunk);
    chunk.version = program->has_version ? program->version : pscal_vm_version();
    /* Not initBytecodeChunk()'s frontendGetKind(): pscalasm pushes Pascal for
     * its own compile-time helpers, but the chunk it assembles belongs to
     * whatever the source says -- and to no frontend at all when it says
     * nothing. */
    chunk.frontend_kind = program->has_frontend ? program->frontend_kind : FRONTEND_KIND_UNKNOWN;
    chunk.cache_count = program->has_cache_count ? program->cache_count : 0;

    if (program->constants_count > 0) {
        chunk.constants = (Value *)calloc((size_t)program->constants_count, sizeof(Value));
        chunk.builtin_lowercase_indices = (int *)malloc(sizeof(int) * (size_t)program->constants_count);
        if (!chunk.constants || !chunk.builtin_lowercase_indices) {
            fprintf(stderr, "pscalasm: out of memory allocating constants.\n");
            goto cleanup;
        }
        chunk.constants_count = program->constants_count;
        chunk.constants_capacity = program->constants_count;
        for (int i = 0; i < program->constants_count; ++i) {
            chunk.constants[i] = makeCopyOfValue(&program->constants[i]);
            chunk.builtin_lowercase_indices[i] = -1;
        }
    }

    for (int i = 0; i < program->builtin_entry_count; ++i) {
        int original_idx = program->builtin_entries[i].original_idx;
        int lower_idx = program->builtin_entries[i].lowercase_idx;
        if (original_idx < 0 || original_idx >= chunk.constants_count ||
            lower_idx < 0 || lower_idx >= chunk.constants_count) {
            fprintf(stderr, "pscalasm: builtin map index out of range (%d -> %d).\n",
                    original_idx, lower_idx);
            goto cleanup;
        }
        setBuiltinLowercaseIndex(&chunk, original_idx, lower_idx);
    }

    for (int i = 0; i < program->const_symbol_count; ++i) {
        const ParsedConstSymbol *cs = &program->const_symbols[i];
        insertGlobalSymbol(cs->name, cs->type, NULL);
        Symbol *sym = lookupGlobalSymbol(cs->name);
        if (!sym || !sym->value) {
            fprintf(stderr, "pscalasm: failed to materialize const symbol '%s'.\n", cs->name);
            goto cleanup;
        }
        freeValue(sym->value);
        *(sym->value) = makeCopyOfValue(&cs->value);
        sym->type = cs->type;
        sym->is_const = true;
        insertConstGlobalSymbol(cs->name, cs->value);
    }

    for (int i = 0; i < program->type_count; ++i) {
        const ParsedTypeEntry *te = &program->types[i];
        AST *type_ast = typeFromJson(te->json, te->name);
        if (!type_ast) {
            goto cleanup;
        }
        insertType(te->name, type_ast);
        freeAST(type_ast);
    }

    for (int i = 0; i < program->global_var_count; ++i) {
        const ParsedGlobalVar *gv = &program->global_vars[i];
        AST *type_def = NULL;
        if (gv->json && gv->json[0]) {
            type_def = typeFromJson(gv->json, gv->name);
            if (!type_def) {
                goto cleanup;
            }
        }
        if (!lookupGlobalSymbol(gv->name)) {
            insertGlobalSymbol(gv->name, gv->type, type_def);
        }
        freeAST(type_def);
    }
    pscalLexerSetRuntimeLayout(program->has_layout && program->layout_packed_sets,
                               program->has_layout ? program->layout_pack_enum : 4);

    for (int i = 0; i < program->code_count; ++i) {
        bytecodeSetEmitFile(program->files[i]);
        writeBytecodeChunk(&chunk, program->code[i], program->lines[i]);
    }
    bytecodeSetEmitFile(NULL);

    if (program->procedures_count > 0) {
        if (!validateProcedureEnclosingGraph(program)) {
            goto cleanup;
        }

        symbols_by_index = (Symbol **)calloc((size_t)program->procedures_count, sizeof(Symbol *));
        if (!symbols_by_index) {
            fprintf(stderr, "pscalasm: out of memory allocating procedure index map.\n");
            goto cleanup;
        }

        for (int i = 0; i < program->procedures_count; ++i) {
            Symbol *sym = makeProcedureSymbol(&program->procedures[i]);
            if (!sym) {
                fprintf(stderr, "pscalasm: failed to allocate procedure symbol %d.\n", i);
                goto cleanup;
            }
            symbols_by_index[i] = sym;
        }

        for (int i = 0; i < program->procedures_count; ++i) {
            int enclosing_idx = program->procedures[i].enclosing_index;
            HashTable *scope = procedure_table;
            if (enclosing_idx >= 0) {
                Symbol *parent = symbols_by_index[enclosing_idx];
                scope = ensureProcedureScopeTable(parent);
                if (!scope) {
                    fprintf(stderr, "pscalasm: failed to create procedure scope for index %d.\n",
                            enclosing_idx);
                    goto cleanup;
                }
                symbols_by_index[i]->enclosing = parent;
            }
            hashTableInsert(scope, symbols_by_index[i]);
        }
    }

    ok = saveBytecodeToFile(output_path, source_hint, &chunk);
    if (!ok) {
        fprintf(stderr, "pscalasm: failed to write assembled bytecode to '%s'.\n", output_path);
    }

cleanup:
    free(symbols_by_index);
    freeBytecodeChunk(&chunk);
    cleanupAssemblerSymbolTables();
    return ok;
}

int pscalasm_main(int argc, char **argv) {
    FrontendKind previousKind = frontendPushKind(FRONTEND_KIND_PASCAL);
#define PSCALASM_RETURN(value)         \
    do {                                \
        int __pscalasm_rc = (value);    \
        frontendPopKind(previousKind);  \
        return __pscalasm_rc;           \
    } while (0)

    for (int i = 1; i < argc; ++i) {
        if (argv[i][0] != '-' || !argv[i][1]) {
            continue;
        }
        if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
            printf("%s", PSCALASM_USAGE);
            PSCALASM_RETURN(EXIT_SUCCESS);
        }
        if (strcmp(argv[i], "-v") == 0 || strcmp(argv[i], "--version") == 0) {
            pscalPrintToolVersion("pscalasm");
            PSCALASM_RETURN(EXIT_SUCCESS);
        }
        pscalUnknownOption("pscalasm", argv[i]);
        PSCALASM_RETURN(EXIT_FAILURE);
    }
    if (argc != 3) {
        fprintf(stderr, "%s", PSCALASM_USAGE);
        PSCALASM_RETURN(EXIT_FAILURE);
    }

    const char *input_path = argv[1];
    const char *output_path = argv[2];

    FILE *in = NULL;
    if (strcmp(input_path, "-") == 0) {
        in = stdin;
    } else {
        in = fopen(input_path, "rb");
        if (!in) {
            fprintf(stderr, "pscalasm: cannot open input '%s': %s\n", input_path, strerror(errno));
            PSCALASM_RETURN(EXIT_FAILURE);
        }
    }

    char *input_text = pscalReadTextStream(in, NULL);
    int read_error = errno;
    if (in != stdin) {
        fclose(in);
    }
    if (!input_text) {
        fprintf(stderr, "pscalasm: cannot read '%s': %s\n", input_path, strerror(read_error));
        PSCALASM_RETURN(EXIT_FAILURE);
    }

    ParsedAsmProgram parsed;
    initParsedAsmProgram(&parsed);
    int parse_status = parsePscalasm2(input_text, &parsed);
    if (parse_status < 0) {
        freeParsedAsmProgram(&parsed);
        free(input_text);
        PSCALASM_RETURN(EXIT_FAILURE);
    }

    if (parse_status > 0) {
        const char *source_hint = (strcmp(input_path, "-") == 0) ? "<stdin-pscalasm2>" : input_path;
        int ok = assembleAndWritePscalasm2(&parsed, source_hint, output_path);
        freeParsedAsmProgram(&parsed);
        free(input_text);
        if (!ok) {
            PSCALASM_RETURN(EXIT_FAILURE);
        }
        PSCALASM_RETURN(EXIT_SUCCESS);
    }

    uint8_t *bytes = NULL;
    size_t len = 0;
    int legacy_status = parseLegacyPscalasmBlock(input_text, &bytes, &len);
    free(input_text);
    if (legacy_status <= 0) {
        fprintf(stderr, "pscalasm: input is neither PSCALASM2 nor legacy PSCALASM block.\n");
        free(bytes);
        PSCALASM_RETURN(EXIT_FAILURE);
    }

    int ok = writeOutputFile(output_path, bytes, len);
    free(bytes);
    if (!ok) {
        PSCALASM_RETURN(EXIT_FAILURE);
    }

    PSCALASM_RETURN(EXIT_SUCCESS);
}
#undef PSCALASM_RETURN

#ifndef PSCAL_NO_CLI_ENTRYPOINTS
int main(int argc, char **argv) {
    return pscalasm_main(argc, argv);
}
#endif
