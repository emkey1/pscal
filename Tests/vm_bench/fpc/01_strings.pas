program BenchStrings;

{$mode fpc}{$H+}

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

function BuildSeedSequence(TargetLen: LongInt): string;
const
  MOTIF = 'ACGTACGTNNTGCATGCAGGATCCGAATTC';
var
  S, Chunk: string;
  State: DWord;
  Idx: LongInt;
begin
  S := '';
  State := $12345678;
  while Length(S) < TargetLen do
  begin
    State := State * 1664525 + 1013904223;
    Idx := (State shr 16) mod (Length(MOTIF) - 6) + 1;
    Chunk := Copy(MOTIF, Idx, 7);
    S := S + Chunk;
  end;
  if Length(S) > TargetLen then
    Delete(S, TargetLen + 1, Length(S) - TargetLen);
  BuildSeedSequence := S;
end;

function RewriteMotifs(const Src: string): string;
var
  Work, LeftPart, RightPart, Tag: string;
  P, Count: LongInt;
  NumStr: string;
begin
  Work := Src;
  Count := 0;
  P := Pos('GAATTC', Work);
  while P > 0 do
  begin
    Inc(Count);
    Str(Count, NumStr);
    Tag := '[CUT_' + NumStr + ':G^AATTC]';
    LeftPart := Copy(Work, 1, P - 1);
    RightPart := Copy(Work, P + 6, Length(Work) - (P + 5));
    Work := LeftPart + Tag + RightPart;
    P := Pos('GAATTC', Work);
  end;
  RewriteMotifs := Work;
end;

function ReverseComplement(const S: string): string;
var
  I, Len: LongInt;
  Res: string;
  Ch: Char;
begin
  Len := Length(S);
  SetLength(Res, Len);
  for I := 1 to Len do
  begin
    Ch := S[Len - I + 1];
    case Ch of
      'A': Res[I] := 'T';
      'T': Res[I] := 'A';
      'C': Res[I] := 'G';
      'G': Res[I] := 'C';
    else
      Res[I] := Ch;
    end;
  end;
  ReverseComplement := Res;
end;

var
  Iterations, SeqLen, Iter, I: LongInt;
  Seq, Rewritten, RevComp, Digest: string;
  Checksum: QWord;
begin
  Iterations := 400;
  SeqLen := 25000;
  if ParamCount >= 1 then Iterations := ParsePositiveInt(ParamStr(1), Iterations);
  if ParamCount >= 2 then SeqLen := ParsePositiveInt(ParamStr(2), SeqLen);

  Seq := BuildSeedSequence(SeqLen);
  Checksum := 0;

  for Iter := 1 to Iterations do
  begin
    Rewritten := RewriteMotifs(Seq);
    RevComp := ReverseComplement(Rewritten);

    { Build rolling k-mer digest string }
    Digest := '';
    I := 1;
    while I + 12 <= Length(RevComp) do
    begin
      Digest := Digest + Copy(RevComp, I, 5) + '-';
      Inc(I, 97);
    end;

    Checksum := Checksum + QWord(Length(Digest));
    if Length(Digest) > 0 then
      Checksum := Checksum + Ord(Digest[1]) + Ord(Digest[Length(Digest)]);

    { Mutate base sequence slightly each iteration to defeat loop hoisting }
    Seq := Copy(Seq, 18, Length(Seq) - 17) + Copy(Seq, 1, 17);
  end;

  WriteLn('01_strings | iters=', Iterations, ' len=', SeqLen, ' checksum=', Checksum);
end.
