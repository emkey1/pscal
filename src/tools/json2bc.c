// pscaljson2bc: read AST JSON from stdin or a file and compile to bytecode.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <ctype.h>
#include <errno.h>
#include <unistd.h>

#include "tools/ast_json_loader.h"
#include "compiler/compiler.h"
#include "compiler/bytecode.h"
#include "compiler/bytecode_link.h"
#include "backend_ast/builtin.h"
#include "symbol/symbol.h"
#include "core/globals.h"
#include "core/cache.h"
#include "core/utils.h"
#include "common/cli_help.h"
#include "common/frontend_kind.h"

static const char USAGE[] =
    "Usage: pscaljson2bc [options] [program.json]\n"
    "Make bytecode of a syntax tree, as --dump-ast-json prints it. Without a file, or\n"
    "with \"-\", the tree comes from standard input.\n"
    "\n"
    "Options:\n"
    PSCAL_HELP_ABOUT
    "  -o, --output FILE         Write the bytecode to FILE, not to standard output.\n"
    "      --frontend NAME       The program's language: pascal (if left out), rea,\n"
    "                            aether, clike or shell. The tree doesn't name it,\n"
    "                            but how a program runs depends on it: in Aether and\n"
    "                            the shell a string's first letter is number 0.\n"
    "      --dump-bytecode       Print the bytecode as text as well.\n"
    "      --dump-bytecode-only  Print it as text and write nothing.\n";

static void initSymbolSystemMinimal(void) {
    globalSymbols = createHashTable();
    constGlobalSymbols = createHashTable();
    procedure_table = createHashTable();
    current_procedure_table = procedure_table;
}

/* A front end registers these while it parses: the types, and an enumeration's members as constants. */
static void predeclare_types(AST* node) {
    if (!node || astNoRoomFor(node)) return;
    if (node->type == AST_TYPE_DECL) {
        insertType(node->token->value, node->left);
    } else if (node->type == AST_ENUM_TYPE) {
        for (int i = 0; i < node->child_count; i++) {
            AST* member = node->children[i];
            if (!member || member->type != AST_ENUM_VALUE) continue;
            insertGlobalSymbol(member->token->value, TYPE_ENUM, node);
            Symbol* sym = lookupGlobalSymbol(member->token->value);
            EnumObj* value = sym && sym->value ? PSCAL_VALUE_PTR(*sym->value, EnumObj) : NULL;
            if (!value) continue;
            value->ordinal = member->i_val;
            sym->is_const = true;
        }
    }
    predeclare_types(astOwnLeft(node));
    predeclare_types(node->right);
    predeclare_types(node->extra);
    for (int i = 0; i < node->child_count; i++) {
        predeclare_types(node->children[i]);
    }
}

/* Whether something is made of a type that is still open: a name that stands for itself, a class above
 * itself, a record with a value of its own type inside. No front end lets one through, and what goes into
 * the parts of such a type never comes out again. A pointer to the type is no part of it. `state` has a
 * letter for every type of the table: o(pen) or d(one). */
static const char* made_of_open_type(const AST* node, char* state) {
    if (!node || astNoRoomFor(node)) return NULL;
    if (node->type == AST_ARRAY_TYPE) return made_of_open_type(node->right, state);
    if (node->type == AST_TYPE_DECL) return made_of_open_type(node->left, state);
    if (node->type == AST_RECORD_TYPE) {
        for (int i = 0; i < node->child_count; i++) {
            const AST* field = node->children[i];
            const char* found = field && field->type == AST_VAR_DECL ? made_of_open_type(field->right, state) : NULL;
            if (found) return found;
        }
        node = node->extra; /* the class above it, which goes by its name */
    } else if (node->type != AST_TYPE_REFERENCE && node->type != AST_VARIABLE) {
        return NULL;
    }
    if (!node || !node->token || !node->token->value) return NULL;
    int at = 0;
    const TypeEntry* entry = type_table;
    for (; entry && strcasecmp(entry->name, node->token->value) != 0; entry = entry->next) at++;
    if (!entry || state[at] == 'd') return NULL;
    if (state[at] == 'o') return entry->name;
    state[at] = 'o';
    const char* found = made_of_open_type(entry->typeAST, state);
    state[at] = 'd';
    return found;
}

static bool types_can_be_made(void) {
    int count = 0;
    for (const TypeEntry* entry = type_table; entry; entry = entry->next) count++;
    char* state = calloc((size_t)count + 1, 1);
    if (!state) return false;
    const char* found = NULL;
    int at = 0;
    for (const TypeEntry* entry = type_table; entry && !found; entry = entry->next, at++) {
        if (state[at]) continue;
        state[at] = 'o';
        found = made_of_open_type(entry->typeAST, state);
        state[at] = 'd';
    }
    free(state);
    if (found) fprintf(stderr, "pscaljson2bc: the type '%s' is made of itself\n", found);
    return !found;
}

/* The program's own constants, which the ones after them and an array's bounds may use. */
static void predeclare_constants(const AST* root) {
    const AST* block = root->type == AST_PROGRAM ? root->right : NULL;
    for (int part = 0; block && block->type == AST_BLOCK && part < block->child_count; part++) {
        for (int i = 0; i < block->children[part]->child_count; i++) {
            const AST* node = block->children[part]->children[i];
            if (node->type != AST_CONST_DECL) continue;
            Value value = evaluateConstantDeclaration(node->left, node->right ? node->right->var_type : TYPE_UNKNOWN);
            if (VALUE_TYPE(value) != TYPE_VOID && VALUE_TYPE(value) != TYPE_NIL) {
                addCompilerConstant(node->token->value, &value, node->token->line);
            }
            freeValue(&value);
        }
    }
}

/* What the type of a variable is made of (a record's fields, an array's elements) is not in the JSON.
 * annotateTypes() finds it, but passes over a node that has a type already, so for Pascal, whose parser
 * leaves nearly all types to it, those types are taken off. The others' own passes give types that it
 * would not find again. */
static void forget_types(AST* node) {
    if (!node || astNoRoomFor(node)) return;
    if ((node->type == AST_VARIABLE || node->type == AST_FIELD_ACCESS || node->type == AST_ARRAY_ACCESS ||
         node->type == AST_DEREFERENCE) &&
        (node->var_type == TYPE_RECORD || node->var_type == TYPE_ARRAY || node->var_type == TYPE_POINTER)) {
        node->var_type = TYPE_VOID;
    }
    forget_types(astOwnLeft(node));
    forget_types(node->right);
    forget_types(node->extra);
    for (int i = 0; i < node->child_count; i++) forget_types(node->children[i]);
}

static bool hasBody(const AST* routine) {
    return routine->type == AST_PROCEDURE_DECL ? routine->right != NULL : routine->extra != NULL;
}

/* Puts the routines into the global table, so that calls find them and their code is made. The table
 * owns a copy of each (freeProcedureTable). False when two of them have one name. */
static bool predeclare_procedures(AST* node) {
    // The methods a class or an interface lists are declared under their full names elsewhere.
    if (!node || astNoRoomFor(node) || node->type == AST_RECORD_TYPE || node->type == AST_INTERFACE) return true;
    bool ok = true;

    if (node->type == AST_PROCEDURE_DECL || node->type == AST_FUNCTION_DECL) {
        char* name = strdup(node->token->value);
        for (char* p = name; p && *p; ++p) *p = (char)tolower((unsigned char)*p); // as they are looked up
        Symbol* sym = name ? hashTableLookup(procedure_table, name) : NULL;
        bool is_new = !sym;
        if (sym && hasBody(node) && hasBody(sym->type_def)) {
            fprintf(stderr, "L%d: Compiler error: '%s' is declared twice, and a call does not say which one it means.\n",
                    node->token->line, node->token->value);
            ok = false;
        } else if (sym && hasBody(node)) { // it was declared ahead
            freeAST(sym->type_def);
        } else if (is_new && name) {
            sym = (Symbol*)calloc(1, sizeof(Symbol));
        } else {
            sym = NULL;
        }
        if (sym && ok) {
            sym->name = is_new ? name : sym->name;
            sym->type = node->type == AST_FUNCTION_DECL ? node->var_type : TYPE_VOID;
            sym->type_def = copyAST(node);
            sym->arity = node->child_count;
            sym->is_inline = node->is_inline;
            sym->bytecode_address = -1;
            sym->slot_index = -1;
            sym->is_defined = true;
            annotateTypes(sym->type_def, NULL, sym->type_def);
            if (is_new) hashTableInsert(procedure_table, sym);
        }
        if (!sym || !is_new) free(name);
    }

    ok = predeclare_procedures(astOwnLeft(node)) && ok;
    ok = predeclare_procedures(node->right) && ok;
    ok = predeclare_procedures(node->extra) && ok;
    for (int i = 0; i < node->child_count; i++) {
        ok = predeclare_procedures(node->children[i]) && ok;
    }
    return ok;
}

static int finish(AST* root, BytecodeChunk* chunk, int status) {
    freeBytecodeChunk(chunk);
    freeAST(root);
    freeProcedureTable();
    freeTypeTableASTNodes();
    freeTypeTable();
    if (globalSymbols) freeHashTable(globalSymbols);
    if (constGlobalSymbols) freeHashTable(constGlobalSymbols);
    return status;
}

int pscaljson2bc_main(int argc, char** argv) {
    /* Parsed out of argv before the push below, because the kind has to be in
     * effect for the compile itself, not just stamped on the result: the
     * compiler branches on it (compiler.c), and initBytecodeChunk() reads it. */
    FrontendKind requestedKind = FRONTEND_KIND_PASCAL;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--frontend") != 0) continue;
        const char* language = pscalOptionValue("pscaljson2bc", argc, argv, &i);
        if (!language) return EXIT_FAILURE;
        if (!frontendKindFromName(language, &requestedKind)) {
            fprintf(stderr, "pscaljson2bc: --frontend takes pascal, rea, aether, clike or shell, not %s\n", language);
            return EXIT_FAILURE;
        }
    }
    FrontendKind previousKind = frontendPushKind(requestedKind);
#define JSON2BC_RETURN(value)           \
    do {                                \
        int __json2bc_rc = (value);     \
        frontendPopKind(previousKind);  \
        return __json2bc_rc;            \
    } while (0)
    int dump_bc = 0, dump_only = 0;
    const char* in_path = NULL;
    const char* out_path = NULL;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
            printf("%s", USAGE);
            JSON2BC_RETURN(EXIT_SUCCESS);
        } else if (strcmp(argv[i], "-v") == 0 || strcmp(argv[i], "--version") == 0) {
            pscalPrintToolVersion("pscaljson2bc");
            JSON2BC_RETURN(EXIT_SUCCESS);
        } else if (strcmp(argv[i], "--dump-bytecode") == 0) {
            dump_bc = 1;
        } else if (strcmp(argv[i], "--dump-bytecode-only") == 0) {
            dump_bc = 1;
            dump_only = 1;
        } else if (strcmp(argv[i], "--frontend") == 0) {
            i++; /* handled above */
        } else if (strcmp(argv[i], "-o") == 0 || strcmp(argv[i], "--output") == 0) {
            out_path = pscalOptionValue("pscaljson2bc", argc, argv, &i);
            if (!out_path) JSON2BC_RETURN(EXIT_FAILURE);
        } else if (argv[i][0] == '-' && argv[i][1]) {
            pscalUnknownOption("pscaljson2bc", argv[i]);
            JSON2BC_RETURN(EXIT_FAILURE);
        } else {
            in_path = argv[i];
        }
    }

    bool from_stdin = !in_path || strcmp(in_path, "-") == 0;
    if (from_stdin) in_path = "<stdin>";
    char* json = from_stdin ? pscalReadTextStream(stdin, NULL) : pscalReadTextFile(in_path, NULL);
    if (!json) {
        fprintf(stderr, "pscaljson2bc: %s: %s\n", in_path, strerror(errno));
        JSON2BC_RETURN(EXIT_FAILURE);
    }

    char problem[200];
    AST* root = loadASTFromJSON(json, problem, sizeof(problem));
    free(json);
    if (!root) {
        fprintf(stderr, "pscaljson2bc: %s, %s\n", in_path, problem);
        // Best-effort: avoid leaving a stale or partial output file on failure.
        if (out_path && strcmp(out_path, "-") != 0) { unlink(out_path); }
        JSON2BC_RETURN(EXIT_FAILURE); }

    initSymbolSystemMinimal();
    registerAllBuiltins();

    // Frontends that dump AST JSON (like clike) typically represent function bodies
    // as a single COMPOUND block without a separate declarations section. Enable
    // dynamic-locals so the compiler discovers local variables declared inside
    // the body and assigns them slots before use.
    compilerEnableDynamicLocals(1);

    if (frontendIsPascal()) forget_types(root);
    predeclare_types(root);
    BytecodeChunk chunk; initBytecodeChunk(&chunk);
    bool ok = types_can_be_made();
    if (ok) {
        predeclare_constants(root);
        ok = predeclare_procedures(root);
        annotateTypes(root, NULL, root); // what a node's type is made of, which the JSON does not say
        ok = ok && compileASTToBytecode(root, &chunk);
    }
    if (!ok) {
        if (out_path && strcmp(out_path, "-") != 0) { unlink(out_path); }
        JSON2BC_RETURN(finish(root, &chunk, EXIT_FAILURE));
    }
    finalizeBytecode(&chunk);

    // Write bytecode to output, preserving metadata so the VM can load it.
    // VM 2.0 Phase 2b (plan §5.7): this must happen BEFORE linking below --
    // the on-disk/stdout representation has to stay pre-link (name-index
    // operands), exactly like saveBytecodeToCache()'s contract in each
    // frontend's main.c, so that loadBytecodeFromFile() (which links once
    // itself) doesn't get handed already-linked bytecode and link it again.
    if (!dump_only) {
        bool to_file = out_path && strcmp(out_path, "-") != 0;
        errno = 0;
        ok = to_file ? saveBytecodeToFile(out_path, in_path, &chunk)
                     : saveBytecodeToStream(stdout, in_path, &chunk) && fflush(stdout) == 0;
        if (!ok) {
            fprintf(stderr, "pscaljson2bc: cannot write %s: %s\n", to_file ? out_path : "the bytecode",
                    errno ? strerror(errno) : "the file was not written");
            JSON2BC_RETURN(finish(root, &chunk, EXIT_FAILURE));
        }
    }

    if (dump_bc) {
        // Link now, in memory only (after the write above), so the
        // disassembly shows resolved GET_GSLOT/SET_GSLOT/DEFINE_GLOBAL_SLOT
        // slot names instead of raw pre-link constant-pool indices.
        char link_err[256];
        if (!pscalLinkGlobalSlots(&chunk, link_err, sizeof(link_err))) {
            fprintf(stderr, "Failed to link global slots: %s\n", link_err);
            JSON2BC_RETURN(finish(root, &chunk, EXIT_FAILURE));
        }
        disassembleBytecodeChunk(&chunk, bytecodeDisplayNameForPath(in_path), procedure_table);
    }
    JSON2BC_RETURN(finish(root, &chunk, EXIT_SUCCESS));
}
#undef JSON2BC_RETURN

#ifndef PSCAL_NO_CLI_ENTRYPOINTS
int main(int argc, char** argv) {
    return pscaljson2bc_main(argc, argv);
}
#endif
