program BenchMandelbrot;

{$mode fpc}{$H+}

type
  TByteVec = array of Byte;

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

var
  N, X, Y, Iter, BitNum, RowBytes, OutIdx: LongInt;
  ZR, ZI, CR, CI, TR, TI, ZR2, ZI2, InvN: Double;
  ByteAcc: Byte;
  Buf: TByteVec;
  Hash: QWord;
begin
  N := 4000;
  if ParamCount >= 1 then N := ParsePositiveInt(ParamStr(1), N);

  RowBytes := (N + 7) div 8;
  SetLength(Buf, RowBytes * N);
  InvN := 2.0 / N;
  OutIdx := 0;

  for Y := 0 to N - 1 do
  begin
    CI := Y * InvN - 1.0;
    ByteAcc := 0;
    BitNum := 0;

    for X := 0 to N - 1 do
    begin
      CR := X * InvN - 1.5;
      ZR := 0.0;
      ZI := 0.0;
      ZR2 := 0.0;
      ZI2 := 0.0;

      Iter := 0;
      while (Iter < 50) and ((ZR2 + ZI2) <= 4.0) do
      begin
        TI := 2.0 * ZR * ZI + CI;
        TR := ZR2 - ZI2 + CR;
        ZR := TR;
        ZI := TI;
        ZR2 := ZR * ZR;
        ZI2 := ZI * ZI;
        Inc(Iter);
      end;

      ByteAcc := ByteAcc shl 1;
      if (ZR2 + ZI2) <= 4.0 then
        ByteAcc := ByteAcc or 1;

      Inc(BitNum);
      if BitNum = 8 then
      begin
        Buf[OutIdx] := ByteAcc;
        Inc(OutIdx);
        ByteAcc := 0;
        BitNum := 0;
      end
      else if X = N - 1 then
      begin
        ByteAcc := ByteAcc shl (8 - BitNum);
        Buf[OutIdx] := ByteAcc;
        Inc(OutIdx);
        ByteAcc := 0;
        BitNum := 0;
      end;
    end;
  end;

  { FNV-1a 64-bit checksum of the packed bitmap }
  Hash := QWord(14695981039346656037);
  for X := 0 to OutIdx - 1 do
  begin
    Hash := Hash xor QWord(Buf[X]);
    Hash := Hash * QWord(1099511628211);
  end;

  WriteLn('09_mandlbr | N=', N, ' bytes=', OutIdx, ' fnv1a=', Hash);
end.
