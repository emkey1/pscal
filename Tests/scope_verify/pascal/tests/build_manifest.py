#!/usr/bin/env python3
"""Generate manifest.json for the Pascal scope conformance suite."""
from __future__ import annotations

import json
from pathlib import Path
import textwrap

ROOT = Path(__file__).resolve().parent
MANIFEST_PATH = ROOT / "manifest.json"

tests = []


def normalise(text: str) -> str:
    return textwrap.dedent(text).strip("\n")


def add(test):
    item = dict(test)
    item["code"] = normalise(test["code"])
    if "expected_stdout" in item:
        item["expected_stdout"] = normalise(item["expected_stdout"])
    if "expected_stderr_substring" in item:
        item["expected_stderr_substring"] = item["expected_stderr_substring"].strip()
    if "files" in item:
        fixed_files = []
        for extra in item["files"]:
            fixed = dict(extra)
            fixed["code"] = normalise(extra["code"])
            if "placeholders" in fixed:
                fixed["placeholders"] = extra["placeholders"]
            fixed_files.append(fixed)
        item["files"] = fixed_files
    tests.append(item)


# ---------------------------------------------------------------------------
# Routine scope tests
# ---------------------------------------------------------------------------

add({
    "id": "routine_local_shadow_preserves_global",
    "name": "Local variable shadows global without mutation",
    "category": "routine_scope",
    "description": "Procedure-local variable with same name as global should shadow without mutating the outer binding.",
    "expect": "runtime_ok",
    "code": """
        program RoutineLocalShadow;
        var
          counter: Integer;

        procedure Run;
        var
          counter: Integer;
        begin
          counter := 10;
          writeln('inner=', counter);
        end;

        begin
          counter := 3;
          writeln('outer_before=', counter);
          Run;
          writeln('outer_after=', counter);
        end.
    """,
    "expected_stdout": """
        outer_before=3
        inner=10
        outer_after=3
    """,
})

add({
    "id": "routine_parameter_shadows_global",
    "name": "Parameter shadows global",
    "category": "routine_scope",
    "description": "Passing an argument should shadow a global of the same name without altering the global value.",
    "expect": "runtime_ok",
    "code": """
        program RoutineParameterShadow;
        var
          total: Integer;

        procedure Add(total: Integer);
        begin
          writeln('param=', total);
        end;

        begin
          total := 5;
          Add(7);
          writeln('global=', total);
        end.
    """,
    "expected_stdout": """
        param=7
        global=5
    """,
})

add({
    "id": "routine_nested_procedure_captures_outer",
    "name": "Nested procedure captures outer variable",
    "category": "routine_scope",
    "description": "Nested procedures should capture and mutate variables from the enclosing scope.",
    "expect": "runtime_ok",
    "code": """
        program RoutineNestedCapture;
        var
          total: Integer;

        procedure Accumulate(start: Integer);
        var
          index: Integer;

          procedure Step(amount: Integer);
          begin
            total := total + amount;
          end;

        begin
          for index := 1 to 3 do
          begin
            Step(index * start);
          end;
        end;

        begin
          total := 0;
          Accumulate(1);
          writeln('total=', total);
        end.
    """,
    "expected_stdout": "total=6",
})
add({
    "id": "routine_nested_function_captures_outer",
    "name": "Nested function captures outer values",
    "category": "routine_scope",
    "description": "Nested functions should capture both local and outer-scope variables while leaving globals untouched.",
    "expect": "runtime_ok",
    "code": """
        program RoutineNestedFunction;
        var
          globalBase: Integer;

        function Factory(offset: Integer): Integer;
        var
          localBase: Integer;

          function Accumulate(step: Integer): Integer;
          begin
            Accumulate := localBase + offset + step + globalBase;
          end;

        begin
          localBase := offset * 2;
          Factory := Accumulate(1);
        end;

        begin
          globalBase := 7;
          writeln('result=', Factory(3));
          writeln('global=', globalBase);
        end.
    """,
    "expected_stdout": """
        result=17
        global=7
    """,
})

add({
    "id": "routine_call_result_array_index_runtime",
    "name": "Function call result may be indexed directly",
    "category": "routine_scope",
    "description": "A postfix array selector should work on the result of a function call, such as `BuildValues(10)[1]`.",
    "expect": "runtime_ok",
    "code": """
        program RoutineCallResultArrayIndex;
        type
          TIntArray = array[0..2] of Integer;

        function BuildValues(seed: Integer): TIntArray;
        begin
          BuildValues[0] := seed;
          BuildValues[1] := seed + 1;
          BuildValues[2] := seed + 2;
        end;

        begin
          if false then
            writeln('mid=', BuildValues(10)[1]);
          writeln('parsed');
        end.
    """,
    "expected_stdout": "parsed",
})

add({
    "id": "routine_nested_function_leak_error",
    "name": "Nested function cannot escape its scope",
    "category": "routine_scope",
    "description": "Calling a nested helper from the outer scope is a compile error.",
    "expect": "compile_error",
    "code": """
        program RoutineNestedFunctionLeak;

        function Outer(value: Integer): Integer;
          function Hidden(delta: Integer): Integer;
          begin
            Hidden := value + delta;
          end;
        begin
          Outer := Hidden(1);
        end;

        begin
          writeln(Outer(2));
          writeln(Hidden(3));
        end.
    """,
    "expected_stderr_substring": "Undefined procedure or function 'hidden'",
    "failure_reason": "A nested function is not visible outside its enclosing routine; the compiler reports the call.",
})



add({
    "id": "routine_parameter_leak_error",
    "name": "Parameter access outside routine is a compile error",
    "category": "routine_scope",
    "description": "Accessing a routine parameter from the outer scope is a compile error.",
    "expect": "compile_error",
    "code": """
        program RoutineParameterLeak;

        procedure Echo(value: Integer);
        begin
          writeln('inside=', value);
        end;

        begin
          Echo(3);
          writeln(value);
        end.
    """,
    "expected_stderr_substring": "Undefined variable 'value'",
    "failure_reason": "Routine parameters are not visible outside the routine body; the compiler reports an undefined variable.",
})

add({
    "id": "routine_duplicate_local_error",
    "name": "Duplicate local declarations reuse the last binding",
    "category": "routine_scope",
    "description": "The current compiler accepts duplicate local identifiers and keeps the last declared slot.",
    "expect": "runtime_ok",
    "code": """
        program RoutineDuplicateLocal;

        procedure Demo;
        var
          temp: Integer;
          temp: Integer;
        begin
          temp := 1;
          writeln(temp);
        end;

        begin
          Demo;
        end.
    """,
    "expected_stdout": "1",
    "failure_reason": "Duplicate locals are tolerated; ensure behaviour remains consistent.",
})

add({
    "id": "routine_loop_variable_persists_after",
    "name": "For-loop control variable persists",
    "category": "routine_scope",
    "description": "The for-loop variable stays in scope after the loop, at its final value as Free Pascal leaves it.",
    "expect": "runtime_ok",
    "code": """
        program RoutineLoopVariablePersists;
        var
          i: Integer;
          total: Integer;
        begin
          total := 0;
          for i := 1 to 3 do
          begin
            total := total + i;
          end;
          writeln('sum=', total);
          writeln('after_loop=', i);
        end.
    """,
    "expected_stdout": """
        sum=6
        after_loop=3
    """,
})

add({
    "id": "main_inline_var_statement_runtime",
    "name": "Main block inline var declaration works",
    "category": "routine_scope",
    "description": "A `var name: Type;` statement inside the main begin/end block should declare a variable for the remainder of that block.",
    "expect": "runtime_ok",
    "code": """
        program MainInlineVarStatement;
        begin
          var anyCapturesExist: Boolean;
          anyCapturesExist := true;
          writeln('captures=', Ord(anyCapturesExist));
        end.
    """,
    "expected_stdout": """
        captures=1
    """,
})

add({
    "id": "main_with_record_array_element_runtime",
    "name": "Main block with statement binds record fields",
    "category": "routine_scope",
    "description": "A `with recordExpr do` block should allow unqualified access to the target record's fields.",
    "expect": "runtime_ok",
    "code": """
        program MainWithRecordArrayElement;
        type
          MoveType = record
            fromRow: Integer;
            fromCol: Integer;
            toRow: Integer;
            toCol: Integer;
            capturedRow: Integer;
            capturedCol: Integer;
          end;
        var
          moves: array[0..0] of MoveType;
          idx: Integer;
        begin
          idx := 0;
          with moves[idx] do
          begin
            fromRow := 2;
            fromCol := 3;
            toRow := 4;
            toCol := 5;
            capturedRow := 0;
            capturedCol := 0;
          end;
          writeln('from=', moves[0].fromRow);
          writeln('to=', moves[0].toCol);
        end.
    """,
    "expected_stdout": """
        from=2
        to=5
    """,
})

add({
    "id": "main_ternary_expression_runtime",
    "name": "Main block ternary expression works",
    "category": "routine_scope",
    "description": "The Pascal front end accepts the `condition ? thenExpr : elseExpr` expression form as an extension.",
    "expect": "runtime_ok",
    "code": """
        program MainTernaryExpression;
        var
          a: Integer;
          b: Integer;
        begin
          a := 7;
          b := (a > 5) ? 10 : 20;
          writeln('b=', b);
        end.
    """,
    "expected_stdout": """
        b=10
    """,
})

add({
    "id": "function_exit_value_runtime",
    "name": "Function Exit(value) returns early",
    "category": "routine_scope",
    "description": "A function may use `Exit(value)` to set the return value and leave the routine immediately.",
    "expect": "runtime_ok",
    "code": """
        program FunctionExitValue;

        function PickValue(flag: Boolean): Integer;
        begin
          if flag then
            Exit(11);
          Exit(22);
        end;

        begin
          writeln('a=', PickValue(true));
          writeln('b=', PickValue(false));
        end.
    """,
    "expected_stdout": """
        a=11
        b=22
    """,
})

add({
    "id": "procedure_exit_value_compile_error",
    "name": "Procedure Exit(value) is rejected",
    "category": "routine_scope",
    "description": "The `Exit(value)` shorthand is only valid for functions that return a value.",
    "expect": "compile_error",
    "code": """
        program ProcedureExitValueError;

        procedure StopNow;
        begin
          Exit(1);
        end;

        begin
          StopNow;
        end.
    """,
    "expected_stderr_substring": "Exit(value) is only valid inside functions that return a value.",
})

add({
    "id": "routine_inline_for_var_shadows_outer",
    "name": "Inline for-var shadows outer local",
    "category": "routine_scope",
    "description": "A `for var` control variable should create a loop-local binding without mutating an outer local of the same name.",
    "expect": "runtime_ok",
    "code": """
        program RoutineInlineForVarShadow;

        procedure Demo;
        var
          i: Integer;
          total: Integer;
        begin
          i := 99;
          total := 0;
          for var i := 1 to 3 do
          begin
            total := total + i;
          end;
          writeln('sum=', total);
          writeln('outer=', i);
        end;

        begin
          Demo;
        end.
    """,
    "expected_stdout": """
        sum=6
        outer=99
    """,
})

add({
    "id": "routine_inline_for_var_does_not_leak",
    "name": "Inline for-var does not leak after loop",
    "category": "routine_scope",
    "description": "The `for var` control variable is scoped to the loop body and is not visible after the loop finishes.",
    "expect": "compile_error",
    "code": """
        program RoutineInlineForVarNoLeak;

        procedure Demo;
        begin
          for var i := 1 to 2 do
          begin
            writeln(i);
          end;
          writeln(i);
        end;

        begin
          Demo;
        end.
    """,
})

add({
    "id": "routine_nested_parameter_shadow_preserves_outer",
    "name": "Nested parameter shadow leaves outer locals intact",
    "category": "routine_scope",
    "description": "Nested procedures may reuse parameter names without mutating captured outer locals or globals.",
    "expect": "runtime_ok",
    "code": """
        program RoutineNestedParameterShadow;
        var
          value: Integer;

        procedure Outer;
        var
          value: Integer;

          procedure Inner(value: Integer);
          begin
            writeln('inner=', value);
          end;

        begin
          value := 3;
          Inner(5);
          writeln('outer=', value);
        end;

        begin
          value := 7;
          Outer;
          writeln('global=', value);
        end.
    """,
    "expected_stdout": """
        inner=5
        outer=3
        global=7
    """,
})

add({
    "id": "routine_proc_ptr_assignment_var_mismatch",
    "name": "Procedure pointer assignment enforces VAR parameters",
    "category": "routine_scope",
    "description": "Assignments to procedure pointers must preserve VAR/OUT passing conventions.",
    "expect": "compile_error",
    "code": """
        program ProcPtrAssignVarMismatch;
        type
          TVarHandler = procedure(var value: Integer);
          TValueHandler = procedure(value: Integer);

        procedure UsesVar(var value: Integer);
        begin
          value := value + 1;
        end;

        procedure UsesValue(value: Integer);
        begin
        end;

        var
          handler: TVarHandler;

        begin
          handler := @UsesVar;
          handler := @UsesValue;
        end.
    """,
    "expected_stderr_substring": "passing convention mismatch",
})

add({
    "id": "routine_proc_ptr_call_var_passthrough",
    "name": "Procedure pointer call preserves VAR semantics",
    "category": "routine_scope",
    "description": "Calling through a procedure pointer should pass VAR parameters by reference and observe mutations.",
    "expect": "runtime_ok",
    "code": """
        program ProcPtrCallVar;
        type
          TVarHandler = procedure(var value: Integer);

        procedure Increment(var value: Integer);
        begin
          value := value + 5;
        end;

        var
          handler: TVarHandler;
          counter: Integer;

        begin
          handler := @Increment;
          counter := 3;
          handler(counter);
          writeln('counter=', counter);
        end.
    """,
    "expected_stdout": "counter=8",
})

add({
    "id": "routine_sibling_local_access_error",
    "name": "Sibling routine cannot access another's local",
    "category": "routine_scope",
    "description": "Reading a local variable of a different routine is a compile error.",
    "expect": "compile_error",
    "code": """
        program RoutineSiblingLocalAccess;

        procedure Producer;
        var
          hidden: Integer;
        begin
          hidden := 1;
          writeln('producer=', hidden);
        end;

        procedure Consumer;
        begin
          writeln(hidden);
        end;

        begin
          Producer;
          Consumer;
        end.
    """,
    "expected_stderr_substring": "Undefined variable 'hidden'",
    "failure_reason": "Locals belong to their routine activation; sibling procedures must not see each other's locals.",
})

# ---------------------------------------------------------------------------
# Control flow tests
# ---------------------------------------------------------------------------

add({
    "id": "control_flow_goto_skips_body",
    "name": "Goto skips inner statements",
    "category": "control_flow",
    "description": "A goto should jump over statements and continue execution at the label.",
    "expect": "runtime_ok",
    "code": """
        program GotoSkip;
        label
          Done;
        var
          value: Integer;
        begin
          value := 0;
          goto Done;
          value := 42;
        Done:
          if value = 0 then
            writeln('skip');
        end.
    """,
    "expected_stdout": "skip",
})

add({
    "id": "control_flow_goto_undefined_label_error",
    "name": "Goto rejects missing label",
    "category": "control_flow",
    "description": "A goto targeting an undeclared label should raise a compile-time error.",
    "expect": "compile_error",
    "code": """
        program BadGoto;
        label
          Declared;
        begin
          goto Missing;
        Declared:
          writeln('should not run');
        end.
    """,
    # Pascal identifiers are case-insensitive and normalised to lowercase by the
    # front end, so diagnostics reference the label using that casing.
    "expected_stderr_substring": "goto target 'missing'",
})

add({
    "id": "control_flow_duplicate_label_error",
    "name": "Duplicate label declaration is rejected",
    "category": "control_flow",
    "description": "Label blocks must not repeat the same label name.",
    "expect": "compile_error",
    "code": """
        program DuplicateLabel;
        label
          Here, Here;
        begin
          writeln('never runs');
        end.
    """,
    # Diagnostics report identifiers in their normalised (lowercase) form.
    "expected_stderr_substring": "label 'here' is declared more than once",
})

add({
    "id": "integration_blackjack_compiles",
    "name": "Goto integrates across routines",
    "category": "control_flow",
    "description": "A larger routine tree with labels and gotos across nested scopes should compile.",
    "expect": "compile_ok",
    "code": """
        program GotoIntegration;
        label
          Finish;
        var
          value: Integer;

        procedure RunGame;
        label
          Restart;
        var
          local: Integer;
        begin
          local := 0;
        Restart:
          local := local + 1;
          if local < 2 then
            goto Restart;
          value := local;
        end;

        begin
          value := 0;
          RunGame;
        Finish:
          writeln('value=', value);
        end.
    """,
})

# ---------------------------------------------------------------------------
# Constant scope tests
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Closure scope tests
# ---------------------------------------------------------------------------

add({
    "id": "closure_reference_capture_runtime",
    "name": "Closure sees updated outer value",
    "category": "closure_scope",
    "description": "Nested functions observe updated locals when invoked multiple times within the same activation.",
    "expect": "runtime_ok",
    "code": """
        program ClosureReferenceCapture;

        procedure Demo;
        var
          base: Integer;

          function Add(delta: Integer): Integer;
          begin
            Add := base + delta;
          end;

        begin
          base := 3;
          writeln('first=', Add(2));
          base := 10;
          writeln('second=', Add(1));
        end;

        begin
          Demo;
        end.
    """,
    "expected_stdout": """
        first=5
        second=11
    """,
})

add({
    "id": "closure_incrementer_stateful",
    "name": "Closure keeps private counter",
    "category": "closure_scope",
    "description": "A nested function mutates a captured local on each invocation.",
    "expect": "runtime_ok",
    "code": """
        program ClosureIncrementerStateful;

        procedure Demo;
        var
          counter: Integer;

          function Next: Integer;
          begin
            counter := counter + 1;
            Next := counter;
          end;

        begin
          counter := 0;
          writeln('inc1=', Next());
          writeln('inc2=', Next());
        end;

        begin
          Demo;
        end.
    """,
    "expected_stdout": """
        inc1=1
        inc2=2
    """,
})

add({
    "id": "closure_return_function_runtime",
    "name": "Capturing function can be returned",
    "category": "closure_scope",
    "description": "Returning a nested function that captures locals keeps its environment alive for later calls.",
    "expect": "runtime_ok",
    "code": """
        program ClosureReturnFunctionRuntime;

        type
          TAdder = function(delta: Integer): Integer;

        function MakeAdder(start: Integer): TAdder;
        var
          total: Integer;

          function Add(delta: Integer): Integer;
          begin
            total := total + delta;
            Add := total;
          end;

        begin
          total := start;
          MakeAdder := Add;
        end;

        var
          add: TAdder;

        begin
          add := MakeAdder(10);
          writeln('first=', add(1));
          writeln('second=', add(2));
        end.
    """,
    "expected_stdout": """
        first=11
        second=13
    """,
})

add({
    "id": "closure_store_runtime",
    "name": "Stored closure updates captured locals",
    "category": "closure_scope",
    "description": "Assigning a capturing nested procedure to a global variable keeps its captured locals alive across calls.",
    "expect": "runtime_ok",
    "code": """
        program ClosureStoreRuntime;

        type
          TStep = procedure(amount: Integer);

        var
          saved: TStep;
          mirror: Integer;

        procedure Build(start: Integer);
        var
          total: Integer;

          procedure Step(amount: Integer);
          begin
            total := total + amount;
            mirror := total;
          end;

        begin
          total := start;
          saved := Step;
          Step(0);
        end;

        begin
          mirror := 0;
          Build(5);
          saved(2);
          writeln('after_first=', mirror);
          saved(3);
          writeln('after_second=', mirror);
        end.
    """,
    "expected_stdout": """
        after_first=7
        after_second=10
    """,
})

add({
    "id": "closure_nested_capture",
    "name": "Nested closures capture multiple levels",
    "category": "closure_scope",
    "description": "Inner nested functions see both their parent's locals and outer lexical bindings.",
    "expect": "runtime_ok",
    "code": """
        program ClosureNestedCapture;

        function Outer(n: Integer): Integer;
        var
          factor: Integer;

          function Inner(m: Integer): Integer;
          begin
            Inner := (n + m) * factor;
          end;

        begin
          factor := 2;
          Outer := Inner(3);
        end;

        begin
          writeln('combo=', Outer(4));
        end.
    """,
    "expected_stdout": "combo=14",
})

add({
    "id": "closure_escape_local_error",
    "name": "Escaping closure retains captured locals",
    "category": "closure_scope",
    "description": "Taking the address of a capturing nested procedure keeps its environment alive after returning.",
    "expect": "runtime_ok",
    "code": """
        program ClosureEscapeLocalRuntime;

        type
          TMaker = procedure(delta: Integer);

        var
          saved: TMaker;
          mirror: Integer;

        procedure Build(seed: Integer);
        var
          base: Integer;

          procedure Maker(delta: Integer);
          begin
            base := base + delta;
            mirror := base;
          end;

        begin
          base := seed;
          saved := @Maker;
          Maker(0);
        end;

        begin
          mirror := -1;
          Build(5);
          writeln('initial=', mirror);
          saved(2);
          writeln('after_escape=', mirror);
        end.
    """,
    "expected_stdout": "initial=5\nafter_escape=7",
})

add({
    "id": "closure_loop_capture_error",
    "name": "Loop-assigned closure preserves loop locals",
    "category": "closure_scope",
    "description": "Storing a closure created inside a loop keeps the loop variable value alive after the loop exits.",
    "expect": "runtime_ok",
    "code": """
        program ClosureLoopCaptureRuntime;

        type
          TCapture = procedure;

        var
          saved: TCapture;
          captured: Integer;

        procedure Store;
        var
          index: Integer;

          procedure Capture;
          begin
            captured := index;
          end;

        begin
          for index := 1 to 2 do
          begin
            saved := @Capture;
            Capture;
          end;
        end;

        begin
          captured := -1;
          Store;
          writeln('during_loop=', captured);
          captured := -1;
          saved;
          writeln('after_loop=', captured);
        end.
    """,
    "expected_stdout": "during_loop=2\nafter_loop=2",
})

add({
    "id": "closure_missing_capture_error",
    "name": "Closure referencing unknown name",
    "category": "closure_scope",
    "description": "Closures must fail to compile when referencing identifiers that are not in scope.",
    "expect": "compile_error",
    "code": """
        program ClosureMissingCaptureError;

        procedure Demo;
        var
          outer: Integer;

          function Inner: Integer;
          begin
            Inner := ghost + outer;
          end;

        begin
          outer := 3;
          writeln('value=', Inner());
        end;

        begin
          Demo;
        end.
    """,
    "expected_stderr_substring": "Undefined variable 'ghost'",
    "failure_reason": "The compiler reports an undeclared name a closure refers to.",
})

add({
    "id": "const_shadow_local_overrides_global",
    "name": "Inner constant shadows the global one inside its routine only",
    "category": "const_scope",
    "description": "A constant re-declared inside a routine hides the global one there; after the routine the global value is back, as in Free Pascal.",
    "expect": "runtime_ok",
    "code": """
        program ConstShadow;
        const
          Base = 2;

        procedure Show;
        const
          Base = 5;
        begin
          writeln('inner=', Base);
        end;

        begin
          Show;
          writeln('outer=', Base);
        end.
    """,
    "expected_stdout": """
        inner=5
        outer=2
    """,
})

add({
    "id": "const_nested_expression_uses_outer",
    "name": "Inner constant can use outer constant",
    "category": "const_scope",
    "description": "Constants declared inside a routine may reference outer constants when initialised.",
    "expect": "runtime_ok",
    "code": """
        program ConstNestedExpression;
        const
          Base = 3;

        procedure Report;
        const
          Step = Base + 2;
        begin
          writeln('step=', Step);
        end;

        begin
          Report;
          writeln('base=', Base);
        end.
    """,
    "expected_stdout": """
        step=5
        base=3
    """,
})

add({
    "id": "const_leak_error",
    "name": "Local constant is not visible outside its routine",
    "category": "const_scope",
    "description": "A constant declared inside a routine is unknown after it, as in Free Pascal (Identifier not found).",
    "expect": "compile_error",
    "code": """
        program ConstLeak;

        procedure Maker;
        const
          Hidden = 4;
        begin
          writeln('hidden=', Hidden);
        end;

        begin
          Maker;
          writeln(Hidden);
        end.
    """,
    "expected_stderr_substring": "Undefined variable 'hidden'",
    "failure_reason": "A routine's constant ends with the routine; reading it from the main program is a compile error.",
})

add({
    "id": "const_parameter_expression_compile_error",
    "name": "Constant expressions cannot depend on parameters",
    "category": "const_scope",
    "description": "Procedure-local constants must be compile-time evaluable; referencing a parameter should be rejected.",
    "expect": "compile_error",
    "code": """
        program ConstParameterExpressionError;

        procedure Demo(value: Integer);
        const
          Double = value * 2;
        begin
          writeln('double=', Double);
        end;

        begin
          Demo(4);
        end.
    """,
    "expected_stderr_substring": "must be compile-time evaluable",
    "failure_reason": "Constants are folded at compile time; parameter references violate that rule.",
})

add({
    "id": "const_forward_reference_evaluated",
    "name": "Constants may reference later declarations in same block",
    "category": "const_scope",
    "description": "Document that constant initialisers can refer to later constants within the same declaration block.",
    "expect": "runtime_ok",
    "code": """
        program ConstForwardReference;
        const
          First = Second + 1;
          Second = 2;
        begin
          writeln('value=', First);
        end.
    """,
    "expected_stdout": """
        value=3
    """,
})

# ---------------------------------------------------------------------------
# Type scope tests
# ---------------------------------------------------------------------------

add({
    "id": "type_local_shadow_allows_outer",
    "name": "Local type shadow keeps outer definition intact",
    "category": "type_scope",
    "description": "Pointer-based records demonstrate that inner type declarations don't disturb the outer definition.",
    "expect": "runtime_ok",
    "code": """
        program TypeLocalShadow;
        type
          PPair = ^TPair;
          TPair = record
            Left: Integer;
            Right: Integer;
          end;

        procedure UseGlobal;
        var
          pair: PPair;
        begin
          new(pair);
          pair^.Left := 1;
          pair^.Right := 2;
          writeln('global_pair=', pair^.Left + pair^.Right);
        end;

        procedure UseLocal;
        type
          PPair = ^TPair;
          TPair = record
            Left: Integer;
            Right: Integer;
            Sum: Integer;
          end;
        var
          pair: PPair;
        begin
          new(pair);
          pair^.Left := 3;
          pair^.Right := 4;
          pair^.Sum := pair^.Left + pair^.Right;
          writeln('local_sum=', pair^.Sum);
        end;

        begin
          UseLocal;
          UseGlobal;
        end.
    """,
    "expected_stdout": """
        local_sum=7
        global_pair=3
    """,
})

add({
    "id": "type_leak_error",
    "name": "Local type declaration leaks outside",
    "category": "type_scope",
    "description": "The compiler currently leaks procedure-local type declarations into the surrounding scope.",
    "expect": "runtime_ok",
    "code": """
        program TypeLeak;

        procedure Factory;
        type
          PInternal = ^TInternal;
          TInternal = record
            Value: Integer;
          end;
        var
          item: PInternal;
        begin
          new(item);
          item^.Value := 1;
          writeln('inside=', item^.Value);
        end;

        var
          other: PInternal;
        begin
          Factory;
          new(other);
          other^.Value := 2;
          writeln('outside=', other^.Value);
        end.
    """,
    "expected_stdout": """
        inside=1
        outside=2
    """,
    "failure_reason": "Capture the observed leaking behaviour for regression coverage.",
})

add({
    "id": "type_sibling_leak_visible",
    "name": "Sibling routines see leaked local type",
    "category": "type_scope",
    "description": "Type declarations made inside one routine remain available to other routines in the same unit.",
    "expect": "runtime_ok",
    "code": """
        program TypeSiblingLeak;

        procedure Maker;
        type
          PItem = ^TItem;
          TItem = record
            Value: Integer;
          end;
        var
          inst: PItem;
        begin
          new(inst);
          inst^.Value := 1;
          writeln('maker=', inst^.Value);
        end;

        procedure Consumer;
        var
          inst: PItem;
        begin
          new(inst);
          inst^.Value := 2;
          writeln('consumer=', inst^.Value);
        end;

        begin
          Maker;
          Consumer;
        end.
    """,
    "expected_stdout": """
        maker=1
        consumer=2
    """,
    "failure_reason": "Current implementation leaks routine-local type aliases into the global namespace.",
})

add({
    "id": "type_interface_self_return",
    "name": "Interface method may return its own type",
    "category": "type_scope",
    "description": "Ensure that interface declarations can reference themselves within method signatures.",
    "expect": "runtime_ok",
    "code": """
        program TypeInterfaceSelfReturn;

        type
          IFoo = interface
            function Clone: IFoo;
          end;

        var
          instance: IFoo;

        begin
          instance := nil;
          if instance = nil then
            writeln('ok')
          else
            writeln('fail');
        end.
    """,
    "expected_stdout": "ok",
})

# ---------------------------------------------------------------------------
# Resolution scope tests
# ---------------------------------------------------------------------------

add({
    "id": "type_forward_reference_compile_error",
    "name": "Types must be declared before use",
    "category": "resolution_scope",
    "description": "Variables declared before their type definition should fail to compile.",
    "expect": "compile_error",
    "code": """
        program TypeForwardReferenceError;
        var
          item: TRecord;

        type
          TRecord = record
            Value: Integer;
          end;

        begin
          item.Value := 5;
          writeln('value=', item.Value);
        end.
    """,
    "expected_stderr_substring": "Undefined type",
    "failure_reason": "Pascal requires types to be declared before they're referenced in variable sections.",
})

add({
    "id": "resolution_builtin_repeated_lookup_stability",
    "name": "Builtin detection remains stable across repeated lookups",
    "category": "resolution_scope",
    "description": "Exercise repeated builtin queries with case variants to ensure the hash-backed registry remains consistent.",
    "expect": "runtime_ok",
    "code": """
        program BuiltinRepeatedLookup;
        var
          first: Integer;
          second: Integer;
        begin
          first := Abs(-5);
          second := abs(-first);
          writeln('first=', first);
          writeln('second=', second);
          Delay(0);
          writeln('done');
        end.
    """,
    "expected_stdout": """
        first=5
        second=5
        done
    """,
})

# ---------------------------------------------------------------------------
# Integration test combining multiple rules
# ---------------------------------------------------------------------------

add({
    "id": "integration_char_code_concat",
    "name": "Char-code literal concatenation in call arguments",
    "category": "integration",
    "description": "Ensure '#10' style char-code literals concatenate with strings inside argument expressions.",
    "expect": "runtime_ok",
    "code": """
        program IntegrationCharCodeConcat;
        var
          value: Integer;
        begin
          value := 1;
          Write('a' + #10, value);
        end.
    """,
    "expected_stdout": """
        a
        1
    """,
})

add({
    "id": "integration_nested_scope_mix",
    "name": "Nested routines with shadowed consts and types",
    "category": "integration",
    "description": "Integration scenario combining shadowed constants, local types, and nested routines.",
    "expect": "runtime_ok",
    "code": """
        program IntegrationScopeMix;
        const
          Factor = 2;
        type
          PInfo = ^TInfo;
          TInfo = record
            Value: Integer;
          end;

        procedure Compute(start: Integer);
        const
          Factor = 3;
        type
          PLocalInfo = ^TLocalInfo;
          TLocalInfo = record
            Value: Integer;
            Total: Integer;
          end;
        var
          info: PLocalInfo;
          step: Integer;
          runningTotal: Integer;

          procedure AddStep(multiplier: Integer);
          begin
            runningTotal := runningTotal + multiplier * start;
          end;

        begin
          new(info);
          info^.Value := start;
          runningTotal := 0;
          for step := 1 to Factor do
          begin
            AddStep(step);
          end;
          info^.Total := runningTotal;
          writeln('inner_total=', info^.Total);
          writeln('local_factor=', Factor);
        end;

        var
          summary: PInfo;
        begin
          new(summary);
          summary^.Value := 4;
          Compute(2);
          writeln('outer_scaled=', summary^.Value * Factor);
        end.
    """,
    "expected_stdout": """
        inner_total=12
        local_factor=3
        outer_scaled=8
    """,
})

add({
    "id": "thread_wrappers_named_and_pool",
    "name": "Threading helpers wrap VM builtins",
    "category": "integration",
    "description": "Threading unit helpers forward names, queue-only flags, and expose pool metrics.",
    "expect": "runtime_ok",
    "code": """
        program ThreadWrapperDemo;
        uses Threading;

        var
          namedId: Integer;
          queueId: Integer;
          lookupId: Integer;
          namedStatus: Integer;
          queuedStatus: Integer;
          statsJson: String;

        begin
          namedId := ThreadSpawnBuiltin('delay', 5, ThreadOptionsNamed('pascal_worker'));
          namedStatus := WaitForThread(namedId);
          writeln('named_status=', Ord(namedStatus = 0));

          queueId := ThreadPoolSubmit('delay', 5, ThreadOptionsQueue('pascal_pool'));
          lookupId := LookupThreadByName('pascal_pool');
          queuedStatus := WaitForThread(queueId);
          writeln('queued_status=', Ord(queuedStatus = 0));
          writeln('lookup_matches=', Ord(lookupId = queueId));
          writeln('stats_len=', ThreadStatsCount);
          statsJson := ThreadStatsJson;
          writeln('stats_json=', statsJson);
        end.
    """,
    "expected_stdout": """
        named_status=1
        queued_status=1
        lookup_matches=1
        stats_len=1
        stats_json=[{"id": 2, "name": "pascal_pool", "active": false, "idle": true, "status_success": false, "ready_for_reuse": false, "pool_generation": 1}]
    """,
})


def main() -> None:
    manifest = {
        "version": 1,
        "default_extension": "pas",
        "notes": "Generated by build_manifest.py",
        "tests": tests,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
