program BenchSetsCase;

{$mode fpc}{$H+}

type
  TCharSet = set of Char;
  TByteSet = set of Byte;

const
  ALPHA_LOWER: TCharSet = ['a'..'z'];
  ALPHA_UPPER: TCharSet = ['A'..'Z'];
  DIGITS:      TCharSet = ['0'..'9'];
  HEX_EXTRA:   TCharSet = ['a'..'f', 'A'..'F'];
  WHITESPACE:  TCharSet = [' ', #9, #10, #13];
  OPERATORS:   TCharSet = ['+', '-', '*', '/', '%', '=', '<', '>', '!', '&', '|', '^', '~'];
  DELIMITERS:  TCharSet = ['(', ')', '[', ']', '{', '}', ',', ';', ':', '.'];

function ParsePositiveInt(const S: string; DefaultVal: LongInt): LongInt;
var
  V: LongInt;
  Code: Integer;
begin
  Val(S, V, Code);
  if (Code = 0) and (V > 0) then
    ParsePositiveInt := V
  else
    ParsePositiveInt := DefaultVal;
end;

function RunBytecodeVM(Steps: LongInt): Int64;
var
  Regs: array[0..15] of Int64;
  ProgramRom: array[0..63] of Byte;
  IP, Step, RDst, RSrc: LongInt;
  Op: Byte;
  Acc: Int64;
begin
  for IP := 0 to 15 do
    Regs[IP] := (IP + 1) * 17;

  for IP := 0 to 63 do
    ProgramRom[IP] := Byte((IP * 7 + 3) and 31);

  IP := 0;
  Acc := 0;
  for Step := 1 to Steps do
  begin
    Op := ProgramRom[IP];
    RDst := (Step + Op) and 15;
    RSrc := (Step * 3 + IP) and 15;

    case Op of
      0:  Regs[RDst] := Regs[RDst] + Regs[RSrc];
      1:  Regs[RDst] := Regs[RDst] - Regs[RSrc];
      2:  Regs[RDst] := Regs[RDst] xor Regs[RSrc];
      3:  Regs[RDst] := (Regs[RDst] shl 1) xor 13;
      4:  Regs[RDst] := Regs[RDst] shr 1;
      5:  Regs[RDst] := Regs[RDst] + 42;
      6:  Regs[RDst] := Regs[RDst] - 19;
      7:  Regs[RDst] := Regs[RDst] or (1 shl (RSrc and 7));
      8:  Regs[RDst] := Regs[RDst] and not (1 shl (RSrc and 7));
      9:  if Regs[RDst] < Regs[RSrc] then Inc(Regs[RDst], 5);
      10: if Regs[RDst] > Regs[RSrc] then Dec(Regs[RDst], 5);
      11: Regs[RDst] := not Regs[RSrc];
      12: Regs[RDst] := (Regs[RDst] * 3) xor Regs[RSrc];
      13: Regs[RDst] := Regs[RDst] + (Step and 255);
      14: Regs[RDst] := Regs[RDst] - (IP and 63);
      15: Regs[RDst] := (Regs[RDst] shr 2) + Regs[RSrc];
      16: Regs[RDst] := Regs[RDst] xor (Regs[RSrc] shl 2);
      17: Regs[RDst] := Abs(Regs[RDst]) mod 1000003;
      18: Regs[RDst] := Regs[RDst] + Regs[(RSrc + 1) and 15];
      19: Regs[RDst] := Regs[RDst] - Regs[(RSrc + 2) and 15];
      20: Regs[RDst] := Regs[RDst] xor $5A5A5A5A;
      21: Regs[RDst] := (Regs[RDst] + 7) div 2;
      22: Regs[RDst] := Regs[RDst] + (RSrc * 11);
      23: Regs[RDst] := Regs[RDst] - (RDst * 13);
      24: if (Regs[RDst] and 1) = 0 then Inc(Regs[RDst]) else Dec(Regs[RDst]);
      25: Regs[RDst] := (Regs[RDst] shl 3) - Regs[RSrc];
      26: Regs[RDst] := (Regs[RDst] shr 3) + Regs[RSrc];
      27: Regs[RDst] := Regs[RDst] xor Int64(Step);
      28: Regs[RDst] := (Regs[RDst] + Regs[0]) and $7FFFFFFF;
      29: Regs[RDst] := (Regs[RDst] - Regs[1]) and $7FFFFFFF;
      30: Regs[RDst] := (Regs[RDst] xor Regs[2]) and $7FFFFFFF;
      31: Regs[RDst] := Regs[RSrc] + 1;
    end;

    Acc := Acc + (Regs[RDst] and $FFFF);
    IP := (IP + 1) and 63;
  end;

  RunBytecodeVM := Acc;
end;

function ScanTokensAndSets(Passes: LongInt): QWord;
const
  SAMPLE_CODE =
    'if (count >= 0x1A4F) { total += rate * 3.14159 - offset; } else { flag = !done && (idx != 0); } ';
var
  IdentStart, IdentBody, HexChars, Punctuation, SeenChars: TCharSet;
  ByteMaskA, ByteMaskB, ByteCombined: TByteSet;
  P, I, Len: LongInt;
  Ch: Char;
  TokCount, SetOpsAcc: QWord;
  B: Byte;
begin
  IdentStart := ALPHA_LOWER + ALPHA_UPPER + ['_'];
  IdentBody  := IdentStart + DIGITS;
  HexChars   := DIGITS + HEX_EXTRA;
  Punctuation := OPERATORS + DELIMITERS - ['_'];

  TokCount := 0;
  SetOpsAcc := 0;
  Len := Length(SAMPLE_CODE);

  for P := 1 to Passes do
  begin
    SeenChars := [];
    ByteMaskA := [0..63];
    ByteMaskB := [32..127];

    I := 1;
    while I <= Len do
    begin
      Ch := SAMPLE_CODE[I];
      Include(SeenChars, Ch);

      if Ch in WHITESPACE then
      begin
        Inc(I);
      end
      else if Ch in IdentStart then
      begin
        Inc(TokCount);
        while (I <= Len) and (SAMPLE_CODE[I] in IdentBody) do
        begin
          Include(SeenChars, SAMPLE_CODE[I]);
          Inc(I);
        end;
      end
      else if Ch in DIGITS then
      begin
        Inc(TokCount);
        while (I <= Len) and (SAMPLE_CODE[I] in (HexChars + ['x', 'X', '.'])) do
        begin
          Include(SeenChars, SAMPLE_CODE[I]);
          Inc(I);
        end;
      end
      else if Ch in Punctuation then
      begin
        Inc(TokCount);
        Inc(I);
      end
      else
        Inc(I);
    end;

    { 256-bit set algebra }
    ByteCombined := (ByteMaskA + ByteMaskB) - ([Byte(P and 127)] * ByteMaskA);
    if Byte((P * 7) and 127) in ByteCombined then
      Inc(SetOpsAcc);
    if (SeenChars * ALPHA_LOWER) <> [] then
      Inc(SetOpsAcc, 3);
    for B := 32 to 126 do
      if Char(B) in (SeenChars - WHITESPACE) then
        Inc(SetOpsAcc);
  end;

  ScanTokensAndSets := TokCount + SetOpsAcc;
end;

var
  VmSteps, LexPasses: LongInt;
  ResVm: Int64;
  ResSets: QWord;
begin
  VmSteps := 35000000;
  LexPasses := 250000;
  if ParamCount >= 1 then VmSteps := ParsePositiveInt(ParamStr(1), VmSteps);
  if ParamCount >= 2 then LexPasses := ParsePositiveInt(ParamStr(2), LexPasses);

  ResVm := RunBytecodeVM(VmSteps);
  ResSets := ScanTokensAndSets(LexPasses);

  WriteLn('04_sets_cs | vm=', ResVm, ' sets=', ResSets);
end.
