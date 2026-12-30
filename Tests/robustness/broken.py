"""Programs that are wrong: one clear message, exit status 1, and soon.

First circles of every kind, then what goes wrong in another file, then names that do not exist, and
last what a fuzzer found: each file of inputs/ once crashed a compiler, made it read outside its
memory, or kept it busy for ever.
"""
import os

from cases import Case, ENDS

INPUTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "inputs")
TOOLS = {".pas": "pascal", ".cl": "clike", ".rea": "rea", ".aether": "aether", ".sh": "exsh"}


def wrong(name, tool, text, message, **more):
    more.setdefault("lines", 8)
    return Case("broken/%s/%s" % (tool, name), tool, text, 1, "", once=message, **more)


CLASS = "class A { int x; void f() { } }\nA p = new A();\n"

CASES = [
    # Circles. The compilers went round them for ever, or until the stack was full.
    wrong("two classes that extend each other", "rea",
          "class A extends B { int x; }\nclass B extends A { int y; }\nA a = new A();\nwriteln(a.zz);\n",
          "class 'B' extends itself, by way of 'A'"),
    wrong("a class that extends itself", "rea", "class A extends A { int x; }\nA a = new A();\nwriteln(1);\n", "class 'A' extends itself."),
    wrong("three classes in a circle", "rea",
          "class A extends C { int x; }\nclass B extends A { int y; }\nclass C extends B { void f() { } }\nC a = new C();\na.g();\nwriteln(a.zz);\n",
          "extends itself, by way of"),
    wrong("a class beside a circle", "rea",
          "class A extends B { int x; }\nclass B extends A { int y; }\nclass C extends A { int z; }\nC c = new C();\nc.z = 1;\nwriteln(c.nosuch);\n",
          "class 'B' extends itself, by way of 'A'"),
    wrong("two type aliases that stand for each other", "rea", "type alias A = B;\ntype alias B = A;\nA x;\nwriteln(1);\n",
          "L2: type alias 'B' stands for itself."),
    wrong("a type alias that is an array of itself", "rea", "type alias A = B[3];\ntype alias B = A[3];\nA x;\nwriteln(1);\n",
          "L1: a type alias can't stand for an array"),
    wrong("a type alias that stands for itself", "rea", "type alias A = A;\nA x;\nwriteln(1);\n", "L1: type alias 'A' stands for itself."),
    wrong("a module that imports itself", "rea", '#import "self.rea";\nwriteln(f());\n', "Cyclic module dependency",
          files={"self.rea": '#import "self.rea";\nmodule Self { export int f() { return 3; } }\n'}),
    wrong("two modules that import each other", "rea", '#import "ma.rea";\nwriteln(fa());\n', "Cyclic module dependency",
          files={"ma.rea": '#import "mb.rea";\nmodule Ma { export int fa() { return 1; } }\n',
                 "mb.rea": '#import "ma.rea";\nmodule Mb { export int fb() { return 2; } }\n'}),
    wrong("a module that uses itself", "aether", 'use "self.aether";\nfn main() -> Void { fx { println(f()); } }\n', "[IMP-001]",
          files={"self.aether": 'use "self.aether";\nmod Self { export fn f() -> Int { ret 3; } }\n'}),
    wrong("two modules that use each other", "aether", 'use "ma.aether";\nfn main() -> Void { fx { println(fa()); } }\n', "[IMP-001]",
          files={"ma.aether": 'use "mb.aether";\nmod Ma { export fn fa() -> Int { ret 1; } }\n',
                 "mb.aether": 'use "ma.aether";\nmod Mb { export fn fb() -> Int { ret 2; } }\n'}),
    wrong("a record that holds itself", "pascal", "program p;\ntype r = record a: array[1..2] of r; end;\nvar x: r;\nbegin writeln('hi'); end.\n",
          "too large"),

    # What is wrong in another file.
    wrong("an error in a unit", "pascal", "program p; uses ue; begin fe; writeln(1); end.\n", "ue.pas:5: ",
          files={"ue.pas": "unit ue;\ninterface\nprocedure fe;\nimplementation\nprocedure fe; begin nosuch(1); writeln(2); end;\nend.\n"}),
    wrong("a syntax error in a unit", "pascal", "program p; uses ue; begin fe; writeln(1); end.\n", "Expected token RPAREN, got END",
          files={"ue.pas": "unit ue;\ninterface\nprocedure fe;\nimplementation\nprocedure fe; begin writeln(2 end;\nend.\n"}),
    wrong("an include file that is missing", "pascal", "program p;\n{$I nosuch.inc}\nbegin writeln(1); end.\n",
          "cannot include 'nosuch.inc': the file cannot be opened."),
    wrong("a folder as an include file", "pascal", "program p;\n{$I sub/}\nbegin writeln(1); end.\n", "cannot include 'sub/'", files={"sub/": ""}),
    wrong("an include file that includes itself", "pascal", "program p;\n{$I loop.inc}\nbegin writeln(1); end.\n",
          "nested more than 16 deep", files={"loop.inc": "const k = 1;\n{$I loop.inc}\n"}, lines=30),
    Case("broken/pascal/an include file in a branch that is off", "pascal",
         "program p;\n{$ifdef NOPE}\n{$I nosuch.inc}\n{$endif}\nbegin writeln(1); end.\n", 0, "1\n"),

    wrong("an $IFDEF without its $ENDIF", "pascal", "program p;\nbegin\n{$IFDEF X}\n  writeln(1);\nend.\n",
          "Parser error at line 3: this {$IFDEF} has no {$ENDIF}."),
    wrong("an $ENDIF without its $IFDEF", "pascal", "program p;\nbegin\n  writeln(1);\n{$ENDIF}\nend.\n",
          "Parser error at line 4: this {$ELSE} or {$ENDIF} belongs to no {$IFDEF}."),
    wrong("a second $ELSE", "pascal",
          "program p;\nbegin\n{$IFDEF X}\n  writeln(1);\n{$ELSE}\n  writeln(2);\n{$ELSE}\n  writeln(3);\n{$ENDIF}\nend.\n",
          "Parser error at line 7: this is a second {$ELSE}."),
    wrong("an $ELSEIF after the $ELSE", "pascal",
          "program p;\nbegin\n{$IF 1 = 2}\n  writeln(1);\n{$ELSE}\n  writeln(2);\n{$ELSEIF 1 = 1}\n  writeln(3);\n{$ENDIF}\nend.\n",
          "Parser error at line 7: this {$ELSEIF} comes after the {$ELSE}."),
    wrong("an $IFDEF without a name", "pascal", "program p;\nbegin\n{$IFDEF}\n  writeln(1);\n{$ENDIF}\nend.\n",
          "Parser error at line 3: this {$IFDEF} needs a name to look for."),
    Case("broken/pascal/an $IFDEF without a name in a branch that is off", "pascal",
         "program p;\nbegin\n{$IFDEF NOPE}\n{$IFDEF}\n  writeln(1);\n{$ENDIF}\n{$ENDIF}\n  writeln(2);\nend.\n", 0, "2\n"),
    wrong("an #ifdef without its #endif", "clike", 'int main() {\n  printf("1");\n  return 0;\n}\n#ifdef X\n',
          "Preprocessor error at line 5: this #ifdef has no #endif"),
    wrong("an #endif without its #ifdef", "clike", 'int main() {\n  printf("1");\n#endif\n  return 0;\n}\n',
          "Preprocessor error at line 3: no #if or #ifdef for this #endif"),
    wrong("a second #else", "clike",
          'int main() {\n#ifdef X\n  printf("1");\n#else\n  printf("2");\n#else\n  printf("3");\n#endif\n  return 0;\n}\n',
          "Preprocessor error at line 6: a second #else, or a branch after it: #else"),
    wrong("an #ifdef without a name", "clike", 'int main() {\n#ifdef\n  printf("1");\n#endif\n  return 0;\n}\n',
          "Preprocessor error at line 2: #ifdef needs a name to look for"),
    Case("broken/pascal/a folder with the name of an include file", "pascal", "program p;\n{$I x}\nbegin writeln(k); end.\n", 0, "5\n",
         files={"x/": "", "x.inc": "const k = 5;\n"}),

    # Names that do not exist: the first of a chain is told, once.
    wrong("a chain of unknown fields", "rea", CLASS + "p.a.b.c.d.e.f = 1;\nwriteln(1);\n", "Unknown field 'a' on class 'A'."),
    wrong("an unknown field of a class with methods", "rea", CLASS + "p.nosuch = 1;\nwriteln(p.x);\n", "Unknown field 'nosuch' on class 'A'."),
    wrong("a chain of unknown fields", "aether", "type P { x: Int; }\nfn main() -> Void { let p: P = P { x: 1 }; fx { println(p.a.b.c.d); } }\n",
          "Unknown field 'a' on type 'P'"),
    wrong("a chain of unknown fields", "pascal", "program t;\nvar x: record a: integer; end;\nbegin x.b.c.d.e := 1; end.\n", "Unknown field 'b'"),
    # It came once for each level.
    wrong("work inside par inside par", "aether",
          "fn main() -> Void {\n    let x: Int = 1;\n    par { par { par { par { x = 2; } } } }\n    fx { println(x); }\n}\n",
          "only direct call statements are allowed inside par blocks"),
]

# What is wrong is told somehow; that it ends soon, by itself and without a flood is what counts here.
for file in sorted(os.listdir(INPUTS)) if os.path.isdir(INPUTS) else []:
    with open(os.path.join(INPUTS, file), "rb") as handle:
        CASES.append(Case("broken/inputs/" + file, TOOLS[os.path.splitext(file)[1]], handle.read(), ENDS, limit=10))
