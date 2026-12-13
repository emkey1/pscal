program BenchBigIntPi;

{$mode fpc}{$H+}

const
  BASE = 1000000000; { 10^9 per 32-bit limb }

type
  TBigNum = array of DWord;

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

procedure BigZero(var A: TBigNum; Limbs: LongInt);
var
  I: LongInt;
begin
  SetLength(A, Limbs);
  for I := 0 to Limbs - 1 do
    A[I] := 0;
end;

procedure BigSetSmall(var A: TBigNum; Limbs: LongInt; ValSmall: DWord);
begin
  BigZero(A, Limbs);
  if Limbs > 0 then
    A[0] := ValSmall;
end;

function BigIsZero(const A: TBigNum): Boolean;
var
  I: LongInt;
begin
  for I := 0 to High(A) do
    if A[I] <> 0 then
    begin
      BigIsZero := False;
      Exit;
    end;
  BigIsZero := True;
end;

procedure BigAdd(var Dst: TBigNum; const Src: TBigNum);
var
  I: LongInt;
  Carry, Sum: QWord;
begin
  Carry := 0;
  for I := High(Dst) downto 0 do
  begin
    Sum := QWord(Dst[I]) + QWord(Src[I]) + Carry;
    if Sum >= BASE then
    begin
      Dst[I] := DWord(Sum - BASE);
      Carry := 1;
    end
    else
    begin
      Dst[I] := DWord(Sum);
      Carry := 0;
    end;
  end;
end;

procedure BigSub(var Dst: TBigNum; const Src: TBigNum);
var
  I: LongInt;
  Borrow: Int64;
  Diff: Int64;
begin
  Borrow := 0;
  for I := High(Dst) downto 0 do
  begin
    Diff := Int64(Dst[I]) - Int64(Src[I]) - Borrow;
    if Diff < 0 then
    begin
      Dst[I] := DWord(Diff + BASE);
      Borrow := 1;
    end
    else
    begin
      Dst[I] := DWord(Diff);
      Borrow := 0;
    end;
  end;
end;

procedure BigDivSmall(var A: TBigNum; Divisor: DWord);
var
  I: LongInt;
  Rem, Cur: QWord;
begin
  Rem := 0;
  for I := 0 to High(A) do
  begin
    Cur := Rem * BASE + QWord(A[I]);
    A[I] := DWord(Cur div Divisor);
    Rem := Cur mod Divisor;
  end;
end;

procedure ComputeArctanInv(var ResultNum: TBigNum; Limbs: LongInt; X: DWord);
var
  PowerTerm, Term: TBigNum;
  K, Divisor: DWord;
  XSq: DWord;
  AddSign: Boolean;
begin
  BigZero(ResultNum, Limbs);
  BigSetSmall(PowerTerm, Limbs, 1);
  BigDivSmall(PowerTerm, X);

  BigZero(Term, Limbs);
  BigAdd(ResultNum, PowerTerm);

  XSq := X * X;
  K := 1;
  AddSign := False;

  while True do
  begin
    BigDivSmall(PowerTerm, XSq);
    if BigIsZero(PowerTerm) then
      Break;

    Inc(K, 2);
    Divisor := K;

    { Copy PowerTerm into Term and divide by (2k + 1) }
    Term := Copy(PowerTerm, 0, Limbs);
    BigDivSmall(Term, Divisor);
    if BigIsZero(Term) then
      Break;

    if AddSign then
      BigAdd(ResultNum, Term)
    else
      BigSub(ResultNum, Term);

    AddSign := not AddSign;
  end;
end;

var
  Digits, Limbs, I: LongInt;
  PiVal, Atan5, Atan239: TBigNum;
  Checksum: QWord;
begin
  Digits := 15000;
  if ParamCount >= 1 then Digits := ParsePositiveInt(ParamStr(1), Digits);

  { Add 4 guard limbs (36 extra decimal digits) to avoid rounding drift }
  Limbs := (Digits div 9) + 5;

  ComputeArctanInv(Atan5, Limbs, 5);
  ComputeArctanInv(Atan239, Limbs, 239);

  BigZero(PiVal, Limbs);
  for I := 1 to 16 do
    BigAdd(PiVal, Atan5);
  for I := 1 to 4 do
    BigSub(PiVal, Atan239);

  { Compute deterministic hash over the generated limbs }
  Checksum := 0;
  for I := 0 to (Digits div 9) do
    Checksum := Checksum * QWord(1315423911) + QWord(PiVal[I]);

  WriteLn('10_bigint  | digits=', Digits, ' head=', PiVal[0], '.', PiVal[1], ' hash=', Checksum);
end.
