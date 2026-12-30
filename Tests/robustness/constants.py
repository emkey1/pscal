"""Whole numbers in constants: exact, or a clear error. Never what floating point makes of them, and never
a trap, which is what C does on Intel for the lowest integer divided by -1 and for a division by zero.

Pascal takes a constant's type from its value and wraps at run time, as Free Pascal does. CLike does
what C does. Rea and Aether stop at an overflow.
"""
from cases import Case

LOW = "-9223372036854775807 - 1"


def pascal(name, text, out, status=0, **more):
    return Case("constants/pascal/" + name, "pascal", text, status, out, **more)


CASES = [
    pascal("above 2^53", """program p;
begin
  writeln(9007199254740993 mod 10, ' ', 9007199254740993 and 1, ' ', 9007199254740993 div 9007199254740992);
  writeln(9007199254740993 = 9007199254740992, ' ', 9007199254740993 > 9007199254740992);
  writeln(18446744073709551615 mod 10, ' ', 9223372036854775807 or 1 = 9223372036854775807);
  writeln(9007199254740993 - 9007199254740992, ' ', (9223372036854775807 - 9223372036854775806) * 5);
  writeln($20000000000001 mod 7, ' ', 1000000007 * 1000000009, ' ', 9007199254740993 * 3);
  writeln(9223372036854775807 div 3, ' ', 9223372036854775807 mod 10);
end.
""", "3 1 1\nFALSE TRUE\n5 TRUE\n1 5\n5 1000000016000000063 27021597764222979\n3074457345618258602 7\n"),
    pascal("the lowest integer and -1", """program p;
const
  Mn = Low(Int64);
  A = High(Int64) + 1; B = Low(Int64) - 1; M = High(Int64) * 2; D = Mn div (-1); R = Mn mod (-1);
var x, y: Int64; i, j: LongInt;
begin
  writeln(A, ' ', B, ' ', M, ' ', D, ' ', R);
  x := Low(Int64); y := -1;
  writeln(x div y, ' ', x mod y, ' ', -x, ' ', Abs(x));
  i := Low(LongInt); j := -1;
  writeln(i div j, ' ', i mod j, ' ', -i, ' ', Abs(i), ' ', Sqr(i));
end.
""", "9223372036854775808 9223372036854775807 18446744073709551614 9223372036854775808 0\n"
     "-9223372036854775808 0 -9223372036854775808 -9223372036854775808\n"
     "2147483648 0 2147483648 2147483648 4611686018427387904\n"),
    pascal("a QWord has no sign", """program p;
const A = High(QWord) div 2; B = High(QWord) mod 10; C = High(QWord); D = QWord(18446744073709551615) div 3;
var q: QWord;
begin q := High(QWord); writeln(A, ' ', B, ' ', C, ' ', D, ' ', q div 2, ' ', q mod 10); end.
""", "9223372036854775807 5 18446744073709551615 6148914691236517205 9223372036854775807 5\n"),
    pascal("Sqr, Abs, Succ, Pred, Trunc and Round", """program p;
const
  A = Sqr(100000); B = Abs(-5000000000); C = Succ(2147483647); D = Pred(-2147483648); E = Trunc(5e9);
  F = Round(-7.5e12); H = Succ(5000000000); I = Abs(Low(Int64) + 1); J = Sqr(3000000000);
  K = Odd(5000000001); L = Abs(-7); M = Sqr(2.5); N = Succ('a'); O = Pred(True); P = Trunc(-0.5);
begin
  writeln(A, ' ', B, ' ', C, ' ', D, ' ', E, ' ', F, ' ', H, ' ', I, ' ', J);
  writeln(K, ' ', L, ' ', M:0:2, ' ', N, ' ', O, ' ', P);
end.
""", "10000000000 5000000000 2147483648 -2147483649 5000000000 -7500000000000 5000000001 9223372036854775807 9000000000000000000\n"
     "TRUE 7 6.25 b FALSE 0\n"),
    pascal("Succ and Pred of an enumeration", """program p;
type TColor = (Red, Green, Blue);
const X = Succ(Red); Y = Pred(Blue); Z = Ord(Succ(Red)); B = Succ(False); C = Pred(True);
var a: array[Red..X] of Integer; k: TColor;
begin
  writeln(Ord(X), ' ', Ord(Y), ' ', Z, ' ', B, ' ', C, ' ', Length(a));
  k := X; if k = Green then writeln('green');
end.
""", "1 1 1 TRUE FALSE 2\ngreen\n"),
    pascal("no member after the last", "program p;\ntype TColor = (Red, Green, Blue);\nconst X = Succ(Blue);\nbegin writeln(Ord(X)); end.\n",
           "", 1, says="L3: Constant 'x' must be compile-time evaluable."),
    pascal("Trunc beyond Int64", "program p;\nconst T = Trunc(1e30);\nbegin writeln(T); end.\n", "", 1, says="does not fit an Int64"),
    pascal("div 0 where it runs", "program p;\nbegin\n  writeln('a');\n  writeln(5 div 0);\nend.\n", "a\n", 200, says="ivision by zero"),
    pascal("mod 0 where it runs", "program p;\nbegin\n  writeln('a');\n  writeln(5 mod 0);\nend.\n", "a\n", 200, says="by zero"),
    pascal("div 0 in a constant", "program p;\nconst Z = 5 div 0;\nbegin writeln(Z); end.\n", "", 1, says="Division by zero in constant expression."),
    pascal("div 0 in an array's bounds", "program p;\nvar a: array[1..5 div 0] of Integer;\nbegin writeln(Length(a)); end.\n", "", 1,
           says="Division by zero in constant expression."),
    pascal("mod of a real", "program p;\nconst Z = 5.5 mod 2;\nbegin writeln(Z); end.\n", "", 1, says="L2: Compile-time Error: 'mod' needs integers"),

    Case("constants/clike/the lowest integer and -1", "clike", """const long MN = -9223372036854775807L - 1L;
const long A = 9223372036854775807L + 1L;
const long M = 9223372036854775807L * 2L;
const long D = MN / -1L;
const long R = MN % -1L;
int main() {
  long x = MN; long y = -1L; int i = -2147483647 - 1; int j = -1;
  printf("%ld %ld %ld %ld\\n", A, M, D, R);
  printf("%ld %ld %ld\\n", x / y, x % y, -x);
  printf("%d\\n", i % j);
  return 0;
}
""", 0, "-9223372036854775808 -2 -9223372036854775808 0\n-9223372036854775808 0 -9223372036854775808\n0\n"),
    Case("constants/clike/signed and unsigned", "clike", """const uint64 K1 = -7L / 2UL;
const uint64 K2 = -7L % 4UL;
const uint64 A = 18446744073709551615UL / 2UL;
const uint32 D = 4294967295u * 2u;
const uint64 I = 18446744073709551615UL >> 60;
const long G = -7 / 2; const long H = -7 % 3;
int main() {
    long a = -7; uint64 b = 2; uint64 c = 4;
    printf("%lu %lu %lu\\n", a / b, -7L / 2UL, K1);
    printf("%lu %lu %lu\\n", a % c, -7L % 4UL, K2);
    printf("%lu %d %d\\n", a * b, a < b, -7L < 2UL);
    printf("%lu %lu\\n", b - 5, 2UL - 5);
    printf("%lu %lu\\n", 18446744073709551615UL * 3, 18446744073709551615UL + 2);
    printf("%lu %u %lu %ld %ld\\n", A, D, I, G, H);
    return 0;
}
""", 0, "9223372036854775804 9223372036854775804 9223372036854775804\n1 1 1\n18446744073709551602 0 0\n"
        "18446744073709551613 18446744073709551613\n18446744073709551613 1\n9223372036854775807 4294967294 15 -3 -1\n"),
    Case("constants/clike/division by zero", "clike", 'const int Z = 5 / 0;\nint main() { printf("%d\\n", Z); return 0; }\n', 1, "",
         says="ivision by zero"),
    Case("constants/clike/division by zero in an array's size", "clike", 'int a[5 / 0];\nint main() { printf("1\\n"); return 0; }\n', 1, "",
         says="must be a constant at line 1"),

    Case("constants/rea/overflow", "rea", "const int A = 9223372036854775807 + 1;\nwriteln(A);\n", 1, "",
         says="Integer overflow in constant expression."),
    Case("constants/rea/the lowest integer divided by -1", "rea", "const int MN = %s;\nconst int D = MN / -1;\nwriteln(D);\n" % LOW, 1, "",
         says="Integer overflow in constant expression."),
    Case("constants/rea/its remainder", "rea", "const int MN = %s;\nconst int R = MN %% -1;\nwriteln(R);\n" % LOW, 0, "0\n"),
    Case("constants/rea/its remainder where it runs", "rea", "int x = %s; int y = -1;\nwriteln(x %% y);\n" % LOW, 0, "0\n"),
    Case("constants/rea/division by zero", "rea", "const int Z = 5 / 0;\nwriteln(1);\n", 1, "", says="Division by zero in constant expression."),
    Case("constants/rea/remainder by zero", "rea", "const int Z = 5 % 0;\nwriteln(1);\n", 1, "", says="Division by zero in constant expression."),

    Case("constants/aether/overflow", "aether", "const A: Int = 9223372036854775807 + 1;\nfn main() -> Void { fx { println(A); } }\n", 1, "",
         says="[TYPE-001]"),
    Case("constants/aether/the lowest integer divided by -1", "aether",
         "const M: Int = %s;\nconst Z: Int = M div -1;\nfn main() -> Void { fx { println(Z); } }\n" % LOW, 1, "", says="[TYPE-001]"),
    Case("constants/aether/its remainder", "aether",
         "const M: Int = %s;\nconst R: Int = M %% -1;\nfn main() -> Void { fx { println(R); } }\n" % LOW, 0, "0\n"),
    Case("constants/aether/its remainder where it runs", "aether",
         "fn main() -> Void { let x: Int = %s; let y: Int = -1; fx { println(x %% y); } }\n" % LOW, 0, "0\n"),
    Case("constants/aether/division by zero", "aether", "const Z: Int = 5 div 0;\nfn main() -> Void { fx { println(Z); } }\n", 1, "",
         says="divides by zero"),
    Case("constants/aether/remainder by zero", "aether", "const Z: Int = 5 % 0;\nfn main() -> Void { fx { println(Z); } }\n", 1, "",
         says="divides by zero"),

    Case("constants/exsh/the lowest integer and -1", "exsh", "x=$((%s)); y=-1; echo $((x / -1)) $((x / y)) $((x %% -1)) $((x %% y)) $((-x))\n" % LOW,
         0, "-9223372036854775808 -9223372036854775808 0 0 -9223372036854775808\n"),

    # An array's size.
    Case("constants/rea/a size that is no constant", "rea", "int n = 3;\nint a[n];\nwriteln(1);\n", 1, "", says="constant"),
    Case("constants/rea/a size below zero", "rea", "int a[-3];\nwriteln(1);\n", 1, ""),
    Case("constants/rea/a size above 2^32", "rea", "int a[4294967299];\nwriteln(1);\n", 1, ""),
]
