unit SysUtils;

interface

type
  TReplaceFlag = (rfReplaceAll, rfIgnoreCase);
  TReplaceFlags = set of TReplaceFlag;

// --- String Manipulation ---
function UpperCase(S: string): string;
function LowerCase(S: string): string;
{override builtin: Trim}
function Trim(S: string): string;
function TrimLeft(S: string): string;
function TrimRight(S: string): string;
function QuotedStr(S: string): string; // Simplified: Doesn't handle internal quotes
function StringReplace(const S, OldPattern, NewPattern: string;
  Flags: TReplaceFlags): string;

// --- File System ---
// FileExists is provided as a VM builtin.
function ExpandFileName(const FileName: string): string;
function ExtractFilePath(const FileName: string): string;
function IncludeTrailingPathDelimiter(const S: string): string;
function ExcludeTrailingPathDelimiter(const S: string): string;

// --- Environment ---
function GetEnvironmentVariable(const Name: string): string;

// --- Conversions ---
// IntToStr is provided as a VM builtin.
// StrToInt, StrToInt64 and StrToFloat raise on a string that is not a number
// (catch it with try..except); the Def and Try forms never raise. Blanks
// around the number are allowed, and '$FF' is hexadecimal.
function TryStrToInt(const S: string; var Value: Integer): Boolean;
function TryStrToInt64(const S: string; var Value: Int64): Boolean;
function TryStrToFloat(const S: string; var Value: Real): Boolean;
function StrToInt(const S: string): Integer;
function StrToInt64(const S: string): Int64;
function StrToIntDef(const S: string; ADefault: Integer): Integer;
function StrToInt64Def(const S: string; ADefault: Int64): Int64;
function StrToFloat(const S: string): Real;
function StrToFloatDef(const S: string; ADefault: Real): Real;
function FloatToStr(Value: Real): string;

// --- Comparisons and tests ---
// SameText compares without regard to case. IsNaN and IsInfinite (Math in
// Free Pascal) are here so a program needs no uses clause for them.
function SameText(const S1, S2: string): Boolean;
function IsNaN(Value: Real): Boolean;
function IsInfinite(Value: Real): Boolean;
// IsZero and SameValue (Free Pascal's Math unit): an Epsilon of 0 means
// 1E-12, Free Pascal's tolerance for Double.
function IsZero(A: Real; Epsilon: Real = 0): Boolean;
function SameValue(A, B: Real; Epsilon: Real = 0): Boolean;
function IntToHex(Value: Int64; Digits: Integer): string;
function GetTempDir(Global: Boolean = True): string;
function DeleteFile(const FileName: string): Boolean;
// BoolToStr(B) is '-1' or '0', as in Free Pascal; BoolToStr(B, True) is
// 'True' or 'False'. StrToBool takes those, and 'Yes'/'No', any case, or a
// number (0 is False); anything else raises EConvertError.
function BoolToStr(B: Boolean; UseBoolStrs: Boolean = False): string;
function StrToBool(const S: string): Boolean;

// --- Date/Time ---
// A TDateTime is days since 30 December 1899, the time of day its fraction,
// as in Free Pascal. The clock has hundredths of a second.
type
  TDateTime = Double;
  TSystemTime = record
    Year, Month, Day, DayOfWeek: Word;
    Hour, Minute, Second, MilliSecond: Word;
  end;

function EncodeDate(Year, Month, Day: Word): TDateTime;
function EncodeTime(Hour, Min, Sec, MSec: Word): TDateTime;
procedure DecodeDate(const DateTime: TDateTime; var Year, Month, Day: Word);
procedure DecodeTime(const DateTime: TDateTime; var Hour, Min, Sec, MSec: Word);
function DayOfWeek(DateTime: TDateTime): Integer;
function Now: TDateTime;
function Date: TDateTime;
function Time: TDateTime;
procedure GetLocalTime(var SystemTime: TSystemTime);

implementation

// --- Date/Time ---

function EncodeDate(Year, Month, Day: Word): TDateTime;
var
  c, ya, y, m: Integer;
begin
  y := Year;
  m := Month;
  if m > 2 then
    m := m - 3
  else
  begin
    m := m + 9;
    y := y - 1;
  end;
  c := y div 100;
  ya := y - 100 * c;
  EncodeDate := (146097 * c) div 4 + (1461 * ya) div 4 + (153 * m + 2) div 5 + Day - 693900;
end;

function EncodeTime(Hour, Min, Sec, MSec: Word): TDateTime;
begin
  EncodeTime := (Hour * 3600000.0 + Min * 60000.0 + Sec * 1000.0 + MSec) / 86400000.0;
end;

procedure DecodeDate(const DateTime: TDateTime; var Year, Month, Day: Word);
var
  j, c, d, m, y: Int64;
begin
  j := (Trunc(DateTime) + 693900) * 4 - 1;
  c := j div 146097;
  j := j - 146097 * c;
  d := j div 4;
  j := (d * 4 + 3) div 1461;
  d := (d * 4 + 7 - 1461 * j) div 4;
  m := (5 * d - 3) div 153;
  d := (5 * d + 2 - 153 * m) div 5;
  y := 100 * c + j;
  if m < 10 then
    m := m + 3
  else
  begin
    m := m - 9;
    y := y + 1;
  end;
  Year := Word(y);
  Month := Word(m);
  Day := Word(d);
end;

procedure DecodeTime(const DateTime: TDateTime; var Hour, Min, Sec, MSec: Word);
var
  ms: Int64;
begin
  ms := Round(Abs(Frac(DateTime)) * 86400000.0);
  Hour := Word(ms div 3600000);
  ms := ms mod 3600000;
  Min := Word(ms div 60000);
  ms := ms mod 60000;
  Sec := Word(ms div 1000);
  MSec := Word(ms mod 1000);
end;

function DayOfWeek(DateTime: TDateTime): Integer;
begin
  DayOfWeek := 1 + (Abs(Trunc(DateTime) - 1) mod 7);
end;

function Now: TDateTime;
var
  y, mo, d, dow, h, mi, s, hs: Word;
begin
  GetDate(y, mo, d, dow);
  GetTime(h, mi, s, hs);
  Now := EncodeDate(y, mo, d) + EncodeTime(h, mi, s, hs * 10);
end;

function Date: TDateTime;
begin
  Date := Trunc(Now());
end;

function Time: TDateTime;
begin
  Time := Frac(Now());
end;

procedure GetLocalTime(var SystemTime: TSystemTime);
var
  dow, hs: Word;
begin
  GetDate(SystemTime.Year, SystemTime.Month, SystemTime.Day, dow);
  GetTime(SystemTime.Hour, SystemTime.Minute, SystemTime.Second, hs);
  SystemTime.DayOfWeek := dow;
  SystemTime.MilliSecond := hs * 10;
end;

// --- Environment ---

// The value of environment variable Name, or '' when it is not set.
function GetEnvironmentVariable(const Name: string): string;
begin
  GetEnvironmentVariable := GetEnv(Name);
end;

// --- Conversions ---

function TryStrToInt64(const S: string; var Value: Int64): Boolean;
var
  T: string;
  N: Int64;
  Code, I, Digit: Integer;
begin
  T := Trim(S);
  N := 0;
  Code := 1;
  if (Length(T) > 1) and (T[1] = '$') then
  begin
    // Hexadecimal, as in '$FF'.
    Code := 0;
    for I := 2 to Length(T) do
    begin
      Digit := Pos(UpCase(T[I]), '0123456789ABCDEF') - 1;
      if (Digit < 0) or (I > 17) then
        Code := I
      else
        N := N * 16 + Digit;
    end;
  end
  else if Length(T) > 0 then
    Val(T, N, Code);
  if Code = 0 then
    Value := N;
  TryStrToInt64 := Code = 0;
end;

function TryStrToInt(const S: string; var Value: Integer): Boolean;
var
  N: Int64;
begin
  N := 0;
  if TryStrToInt64(S, N) and (N >= -2147483648) and (N <= 2147483647) then
  begin
    Value := Integer(N);
    TryStrToInt := True;
  end
  else
    TryStrToInt := False;
end;

function TryStrToFloat(const S: string; var Value: Real): Boolean;
var
  T: string;
  R: Real;
  Code: Integer;
begin
  T := Trim(S);
  R := 0.0;
  Code := 1;
  if Length(T) > 0 then
    Val(T, R, Code);
  if Code = 0 then
    Value := R;
  TryStrToFloat := Code = 0;
end;

function StrToInt64(const S: string): Int64;
var
  N: Int64;
begin
  N := 0;
  if not TryStrToInt64(S, N) then
    raise EConvertError.Create('''' + S + ''' is not a valid integer value');
  StrToInt64 := N;
end;

function StrToInt(const S: string): Integer;
var
  N: Integer;
begin
  N := 0;
  if not TryStrToInt(S, N) then
    raise EConvertError.Create('''' + S + ''' is not a valid integer value');
  StrToInt := N;
end;

function StrToInt64Def(const S: string; ADefault: Int64): Int64;
var
  N: Int64;
begin
  N := 0;
  if TryStrToInt64(S, N) then
    StrToInt64Def := N
  else
    StrToInt64Def := ADefault;
end;

function StrToIntDef(const S: string; ADefault: Integer): Integer;
var
  N: Integer;
begin
  N := 0;
  if TryStrToInt(S, N) then
    StrToIntDef := N
  else
    StrToIntDef := ADefault;
end;

function StrToFloat(const S: string): Real;
var
  R: Real;
begin
  R := 0.0;
  if not TryStrToFloat(S, R) then
    raise EConvertError.Create('''' + S + ''' is not a valid floating point value');
  StrToFloat := R;
end;

function StrToFloatDef(const S: string; ADefault: Real): Real;
var
  R: Real;
begin
  R := 0.0;
  if TryStrToFloat(S, R) then
    StrToFloatDef := R
  else
    StrToFloatDef := ADefault;
end;

// The shortest decimal text that reads back as Value, to 15 digits: 2.5 is
// '2.5' and 3.0 is '3'.
function FloatToStr(Value: Real): string;
begin
  FloatToStr := Format('%.15g', [Value]);
end;

function SameText(const S1, S2: string): Boolean;
begin
  SameText := UpperCase(S1) = UpperCase(S2);
end;

// A NaN is the one value that is not equal to itself.
function IsNaN(Value: Real): Boolean;
begin
  IsNaN := Value <> Value;
end;

// Infinity less itself is a NaN; a finite value less itself is zero.
function IsInfinite(Value: Real): Boolean;
var
  D: Real;
begin
  D := Value - Value;
  IsInfinite := (Value = Value) and (D <> D);
end;

function IsZero(A: Real; Epsilon: Real = 0): Boolean;
begin
  if Epsilon = 0 then
    Epsilon := 1E-12;
  IsZero := Abs(A) <= Epsilon;
end;

// With no Epsilon the tolerance scales with the smaller magnitude, never
// below 1E-12, as Free Pascal's SameValue does.
function SameValue(A, B: Real; Epsilon: Real = 0): Boolean;
var
  M: Real;
begin
  if Epsilon = 0 then
  begin
    M := Abs(A);
    if Abs(B) < M then
      M := Abs(B);
    Epsilon := M * 1E-12;
    if Epsilon < 1E-12 then
      Epsilon := 1E-12;
  end;
  if A > B then
    SameValue := (A - B) <= Epsilon
  else
    SameValue := (B - A) <= Epsilon;
end;

function IntToHex(Value: Int64; Digits: Integer): string;
{ Value in upper-case hexadecimal, at least Digits digits. A negative value
  is its two's complement: 32-bit when it fits a LongInt, as Free Pascal's
  LongInt overload gives, 64-bit otherwise. }
var
  Width: Integer;
begin
  if Value < -2147483648 then
    Width := 16
  else if Value < 0 then begin
    Width := 8;
    Value := Value + 4294967296;
  end
  else begin
    Width := 1;
    while (Width < 16) and ((Value shr (4 * Width)) <> 0) do
      Width := Width + 1;
  end;
  if Digits > Width then
    Width := Digits;
  IntToHex := HexStr(Value, Width);
end;

function GetTempDir(Global: Boolean = True): string;
{ The directory for temporary files, with a trailing delimiter: $TMPDIR,
  or /tmp/. }
var
  Dir: string;
begin
  Dir := GetEnv('TMPDIR');
  if Dir = '' then
    Dir := '/tmp';
  GetTempDir := IncludeTrailingPathDelimiter(Dir);
end;

function DeleteFile(const FileName: string): Boolean;
{ Removes the file; False when it does not exist or cannot be removed. }
var
  F: File;
begin
  if not FileExists(FileName) then
  begin
    DeleteFile := False;
    Exit;
  end;
  Assign(F, FileName);
  Erase(F);
  DeleteFile := (IOResult = 0) and not FileExists(FileName);
end;

function BoolToStr(B: Boolean; UseBoolStrs: Boolean = False): string;
begin
  if UseBoolStrs then
  begin
    if B then BoolToStr := 'True' else BoolToStr := 'False';
  end
  else
  begin
    if B then BoolToStr := '-1' else BoolToStr := '0';
  end;
end;

function StrToBool(const S: string): Boolean;
var
  U: string;
  N: Int64;
begin
  U := UpperCase(Trim(S));
  if (U = 'TRUE') or (U = 'YES') then
    StrToBool := True
  else if (U = 'FALSE') or (U = 'NO') then
    StrToBool := False
  else if TryStrToInt64(U, N) then
    StrToBool := N <> 0
  else
    raise EConvertError.Create('''' + S + ''' is not a valid boolean value');
end;

// --- String Manipulation ---

function UpperCase(S: string): string;
var
  I: Integer;
  Res: string;
begin
  SetLength(Res, Length(S)); // Assumes SetLength exists or string assignment pre-allocates
  if Length(S) > 0 then
  begin
    for I := 1 to Length(S) do
    begin
      // Use built-in UpCase which works on single chars
      // Note: pscal's UpCase returns CHAR, need conversion if Res[I] assignment expects CHAR
      // Assuming direct string indexing works and assigns CHAR implicitly, OR
      // that UpCase returns a single-char string (less likely standard).
      // Let's assume we need Ord/Chr if UpCase returns CHAR.
      // Simpler approach if assignment handles it: Res[I] := UpCase(S[I]);
      // Safer approach:
      if (S[I] >= 'a') and (S[I] <= 'z') then
         Res[I] := Chr(Ord(S[I]) - 32) // Basic ASCII conversion
      else
         Res[I] := S[I];
    end;
  end
  else
    Res := '';

  UpperCase := Res;
end;

function LowerCase(S: string): string;
var
  I: Integer;
  Res: string;
begin
  SetLength(Res, Length(S)); // Assumption
   if Length(S) > 0 then
   begin
     for I := 1 to Length(S) do
     begin
       if (S[I] >= 'A') and (S[I] <= 'Z') then
          Res[I] := Chr(Ord(S[I]) + 32) // Basic ASCII conversion
       else
          Res[I] := S[I];
     end;
   end
   else
     Res := '';

  LowerCase := Res;
end;

function TrimLeft(S: string): string;
var
  First, Len: Integer;
begin
  Len := Length(S);
  First := 1;
  while First <= Len do
  begin
    if S[First] <> ' ' then
      break;
    Inc(First);
  end;
  if First > Len then
    TrimLeft := ''
  else
    TrimLeft := Copy(S, First, Len - First + 1);
end;

function TrimRight(S: string): string;
var
  Last: Integer;
begin
  Last := Length(S);
  while Last > 0 do
  begin
    if S[Last] <> ' ' then
      break;
    Dec(Last);
  end;
  if Last < 1 then
    TrimRight := ''
  else
    TrimRight := Copy(S, 1, Last);
end;

{override builtin: Trim}
function Trim(S: string): string;
var
  First, Last, Len: Integer;
begin
  Len := Length(S);
  First := 1;
  // Find first non-space character
  while First <= Len do
  begin
    if S[First] <> ' ' then
      break;
    Inc(First);
  end;

  // Find last non-space character
  Last := Len;
  while Last >= First do
  begin
    if S[Last] <> ' ' then
      break;
    Dec(Last);
  end;

  if First > Last then // String was all spaces or empty
    Trim := ''
  else
    Trim := Copy(S, First, Last - First + 1); // Use built-in Copy
end;

// Simplified QuotedStr - doesn't handle doubling internal quotes
function QuotedStr(S: string): string;
begin
  QuotedStr := '''' + S + ''''; // Basic concatenation
end;

function StringReplace(const S, OldPattern, NewPattern: string;
  Flags: TReplaceFlags): string;
var
  SourceLen, PatternLen: Integer;
  I: Integer;
  Buffer, Slice, PatternToMatch: string;
  DoReplaceAll, DoIgnoreCase: Boolean;
begin
  PatternLen := Length(OldPattern);
  SourceLen := Length(S);

  if PatternLen = 0 then
  begin
    StringReplace := S;
    exit;
  end;

  DoReplaceAll := rfReplaceAll in Flags;
  DoIgnoreCase := rfIgnoreCase in Flags;

  if DoIgnoreCase then
    PatternToMatch := LowerCase(OldPattern)
  else
    PatternToMatch := OldPattern;

  Buffer := '';
  I := 1;

  while I <= SourceLen do
  begin
    Slice := Copy(S, I, PatternLen);

    if DoIgnoreCase then
    begin
      if LowerCase(Slice) = PatternToMatch then
      begin
        Buffer := Buffer + NewPattern;
        Inc(I, PatternLen);
        if not DoReplaceAll then
        begin
          Buffer := Buffer + Copy(S, I, SourceLen - I + 1);
          StringReplace := Buffer;
          exit;
        end;
        continue;
      end;
    end
    else if Slice = PatternToMatch then
    begin
      Buffer := Buffer + NewPattern;
      Inc(I, PatternLen);
      if not DoReplaceAll then
      begin
        Buffer := Buffer + Copy(S, I, SourceLen - I + 1);
        StringReplace := Buffer;
        exit;
      end;
      continue;
    end;

    Buffer := Buffer + S[I];
    Inc(I);
  end;

  StringReplace := Buffer;
end;


// --- Other sections would go here ---

function IncludeTrailingPathDelimiter(const S: string): string;
begin
  if Length(S) = 0 then
    IncludeTrailingPathDelimiter := '/'
  else if (S[Length(S)] = '/') or (S[Length(S)] = '\') then
    IncludeTrailingPathDelimiter := S
  else
    IncludeTrailingPathDelimiter := S + '/';
end;

function ExcludeTrailingPathDelimiter(const S: string): string;
var
  L: Integer;
begin
  L := Length(S);
  while (L > 1) and ((S[L] = '/') or (S[L] = '\')) do
    Dec(L);
  ExcludeTrailingPathDelimiter := Copy(S, 1, L);
end;

function ExtractFilePath(const FileName: string): string;
var
  L: Integer;
begin
  L := Length(FileName);
  while (L > 0) and (FileName[L] <> '/') and (FileName[L] <> '\') do
    Dec(L);
  if L = 0 then
    ExtractFilePath := ''
  else
    ExtractFilePath := Copy(FileName, 1, L);
end;

function ExpandFileName(const FileName: string): string;
var
  base: string;
begin
  if Length(FileName) = 0 then
  begin
    ExpandFileName := GetCurrentDir;
    exit;
  end;
  if (FileName[1] = '/') or (FileName[1] = '\') then
  begin
    ExpandFileName := FileName;
    exit;
  end;
  if (Length(FileName) >= 2) and (FileName[2] = ':') then
  begin
    ExpandFileName := FileName;
    exit;
  end;
  base := IncludeTrailingPathDelimiter(GetCurrentDir);
  ExpandFileName := base + FileName;
end;

end.
