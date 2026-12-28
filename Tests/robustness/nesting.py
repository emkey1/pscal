"""Everything that nests, 100 levels deep and 100,000.

At 100 levels a program does what it says. At 100,000 it does too, or its compiler says that this is
nested too deeply; it never runs out of stack. Each shape is a function from the number of levels to
the program, and what the program prints at 100 levels, or None for one that is wrong at any depth.
"""
from cases import Case, ENDS

MANY = 100000


def pascal(body, variables="x: integer;"):
    return "program t;\nvar %s\nbegin\n%s\nend.\n" % (variables, body)


def clike(body, before=""):
    return before + "int main() {\n%s\nreturn 0; }\n" % body


def aether(body, before=""):
    return before + "fn main() -> Void {\n    let x: Int = 1;\n%s\n    fx { println(x); }\n}\n" % body


def numbered(text, count):
    return "".join(text.replace("#", str(i)) for i in range(count))


SHAPES = {
    "pascal": {
        "parentheses": (lambda n: pascal("x := " + "(" * n + "1" + ")" * n + "; writeln(x)"), "1"),
        "sum": (lambda n: pascal("x := 1" + "+1" * n + "; writeln(x)"), "101"),
        "sum of variables": (lambda n: pascal("x := 1; x := x" + "+x" * n + "; writeln(x)"), "101"),
        "and": (lambda n: pascal("b := true" + " and b" * n + "; writeln(b)", "b: boolean;"), "FALSE"),
        "minus": (lambda n: pascal("x := " + "-" * n + "1; writeln(x)"), "1"),
        "not": (lambda n: pascal("b := " + "not " * n + "true; writeln(b)", "b: boolean;"), "TRUE"),
        "call": (lambda n: pascal("x := " + "abs(" * n + "1" + ")" * n + "; writeln(x)"), "1"),
        "index": (lambda n: pascal("x := a" + "[a" * n + "[0]" + "]" * n + "; writeln(x)",
                                   "x: integer; a: array[0..1] of integer;"), "0"),
        "begin": (lambda n: pascal("begin " * n + "x := 1;" + " end;" * n + " writeln(x)"), "1"),
        "if": (lambda n: pascal("if true then " * n + "x := 1; writeln(x)"), "1"),
        "else": (lambda n: pascal("if false then x := 2 else " * n + "x := 1; writeln(x)"), "1"),
        "while": (lambda n: pascal("while x < 1 do " * n + "x := 1; writeln(x)"), "1"),
        "for": (lambda n: pascal("for x := 1 to 1 do " * n + "y := 1; writeln(y)", "x,y: integer;"), "1"),
        "try": (lambda n: pascal("try " * n + "x := 1;" + " finally end;" * n + " writeln(x)"), "1"),
        "case": (lambda n: pascal("case x of 0: " * n + "x := 1;" + " end;" * n + " writeln(x)"), "1"),
        "procedures": (lambda n: "program t;\n" + numbered("procedure p#;\n", n) + "begin end;\n" * n +
                       "begin writeln(1) end.\n", "1"),
        "array type": (lambda n: pascal("writeln(1)", "x: " + "array[0..0] of " * n + "integer;"), "1"),
        # A sum goes deeper once it is worked out than when it is read: that finds the end of the stack first.
        "array type with sums": (lambda n: pascal("writeln(1)", "x: " + ("array[0..0" + "+0" * 40 + "] of ") * n + "integer;"), "1"),
        "record type": (lambda n: pascal("writeln(1)", "x: " + "record a: " * n + "integer" + " end" * n + ";"), "1"),
        "string sum": (lambda n: pascal("s := 'a'" + "+'b'" * n + "; writeln(length(s))", "s: ansistring;"), "101"),
        "array constant": (lambda n: "program t;\nconst c: array[0..0] of integer = " + "(" * n + "1" + ")" * n +
                           ";\nbegin writeln(1) end.\n", "1"),
        "constant": (lambda n: "program t;\nconst c = " + "(" * n + "1" + ")" * n + ";\nbegin writeln(c) end.\n", "1"),
        "constant sum": (lambda n: "program t;\nconst c = 1" + "+1" * n + ";\nbegin writeln(c) end.\n", "101"),
        "ifdef": (lambda n: "program t;\n" + "{$ifdef x}\n" * n + "{$endif}\n" * n + "begin writeln(1) end.\n", "1"),
        "if directive": (lambda n: "program t;\n{$if " + "(" * n + "1" + ")" * n + "=1}\n{$endif}\nbegin writeln(1) end.\n", "1"),
        "comment": (lambda n: "program t;\n" + "{" * n + "}" * n + "\nbegin writeln(1) end.\n", "1"),
        "pointer type": (lambda n: pascal("writeln(1)", "x: " + "^" * n + "integer;"), None),
        "field": (lambda n: pascal("x" + ".a" * n + " := 1; writeln(1)", "x: record a: integer; end;"), None),
        "pointer": (lambda n: pascal("x" + "^" * n + " := 1; writeln(1)", "x: ^integer;"), None),
        "set": (lambda n: pascal("b := 1 in " + "[" * n + "1" + "]" * n + "; writeln(b)", "b: boolean;"), None),
    },
    "clike": {
        "parentheses": (lambda n: clike("int x = " + "(" * n + "1" + ")" * n + '; printf("%d\\n", x);'), "1"),
        "sum": (lambda n: clike("int x = 1" + "+1" * n + '; printf("%d\\n", x);'), "101"),
        "sum of variables": (lambda n: clike("int x = 1; x = x" + "+x" * n + '; printf("%d\\n", x);'), "101"),
        "and": (lambda n: clike("int x = 1; x = x" + " && x" * n + '; printf("%d\\n", x);'), "1"),
        "minus": (lambda n: clike("int x = " + "- " * n + '1; printf("%d\\n", x);'), "1"),
        "not": (lambda n: clike("int x = " + "!" * n + '1; printf("%d\\n", x);'), "1"),
        "cast": (lambda n: clike("int x = " + "(int)" * n + '1; printf("%d\\n", x);'), "1"),
        "condition": (lambda n: clike("int x = " + "1 ? 1 : " * n + '2; printf("%d\\n", x);'), "1"),
        "assignment": (lambda n: clike("int x; x = " + "x = " * n + '2; printf("%d\\n", x);'), "2"),
        "call": (lambda n: clike("int x = f(" + "f(" * n + "1" + ")" * n + '); printf("%d\\n", x);',
                                 "int f(int a) { return a; }\n"), "1"),
        "index": (lambda n: clike("int a[2]; a[0] = 0; int x = a" + "[a" * n + "[0]" + "]" * n + '; printf("%d\\n", x);'), "0"),
        "block": (lambda n: clike("{" * n + "}" * n + ' printf("1\\n");'), "1"),
        "if": (lambda n: clike("int x = 1; " + "if (x) " * n + 'x = 2; printf("%d\\n", x);'), "2"),
        "else": (lambda n: clike("int x = 1; " + "if (x > 5) x = 3; else " * n + 'x = 2; printf("%d\\n", x);'), "2"),
        "for": (lambda n: clike("int i; " + "for (i = 0; i < 1; i++) " * n + '; printf("%d\\n", 1);'), "1"),
        "switch": (lambda n: clike("int x = 1; " + "switch (x) { case 1: " * n + "x = 2;" + " }" * n + ' printf("%d\\n", 1);'), "1"),
        "struct": (lambda n: numbered("struct s# { ", n) + "int x; " + numbered("} f#; ", n - 1) + "};\n" +
                   clike('printf("1\\n");'), "1"),
        "pointer": (lambda n: clike("int x = 1; int *p = &x; x = " + "*" * n + 'p; printf("%d\\n", x);'), None),
        "pointer type": (lambda n: clike("int " + "*" * n + 'p; printf("1\\n");'), None),
        "ifdef": (lambda n: "#ifdef x\n" * n + "#endif\n" * n + clike('printf("1\\n");'), None),
    },
    "rea": {
        "parentheses": (lambda n: "int x = " + "(" * n + "1" + ")" * n + "; writeln(x);\n", "1"),
        "sum": (lambda n: "int x = 1" + "+1" * n + "; writeln(x);\n", "101"),
        "sum of variables": (lambda n: "int x = 1; x = x" + "+x" * n + "; writeln(x);\n", "101"),
        "minus": (lambda n: "int x = " + "- " * n + "1; writeln(x);\n", "1"),
        "not": (lambda n: "bool x = " + "!" * n + "true; writeln(x);\n", "true"),
        "condition": (lambda n: "int x = " + "true ? 1 : " * n + "2; writeln(x);\n", "1"),
        "assignment": (lambda n: "int x = 0; x = " + "x = " * n + "2; writeln(x);\n", "2"),
        "call": (lambda n: "int f(int a) { return a; }\nint x = " + "f(" * n + "1" + ")" * n + "; writeln(x);\n", "1"),
        "method": (lambda n: "class A { int x; A me() { return myself; } }\nA p = new A();\np" + ".me()" * n +
                   "; writeln(1);\n", "1"),
        "block": (lambda n: "{" * n + "}" * n + " writeln(1);\n", "1"),
        "if": (lambda n: "int x = 1; " + "if (x > 0) " * n + "x = 2; writeln(x);\n", "2"),
        "else": (lambda n: "int x = 1; " + "if (x > 5) x = 3; else " * n + "x = 2; writeln(x);\n", "2"),
        "for": (lambda n: "int i; " + "for (i = 0; i < 1; i++) " * n + "{ } writeln(1);\n", "1"),
        "switch": (lambda n: "int x = 1; " + "switch (x) { case 1: " * n + "x = 2;" + " }" * n + " writeln(1);\n", "1"),
        "try": (lambda n: "int x = 1; " + "try { " * n + "x = 2;" + " } catch (int e) { }" * n + " writeln(1);\n", "1"),
        "functions": (lambda n: numbered("void f#() { ", n) + "}" * n + " writeln(1);\n", "1"),
        "string sum": (lambda n: 'str s = "a"' + '+"b"' * n + "; writeln(length(s));\n", "101"),
        "field": (lambda n: "class A { int x; A a; }\nA p = new A();\np" + ".a" * n + ".x = 1; writeln(1);\n", None),
        "unknown field": (lambda n: "class A { int x; }\nA p = new A();\np" + ".a" * n + " = 1; writeln(1);\n", None),
        "array type": (lambda n: "int" + "[1]" * n + " a; writeln(1);\n", None),
        "array": (lambda n: "int[] a = " + "[" * n + "1" + "]" * n + "; writeln(1);\n", None),
        "arrays in blocks": (lambda n: ("{ int a[1" + "+0" * 40 + "]; ") * n + "}" * n + " writeln(1);\n", "1"),
        "type arguments": (lambda n: "class A<T> { int x; }\n" + "A<" * n + "int" + ">" * n + " a; writeln(1);\n", None),
    },
    "aether": {
        "parentheses": (lambda n: aether("    x = " + "(" * n + "1" + ")" * n + ";"), "1"),
        "sum": (lambda n: aether("    x = 1" + " + 1" * n + ";"), "101"),
        "sum of variables": (lambda n: aether("    x = x" + " + x" * n + ";"), "101"),
        "and": (lambda n: aether("    let b: Bool = x == 1" + " && x == 1" * n + ";"), "1"),
        "minus": (lambda n: aether("    x = " + "- " * n + "1;"), "1"),
        "not": (lambda n: aether("    let b: Bool = " + "!" * n + "true;"), "1"),
        "call": (lambda n: aether("    x = " + "f(" * n + "1" + ")" * n + ";", "fn f(a: Int) -> Int {\n    ret a;\n}\n"), "1"),
        "method": (lambda n: aether('    let s: Text = "a"' + ".trim()" * n + ";"), "1"),
        "index": (lambda n: aether("    let a: Int[] = [0];\n    x = a" + "[a" * n + "[0]" + "]" * n + ";"), "0"),
        "if": (lambda n: aether("    " + "if x == 1 { " * n + "x = 2;" + " }" * n), "2"),
        "if, a line each": (lambda n: aether("    if x == 1 {\n" * n + "x = 2;\n" + "}\n" * n), "2"),
        "else if": (lambda n: aether("    if x == 5 { x = 6; }" + " else if x == 7 { x = 8; }" * n), "1"),
        "if expression": (lambda n: aether("    x = " + "if x == 1 { " * n + "1" + " } else { 2 }" * n + ";"), "1"),
        "loop": (lambda n: aether("    " + "loop x < 0 { " * n + "x = 2;" + " }" * n), "1"),
        "block": (lambda n: aether("    " + "{ " * n + "x = 2;" + " }" * n), "2"),
        "fx": (lambda n: aether("    " + "fx { " * n + "println(1);" + " }" * n), "1\n1"),
        "list": (lambda n: aether("    let a: Int" + "[]" * n + " = " + "[" * n + "1" + "]" * n + ";"), "1"),
        "length of a list": (lambda n: aether("    x = length(" + "[" * n + "1" + "]" * n + ");"), "1"),
        "list type": (lambda n: aether("    let a: Int" + "[]" * n + " = [];"), "1"),
        "map type": (lambda n: aether("    let a: " + "Map[Text, " * n + "Int" + "]" * n + " = {};"), "1"),
        "string sum": (lambda n: aether('    let s: Text = "a"' + ' + "b"' * n + ";"), "1"),
        "loop over a range": (lambda n: aether("    " + "loop i in 0..1 { " * n + "x = 2;" + " }" * n), None),
        "loop over a range, a line each": (lambda n: aether("    loop i in 0..1 {\n" * n + "x = 2;\n" + "}\n" * n), None),
        "par": (lambda n: aether("    " + "par { " * n + "x = 2;" + " }" * n), None),
        "field": (lambda n: aether("    let a: P = P { v: 1 };\n    x = a" + ".v" * n + ";", "type P {\n    v: Int;\n}\n"), None),
        "unknown field": (lambda n: aether("    x = q" + ".v" * n + ";"), None),
        "record": (lambda n: aether("    let a: P = " + "P { v: " * n + "1" + " }" * n + ";", "type P {\n    v: Int;\n}\n"), None),
        "interpolation": (lambda n: aether("    let s: Text = " + '"{' * n + "x" + '}"' * n + ";"), None),
        "tuple": (lambda n: aether("    let a: Int = " + "(1, " * n + "1" + ")" * n + ";"), None),
        "only (": (lambda n: "(" * n, None),
        "only {": (lambda n: "{" * n, None),
        "if ( to the end": (lambda n: "fn main() -> Void { " + "if (" * n, None),
    },
    "exsh": {
        "arithmetic": (lambda n: "echo $((" + "(" * n + "1" + ")" * n + "))\n", "1"),
        "arithmetic sum": (lambda n: "echo $((1" + "+1" * n + "))\n", "101"),
        "arithmetic minus": (lambda n: "echo $((" + "- " * n + "1))\n", "1"),
        "arithmetic condition": (lambda n: "echo $((" + "1?1:" * n + "2))\n", "1"),
        "arithmetic assignment": (lambda n: "echo $((" + "a=" * n + "2))\n", "2"),
        "arithmetic index": (lambda n: "echo $((" + "a[" * n + "0" + "]" * n + "))\n", "0"),
        "arithmetic expansion": (lambda n: "echo " + "$(( " * n + "1" + " ))" * n + "\n", "1"),
        "group": (lambda n: "{ " * n + "echo 1; " + "}; " * n + "\n", "1"),
        "subshell": (lambda n: "( " * n + "echo 1 " + ") " * n + "\n", "1"),
        "command substitution": (lambda n: "echo " + "$(echo " * n + "1" + ")" * n + "\n", "1"),
        "quoted command substitution": (lambda n: "echo `echo " + '"$(echo ' * n + "1" + ')"' * n + "`\n", "1"),
        "command substitution with case": (lambda n: "echo " + "$(case 1 in 1) echo " * n + "1" + ";; esac)" * n + "\n", "1"),
        "process substitution": (lambda n: "cat " + "<(cat " * n + "/dev/null" + ")" * n + "; echo 1\n", "1"),
        "array": (lambda n: "a=(" + "$(echo " * n + "1" + ")" * n + "); echo ${a[0]}\n", "1"),
        "if": (lambda n: "if true; then " * n + "echo 1; " + "fi; " * n + "\n", "1"),
        "elif": (lambda n: "if false; then echo 2; " + "elif false; then echo 3; " * n + "else echo 1; fi\n", "1"),
        "while": (lambda n: "while :; do " * n + "break %d; " % (n + 1) + "done; " * n + "echo 1\n", "1"),
        "case": (lambda n: "case 1 in 1) " * n + "echo 1;; " + "esac;; " * (n - 1) + "esac\n", "1"),
        "functions": (lambda n: "f() { " * n + "echo 1; " + "}; " * n + "f; echo 1\n", "1"),
        "parameter": (lambda n: "echo " + "${x:-" * n + "1" + "}" * n + "\n", "1"),
        "quoted parameter": (lambda n: "echo " + '"${x:-' * n + "1" + '}"' * n + "\n", "1"),
        "assignment": (lambda n: "x=" + "${x:-" * n + "1" + "}" * n + "; echo $x\n", "1"),
        "indirect index": (lambda n: "a[0]=0; echo ${a" + "[a" * n + "[0]" + "]" * n + "}\n", "0"),
        "and": (lambda n: "true" + " && true" * n + "; echo 1\n", "1"),
        "pipe": (lambda n: "echo 1" + " | cat" * min(n, 300) + "\n", "1"),
        "!": (lambda n: "! " * n + "true; echo 1\n", "1"),
        "[ !": (lambda n: "[ " + "! " * n + "1 ]; echo 1\n", "1"),
        "[ (": (lambda n: "[ " + "\\( " * n + "1" + " \\)" * n + " ]; echo 1\n", "1"),
        "[[ (": (lambda n: "[[ " + "( " * n + "1" + " )" * n + " ]]; echo 1\n", "1"),
        "[[ !": (lambda n: "[[ " + "! " * n + "1 ]]; echo 1\n", "1"),
        "[[ &&": (lambda n: "[[ 1" + " && 1" * n + " ]]; echo 1\n", "1"),
        "pattern": (lambda n: "x=a; case $x in " + "@(" * n + "a" + ")" * n + ") echo 1;; *) echo 2;; esac\n", "1"),
        "repeated pattern": (lambda n: "x=a; case $x in " + "+(" * n + "a" + ")" * n + ") echo 1;; *) echo 2;; esac\n", "1"),
        "braces": (lambda n: "echo " + "{a," * n + "b" + "}" * n + " > /dev/null; echo 1\n", "1"),
        # Every level reads all that is inside it once more, here as in bash.
        "eval": (lambda n: "eval " * min(n, 2000) + "echo 1\n", "1"),
        "here-document": (lambda n: numbered("cat <<E#\n$(\n", min(n, 150)) +
                          "".join(")\nE%d\n" % i for i in reversed(range(min(n, 150)))) + "echo 1\n", None),
        "{ to the end": (lambda n: "{ " * n + "\n", None),
        "( to the end": (lambda n: "(" * n + "\n", None),
        "$( to the end": (lambda n: "echo " + "$(" * n + "\n", None),
        "$(( to the end": (lambda n: "echo " + "$((" * n + "\n", None),
        "${ to the end": (lambda n: "echo " + "${x:-" * n + "\n", None),
        "if to the end": (lambda n: "if " * n + "\n", None),
    },
}

# What each compiler and the shell call it.
REFUSALS = ("nested too deeply", "nesting level exceeded", "recursion level exceeded", "more than 255 deep",
            "too many #ifdefs", "too many different words")


class Deep(Case):
    """A shape at MANY levels: it ends, and if with an error, then with one message, not a flood."""

    def __init__(self, name, tool, shape, right, stack):
        super().__init__(name, tool, lambda: shape(MANY), status=ENDS, stack=stack, limit=60, lines=15)
        self.right = right

    def also(self, status, printed):
        if status == 0:
            return []
        if not printed.strip():
            return ["an error without a message"]
        if self.right and not any(refusal in printed for refusal in REFUSALS):
            return ["an error, but not that this is nested too deeply"]
        return []


def cases():
    for tool, shapes in SHAPES.items():
        for name, (shape, prints) in shapes.items():
            label = "%s/%s" % (tool, name)
            if prints is None:
                yield Case("nesting/100/" + label, tool, shape(100), status=ENDS)
            else:
                yield Case("nesting/100/" + label, tool, shape(100), out=prints + "\n", never="nested too deeply")
            for stack in (8192, 1024):
                yield Deep("nesting/%d/%d KB/%s" % (MANY, stack, label), tool, shape, prints is not None, stack)


CASES = list(cases())
