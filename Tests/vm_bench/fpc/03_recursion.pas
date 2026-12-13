program BenchRecursion;

{$mode fpc}{$H+}

const
  MAX_N = 16;

type
  TBoard = array[0..MAX_N - 1] of LongInt;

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

function Tak(X, Y, Z: LongInt): LongInt;
begin
  if Y < X then
    Tak := Tak(Tak(X - 1, Y, Z),
               Tak(Y - 1, Z, X),
               Tak(Z - 1, X, Y))
  else
    Tak := Z;
end;

function Ack(M, N: LongInt): LongInt;
begin
  if M = 0 then
    Ack := N + 1
  else if N = 0 then
    Ack := Ack(M - 1, 1)
  else
    Ack := Ack(M - 1, Ack(M, N - 1));
end;

function CountNQueens(N, Row: LongInt; Cols, Diag1, Diag2: DWord): Int64;
var
  Avail, Bit: DWord;
  Total: Int64;
begin
  if Row = N then
  begin
    CountNQueens := 1;
    Exit;
  end;

  Total := 0;
  Avail := ((DWord(1) shl N) - 1) and not (Cols or Diag1 or Diag2);
  while Avail <> 0 do
  begin
    Bit := Avail and DWord(-LongInt(Avail));
    Avail := Avail xor Bit;
    Total := Total + CountNQueens(
      N,
      Row + 1,
      Cols or Bit,
      (Diag1 or Bit) shl 1,
      (Diag2 or Bit) shr 1
    );
  end;
  CountNQueens := Total;
end;

{ Deep linear recursion with non-trivial stack frame to test call/return overhead }
function DeepStackWalk(Depth: LongInt; A, B, C, D: Int64): Int64;
var
  Local1, Local2: Int64;
begin
  if Depth <= 0 then
  begin
    DeepStackWalk := A xor B + C - D;
    Exit;
  end;
  Local1 := (A + Depth) xor (B shr 1);
  Local2 := (C - Depth) + (D shl 1);
  DeepStackWalk := DeepStackWalk(Depth - 1, Local2, Local1, A xor Depth, B + Depth) + (Depth and 1);
end;

var
  QueenN, I: LongInt;
  TakAcc, AckAcc, StackAcc, QueensTotal: Int64;
begin
  QueenN := 14;
  if ParamCount >= 1 then QueenN := ParsePositiveInt(ParamStr(1), QueenN);
  if QueenN > MAX_N then QueenN := MAX_N;

  TakAcc := 0;
  for I := 1 to 25 do
    TakAcc := TakAcc + Tak(24, 16, 8);

  AckAcc := 0;
  for I := 1 to 8 do
    AckAcc := AckAcc + Ack(3, 10);

  StackAcc := 0;
  for I := 1 to 400 do
    StackAcc := StackAcc + DeepStackWalk(12000, I, I * 3, I * 7, I * 11);

  QueensTotal := CountNQueens(QueenN, 0, 0, 0, 0);

  WriteLn('03_recurs  | queens(', QueenN, ')=', QueensTotal,
          ' tak=', TakAcc, ' ack=', AckAcc, ' stack=', StackAcc);
end.
