program BenchFileIO;

{$mode fpc}{$H+}

const
  BLOCK_WORDS = 4096;

type
  TDataBlock = array[0..BLOCK_WORDS - 1] of DWord;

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

function RunTextFileBench(const FilePath: string; LineCount: LongInt): Int64;
var
  TF: Text;
  I, Code: LongInt;
  Line, NumPart: string;
  CommaPos: LongInt;
  ParsedVal, Total: Int64;
begin
  Assign(TF, FilePath);
  Rewrite(TF);
  for I := 1 to LineCount do
    WriteLn(TF, 'record_', I, ',', I * 13 - 7, ',status_ok');
  Close(TF);

  Total := 0;
  Assign(TF, FilePath);
  Reset(TF);
  while not Eof(TF) do
  begin
    ReadLn(TF, Line);
    CommaPos := Pos(',', Line);
    if CommaPos > 0 then
    begin
      Delete(Line, 1, CommaPos);
      CommaPos := Pos(',', Line);
      if CommaPos > 0 then
        NumPart := Copy(Line, 1, CommaPos - 1)
      else
        NumPart := Line;
      Val(NumPart, ParsedVal, Code);
      if Code = 0 then
        Total := Total + ParsedVal;
    end;
  end;
  Close(TF);
  Erase(TF);

  RunTextFileBench := Total;
end;

function RunBinaryFileBench(const FilePath: string; NumBlocks: LongInt): QWord;
var
  BF: File;
  Buf: TDataBlock;
  B, I: LongInt;
  ReadCount: LongInt;
  Checksum: QWord;
begin
  Assign(BF, FilePath);
  Rewrite(BF, SizeOf(DWord));
  for B := 1 to NumBlocks do
  begin
    for I := 0 to BLOCK_WORDS - 1 do
      Buf[I] := DWord(B * 1315423911 + I * 2654435761);
    BlockWrite(BF, Buf[0], BLOCK_WORDS);
  end;
  Close(BF);

  Checksum := 0;
  Assign(BF, FilePath);
  Reset(BF, SizeOf(DWord));
  while not Eof(BF) do
  begin
    BlockRead(BF, Buf[0], BLOCK_WORDS, ReadCount);
    for I := 0 to ReadCount - 1 do
      Checksum := Checksum xor QWord(Buf[I]);
  end;
  Close(BF);
  Erase(BF);

  RunBinaryFileBench := Checksum;
end;

var
  TextLines, BinBlocks: LongInt;
  TextSum: Int64;
  BinXor: QWord;
begin
  TextLines := 250000;
  BinBlocks := 2048; { 2048 * 16 KB = 32 MB written & read }
  if ParamCount >= 1 then TextLines := ParsePositiveInt(ParamStr(1), TextLines);
  if ParamCount >= 2 then BinBlocks := ParsePositiveInt(ParamStr(2), BinBlocks);

  TextSum := RunTextFileBench('vm_bench_text.tmp', TextLines);
  BinXor  := RunBinaryFileBench('vm_bench_bin.tmp', BinBlocks);

  WriteLn('05_fileio  | lines=', TextLines, ' text_sum=', TextSum, ' bin_xor=', BinXor);
end.
