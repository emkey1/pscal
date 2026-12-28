#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
CLIKE_BIN="$ROOT_DIR/build/bin/clike"
CLIKE_ARGS=(--no-cache)
JSON2BC_BIN="$ROOT_DIR/build/bin/pscaljson2bc"
PSCALVM_BIN="$ROOT_DIR/build/bin/pscalvm"

. "$SCRIPT_DIR/tools/harness_utils.sh"
harness_init

strip_ansi_inplace() {
    local path="$1"
    perl -pe 's/\e\[[0-9;?]*[ -\/]*[@-~]|\e\][^\a]*(?:\a|\e\\)//g' "$path" > "$path.clean"
    mv "$path.clean" "$path"
}

run_json2bc_fixture() {
    local src="$1"
    local test_name="$2"
    local stdout_expect="$SCRIPT_DIR/json2bc/$test_name.out"

    local actual_out=$(mktemp)
    local actual_err=$(mktemp)
    local tmp_bc=$(mktemp)

    local details=()
    local status="PASS"

    set +e
    "$CLIKE_BIN" "${CLIKE_ARGS[@]}" --dump-ast-json "$src" | "$JSON2BC_BIN" -o "$tmp_bc" > "$actual_err" 2>&1
    local compile_status=$?
    set -e
    if [ $compile_status -ne 0 ]; then
        status="FAIL"
        details+=("clike | json2bc pipeline exited with $compile_status")
        if [ -s "$actual_err" ]; then
            details+=("pipeline output:\n$(cat "$actual_err")")
        fi
    else
        "$PSCALVM_BIN" "$tmp_bc" > "$actual_out" 2>> "$actual_err"
        local vm_status=$?
        strip_ansi_inplace "$actual_out"
        strip_ansi_inplace "$actual_err"

        if [ -f "$stdout_expect" ]; then
            set +e
            diff_output=$(diff -u "$stdout_expect" "$actual_out")
            local diff_status=$?
            set -e
            if [ $diff_status -ne 0 ]; then
                status="FAIL"
                if [ $diff_status -eq 1 ]; then
                    details+=("stdout mismatch:\n$diff_output")
                else
                    details+=("diff on stdout failed with status $diff_status")
                fi
            fi
        elif [ -s "$actual_out" ]; then
            status="FAIL"
            details+=("Unexpected stdout:\n$(cat "$actual_out")")
        fi

        if [ $vm_status -ne 0 ]; then
            status="FAIL"
            details+=("pscalvm exited with $vm_status")
        fi

        if [ -s "$actual_err" ]; then
            status="FAIL"
            details+=("Unexpected stderr:\n$(cat "$actual_err")")
        fi
    fi

    rm -f "$tmp_bc" "$actual_out" "$actual_err"

    if [ "$status" = "PASS" ]; then
        harness_report PASS "json2bc_${test_name}" "json2bc fixture $test_name"
    else
        harness_report FAIL "json2bc_${test_name}" "json2bc fixture $test_name" "${details[@]}"
    fi
}

if [ ! -x "$CLIKE_BIN" ]; then
    echo "clike binary not found at $CLIKE_BIN" >&2
    exit 1
fi
if [ ! -x "$JSON2BC_BIN" ]; then
    echo "pscaljson2bc binary not found at $JSON2BC_BIN" >&2
    exit 1
fi
if [ ! -x "$PSCALVM_BIN" ]; then
    echo "pscalvm binary not found at $PSCALVM_BIN" >&2
    exit 1
fi

TEST_HOME=$(mktemp -d)
export HOME="$TEST_HOME"
trap 'rm -rf "$TEST_HOME"' EXIT

WORK="$TEST_HOME/work"
mkdir -p "$WORK"

# Ends a command that does not end by itself (macOS has no timeout).
within() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }

# The program must print the same through the tree as it does run by its own front end.
run_same_output() {
    local frontend="$1" src="$2" id="json2bc_same_$1_$(basename "${2%.*}")"
    local bin="$ROOT_DIR/build/bin/$frontend" details=()
    if [ ! -x "$bin" ]; then
        harness_report SKIP "$id" "$(basename "$src") through its tree" "missing $bin"
        return
    fi
    "$bin" --no-cache "$src" > "$WORK/direct" 2>/dev/null || details+=("$frontend failed")
    "$bin" --no-cache --dump-ast-json "$src" > "$WORK/tree.json" 2>/dev/null || details+=("--dump-ast-json failed")
    rm -f "$WORK/tree.bc"
    within 20 "$JSON2BC_BIN" --frontend "$frontend" -o "$WORK/tree.bc" "$WORK/tree.json" > "$WORK/err" 2>&1 ||
        details+=("pscaljson2bc failed: $(head -3 "$WORK/err")")
    "$PSCALVM_BIN" "$WORK/tree.bc" > "$WORK/through" 2>&1 || details+=("pscalvm failed")
    diff "$WORK/direct" "$WORK/through" > "$WORK/diff" || details+=("$(head -8 "$WORK/diff")")
    # The same bytes through pipes.
    "$JSON2BC_BIN" --frontend "$frontend" < "$WORK/tree.json" 2>/dev/null > "$WORK/piped.bc" || true
    "$PSCALVM_BIN" "$WORK/piped.bc" > "$WORK/piped" 2>&1 || true
    cmp -s "$WORK/direct" "$WORK/piped" || details+=("the bytecode written to stdout does not run the same")
    if [ ${#details[@]} -eq 0 ]; then
        harness_report PASS "$id" "$(basename "$src") through its tree"
    else
        harness_report FAIL "$id" "$(basename "$src") through its tree" "${details[@]}"
    fi
}

# Exit status 1 (no signal, no hang), the message, and no output file.
expect_refusal() {
    local id="json2bc_refuses_$1" message="$2" status=0 details=()
    shift 2
    : > "$WORK/refused.bc"
    within 20 "$JSON2BC_BIN" -o "$WORK/refused.bc" "$@" > "$WORK/err" 2>&1 || status=$?
    [ "$status" -eq 1 ] || details+=("exit status $status, not 1")
    grep -qF -- "$message" "$WORK/err" || details+=("no \"$message\" in: $(head -3 "$WORK/err")")
    [ ! -s "$WORK/refused.bc" ] || details+=("it wrote bytecode")
    if [ ${#details[@]} -eq 0 ]; then
        harness_report PASS "$id" "pscaljson2bc says: $message"
    else
        harness_report FAIL "$id" "pscaljson2bc says: $message" "${details[@]}"
    fi
}

refuse_text() {
    printf '%s' "$3" > "$WORK/broken.json"
    expect_refusal "$1" "$2" "$WORK/broken.json"
}

# A program around one statement.
program_with() {
    printf '%s' '{"node_type":"PROGRAM","main_block":{"node_type":"BLOCK","declarations":{"node_type":"COMPOUND"},"body":{"node_type":"COMPOUND","children":['"$1"']}}}'
}

shopt -s nullglob
for src in "$SCRIPT_DIR"/json2bc/*.cl; do
    test_name=$(basename "$src" .cl)
    if [ -f "${src%.cl}.out" ]; then
        run_json2bc_fixture "$src" "$test_name"
    else
        run_same_output clike "$src"
    fi
done
for src in "$SCRIPT_DIR"/json2bc/*.pas; do run_same_output pascal "$src"; done
for src in "$SCRIPT_DIR"/json2bc/*.rea; do run_same_output rea "$src"; done
for src in "$SCRIPT_DIR"/json2bc/*.aether; do run_same_output aether "$src"; done
shopt -u nullglob

# What is no file.
mkdir -p "$WORK/folder"
expect_refusal folder "folder: Is a directory" "$WORK/folder"
expect_refusal missing_file "nothing.json: No such file or directory" "$WORK/nothing.json"

# What is no JSON. An unfinished list used to be read for ever.
refuse_text empty "line 1, column 1: the text ends in the middle" ''
refuse_text list_without_end "a , or a ] is missing" '{"node_type":"COMPOUND","children":[{"node_type":"NIL"}'
refuse_text object_without_end "line 2, column 3: a string is missing" $'{\n  '
refuse_text missing_comma "line 1, column 24: a , or a } is missing" '{"node_type":"PROGRAM" "main_block":null}'
refuse_text string_without_end "this string has no end" '{"node_type":"PROGRAM'
refuse_text escape "there is no \\q" '{"node_type":"PRO\q"}'
refuse_text text_after "there is more after the tree" "$(program_with '') x"
refuse_text only_null "there is no tree" 'null'

# What is JSON, and no tree a front end makes. The compiler used to crash on these.
refuse_text node_type "there is no node type PRGRAM" '{"node_type":"PRGRAM"}'
refuse_text var_type "there is no type INTGER" "$(program_with '{"node_type":"NIL","var_type_annotated":"INTGER"}')"
refuse_text no_body 'needs both "declarations" and "body"' '{"node_type":"PROGRAM","main_block":{"node_type":"BLOCK","declarations":{"node_type":"COMPOUND"}}}'
refuse_text null_child "a child cannot be null" "$(program_with 'null')"
refuse_text missing_part 'a node of the type ASSIGN needs "right"' "$(program_with '{"node_type":"ASSIGN","left":{"node_type":"NIL"}}')"
refuse_text missing_token 'a node of the type VARIABLE needs "token"' "$(program_with '{"node_type":"VARIABLE"}')"
refuse_text case_without_label "one of its branches has no label" "$(program_with '{"node_type":"CASE","left":{"node_type":"NIL"},"children":[{"node_type":"CASE_BRANCH","right":{"node_type":"NIL"}}]}')"
refuse_text string_length '"i_val" is not its length' "$(program_with '{"node_type":"STRING","i_val":9,"token":{"type":"STRING_CONST","value":"abc"}}')"
refuse_text method_call "needs --frontend rea or --frontend aether" "$(program_with '{"node_type":"PROCEDURE_CALL","token":{"type":"IDENTIFIER","value":"insert"},"left":{"node_type":"NIL"},"left_is_first_child":true}')"
refuse_text same_routine_twice "'F' is declared twice" "$(program_with '{"node_type":"PROCEDURE_DECL","token":{"type":"IDENTIFIER","value":"f"},"right":{"node_type":"COMPOUND"}},{"node_type":"PROCEDURE_DECL","token":{"type":"IDENTIFIER","value":"F"},"right":{"node_type":"COMPOUND"}}')"

# A type made of itself. The compiler went round it for ever, or the program that was made did.
type_decl() { printf '%s' '{"node_type":"TYPE_DECL","token":{"type":"IDENTIFIER","value":"'"$1"'"},"left":'"$2"'}'; }
named() { printf '%s' '{"node_type":"TYPE_REFERENCE","token":{"type":"IDENTIFIER","value":"'"$1"'"}}'; }
record() { printf '%s' '{"node_type":"RECORD_TYPE"'; [ -z "$1" ] || printf '%s' ',"extra":'"$1"; printf '%s' ',"children":['"${2:-}"']}'; }
field() { printf '%s' '{"node_type":"VAR_DECL","var_type_annotated":"'"$2"'","right":'"$3"',"children":[{"node_type":"VARIABLE","token":{"type":"IDENTIFIER","value":"'"$1"'"}}]}'; }
with_types() {
    printf '%s' '{"node_type":"PROGRAM","main_block":{"node_type":"BLOCK","declarations":{"node_type":"COMPOUND","children":['"$1"']},"body":{"node_type":"COMPOUND","children":[{"node_type":"EXPR_STMT","left":{"node_type":"NEW","token":{"type":"IDENTIFIER","value":"A"}}}]}}}'
}
refuse_text class_above_itself "is made of itself" "$(with_types "$(type_decl A "$(record "$(named A)")")")"
refuse_text classes_in_a_circle "is made of itself" "$(with_types "$(type_decl A "$(record "$(named B)")"),$(type_decl B "$(named C)"),$(type_decl C "$(record "$(named A)")")")"
refuse_text names_in_a_circle "is made of itself" "$(with_types "$(type_decl A "$(named B)"),$(type_decl B "$(named A)")")"
refuse_text record_in_itself "is made of itself" "$(with_types "$(type_decl A "$(record "" "$(field f RECORD "$(named B)"),$(field g RECORD "$(named B)")")"),$(type_decl B "$(record "" "$(field h RECORD "$(named A)")")")")"

# Levels without end, also on a small stack. The text is whole: where the stack is large (CTest makes it
# so on a Mac) the reader gets to its end.
deep="$(perl -e 'print "{\"node_type\":\"EXPR_STMT\",\"left\":" x 100000, "{\"node_type\":\"NIL\"}", "}" x 100000')"
refuse_text too_deep "the program is nested too deeply" "$(program_with "$deep")"
( ulimit -s 512; within 20 "$JSON2BC_BIN" -o "$WORK/deep.bc" "$WORK/broken.json" > "$WORK/err" 2>&1; echo $? > "$WORK/status" ) || true
if [ "$(cat "$WORK/status")" = 1 ] && grep -q "nested too deeply" "$WORK/err"; then
    harness_report PASS json2bc_too_deep_small_stack "100,000 levels on a small stack"
else
    harness_report FAIL json2bc_too_deep_small_stack "100,000 levels on a small stack" "exit status $(cat "$WORK/status"): $(head -2 "$WORK/err")"
fi

# A chain of 200 method calls: its tree doubled with every call.
if [ -x "$ROOT_DIR/build/bin/rea" ]; then
    { printf 'class C { int n; C add(int by) { myself.n = myself.n + by; return myself; } }\nC c = new C();\nc'
      perl -e 'print ".add(1)" x 200'; printf ';\nwriteln(c.n);\n'; } > "$WORK/chain.rea"
    within 30 "$ROOT_DIR/build/bin/rea" --no-cache --dump-ast-json "$WORK/chain.rea" > "$WORK/chain.json" 2>/dev/null || true
    size=$(wc -c < "$WORK/chain.json" | tr -d ' ')
    if [ "$size" -gt 1000 ] && [ "$size" -lt 2000000 ] && [ "$("$ROOT_DIR/build/bin/rea" --no-cache "$WORK/chain.rea")" = 200 ]; then
        harness_report PASS dump_method_chain "the tree of 200 chained method calls stays small"
    else
        harness_report FAIL dump_method_chain "the tree of 200 chained method calls stays small" "its JSON has $size bytes"
    fi
fi

# A dump of a program with errors has the messages and the exit status of the errors.
printf 'int x = 1;\nwriteln(y);\n' > "$WORK/bad.rea"
printf 'program Bad;\nvar x: Integer;\nbegin\n  x := ;\nend.\n' > "$WORK/bad.pas"
for case in rea:bad.rea aether:bad.aether pascal:bad.pas; do
    frontend=${case%%:*} src="$WORK/${case#*:}" status=0
    [ "$frontend" = aether ] && printf 'fn main() -> Void {\n    println(1);\n}\n' > "$src"
    [ -x "$ROOT_DIR/build/bin/$frontend" ] || continue
    direct=0
    "$ROOT_DIR/build/bin/$frontend" --no-cache "$src" > /dev/null 2>&1 || direct=$?
    "$ROOT_DIR/build/bin/$frontend" --no-cache --dump-ast-json "$src" > "$WORK/bad.json" 2> "$WORK/err" || status=$?
    if [ "$direct" -ne 0 ] && [ "$status" -eq 1 ] && [ -s "$WORK/err" ]; then
        harness_report PASS "dump_with_errors_$frontend" "$frontend --dump-ast-json reports a program's errors"
    else
        harness_report FAIL "dump_with_errors_$frontend" "$frontend --dump-ast-json reports a program's errors" \
            "exit status $status (run: $direct), messages: $(head -2 "$WORK/err")"
    fi
done

# --dump-bytecode-only writes no bytecode.
"$CLIKE_BIN" --no-cache --dump-ast-json "$SCRIPT_DIR/json2bc/format_int.cl" > "$WORK/tree.json" 2>/dev/null
"$JSON2BC_BIN" --frontend clike --dump-bytecode-only "$WORK/tree.json" > "$WORK/only" 2> "$WORK/err" || true
if [ ! -s "$WORK/only" ] && grep -q HALT "$WORK/err"; then
    harness_report PASS json2bc_dump_only "--dump-bytecode-only writes the listing and no bytecode"
else
    harness_report FAIL json2bc_dump_only "--dump-bytecode-only writes the listing and no bytecode" "$(wc -c < "$WORK/only") bytes on stdout"
fi

harness_summary "json2bc"
if harness_exit_code; then
    exit 0
fi
exit 1
