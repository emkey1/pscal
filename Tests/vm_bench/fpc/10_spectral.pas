program BenchSpectralNorm;

{$mode fpc}{$H+}

type
  TDoubleVec = array of Double;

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

function EvalA(I, J: LongInt): Double; inline;
var
  IJ: Int64;
begin
  IJ := Int64(I) + Int64(J);
  EvalA := 1.0 / ((IJ * (IJ + 1)) shr 1 + Int64(I) + 1);
end;

procedure EvalATimesU(N: LongInt; const U: TDoubleVec; var AU: TDoubleVec);
var
  I, J: LongInt;
  Sum: Double;
begin
  for I := 0 to N - 1 do
  begin
    Sum := 0.0;
    for J := 0 to N - 1 do
      Sum := Sum + EvalA(I, J) * U[J];
    AU[I] := Sum;
  end;
end;

procedure EvalAtTimesU(N: LongInt; const U: TDoubleVec; var AtU: TDoubleVec);
var
  I, J: LongInt;
  Sum: Double;
begin
  for I := 0 to N - 1 do
  begin
    Sum := 0.0;
    for J := 0 to N - 1 do
      Sum := Sum + EvalA(J, I) * U[J];
    AtU[I] := Sum;
  end;
end;

procedure EvalAtATimesU(N: LongInt; const U: TDoubleVec; var AtAU, Tmp: TDoubleVec);
begin
  EvalATimesU(N, U, Tmp);
  EvalAtTimesU(N, Tmp, AtAU);
end;

var
  N, Iter, I: LongInt;
  U, V, Tmp: TDoubleVec;
  VBv, VV, Norm: Double;
begin
  N := 5500;
  if ParamCount >= 1 then N := ParsePositiveInt(ParamStr(1), N);

  SetLength(U, N);
  SetLength(V, N);
  SetLength(Tmp, N);

  for I := 0 to N - 1 do
    U[I] := 1.0;

  for Iter := 1 to 10 do
  begin
    EvalAtATimesU(N, U, V, Tmp);
    EvalAtATimesU(N, V, U, Tmp);
  end;

  VBv := 0.0;
  VV := 0.0;
  for I := 0 to N - 1 do
  begin
    VBv := VBv + U[I] * V[I];
    VV := VV + V[I] * V[I];
  end;

  Norm := Sqrt(VBv / VV);
  WriteLn('08_spectrl | N=', N, ' norm=', Norm:0:9);
end.
