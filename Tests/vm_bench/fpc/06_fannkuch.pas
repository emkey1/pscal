program BenchFannkuch;

{$mode fpc}{$H+}

const
  MAX_N = 16;

type
  TPermArray = array[0..MAX_N - 1] of LongInt;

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

procedure FannkuchRedux(N: LongInt; var MaxFlips, CheckSum: LongInt);
var
  Perm, Perm1, Count: TPermArray;
  I, R, Temp, K, Flips, PermCount, Lo, Hi: LongInt;
begin
  MaxFlips := 0;
  CheckSum := 0;
  PermCount := 0;

  for I := 0 to N - 1 do
    Perm1[I] := I;

  R := N;
  while True do
  begin
    while R <> 1 do
    begin
      Count[R - 1] := R;
      Dec(R);
    end;

    for I := 0 to N - 1 do
      Perm[I] := Perm1[I];

    Flips := 0;
    K := Perm[0];
    while K <> 0 do
    begin
      Lo := 0;
      Hi := K;
      while Lo < Hi do
      begin
        Temp := Perm[Lo];
        Perm[Lo] := Perm[Hi];
        Perm[Hi] := Temp;
        Inc(Lo);
        Dec(Hi);
      end;
      Inc(Flips);
      K := Perm[0];
    end;

    if Flips > MaxFlips then
      MaxFlips := Flips;

    if (PermCount and 1) = 0 then
      Inc(CheckSum, Flips)
    else
      Dec(CheckSum, Flips);

    Inc(PermCount);

    while True do
    begin
      if R = N then
        Exit;
      Temp := Perm1[0];
      for I := 0 to R - 1 do
        Perm1[I] := Perm1[I + 1];
      Perm1[R] := Temp;

      Dec(Count[R]);
      if Count[R] > 0 then
        Break;
      Inc(R);
    end;
  end;
end;

var
  N, MaxFlips, CheckSum: LongInt;
begin
  N := 11;
  if ParamCount >= 1 then N := ParsePositiveInt(ParamStr(1), N);
  if N > MAX_N then N := MAX_N;

  FannkuchRedux(N, MaxFlips, CheckSum);
  WriteLn('06_fannkch | N=', N, ' checksum=', CheckSum, ' max_flips=', MaxFlips);
end.
