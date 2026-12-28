// Reads back the AST JSON that dumpASTJSON writes.
#ifndef AST_JSON_LOADER_H
#define AST_JSON_LOADER_H

#include "ast/ast.h"

// Parse an AST from a JSON string: what --dump-ast-json writes (dumpASTJSON), or pscald, whose form
// carries every field the bytecode cache stores. NULL when that fails, with the place and the reason
// in `problem`, "line 3, column 14: a , or a } is missing"; it may be NULL. A node that lacks a part
// the compiler takes for granted is a failure too.
AST* loadASTFromJSON(const char* json_text, char* problem, size_t problem_size);

#endif // AST_JSON_LOADER_H
