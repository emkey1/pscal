/*
 * Licensed under the Apache License, Version 2.0; see LICENSE.
 *
 * Earlier versions were released under the MIT License, and versions prior
 * to 2.22 under the Unlicense.
 */

#include "core/cache.h"
#include "core/utils.h"
#include "core/list.h"
#include "vm/vm.h"
#include "core/globals.h"
#include "symbol/symbol.h"
#include "backend_ast/builtin.h"
#include "ast/ast.h"
#include "compiler/bytecode.h"
#include "common/cli_help.h"
#include "common/frontend_kind.h"
#include "disassembler/opcode_meta.h"
#include "shell/function.h"
#include "vm/string_sentinels.h"
#include "lexer/lexer.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>

/* Initialize symbol tables needed for bytecode loading and disassembly. */
static void initSymbolSystem(void) {
#ifdef DEBUG
    inserted_global_names = createList();
#endif
    globalSymbols = createHashTable();
    if (!globalSymbols) {
        fprintf(stderr, "FATAL: Failed to create global symbol hash table.\n");
        EXIT_FAILURE_HANDLER();
    }
    insertStandardStreamSymbols();

    constGlobalSymbols = createHashTable();
    if (!constGlobalSymbols) {
        fprintf(stderr, "FATAL: Failed to create constant symbol hash table.\n");
        EXIT_FAILURE_HANDLER();
    }

    procedure_table = createHashTable();
    if (!procedure_table) {
        fprintf(stderr, "FATAL: Failed to create procedure hash table.\n");
        EXIT_FAILURE_HANDLER();
    }
    current_procedure_table = procedure_table;
#ifdef SDL
    initializeTextureSystem();
#endif
}

static const char PSCALD_USAGE[] =
    "Usage: pscald [options] program.bc\n"
    "Print the instructions of a bytecode file, on standard error.\n"
    "\n"
    "Options:\n"
    PSCAL_HELP_ABOUT
    "      --emit-asm            Write the program's text to standard output as well;\n"
    "                            pscalasm makes a bytecode file of that.\n"
    "  -a, --asm                 Print the bytes of the file in hexadecimal as well;\n"
    "                            pscalasm takes these too.\n";

typedef struct {
    Symbol **items;
    size_t count;
    size_t capacity;
} ProcVector;

static int emitAsmV2(FILE *out, const BytecodeChunk *chunk, HashTable *procedureTable);

static void procVectorFree(ProcVector *vec) {
    if (!vec) {
        return;
    }
    free(vec->items);
    vec->items = NULL;
    vec->count = 0;
    vec->capacity = 0;
}

static int procVectorAppend(ProcVector *vec, Symbol *sym) {
    if (!vec || !sym) {
        return 0;
    }
    if (vec->count == vec->capacity) {
        size_t new_capacity = vec->capacity == 0 ? 16u : vec->capacity * 2u;
        Symbol **new_items = (Symbol **)realloc(vec->items, sizeof(Symbol *) * new_capacity);
        if (!new_items) {
            return 0;
        }
        vec->items = new_items;
        vec->capacity = new_capacity;
    }
    vec->items[vec->count++] = sym;
    return 1;
}

static int collectProceduresRecursive(HashTable *table, ProcVector *out) {
    if (!table) {
        return 1;
    }
    for (int i = 0; i < HASHTABLE_SIZE; ++i) {
        for (Symbol *sym = table->buckets[i]; sym; sym = sym->next) {
            if (!sym || sym->is_alias) {
                continue;
            }
            if (!procVectorAppend(out, sym)) {
                return 0;
            }
            if (sym->type_def && sym->type_def->symbol_table) {
                HashTable *nested = (HashTable *)sym->type_def->symbol_table;
                if (!collectProceduresRecursive(nested, out)) {
                    return 0;
                }
            }
        }
    }
    return 1;
}

static int findProcedureIndexByPointer(const ProcVector *vec, const Symbol *sym) {
    if (!vec || !sym) {
        return -1;
    }
    for (size_t i = 0; i < vec->count; ++i) {
        if (vec->items[i] == sym) {
            return (int)i;
        }
    }
    return -1;
}

static void printEscapedQuoted(FILE *out, const char *text) {
    fputc('"', out);
    if (text) {
        for (const unsigned char *p = (const unsigned char *)text; *p; ++p) {
            switch (*p) {
                case '\\': fputs("\\\\", out); break;
                case '"':  fputs("\\\"", out); break;
                case '\n': fputs("\\n", out); break;
                case '\r': fputs("\\r", out); break;
                case '\t': fputs("\\t", out); break;
                default:
                    fputc((int)*p, out);
                    break;
            }
        }
    }
    fputc('"', out);
}

static void printJsonString(FILE *out, const char *text) {
    fputc('"', out);
    for (const unsigned char *p = (const unsigned char *)(text ? text : ""); *p; ++p) {
        switch (*p) {
            case '"':  fputs("\\\"", out); break;
            case '\\': fputs("\\\\", out); break;
            case '\n': fputs("\\n", out); break;
            case '\r': fputs("\\r", out); break;
            case '\t': fputs("\\t", out); break;
            default:
                if (*p < 0x20) {
                    fprintf(out, "\\u%04x", (unsigned)*p);
                } else {
                    fputc((int)*p, out);
                }
                break;
        }
    }
    fputc('"', out);
}

/* One AST as compact JSON holding every field core/cache.c's writeAst()
 * stores, which pscalasm reads back with loadASTFromJSON() into the node
 * writeAst would write again. var_type_id is there because FLOAT and DOUBLE
 * share the name REAL. */
static void printAstJsonExact(FILE *out, const AST *node) {
    if (!node) {
        fputs("null", out);
        return;
    }
    fputs("{\"node_type\":", out);
    printJsonString(out, astTypeToString(node->type));
    if (node->token) {
        fputs(",\"token\":{\"type\":", out);
        printJsonString(out, tokenTypeToString(node->token->type));
        fputs(",\"value\":", out);
        printJsonString(out, node->token->value);
        /* The name as declared (cGreen for cgreen), which the cache keeps. */
        if (node->token->display) {
            fputs(",\"display\":", out);
            printJsonString(out, node->token->display);
        }
        fputc('}', out);
    }
    fputs(",\"var_type_annotated\":", out);
    printJsonString(out, varTypeToString(node->var_type));
    fprintf(out, ",\"var_type_id\":%d", (int)node->var_type);
    if (node->by_ref) {
        fputs(",\"by_ref\":true", out);
    }
    if (node->is_inline) {
        fputs(",\"is_inline\":true", out);
    }
    if (node->is_virtual) {
        fputs(",\"is_virtual\":true", out);
    }
    if (node->is_global_scope) {
        fputs(",\"is_global_scope\":true", out);
    }
    if (node->i_val) {
        fprintf(out, ",\"i_val\":%d", (int)node->i_val);
    }
    if (node->left) {
        fputs(",\"left\":", out);
        printAstJsonExact(out, node->left);
    }
    if (node->right) {
        fputs(",\"right\":", out);
        printAstJsonExact(out, node->right);
    }
    if (node->extra) {
        fputs(",\"extra\":", out);
        printAstJsonExact(out, node->extra);
    }
    if (node->child_count > 0) {
        fputs(",\"children\":[", out);
        for (int i = 0; i < node->child_count; ++i) {
            if (i > 0) {
                fputc(',', out);
            }
            printAstJsonExact(out, node->children ? node->children[i] : NULL);
        }
        fputc(']', out);
    }
    fputc('}', out);
}

static int astToJsonString(const AST *node, char **json_out) {
    if (!node || !json_out) {
        return 0;
    }

    FILE *tmp = tmpfile();
    if (!tmp) {
        return 0;
    }

    printAstJsonExact(tmp, node);
    if (fflush(tmp) != 0 || fseek(tmp, 0, SEEK_END) != 0) {
        fclose(tmp);
        return 0;
    }

    long json_size = ftell(tmp);
    if (json_size < 0 || fseek(tmp, 0, SEEK_SET) != 0) {
        fclose(tmp);
        return 0;
    }

    char *json = (char *)malloc((size_t)json_size + 1u);
    if (!json) {
        fclose(tmp);
        return 0;
    }

    if (json_size > 0) {
        size_t nread = fread(json, 1, (size_t)json_size, tmp);
        if (nread != (size_t)json_size) {
            free(json);
            fclose(tmp);
            return 0;
        }
    }
    json[json_size] = '\0';
    fclose(tmp);

    *json_out = json;
    return 1;
}

static int bytecodeChunkToAsmStringIsolated(const BytecodeChunk *chunk, char **asm_out) {
    if (!chunk || !asm_out) {
        return 0;
    }

    FILE *tmp = tmpfile();
    if (!tmp) {
        return 0;
    }

    HashTable *saved_global_symbols = globalSymbols;
    TypeEntry *saved_type_table = type_table;
    globalSymbols = NULL;
    type_table = NULL;
    int emit_ok = emitAsmV2(tmp, chunk, NULL);
    globalSymbols = saved_global_symbols;
    type_table = saved_type_table;
    if (!emit_ok) {
        fclose(tmp);
        return 0;
    }

    if (fflush(tmp) != 0 || fseek(tmp, 0, SEEK_END) != 0) {
        fclose(tmp);
        return 0;
    }

    long text_size = ftell(tmp);
    if (text_size < 0 || fseek(tmp, 0, SEEK_SET) != 0) {
        fclose(tmp);
        return 0;
    }

    char *text = (char *)malloc((size_t)text_size + 1u);
    if (!text) {
        fclose(tmp);
        return 0;
    }

    if (text_size > 0) {
        size_t nread = fread(text, 1, (size_t)text_size, tmp);
        if (nread != (size_t)text_size) {
            free(text);
            fclose(tmp);
            return 0;
        }
    }
    text[text_size] = '\0';
    fclose(tmp);

    *asm_out = text;
    return 1;
}

static int emitAsmV2ValuePayload(FILE *out, const Value *value);

/* Whether an array element can go in the untyped `values` list, which pscalasm
 * reads back as the array's element type. That list covers scalar and string
 * element types only. Anything else, or an element whose own type is not the
 * array's (the cache stores a type tag per element, so one can differ), goes
 * in `typed_values`, where each element carries its type. */
static bool asmArrayElementFitsUntypedList(VarType elem_type, const Value *elem) {
    if (elem->type != elem_type) {
        return false;
    }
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
        case TYPE_CHAR:
        case TYPE_NIL:
            return true;
        case TYPE_STRING: {
            // The untyped list has no spelling for a NULL string.
            StringObj *str_obj = PSCAL_VALUE_PTR(*elem, StringObj);
            return str_obj && str_obj->buffer;
        }
        default:
            return false;
    }
}

/* One case per type core/cache.c's writeValue() serializes, since that codec
 * decides which constants a real chunk can hold, and pscalasm writes whatever
 * it rebuilds back out through it. */
static int emitAsmV2ValuePayload(FILE *out, const Value *value) {
    if (!out || !value) {
        return 0;
    }
    switch (value->type) {
        case TYPE_INTEGER:
        case TYPE_WORD:
        case TYPE_BYTE:
        case TYPE_BOOLEAN:
        case TYPE_INT8:
        case TYPE_INT16:
        case TYPE_INT64:
        case TYPE_THREAD:
            fprintf(out, " %lld", VAL_INT(*value));
            break;
        case TYPE_UINT8:
        case TYPE_UINT16:
        case TYPE_UINT32:
        case TYPE_UINT64:
            fprintf(out, " %llu", VAL_UINT(*value));
            break;
        case TYPE_CURRENCY:
            /* Its raw bits, a scaled Int64, as the cache stores them. */
            fprintf(out, " %lld", (long long)(int64_t)value->bits);
            break;
        case TYPE_FLOAT:
        case TYPE_DOUBLE:
            fprintf(out, " %.21Lg", AS_REAL(*value));
            break;
        case TYPE_LONG_DOUBLE:
            fprintf(out, " %La", AS_REAL(*value)); // all its digits, as the cache keeps them
            break;
        case TYPE_STRING:
        case TYPE_UNICODE_STRING: {
            // The cache keeps a NULL string apart from "", so this does too.
            StringObj *str_obj = PSCAL_VALUE_PTR(*value, StringObj);
            if (!str_obj || !str_obj->buffer) {
                fprintf(out, " null");
                break;
            }
            fputc(' ', out);
            printEscapedQuoted(out, str_obj->buffer);
            break;
        }
        case TYPE_CHAR:
        case TYPE_WIDECHAR:
            fprintf(out, " %d", AS_CHAR(*value));
            break;
        case TYPE_NIL:
        case TYPE_VOID:
            break;
        case TYPE_TASK:
        case TYPE_CHANNEL:
            // Only the unset handle a declaration pools, as in the cache: a
            // live task or channel means nothing outside its process.
            if (PSCAL_VALUE_PTR(*value, void)) {
                fprintf(stderr, "pscald: live %s constant cannot be emitted in --emit-asm.\n",
                        varTypeToString(value->type));
                return 0;
            }
            break;
        case TYPE_MEMORYSTREAM: {
            // The pooled default of an mstream variable. Its bytes are
            // decimals, like a packed array's, because a stream may hold NULs.
            const MStream *ms = PSCAL_VALUE_PTR(*value, MStream);
            if (!ms) {
                fprintf(out, " null");
                break;
            }
            int size = (ms->buffer && ms->size > 0) ? ms->size : 0;
            fprintf(out, " bytes %d", size);
            for (int i = 0; i < size; ++i) {
                fprintf(out, " %u", (unsigned)ms->buffer[i]);
            }
            break;
        }
        case TYPE_ENUM: {
            EnumObj *enum_obj = PSCAL_VALUE_PTR(*value, EnumObj);
            const char *name = enum_obj ? enum_obj->enum_name : NULL;
            int ordinal = enum_obj ? enum_obj->ordinal : 0;
            fputc(' ', out);
            printEscapedQuoted(out, name ? name : "");
            fprintf(out, " %d", ordinal);
            break;
        }
        case TYPE_SET: {
            SetObj *set_obj = PSCAL_VALUE_PTR(*value, SetObj);
            int set_size = set_obj ? set_obj->set_size : 0;
            fprintf(out, " %d", set_size);
            for (int i = 0; i < set_size; ++i) {
                fprintf(out, " %lld", (set_obj && set_obj->set_values) ? set_obj->set_values[i] : 0LL);
            }
            break;
        }
        case TYPE_POINTER: {
            if (!PSCAL_VALUE_PTR(*value, PointerObj)) {
                fprintf(out, " null");
                break;
            }
            AST *base = PTR_BASE_TYPE_NODE(*value);
            void *address = (void *)AS_POINTER(*value);
            if (base == STRING_CHAR_PTR_SENTINEL || base == SERIALIZED_CHAR_PTR_SENTINEL) {
                fprintf(out, " charptr ");
                printEscapedQuoted(out, (const char *)address);
                break;
            }
            if (base == SHELL_FUNCTION_PTR_SENTINEL) {
                ShellCompiledFunction *compiled = (ShellCompiledFunction *)address;
                if (!compiled || compiled->magic != SHELL_COMPILED_FUNCTION_MAGIC) {
                    fprintf(stderr, "pscald: unsupported pointer constant payload in --emit-asm.\n");
                    return 0;
                }
                char *nested_asm = NULL;
                if (!bytecodeChunkToAsmStringIsolated(&compiled->chunk, &nested_asm)) {
                    fprintf(stderr, "pscald: failed to emit nested shell function chunk in --emit-asm.\n");
                    return 0;
                }
                fprintf(out, " shellfn_asm ");
                printEscapedQuoted(out, nested_asm);
                free(nested_asm);
                break;
            }
            /* A nil pointer that keeps its base type, e.g. each element of an
             * Aether array-of-records literal before its object is stored.
             * Field access hydrates records from that type, which is why the
             * cache stores it (writePointerValue kind 4) rather than folding
             * the pointer into an opaque address. Same test as the cache's. */
            if (!address && base != OPAQUE_POINTER_SENTINEL &&
                base != STRING_LENGTH_SENTINEL && base != BYTE_ARRAY_PTR_SENTINEL) {
                if (!base) {
                    fprintf(out, " typed_nil none");
                    break;
                }
                char *json = NULL;
                if (!astToJsonString(base, &json)) {
                    fprintf(stderr, "pscald: failed to emit a nil pointer's base type in --emit-asm.\n");
                    return 0;
                }
                fprintf(out, " typed_nil ");
                printEscapedQuoted(out, json);
                free(json);
                break;
            }
            fprintf(out, " opaque_addr %llu",
                    (unsigned long long)(uintptr_t)address);
            break;
        }
        case TYPE_ARRAY: {
            ArrayObj *array_obj = PSCAL_VALUE_PTR(*value, ArrayObj);
            int dims = array_obj ? ARRAY_DIMENSIONS(*value) : 0;
            int *lower_bounds = array_obj ? ARRAY_LOWER_BOUNDS(*value) : NULL;
            int *upper_bounds = array_obj ? ARRAY_UPPER_BOUNDS(*value) : NULL;
            VarType elem_type = array_obj ? ARRAY_ELEMENT_TYPE(*value) : TYPE_VOID;
            // No dimensions is an empty dynamic array, e.g. Aether's `[]`: no
            // bounds and no elements, which is all the cache stores for it.
            if (dims == 0) {
                fprintf(out, " dims 0 elem %d bounds values 0", (int)elem_type);
                break;
            }
            if (dims < 0 || !lower_bounds || !upper_bounds) {
                fprintf(stderr, "pscald: invalid array constant shape in --emit-asm.\n");
                return 0;
            }
            int total = calculateArrayTotalSize(value);
            if (total < 0) {
                fprintf(stderr, "pscald: invalid array constant size in --emit-asm.\n");
                return 0;
            }

            fprintf(out, " dims %d elem %d bounds", dims, (int)elem_type);
            for (int i = 0; i < dims; ++i) {
                fprintf(out, " %d %d", lower_bounds[i], upper_bounds[i]);
            }

            if (total > 0 && arrayUsesPackedBytes(value)) {
                uint8_t *raw = AS_ARRAY_RAW(*value);
                if (!raw) {
                    fprintf(stderr, "pscald: packed array constant missing raw bytes.\n");
                    return 0;
                }
                fprintf(out, " values %d", total);
                for (int i = 0; i < total; ++i) {
                    fprintf(out, " %u", (unsigned)raw[i]);
                }
                break;
            }

            Value *elements = total > 0 ? AS_ARRAY(*value) : NULL;
            if (total > 0 && !elements) {
                fprintf(stderr, "pscald: array constant missing elements.\n");
                return 0;
            }
            bool untyped = true;
            for (int i = 0; i < total && untyped; ++i) {
                untyped = asmArrayElementFitsUntypedList(elem_type, &elements[i]);
            }
            fprintf(out, untyped ? " values %d" : " typed_values %d", total);
            for (int i = 0; i < total; ++i) {
                const Value *elem = &elements[i];
                if (untyped) {
                    // Each untyped spelling is the element's own payload,
                    // except nil, which needs a word to take up its place.
                    if (elem_type == TYPE_NIL) {
                        fprintf(out, " nil");
                        continue;
                    }
                } else {
                    fprintf(out, " %d", (int)elem->type);
                }
                if (!emitAsmV2ValuePayload(out, elem)) {
                    return 0;
                }
            }
            break;
        }
        case TYPE_RECORD: {
            /* A pooled record (a Pascal `array of const` argument's TVarRec
             * elements, a typed record constant): the same fields as the
             * cache's writeRecordValue, in the same order. */
            RecordObj *r = PSCAL_VALUE_PTR(*value, RecordObj);
            if (!r) {
                fprintf(out, " null");
                break;
            }
            RecordOverlay *ov = recordOverlayOf(r);
            fprintf(out, " fields %u pack %u overlay %d", (unsigned)r->field_count,
                    (unsigned)r->pack_align, ov ? 1 : 0);
            if (ov) {
                fprintf(out, " %d %u %u", (int)ov->active, (unsigned)ov->nbytes, (unsigned)ov->nfields);
                int32_t *offs = recordOverlayOffsets(ov);
                int32_t *sizes = recordOverlaySizes(ov);
                uint8_t *bytes = recordOverlayBytes(ov);
                for (uint32_t k = 0; k < ov->nfields; ++k) fprintf(out, " %d", (int)offs[k]);
                for (uint32_t k = 0; k < ov->nfields; ++k) fprintf(out, " %d", (int)sizes[k]);
                for (uint32_t k = 0; k < ov->nbytes; ++k) fprintf(out, " %u", (unsigned)bytes[k]);
            }
            for (uint32_t i = 0; i < r->field_count; ++i) {
                const FieldValue *f = &r->field_block[i];
                fprintf(out, " field ");
                if (f->name) printEscapedQuoted(out, f->name);
                else fprintf(out, "none");
                fprintf(out, " %d %d %d %u %u %u", (int)f->declared_type, f->slot_index,
                        f->variant_shared ? 1 : 0, (unsigned)f->variant_section,
                        (unsigned)f->variant_arm, (unsigned)(ov ? f->overlay_index : 0));
                if (f->type_def) {
                    char *json = NULL;
                    if (!astToJsonString(f->type_def, &json)) {
                        fprintf(stderr, "pscald: failed to emit a record field's type in --emit-asm.\n");
                        return 0;
                    }
                    fputc(' ', out);
                    printEscapedQuoted(out, json);
                    free(json);
                } else {
                    fprintf(out, " none");
                }
                /* The earlier field whose storage this one shares, or -1. */
                int owner = -1;
                const Value *storage = fieldValueStorageConst(f);
                if (!f->owns_storage) {
                    uintptr_t base = (uintptr_t)r->field_block;
                    uintptr_t at = (uintptr_t)storage;
                    if (at >= base && at < (uintptr_t)f &&
                        (at - base) % sizeof(FieldValue) == offsetof(FieldValue, value)) {
                        size_t j = (at - base) / sizeof(FieldValue);
                        if (r->field_block[j].owns_storage) owner = (int)j;
                    }
                }
                fprintf(out, " %d", owner);
                if (owner < 0) {
                    if (!storage) {
                        fprintf(stderr, "pscald: record constant field without a value.\n");
                        return 0;
                    }
                    fprintf(out, " %d", (int)storage->type);
                    if (!emitAsmV2ValuePayload(out, storage)) return 0;
                }
            }
            break;
        }
        default:
            fprintf(stderr, "pscald: unsupported constant type in --emit-asm: %s\n",
                    varTypeToString(value->type));
            return 0;
    }
    return 1;
}

static int emitAsmV2Constant(FILE *out, int idx, const Value *value) {
    if (!out || !value) {
        return 0;
    }
    fprintf(out, "const %d %d", idx, (int)value->type);
    if (!emitAsmV2ValuePayload(out, value)) {
        return 0;
    }
    fputc('\n', out);
    return 1;
}

/* A parameter's type as PSB3 format 7 stores it (cache.c writeShallowTypeAst):
 * the node, and for a pointer or array its target, at most five deep. Printed
 * as the count, then per node its type, var type, token type (-1: none) and
 * token text. */
static void emitAsmV2ParamType(FILE *out, const AST *node) {
    const AST *chain[5];
    int n = 0;
    for (const AST *t = node; t && n < 5; n++) {
        chain[n] = t;
        t = (t->type == AST_POINTER_TYPE || t->type == AST_ARRAY_TYPE) ? t->right : NULL;
    }
    fprintf(out, " %d", n);
    for (int i = 0; i < n; i++) {
        const AST *t = chain[i];
        fprintf(out, " %d %d %d ", (int)t->type, (int)t->var_type,
                t->token ? (int)t->token->type : -1);
        printEscapedQuoted(out, (t->token && t->token->value) ? t->token->value : "");
        if (t->token && t->token->display) {
            fprintf(out, " display ");
            printEscapedQuoted(out, t->token->display);
        }
    }
}

static int emitAsmV2(FILE *out, const BytecodeChunk *chunk, HashTable *procedureTable) {
    if (!out || !chunk) {
        return 0;
    }

    fprintf(out, "PSCALASM2\n");
    fprintf(out, "version %u\n", (unsigned)chunk->version);
    /* Only when the chunk names one. A chunk with FRONTEND_KIND_UNKNOWN --
     * every hand-written .asm, every tools/tiny output -- emits nothing, so
     * the .asm text for those is byte-identical to what this printed before
     * the frontend field existed. */
    if (chunk->frontend_kind != FRONTEND_KIND_UNKNOWN) {
        const char *frontend_name = frontendKindName(chunk->frontend_kind);
        if (!frontend_name) {
            fprintf(stderr, "pscald: unknown frontend kind %d in --emit-asm.\n",
                    (int)chunk->frontend_kind);
            return 0;
        }
        fprintf(out, "frontend %s\n", frontend_name);
    }
    /* The Pascal layout switches the chunk's header records (loading it set
     * them); only when they are not the defaults. */
    if (pscalLexerPackedSets() || pscalLexerPackEnum() != 4) {
        fprintf(out, "layout %d %d\n", pscalLexerPackedSets() ? 1 : 0, pscalLexerPackEnum());
    }
    fprintf(out, "constants %d\n", chunk->constants_count);
    for (int i = 0; i < chunk->constants_count; ++i) {
        if (!emitAsmV2Constant(out, i, &chunk->constants[i])) {
            return 0;
        }
    }

    int builtin_map_count = 0;
    if (chunk->builtin_lowercase_indices) {
        for (int i = 0; i < chunk->constants_count; ++i) {
            int lower_idx = chunk->builtin_lowercase_indices[i];
            if (lower_idx >= 0 && lower_idx < chunk->constants_count) {
                builtin_map_count++;
            }
        }
    }
    fprintf(out, "builtin_map %d\n", builtin_map_count);
    if (chunk->builtin_lowercase_indices) {
        for (int i = 0; i < chunk->constants_count; ++i) {
            int lower_idx = chunk->builtin_lowercase_indices[i];
            if (lower_idx >= 0 && lower_idx < chunk->constants_count) {
                fprintf(out, "builtin %d %d\n", i, lower_idx);
            }
        }
    }

    int const_symbol_count = 0;
    if (globalSymbols) {
        for (int b = 0; b < HASHTABLE_SIZE; ++b) {
            for (Symbol *sym = globalSymbols->buckets[b]; sym; sym = sym->next) {
                if (!sym || sym->is_alias || !sym->is_const || !sym->name || !sym->value) {
                    continue;
                }
                const_symbol_count++;
            }
        }
    }
    fprintf(out, "const_symbols %d\n", const_symbol_count);
    if (globalSymbols) {
        for (int b = 0; b < HASHTABLE_SIZE; ++b) {
            for (Symbol *sym = globalSymbols->buckets[b]; sym; sym = sym->next) {
                if (!sym || sym->is_alias || !sym->is_const || !sym->name || !sym->value) {
                    continue;
                }
                fprintf(out, "const_symbol ");
                printEscapedQuoted(out, sym->name);
                fprintf(out, " %d", (int)sym->type);
                if (!emitAsmV2ValuePayload(out, sym->value)) {
                    fprintf(stderr, "pscald: failed to emit const symbol '%s'.\n", sym->name);
                    return 0;
                }
                fputc('\n', out);
            }
        }
    }

    int type_count = 0;
    for (TypeEntry *entry = type_table; entry; entry = entry->next) {
        if (entry->name && entry->typeAST) {
            type_count++;
        }
    }
    fprintf(out, "types %d\n", type_count);
    for (TypeEntry *entry = type_table; entry; entry = entry->next) {
        if (!entry->name || !entry->typeAST) {
            continue;
        }
        char *json = NULL;
        if (!astToJsonString(entry->typeAST, &json)) {
            fprintf(stderr, "pscald: failed to emit type '%s'.\n", entry->name);
            return 0;
        }
        fprintf(out, "type ");
        printEscapedQuoted(out, entry->name);
        fputc(' ', out);
        printEscapedQuoted(out, json);
        fputc('\n', out);
        free(json);
    }

    /* Variables entered in the global table with no DEFINE (PSB3 GVAR). */
    if (globalSymbols) {
        for (int b = 0; b < HASHTABLE_SIZE; ++b) {
            for (Symbol *sym = globalSymbols->buckets[b]; sym; sym = sym->next) {
                if (!sym || sym->is_alias || sym->is_const || !sym->name) {
                    continue;
                }
                char *json = NULL;
                if (sym->type_def && !astToJsonString(sym->type_def, &json)) {
                    fprintf(stderr, "pscald: failed to emit global '%s'.\n", sym->name);
                    return 0;
                }
                fprintf(out, "global_var ");
                printEscapedQuoted(out, sym->name);
                fprintf(out, " %d ", (int)sym->type);
                printEscapedQuoted(out, json ? json : "");
                fputc('\n', out);
                free(json);
            }
        }
    }

    ProcVector procs = {0};
    if (!collectProceduresRecursive(procedureTable, &procs)) {
        procVectorFree(&procs);
        fprintf(stderr, "pscald: out of memory while exporting procedure metadata.\n");
        return 0;
    }

    uint8_t *label_offsets = (uint8_t *)calloc((size_t)chunk->count + 1u, sizeof(uint8_t));
    if (!label_offsets) {
        procVectorFree(&procs);
        fprintf(stderr, "pscald: out of memory while preparing labels for --emit-asm.\n");
        return 0;
    }

    fprintf(out, "procedures %zu\n", procs.count);
    for (size_t i = 0; i < procs.count; ++i) {
        Symbol *sym = procs.items[i];
        Symbol *enclosing = resolveSymbolAlias(sym->enclosing);
        int enclosing_idx = findProcedureIndexByPointer(&procs, enclosing);
        if (sym->bytecode_address >= 0 && sym->bytecode_address <= chunk->count) {
            label_offsets[sym->bytecode_address] = 1;
        }
        fprintf(out, "proc %zu ", i);
        printEscapedQuoted(out, sym->name ? sym->name : "");
        fprintf(out, " %d %u %u %d %u %d%s%s\n",
                sym->bytecode_address,
                (unsigned)sym->locals_count,
                (unsigned)sym->upvalue_count,
                (int)sym->type,
                (unsigned)sym->arity,
                enclosing_idx,
                sym->closure_captures ? " captures" : "",
                sym->closure_escapes ? " escapes" : "");
        for (int uv = 0; uv < sym->upvalue_count; ++uv) {
            fprintf(out, "upvalue %zu %d %u %u %u\n",
                    i,
                    uv,
                    (unsigned)sym->upvalues[uv].index,
                    sym->upvalues[uv].isLocal ? 1u : 0u,
                    sym->upvalues[uv].is_ref ? 1u : 0u);
        }
        /* The parameter nodes PSB3 format 7 keeps (cache.c). */
        AST *td = sym->type_def;
        int params = (td && td->children) ? td->child_count : 0;
        if (params > 255) params = 255;
        bool is_virtual = td && td->is_virtual;
        if (params > 0 || is_virtual) {
            fprintf(out, "params %zu %d %d\n", i, is_virtual ? 1 : 0, params);
        }
        for (int p = 0; p < params; ++p) {
            AST *param = td->children[p];
            int names = param ? param->child_count : 0;
            if (names > 255) names = 255;
            if (names < 0) names = 0;
            fprintf(out, "param %zu %d %d %d %d %d", i, p,
                    param ? (int)(uint16_t)param->type : 0,
                    param ? (int)param->var_type : 0,
                    names, (param && param->by_ref) ? 1 : 0);
            emitAsmV2ParamType(out, param ? param->right : NULL);
            fputc('\n', out);
        }
    }
    procVectorFree(&procs);

    for (int offset = 0; offset < chunk->count; ) {
        uint8_t opcode = chunk->code[offset];
        int length = getInstructionLength((BytecodeChunk *)chunk, offset);
        if (length <= 0 || (offset + length) > chunk->count) {
            free(label_offsets);
            fprintf(stderr, "pscald: invalid instruction length at offset %d during --emit-asm.\n",
                    offset);
            return 0;
        }
        if ((opcode == JUMP || opcode == JUMP_IF_FALSE) && length >= 5) {
            int32_t distance = (int32_t)(((uint32_t)chunk->code[offset + 1] << 24) |
                                         ((uint32_t)chunk->code[offset + 2] << 16) |
                                         ((uint32_t)chunk->code[offset + 3] << 8) |
                                         (uint32_t)chunk->code[offset + 4]);
            int target = offset + 5 + (int)distance;
            if (target >= 0 && target <= chunk->count) {
                label_offsets[target] = 1;
            }
        }
        offset += length;
    }

    fprintf(out, "code %d\n", chunk->count);
    const char *file = NULL; /* the instructions below come from it; NULL: from the program's own */
    int span = 0;
    for (int offset = 0; offset < chunk->count; ) {
        const char *next_file = file;
        while (span < chunk->file_span_count && chunk->file_spans[span].start <= offset) {
            next_file = chunk->file_spans[span++].path;
        }
        if (next_file != file) {
            file = next_file;
            fprintf(out, "file");
            if (file) {
                fputc(' ', out);
                printEscapedQuoted(out, file);
            }
            fputc('\n', out);
        }
        if (label_offsets[offset]) {
            fprintf(out, "label L%04d\n", offset);
        }
        int line = (chunk->lines && offset < chunk->count) ? chunk->lines[offset] : 0;
        uint8_t opcode = chunk->code[offset];
        const char *name = pscalOpcodeName(opcode);
        if (!name) {
            free(label_offsets);
            fprintf(stderr, "pscald: unknown opcode %u at offset %d during --emit-asm.\n",
                    (unsigned)opcode, offset);
            return 0;
        }
        int length = getInstructionLength((BytecodeChunk *)chunk, offset);
        if (length <= 0 || (offset + length) > chunk->count) {
            free(label_offsets);
            fprintf(stderr, "pscald: invalid instruction length at offset %d during --emit-asm.\n",
                    offset);
            return 0;
        }

        fprintf(out, "inst %d %s", line, name);
        if ((opcode == JUMP || opcode == JUMP_IF_FALSE) && length >= 5) {
            int32_t distance = (int32_t)(((uint32_t)chunk->code[offset + 1] << 24) |
                                         ((uint32_t)chunk->code[offset + 2] << 16) |
                                         ((uint32_t)chunk->code[offset + 3] << 8) |
                                         (uint32_t)chunk->code[offset + 4]);
            int target = offset + 5 + (int)distance;
            if (target >= 0 && target <= chunk->count && label_offsets[target]) {
                fprintf(out, " @L%04d", target);
            } else {
                fprintf(out, " %u %u %u %u",
                        (unsigned)chunk->code[offset + 1],
                        (unsigned)chunk->code[offset + 2],
                        (unsigned)chunk->code[offset + 3],
                        (unsigned)chunk->code[offset + 4]);
            }
        } else {
            for (int i = 1; i < length; ++i) {
                fprintf(out, " %u", (unsigned)chunk->code[offset + i]);
            }
        }
        fputc('\n', out);
        offset += length;
    }
    free(label_offsets);
    fprintf(out, "end\n");
    return 1;
}

static int pscaldDumpAsmBlock(const char *path) {
    FILE *in = fopen(path, "rb");
    if (!in) {
        fprintf(stderr, "pscald: failed to open '%s' for asm export: %s\n", path, strerror(errno));
        return 0;
    }

    uint8_t *bytes = NULL;
    size_t count = 0;
    size_t capacity = 0;
    uint8_t buffer[4096];

    for (;;) {
        size_t n = fread(buffer, 1, sizeof(buffer), in);
        if (n > 0) {
            if (count + n > capacity) {
                size_t new_capacity = capacity ? capacity : 8192u;
                while (new_capacity < count + n) {
                    new_capacity *= 2u;
                }
                uint8_t *new_bytes = (uint8_t *)realloc(bytes, new_capacity);
                if (!new_bytes) {
                    fprintf(stderr, "pscald: out of memory while exporting asm block.\n");
                    free(bytes);
                    fclose(in);
                    return 0;
                }
                bytes = new_bytes;
                capacity = new_capacity;
            }
            memcpy(bytes + count, buffer, n);
            count += n;
        }

        if (n < sizeof(buffer)) {
            if (ferror(in)) {
                fprintf(stderr, "pscald: read error exporting '%s': %s\n", path, strerror(errno));
                free(bytes);
                fclose(in);
                return 0;
            }
            break;
        }
    }

    fclose(in);

    fprintf(stderr, "== PSCALASM BEGIN v1 ==\n");
    fprintf(stderr, "bytes: %zu\n", count);
    fprintf(stderr, "hex:\n");
    for (size_t i = 0; i < count; ++i) {
        if (i % 16 == 0) {
            fprintf(stderr, "  ");
        }
        fprintf(stderr, "%02x", bytes[i]);
        if ((i % 16) == 15 || i + 1 == count) {
            fprintf(stderr, "\n");
        } else {
            fprintf(stderr, " ");
        }
    }
    fprintf(stderr, "== PSCALASM END ==\n");

    free(bytes);
    return 1;
}

int pscald_main(int argc, char* argv[]) {
    FrontendKind previousKind = frontendPushKind(FRONTEND_KIND_PASCAL);
#define PSCALD_RETURN(value)            \
    do {                                \
        int __pscald_rc = (value);      \
        frontendPopKind(previousKind);  \
        return __pscald_rc;             \
    } while (0)
    bool emit_asm_block = false;
    bool emit_asm_v2 = false;
    const char *path = NULL;
    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
            printf("%s", PSCALD_USAGE);
            PSCALD_RETURN(EXIT_SUCCESS);
        }
        if (strcmp(argv[i], "-v") == 0 || strcmp(argv[i], "--version") == 0) {
            pscalPrintToolVersion("pscald");
            PSCALD_RETURN(EXIT_SUCCESS);
        }
        if (strcmp(argv[i], "--asm") == 0 || strcmp(argv[i], "-a") == 0) {
            emit_asm_block = true;
            continue;
        }
        if (strcmp(argv[i], "--emit-asm") == 0) {
            emit_asm_v2 = true;
            continue;
        }
        if (argv[i][0] == '-' && argv[i][1]) {
            pscalUnknownOption("pscald", argv[i]);
            PSCALD_RETURN(EXIT_FAILURE);
        }
        if (!path) {
            path = argv[i];
            continue;
        }
        fprintf(stderr, "%s", PSCALD_USAGE);
        PSCALD_RETURN(EXIT_FAILURE);
    }

    if (!path) {
        fprintf(stderr, "%s", PSCALD_USAGE);
        PSCALD_RETURN(EXIT_FAILURE);
    }

    initSymbolSystem();
    registerAllBuiltins();

    BytecodeChunk chunk;
    initBytecodeChunk(&chunk);
    if (!loadBytecodeFromFile(path, &chunk)) {  // reports why itself
        PSCALD_RETURN(EXIT_FAILURE);
    }

    const char* disasm_name = bytecodeDisplayNameForPath(path);
    disassembleBytecodeChunk(&chunk, disasm_name ? disasm_name : path, procedure_table);

    if (emit_asm_v2) {
        // --emit-asm must reproduce the raw, pre-link encoding: `chunk` above
        // has already been through pscalLinkGlobalSlots (VM 2.0 Phase 2b),
        // which rewrites DEFINE_GLOBAL_SLOT/GET_GSLOT/SET_GSLOT/
        // GET_GSLOT_ADDRESS operands from constant-pool name indices into
        // resolved slot indices in place. Dumping that would bake slot
        // indices into the emitted assembly as if they were name indices;
        // pscalasm would re-embed them verbatim and the rebuilt file would
        // fail to link. Load a second, unlinked copy just for this dump.
        BytecodeChunk raw_chunk;
        initBytecodeChunk(&raw_chunk);
        if (!loadBytecodeFromFileUnlinked(path, &raw_chunk)) {
            fprintf(stderr, "Failed to load bytecode from %s: %s\n", path, pscalCacheLastLoadError());
            freeBytecodeChunk(&chunk);
            if (globalSymbols) freeHashTable(globalSymbols);
            if (constGlobalSymbols) freeHashTable(constGlobalSymbols);
            if (procedure_table) freeHashTable(procedure_table);
            PSCALD_RETURN(EXIT_FAILURE);
        }
        int emit_ok = emitAsmV2(stdout, &raw_chunk, procedure_table);
        freeBytecodeChunk(&raw_chunk);
        if (!emit_ok) {
            freeBytecodeChunk(&chunk);
            if (globalSymbols) freeHashTable(globalSymbols);
            if (constGlobalSymbols) freeHashTable(constGlobalSymbols);
            if (procedure_table) freeHashTable(procedure_table);
            PSCALD_RETURN(EXIT_FAILURE);
        }
    }

    if (emit_asm_block && !pscaldDumpAsmBlock(path)) {
        freeBytecodeChunk(&chunk);
        if (globalSymbols) freeHashTable(globalSymbols);
        if (constGlobalSymbols) freeHashTable(constGlobalSymbols);
        if (procedure_table) freeHashTable(procedure_table);
        PSCALD_RETURN(EXIT_FAILURE);
    }

    freeBytecodeChunk(&chunk);
    if (globalSymbols) freeHashTable(globalSymbols);
    if (constGlobalSymbols) freeHashTable(constGlobalSymbols);
    if (procedure_table) freeHashTable(procedure_table);
    PSCALD_RETURN(EXIT_SUCCESS);
}
#undef PSCALD_RETURN

#ifndef PSCAL_NO_CLI_ENTRYPOINTS
int main(int argc, char* argv[]) {
    return pscald_main(argc, argv);
}
#endif
