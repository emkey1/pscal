"""Programs that are right, and long or deep where programs seldom are. They used to crash a compiler, to
hang it, or to do something else than they say. Then arrays that no memory holds, which are refused at once.
"""
from cases import Case


def chain(count, first, item, joint=""):
    """`first`, then `item` for 1 to count - 1, with # for its number and @ for the one before."""
    return joint.join([first] + [item.replace("#", str(i)).replace("@", str(i - 1)) for i in range(1, count)])


def works(name, tool, text, out, **more):
    return Case("limits/%s/%s" % (tool, name), tool, text, 0, out, **more)


def refused(name, tool, text, message, **more):
    more.setdefault("lines", 8)
    return Case("limits/%s/%s" % (tool, name), tool, text, 1, "", once=message, **more)


def units(count):
    files = {"u%d.pas" % i: "unit u%d;\ninterface\n%sfunction f%d: Integer;\nimplementation\nfunction f%d: Integer; begin f%d := %s; end;\nend.\n"
             % (i, "uses u%d;\n" % (i + 1) if i + 1 < count else "", i, i, i, "f%d + 1" % (i + 1) if i + 1 < count else "1")
             for i in range(count)}
    return {"text": "program t;\nuses u0;\nbegin writeln(f0); end.\n", "files": files}


def modules(count):
    rea = {"m%d.rea" % i: ('#import "m%d.rea";\n' % (i + 1) if i + 1 < count else "") +
           "module M%d { export int f%d() { return %d; } }\n" % (i, i, i) for i in range(count)}
    aether = {"m%d.aether" % i: ('use "m%d.aether";\n' % (i + 1) if i + 1 < count else "") +
              "mod M%d { export fn f%d() -> Int { ret %d; } }\n" % (i, i, i) for i in range(count)}
    return rea, aether


def ancestors(count):
    return chain(count + 1, "class C0 { int x; int get() { return myself.x; } }\n", "class C# extends C@ { }\n") + (
        "C%d v = new C%d();\nv.x = 3;\nwriteln(v.get());\n" % (count, count))


REA_MODULES, AETHER_MODULES = modules(100)
DEEP = 70  # calls inside one another, more than the 64 that had room
CUBE = "array[1..2] of " * 50

CASES = [
    # Many names. CLike crashed above 256 globals or 128 constants.
    works("3,000 variables and constants", "pascal", "program t;\n" + chain(3000, "const c0 = 1;\n", "c# = c@ + 1;\n") +
          chain(3000, "var v0: Integer;\n", "v#: Integer;\n") + "begin v0 := c2999; v2999 := v0 + 1; writeln(v2999); end.\n", "3001\n"),
    works("3,000 variables and constants", "clike", chain(3000, "const int c0 = 1;\n", "const int c# = c@ + 1;\n") +
          chain(3000, "int v0;\n", "int v#;\n") + 'int main() { v0 = c2999; v2999 = v0 + 1; printf("%d\\n", v2999); return 0; }\n', "3001\n"),
    works("3,000 variables and constants", "rea", chain(3000, "const int c0 = 1;\n", "const int c# = c@ + 1;\n") +
          chain(3000, "int v0 = 0;\n", "int v# = 0;\n") + "v0 = c2999; v2999 = v0 + 1; writeln(v2999);\n", "3001\n"),
    works("1,000 constants", "aether", chain(1000, "const C0: Int = 1;\n", "const C#: Int = C@ + 1;\n") +
          "fn main() -> Void { fx { println(C999); } }\n", "1000\n"),
    works("2,000 routines", "pascal", "program t;\nfunction f0(x: Integer): Integer; begin f0 := x; end;\n" +
          chain(2000, "", "function f#(x: Integer): Integer; begin f# := f@(x) + 1; end;\n") + "begin writeln(f1999(1)); end.\n", "2000\n"),
    works("a routine of 20,000 lines", "pascal", "program t;\nvar n: Integer;\nprocedure p;\nbegin\n" + "  n := n + 1;\n" * 20000 +
          "end;\nbegin p; writeln(n); end.\n", "20000\n", limit=60),  # takes seconds: names are searched in every statement before
    works("a routine of 20,000 lines", "clike", "int n;\nvoid p() {\n" + "  n = n + 1;\n" * 20000 + '}\nint main() { p(); printf("%d\\n", n); return 0; }\n',
          "20000\n"),

    # A call deep in one argument came before the others.
    works("the order of what is written", "pascal", "program t;\nfunction f(x: Integer): Integer; begin f := x; end;\nbegin writeln(1, ' ', " +
          "f(" * DEEP + "2" + ")" * DEEP + ", ' ', 3); end.\n", "1 2 3\n"),
    works("the order of what is written", "rea", "int f(int x) { return x; }\nwriteln(1, \" \", " + "f(" * DEEP + "2" + ")" * DEEP + ', " ", 3);\n', "1 2 3\n"),
    works("the order of what is written", "aether", "fn f(x: Int) -> Int { ret x; }\nfn main() -> Void { fx { println(1, \" \", " + "f(" * DEEP + "2" +
          ")" * DEEP + ', " ", 3); } }\n', "1 2 3\n"),
    works("the order of what is written", "clike", "int f(int x) { return x; }\nint main() { printf(\"%d %d %d\\n\", 1, " + "f(" * DEEP + "2" + ")" * DEEP +
          ", 3); return 0; }\n", "1 2 3\n"),

    # Chains of names.
    works("a class with 256 ancestors", "rea", ancestors(256), "3\n"),
    refused("a class with 300 ancestors", "rea", ancestors(300), "has more than 256 classes above it."),
    refused("a class with 257 ancestors", "rea", ancestors(257), "has more than 256 classes above it."),
    works("a field 400 links away", "rea", "class N { int x; N next; }\nN p = new N();\np.next = p;\np" + ".next" * 400 + ".x = 5;\nwriteln(p" +
          ".next" * 400 + ".x);\n", "5\n"),
    works("300 calls in a chain", "rea", "class C { int n; C add(int by) { myself.n = myself.n + by; return myself; } }\nC c = new C();\nc" +
          ".add(1)" * 300 + ";\nwriteln(c.n);\n", "300\n"),
    works("a field of what a function returns", "rea",
          "class A { int x; int me() { return myself.x; } }\nA mk() { A a = new A(); a.x = 7; return a; }\nwriteln(mk().x);\nwriteln(mk().me());\n", "7\n7\n"),
    works("a field with the name of a variable", "rea", "int x = 1;\nclass A { int x; int y; }\nA p = new A();\nint y = 2;\np.x = 5;\np.y = 6;\n"
          'writeln(p.x, " ", p.y, " ", x, " ", y);\n', "5 6 1 2\n"),
    works("100 levels of records", "pascal", "program t;\ntype r0 = record x: Integer; end;\n" + chain(100, "", "r# = record a: r@; end;\n") +
          "var v: r99;\nbegin v" + ".a" * 99 + ".x := 5; writeln(v" + ".a" * 99 + ".x); end.\n", "5\n"),
    works("100 levels of records", "aether", chain(100, "type T0 { x: Int; }\n", "type T# { f: T@; }\n") + "fn m0() -> T0 { ret T0 { x: 7 }; }\n" +
          chain(100, "", "fn m#() -> T# { ret T# { f: m@() }; }\n") + "fn main() -> Void { let v: T99 = m99(); fx { println(v" + ".f" * 99 + ".x); } }\n", "7\n"),
    works("2,000 types", "aether", chain(2000, "type T0 { x: Int; }\n", "type T# { x: Int; }\n") + "fn main() -> Void { fx { println(1); } }\n", "1\n"),

    # Files that use one another. Pascal stopped without a word at eleven.
    Case("limits/pascal/150 units in a chain", "pascal", status=0, out="150\n", **units(150)),
    Case("limits/pascal/300 units in a chain", "pascal", status=1, out="", says="200", lines=8, **units(300)),
    works("100 modules in a chain", "rea", '#import "m0.rea";\nwriteln(f0());\n', "0\n", files=REA_MODULES),
    works("100 modules in a chain", "aether", 'use "m0.aether";\nfn main() -> Void { fx { println(f0()); } }\n', "0\n", files=AETHER_MODULES),
    # The 65th closed the wrong one.
    works("{$ifndef} 100 deep", "pascal", "program p;\n" + "{$ifndef A}\n" * 100 + "const k = 5;\n" + "{$else} const k = 6; {$endif}\n" * 99 +
          "{$endif}\nbegin writeln(k); end.\n", "5\n"),
    refused("300 routines inside one another", "pascal", "program t;\n" + chain(301, "", "procedure p#;\n") + "begin end;\n" * 300 + "begin writeln(1); end.\n",
            "more than 255 deep"),
    refused("300 functions inside one another", "rea", chain(301, "", "void f#() { ") + "}" * 300 + " writeln(1);\n", "more than 255 deep"),

    # Arrays. Those inside one another were never added up: a program with 2^50 elements ate memory until it was killed.
    refused("an array of 2,000,000,000", "pascal", "program p; var a: array[1..2000000000] of Integer; begin writeln(1); end.\n", "too large; at most 16777216 fit"),
    refused("an array of 100,000 times 100,000", "pascal", "program p; var a: array[1..100000,1..100000] of Integer; begin writeln(1); end.\n", "too large"),
    refused("an array of arrays", "pascal", "program p; var a: array[1..100000] of array[1..100000] of Integer; begin writeln(1); end.\n",
            "more than 134217728 elements inside its elements"),
    refused("an array of records with arrays", "pascal", "program p; type r = record a: array[1..60000] of Integer; end; var a: array[1..60000] of r;\n"
            "begin writeln(1); end.\n", "more than 134217728 elements inside its elements"),
    refused("2^50 elements", "pascal", "program p; type t = " + CUBE + "Integer; var a: t; begin writeln(1); end.\n", "too large"),
    refused("2^50 elements in a routine", "pascal", "program p; type t = " + CUBE + "Integer; procedure q; var a: t; begin writeln(1); end; begin q; end.\n", "too large"),
    refused("2^50 elements by New", "pascal", "program p; type t = " + CUBE + "Integer; pt = ^t; var a: pt; begin New(a); writeln(1); end.\n", "too large"),
    works("2^50 elements that nobody makes", "pascal", "program p; type t = " + CUBE + "Integer; begin writeln(1); end.\n", "1\n"),
    works("9,000,000 elements", "pascal", "program p; var a: array[1..3000] of array[1..3000] of Integer; begin a[5][7] := 1; writeln(a[5][7]); end.\n", "1\n"),
    refused("an array of 2,000,000,000", "clike", 'int a[2000000000];\nint main() { printf("1\\n"); return 0; }\n', "too large; at most 16777216 fit"),
    refused("an array of 100,000 times 100,000", "clike", 'int a[100000][100000];\nint main() { printf("1\\n"); return 0; }\n', "too large"),
    refused("an array of 2,000,000,000", "rea", "int a[2000000000];\nwriteln(1);\n", "too large; at most 16777216 fit"),
    refused("2^50 elements", "rea", "int a" + "[2]" * 50 + ";\nwriteln(1);\n", "too large"),
]
