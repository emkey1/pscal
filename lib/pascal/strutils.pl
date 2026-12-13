unit StrUtils;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }
{ Free Pascal's StrUtils unit: the routines below behave as Free Pascal's
  do (checked against fpc 3.2.2); they are written here from that
  behaviour. }

interface

type
  TSysCharSet = set of Char;

const
  StdWordDelims: TSysCharSet = [#0..' ', ',', '.', ';', '/', '\', ':', '''', '"', '`',
    '(', ')', '[', ']', '{', '}'];

function Numb2USA(const S: string): string;
function ReverseString(const S: string): string;
function AnsiReverseString(const S: string): string;
function DupeString(const S: string; N: Integer): string;
function LeftStr(const S: string; Count: Integer): string;
function RightStr(const S: string; Count: Integer): string;
function MidStr(const S: string; Start, Count: Integer): string;
function PadLeft(const S: string; N: Integer): string;
function PadRight(const S: string; N: Integer): string;
function PadCenter(const S: string; Len: Integer): string;
function AddChar(C: Char; const S: string; N: Integer): string;
function AddCharR(C: Char; const S: string; N: Integer): string;
function StartsStr(const ASubText, AText: string): Boolean;
function EndsStr(const ASubText, AText: string): Boolean;
function StartsText(const ASubText, AText: string): Boolean;
function EndsText(const ASubText, AText: string): Boolean;
function AnsiStartsStr(const ASubText, AText: string): Boolean;
function AnsiEndsStr(const ASubText, AText: string): Boolean;
function AnsiStartsText(const ASubText, AText: string): Boolean;
function AnsiEndsText(const ASubText, AText: string): Boolean;
function ContainsStr(const AText, ASubText: string): Boolean;
function ContainsText(const AText, ASubText: string): Boolean;
function AnsiContainsStr(const AText, ASubText: string): Boolean;
function AnsiContainsText(const AText, ASubText: string): Boolean;
function PosEx(const SubStr, S: string; Offset: Integer = 1): Integer;
function RPos(const Substr, Source: string): Integer;
function RPosEx(const Substr, Source: string; Offs: Integer): Integer;
function NPos(const C: string; S: string; N: Integer): Integer;
function StuffString(const AText: string; AStart, ALength: Integer; const ASubText: string): string;
function Copy2Symb(const S: string; Symb: Char): string;
function Copy2SymbDel(var S: string; Symb: Char): string;
function Copy2Space(const S: string): string;
function Copy2SpaceDel(var S: string): string;
function DelSpace(const S: string): string;
function DelSpace1(const S: string): string;
function DelChars(const S: string; Chr: Char): string;
function Tab2Space(const S: string; Numb: Byte): string;
function ReplaceStr(const AText, AFromText, AToText: string): string;
function ReplaceText(const AText, AFromText, AToText: string): string;
function AnsiReplaceStr(const AText, AFromText, AToText: string): string;
function AnsiReplaceText(const AText, AFromText, AToText: string): string;
function IndexStr(const AText: string; const AValues: array of string): Integer;
function IndexText(const AText: string; const AValues: array of string): Integer;
function AnsiIndexStr(const AText: string; const AValues: array of string): Integer;
function AnsiIndexText(const AText: string; const AValues: array of string): Integer;
function MatchStr(const AText: string; const AValues: array of string): Boolean;
function MatchText(const AText: string; const AValues: array of string): Boolean;
function AnsiMatchStr(const AText: string; const AValues: array of string): Boolean;
function AnsiMatchText(const AText: string; const AValues: array of string): Boolean;
function WordCount(const S: string; const WordDelims: TSysCharSet): Integer;
function WordPosition(const N: Integer; const S: string; const WordDelims: TSysCharSet): Integer;
function ExtractWord(N: Integer; const S: string; const WordDelims: TSysCharSet): string;
function IsEmptyStr(const S: string; const EmptyChars: TSysCharSet): Boolean;
function TrimLeftSet(const S: string; const CSet: TSysCharSet): string;
function TrimRightSet(const S: string; const CSet: TSysCharSet): string;
function TrimSet(const S: string; const CSet: TSysCharSet): string;
function Hex2Dec(const S: string): Integer;
function Dec2Numb(N: Int64; Len, Base: Byte): string;
function Numb2Dec(S: string; Base: Byte): Int64;
function IntToBin(Value: Int64; Digits: Integer): string;
function IntToRoman(Value: Integer): string;
function RomanToInt(const S: string): Integer;

implementation

{ Inserts a comma between each group of three digits, counted from the
  right, as Free Pascal does: '1234567' gives '1,234,567'. }
function Numb2USA(const S: string): string;
var
  i, NA: Integer;
  R: string;
begin
  i := Length(S);
  R := S;
  NA := 0;
  while i > 0 do
  begin
    if ((Length(R) - i + 1 - NA) mod 3 = 0) and (i <> 1) then
    begin
      Insert(',', R, i);
      Inc(NA);
    end;
    Dec(i);
  end;
  Numb2USA := R;
end;

function StrUpCase(const S: string): string;
var
  i: Integer;
  R: string;
begin
  R := S;
  for i := 1 to Length(R) do
    R[i] := UpCase(R[i]);
  StrUpCase := R;
end;

function ReverseString(const S: string): string;
var
  i, n: Integer;
  R: string;
begin
  n := Length(S);
  R := S;
  for i := 1 to n do
    R[i] := S[n - i + 1];
  ReverseString := R;
end;

function AnsiReverseString(const S: string): string;
begin
  AnsiReverseString := ReverseString(S);
end;

function DupeString(const S: string; N: Integer): string;
var
  i: Integer;
  R: string;
begin
  R := '';
  for i := 1 to N do
    R := R + S;
  DupeString := R;
end;

function LeftStr(const S: string; Count: Integer): string;
begin
  if Count <= 0 then
    LeftStr := ''
  else
    LeftStr := Copy(S, 1, Count);
end;

function RightStr(const S: string; Count: Integer): string;
begin
  if Count <= 0 then
    RightStr := ''
  else if Count >= Length(S) then
    RightStr := S
  else
    RightStr := Copy(S, Length(S) - Count + 1, Count);
end;

function MidStr(const S: string; Start, Count: Integer): string;
begin
  if (Count <= 0) or (Start > Length(S)) then
    MidStr := ''
  else
  begin
    if Start < 1 then
      Start := 1;
    MidStr := Copy(S, Start, Count);
  end;
end;

function PadLeft(const S: string; N: Integer): string;
begin
  if Length(S) < N then
    PadLeft := StringOfChar(' ', N - Length(S)) + S
  else
    PadLeft := S;
end;

function PadRight(const S: string; N: Integer): string;
begin
  if Length(S) < N then
    PadRight := S + StringOfChar(' ', N - Length(S))
  else
    PadRight := S;
end;

function PadCenter(const S: string; Len: Integer): string;
var
  R: string;
begin
  if Length(S) < Len then
  begin
    R := StringOfChar(' ', (Len div 2) - (Length(S) div 2)) + S;
    R := R + StringOfChar(' ', Len - Length(R));
    PadCenter := R;
  end
  else
    PadCenter := S;
end;

function AddChar(C: Char; const S: string; N: Integer): string;
begin
  if Length(S) < N then
    AddChar := StringOfChar(C, N - Length(S)) + S
  else
    AddChar := S;
end;

function AddCharR(C: Char; const S: string; N: Integer): string;
begin
  if Length(S) < N then
    AddCharR := S + StringOfChar(C, N - Length(S))
  else
    AddCharR := S;
end;

function StartsStr(const ASubText, AText: string): Boolean;
begin
  if Length(ASubText) > Length(AText) then
    StartsStr := False
  else
    StartsStr := Copy(AText, 1, Length(ASubText)) = ASubText;
end;

function EndsStr(const ASubText, AText: string): Boolean;
begin
  if Length(ASubText) > Length(AText) then
    EndsStr := False
  else
    EndsStr := Copy(AText, Length(AText) - Length(ASubText) + 1, Length(ASubText)) = ASubText;
end;

function StartsText(const ASubText, AText: string): Boolean;
begin
  StartsText := StartsStr(StrUpCase(ASubText), StrUpCase(AText));
end;

function EndsText(const ASubText, AText: string): Boolean;
begin
  EndsText := EndsStr(StrUpCase(ASubText), StrUpCase(AText));
end;

function AnsiStartsStr(const ASubText, AText: string): Boolean;
begin
  AnsiStartsStr := StartsStr(ASubText, AText);
end;

function AnsiEndsStr(const ASubText, AText: string): Boolean;
begin
  AnsiEndsStr := EndsStr(ASubText, AText);
end;

function AnsiStartsText(const ASubText, AText: string): Boolean;
begin
  AnsiStartsText := StartsText(ASubText, AText);
end;

function AnsiEndsText(const ASubText, AText: string): Boolean;
begin
  AnsiEndsText := EndsText(ASubText, AText);
end;

function ContainsStr(const AText, ASubText: string): Boolean;
begin
  ContainsStr := Pos(ASubText, AText) > 0;
end;

function ContainsText(const AText, ASubText: string): Boolean;
begin
  ContainsText := Pos(StrUpCase(ASubText), StrUpCase(AText)) > 0;
end;

function AnsiContainsStr(const AText, ASubText: string): Boolean;
begin
  AnsiContainsStr := ContainsStr(AText, ASubText);
end;

function AnsiContainsText(const AText, ASubText: string): Boolean;
begin
  AnsiContainsText := ContainsText(AText, ASubText);
end;

function PosEx(const SubStr, S: string; Offset: Integer = 1): Integer;
var
  p: Integer;
begin
  if (Offset < 1) or (Offset > Length(S)) or (SubStr = '') then
    PosEx := 0
  else
  begin
    p := Pos(SubStr, Copy(S, Offset, Length(S) - Offset + 1));
    if p > 0 then
      PosEx := p + Offset - 1
    else
      PosEx := 0;
  end;
end;

function RPosEx(const Substr, Source: string; Offs: Integer): Integer;
var
  i, n: Integer;
begin
  RPosEx := 0;
  n := Length(Substr);
  if (n = 0) or (n > Length(Source)) then
    exit;
  if Offs > Length(Source) - n + 1 then
    Offs := Length(Source) - n + 1;
  for i := Offs downto 1 do
    if Copy(Source, i, n) = Substr then
    begin
      RPosEx := i;
      exit;
    end;
end;

function RPos(const Substr, Source: string): Integer;
begin
  RPos := RPosEx(Substr, Source, Length(Source));
end;

function NPos(const C: string; S: string; N: Integer): Integer;
var
  i, p, k: Integer;
begin
  NPos := 0;
  if N < 1 then
    exit;
  k := 0;
  i := 1;
  while i <= Length(S) do
  begin
    p := PosEx(C, S, i);
    if p = 0 then
      exit;
    Inc(k);
    if k = N then
    begin
      NPos := p;
      exit;
    end;
    i := p + 1;
  end;
end;

function StuffString(const AText: string; AStart, ALength: Integer; const ASubText: string): string;
begin
  StuffString := Copy(AText, 1, AStart - 1) + ASubText +
    Copy(AText, AStart + ALength, Length(AText));
end;

function Copy2Symb(const S: string; Symb: Char): string;
var
  p: Integer;
begin
  p := Pos(Symb, S);
  if p = 0 then
    Copy2Symb := S
  else
    Copy2Symb := Copy(S, 1, p - 1);
end;

function Copy2SymbDel(var S: string; Symb: Char): string;
var
  p: Integer;
begin
  p := Pos(Symb, S);
  if p = 0 then
  begin
    Copy2SymbDel := S;
    S := '';
  end
  else
  begin
    Copy2SymbDel := Copy(S, 1, p - 1);
    Delete(S, 1, p);
  end;
end;

function Copy2Space(const S: string): string;
begin
  Copy2Space := Copy2Symb(S, ' ');
end;

function Copy2SpaceDel(var S: string): string;
begin
  Copy2SpaceDel := Copy2SymbDel(S, ' ');
end;

function DelSpace(const S: string): string;
begin
  DelSpace := DelChars(S, ' ');
end;

function DelSpace1(const S: string): string;
var
  i: Integer;
  R: string;
begin
  R := '';
  for i := 1 to Length(S) do
    if not ((S[i] = ' ') and (i > 1) and (S[i - 1] = ' ')) then
      R := R + S[i];
  DelSpace1 := R;
end;

function DelChars(const S: string; Chr: Char): string;
var
  i: Integer;
  R: string;
begin
  R := '';
  for i := 1 to Length(S) do
    if S[i] <> Chr then
      R := R + S[i];
  DelChars := R;
end;

function Tab2Space(const S: string; Numb: Byte): string;
var
  i: Integer;
  R: string;
begin
  R := '';
  for i := 1 to Length(S) do
    if S[i] = #9 then
      R := R + StringOfChar(' ', Numb)
    else
      R := R + S[i];
  Tab2Space := R;
end;

function ReplaceAll(const AText, AFromText, AToText: string; IgnoreCase: Boolean): string;
var
  R, Hay, Needle: string;
  i, n: Integer;
begin
  n := Length(AFromText);
  if n = 0 then
  begin
    ReplaceAll := AText;
    exit;
  end;
  if IgnoreCase then
  begin
    Hay := StrUpCase(AText);
    Needle := StrUpCase(AFromText);
  end
  else
  begin
    Hay := AText;
    Needle := AFromText;
  end;
  R := '';
  i := 1;
  while i <= Length(AText) do
  begin
    if (i + n - 1 <= Length(AText)) and (Copy(Hay, i, n) = Needle) then
    begin
      R := R + AToText;
      i := i + n;
    end
    else
    begin
      R := R + AText[i];
      Inc(i);
    end;
  end;
  ReplaceAll := R;
end;

function ReplaceStr(const AText, AFromText, AToText: string): string;
begin
  ReplaceStr := ReplaceAll(AText, AFromText, AToText, False);
end;

function ReplaceText(const AText, AFromText, AToText: string): string;
begin
  ReplaceText := ReplaceAll(AText, AFromText, AToText, True);
end;

function AnsiReplaceStr(const AText, AFromText, AToText: string): string;
begin
  AnsiReplaceStr := ReplaceAll(AText, AFromText, AToText, False);
end;

function AnsiReplaceText(const AText, AFromText, AToText: string): string;
begin
  AnsiReplaceText := ReplaceAll(AText, AFromText, AToText, True);
end;

function IndexStr(const AText: string; const AValues: array of string): Integer;
var
  i: Integer;
begin
  IndexStr := -1;
  for i := Low(AValues) to High(AValues) do
    if AValues[i] = AText then
    begin
      IndexStr := i;
      exit;
    end;
end;

function IndexText(const AText: string; const AValues: array of string): Integer;
var
  i: Integer;
begin
  IndexText := -1;
  for i := Low(AValues) to High(AValues) do
    if StrUpCase(AValues[i]) = StrUpCase(AText) then
    begin
      IndexText := i;
      exit;
    end;
end;

function AnsiIndexStr(const AText: string; const AValues: array of string): Integer;
begin
  AnsiIndexStr := IndexStr(AText, AValues);
end;

function AnsiIndexText(const AText: string; const AValues: array of string): Integer;
begin
  AnsiIndexText := IndexText(AText, AValues);
end;

function MatchStr(const AText: string; const AValues: array of string): Boolean;
begin
  MatchStr := IndexStr(AText, AValues) <> -1;
end;

function MatchText(const AText: string; const AValues: array of string): Boolean;
begin
  MatchText := IndexText(AText, AValues) <> -1;
end;

function AnsiMatchStr(const AText: string; const AValues: array of string): Boolean;
begin
  AnsiMatchStr := IndexStr(AText, AValues) <> -1;
end;

function AnsiMatchText(const AText: string; const AValues: array of string): Boolean;
begin
  AnsiMatchText := IndexText(AText, AValues) <> -1;
end;

function WordPosition(const N: Integer; const S: string; const WordDelims: TSysCharSet): Integer;
var
  i, count: Integer;
begin
  WordPosition := 0;
  count := 0;
  i := 1;
  while i <= Length(S) do
  begin
    while (i <= Length(S)) and (S[i] in WordDelims) do
      Inc(i);
    if i <= Length(S) then
    begin
      Inc(count);
      if count = N then
      begin
        WordPosition := i;
        exit;
      end;
    end;
    while (i <= Length(S)) and not (S[i] in WordDelims) do
      Inc(i);
  end;
end;

function WordCount(const S: string; const WordDelims: TSysCharSet): Integer;
var
  i, count: Integer;
begin
  count := 0;
  i := 1;
  while i <= Length(S) do
  begin
    while (i <= Length(S)) and (S[i] in WordDelims) do
      Inc(i);
    if i <= Length(S) then
      Inc(count);
    while (i <= Length(S)) and not (S[i] in WordDelims) do
      Inc(i);
  end;
  WordCount := count;
end;

function ExtractWord(N: Integer; const S: string; const WordDelims: TSysCharSet): string;
var
  i, start: Integer;
begin
  ExtractWord := '';
  start := WordPosition(N, S, WordDelims);
  if start = 0 then
    exit;
  i := start;
  while (i <= Length(S)) and not (S[i] in WordDelims) do
    Inc(i);
  ExtractWord := Copy(S, start, i - start);
end;

function IsEmptyStr(const S: string; const EmptyChars: TSysCharSet): Boolean;
var
  i: Integer;
begin
  IsEmptyStr := True;
  for i := 1 to Length(S) do
    if not (S[i] in EmptyChars) then
    begin
      IsEmptyStr := False;
      exit;
    end;
end;

function TrimLeftSet(const S: string; const CSet: TSysCharSet): string;
var
  i: Integer;
begin
  i := 1;
  while (i <= Length(S)) and (S[i] in CSet) do
    Inc(i);
  TrimLeftSet := Copy(S, i, Length(S));
end;

function TrimRightSet(const S: string; const CSet: TSysCharSet): string;
var
  i: Integer;
begin
  i := Length(S);
  while (i >= 1) and (S[i] in CSet) do
    Dec(i);
  TrimRightSet := Copy(S, 1, i);
end;

function TrimSet(const S: string; const CSet: TSysCharSet): string;
begin
  TrimSet := TrimRightSet(TrimLeftSet(S, CSet), CSet);
end;

function Numb2Dec(S: string; Base: Byte): Int64;
var
  i, d: Integer;
  R: Int64;
  c: Char;
begin
  R := 0;
  for i := 1 to Length(S) do
  begin
    c := UpCase(S[i]);
    if (c >= '0') and (c <= '9') then
      d := Ord(c) - Ord('0')
    else if (c >= 'A') and (c <= 'Z') then
      d := Ord(c) - Ord('A') + 10
    else
      d := Base;
    if d >= Base then
      break;
    R := R * Base + d;
  end;
  Numb2Dec := R;
end;

function Hex2Dec(const S: string): Integer;
var
  T: string;
begin
  T := S;
  if (T <> '') and (T[1] = '$') then
    Delete(T, 1, 1);
  Hex2Dec := Integer(Numb2Dec(T, 16));
end;

function Dec2Numb(N: Int64; Len, Base: Byte): string;
const
  DigitChars = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
var
  R: string;
begin
  R := '';
  repeat
    R := DigitChars[(N mod Base) + 1] + R;
    N := N div Base;
  until N = 0;
  while Length(R) < Len do
    R := '0' + R;
  Dec2Numb := R;
end;

function IntToBin(Value: Int64; Digits: Integer): string;
var
  R: string;
  i: Integer;
begin
  R := StringOfChar('0', Digits);
  for i := Digits downto 1 do
  begin
    if (Value and 1) <> 0 then
      R[i] := '1';
    Value := Value shr 1;
  end;
  IntToBin := R;
end;

function IntToRoman(Value: Integer): string;
const
  Arabics: array[1..13] of Integer = (1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1);
  Romans: array[1..13] of string = ('M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I');
var
  i: Integer;
  R: string;
begin
  R := '';
  for i := 1 to 13 do
    while Value >= Arabics[i] do
    begin
      R := R + Romans[i];
      Value := Value - Arabics[i];
    end;
  IntToRoman := R;
end;

function RomanValue(c: Char): Integer;
begin
  case UpCase(c) of
    'I': RomanValue := 1;
    'V': RomanValue := 5;
    'X': RomanValue := 10;
    'L': RomanValue := 50;
    'C': RomanValue := 100;
    'D': RomanValue := 500;
    'M': RomanValue := 1000;
  else
    RomanValue := 0;
  end;
end;

function RomanToInt(const S: string): Integer;
var
  i, v, nextv, total: Integer;
begin
  total := 0;
  for i := 1 to Length(S) do
  begin
    v := RomanValue(S[i]);
    if i < Length(S) then
      nextv := RomanValue(S[i + 1])
    else
      nextv := 0;
    if v < nextv then
      total := total - v
    else
      total := total + v;
  end;
  RomanToInt := total;
end;

begin
end.
