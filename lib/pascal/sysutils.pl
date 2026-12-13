unit SysUtils;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }
{$MINFPCONSTPREC 64} { real literals are Doubles here, as the code was written for. }

interface

type
  TReplaceFlag = (rfReplaceAll, rfIgnoreCase);
  TReplaceFlags = set of TReplaceFlag;
  TFloatFormat = (ffGeneral, ffExponent, ffFixed, ffNumber, ffCurrency);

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
// FloatToStrF: Free Pascal's, with its default format settings.
function FloatToStrF(Value: Double; Fmt: TFloatFormat; Precision, Digits: Integer): string;
function CurrToStr(Value: Currency): string;
function StrToCurr(const S: string): Currency;
function StrToCurrDef(const S: string; ADefault: Currency): Currency;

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
// FormatDateTime takes Free Pascal's format letters (d..dddddd, m..mmmm, yy,
// yyyy, h, hh, n, nn, s, ss, z, zzz, t, tt, c, am/pm, a/p, ampm, quoted
// text) with its default settings: dates as d-m-yy, times as hh:nn:ss.
function FormatDateTime(const FormatStr: string; DateTime: TDateTime): string;
function DateToStr(DateTime: TDateTime): string;
function TimeToStr(DateTime: TDateTime): string;
function DateTimeToStr(DateTime: TDateTime): string;
// Sleep pauses for the given milliseconds, as Free Pascal's; ^C still
// interrupts it (it is Crt's Delay).
procedure Sleep(Milliseconds: Cardinal);

implementation

procedure Sleep(Milliseconds: Cardinal);
begin
  Delay(Milliseconds);
end;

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

function FDTLongMonth(M: Integer): string;
begin
  case M of
    1: FDTLongMonth := 'January';    2: FDTLongMonth := 'February';
    3: FDTLongMonth := 'March';      4: FDTLongMonth := 'April';
    5: FDTLongMonth := 'May';        6: FDTLongMonth := 'June';
    7: FDTLongMonth := 'July';       8: FDTLongMonth := 'August';
    9: FDTLongMonth := 'September';  10: FDTLongMonth := 'October';
    11: FDTLongMonth := 'November';  12: FDTLongMonth := 'December';
  else
    FDTLongMonth := '';
  end;
end;

function FDTLongDay(W: Integer): string;
begin
  case W of
    1: FDTLongDay := 'Sunday';    2: FDTLongDay := 'Monday';
    3: FDTLongDay := 'Tuesday';   4: FDTLongDay := 'Wednesday';
    5: FDTLongDay := 'Thursday';  6: FDTLongDay := 'Friday';
    7: FDTLongDay := 'Saturday';
  else
    FDTLongDay := '';
  end;
end;

function FDTPad(N, Width: Integer): string;
var
  R: string;
begin
  R := IntToStr(N);
  while Length(R) < Width do
    R := '0' + R;
  FDTPad := R;
end;

// Free Pascal's FormatDateTime: a letter that repeats is one token; an m
// right after an h token is minutes; other characters are copied, letters
// in capitals, as Free Pascal does.
function FDTFormat(const Fmt: string; DateTime: TDateTime; Clock12: Boolean): string;
var
  Res, U: string;
  i, k, n, Len, Hour: Integer;
  c, q, LastTok: Char;
  Yr, Mon, Dy, Hr, Mn, Sc, Msc: Word;
begin
  Res := '';
  DecodeDate(DateTime, Yr, Mon, Dy);
  DecodeTime(DateTime, Hr, Mn, Sc, Msc);
  Hour := Hr;
  if Clock12 then
  begin
    Hour := Hr mod 12;
    if Hour = 0 then
      Hour := 12;
  end;
  Len := Length(Fmt);
  i := 1;
  LastTok := ' ';
  while i <= Len do
  begin
    c := UpCase(Fmt[i]);
    if (c = '''') or (c = '"') then
    begin
      q := Fmt[i];
      Inc(i);
      while (i <= Len) and (Fmt[i] <> q) do
      begin
        Res := Res + Fmt[i];
        Inc(i);
      end;
      Inc(i);
    end
    else if c = 'A' then
    begin
      U := UpperCase(Copy(Fmt, i, 5));
      if Copy(U, 1, 4) = 'AMPM' then
      begin
        if Hr < 12 then Res := Res + 'AM' else Res := Res + 'PM';
        i := i + 4;
      end
      else if U = 'AM/PM' then
      begin
        if Hr < 12 then Res := Res + Copy(Fmt, i, 2) else Res := Res + Copy(Fmt, i + 3, 2);
        i := i + 5;
      end
      else if Copy(U, 1, 3) = 'A/P' then
      begin
        if Hr < 12 then Res := Res + Fmt[i] else Res := Res + Fmt[i + 2];
        i := i + 3;
      end
      else
      begin
        Res := Res + c;
        Inc(i);
      end;
    end
    else if c = '/' then
    begin
      Res := Res + '-';
      Inc(i);
    end
    else if (c = ' ') or (c = 'C') or (c = 'D') or (c = 'H') or (c = 'M') or (c = 'N') or
            (c = 'S') or (c = 'T') or (c = 'Y') or (c = 'Z') then
    begin
      n := 1;
      while (i + n <= Len) and (UpCase(Fmt[i + n]) = c) do
        Inc(n);
      i := i + n;
      case c of
        ' ':
          for k := 1 to n do
            Res := Res + ' ';
        'C':
          begin
            Res := Res + FDTFormat('d/m/yy', DateTime, Clock12);
            if Frac(DateTime) <> 0 then
              Res := Res + ' ' + FDTFormat('hh:nn:ss', DateTime, Clock12);
          end;
        'D':
          case n of
            1: Res := Res + IntToStr(Dy);
            2: Res := Res + FDTPad(Dy, 2);
            3: Res := Res + Copy(FDTLongDay(DayOfWeek(DateTime)), 1, 3);
            4: Res := Res + FDTLongDay(DayOfWeek(DateTime));
            5: Res := Res + FDTFormat('d/m/yy', DateTime, Clock12);
          else
            Res := Res + FDTFormat('dd" "mmmm" "yyyy', DateTime, Clock12);
          end;
        'Y':
          if n <= 2 then
            Res := Res + FDTPad(Yr mod 100, 2)
          else
            Res := Res + FDTPad(Yr, 4);
        'M':
          if LastTok = 'H' then
          begin
            if n = 1 then Res := Res + IntToStr(Mn) else Res := Res + FDTPad(Mn, 2);
          end
          else
            case n of
              1: Res := Res + IntToStr(Mon);
              2: Res := Res + FDTPad(Mon, 2);
              3: Res := Res + Copy(FDTLongMonth(Mon), 1, 3);
            else
              Res := Res + FDTLongMonth(Mon);
            end;
        'H':
          if n = 1 then Res := Res + IntToStr(Hour) else Res := Res + FDTPad(Hour, 2);
        'N':
          if n = 1 then Res := Res + IntToStr(Mn) else Res := Res + FDTPad(Mn, 2);
        'S':
          if n = 1 then Res := Res + IntToStr(Sc) else Res := Res + FDTPad(Sc, 2);
        'Z':
          if n = 1 then Res := Res + IntToStr(Msc) else Res := Res + FDTPad(Msc, 3);
        'T':
          if n = 1 then
            Res := Res + FDTFormat('hh:nn', DateTime, Clock12)
          else
            Res := Res + FDTFormat('hh:nn:ss', DateTime, Clock12);
      end;
      LastTok := c;
    end
    else
    begin
      Res := Res + c;
      Inc(i);
    end;
  end;
  FDTFormat := Res;
end;

function FormatDateTime(const FormatStr: string; DateTime: TDateTime): string;
var
  i, Len: Integer;
  q: Char;
  U: string;
  Clock12: Boolean;
begin
  if FormatStr = '' then
  begin
    FormatDateTime := FDTFormat('c', DateTime, False);
    Exit;
  end;
  // A 12-hour clock when the format has am/pm, a/p or ampm outside quotes.
  Clock12 := False;
  Len := Length(FormatStr);
  i := 1;
  while i <= Len do
  begin
    if (FormatStr[i] = '''') or (FormatStr[i] = '"') then
    begin
      q := FormatStr[i];
      Inc(i);
      while (i <= Len) and (FormatStr[i] <> q) do
        Inc(i);
    end
    else if UpCase(FormatStr[i]) = 'A' then
    begin
      U := UpperCase(Copy(FormatStr, i, 5));
      if (Copy(U, 1, 4) = 'AMPM') or (U = 'AM/PM') or (Copy(U, 1, 3) = 'A/P') then
        Clock12 := True;
    end;
    Inc(i);
  end;
  FormatDateTime := FDTFormat(FormatStr, DateTime, Clock12);
end;

function DateToStr(DateTime: TDateTime): string;
begin
  DateToStr := FormatDateTime('ddddd', DateTime);
end;

function TimeToStr(DateTime: TDateTime): string;
begin
  TimeToStr := FormatDateTime('tt', DateTime);
end;

function DateTimeToStr(DateTime: TDateTime): string;
begin
  DateTimeToStr := FormatDateTime('c', DateTime);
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

// A Currency's exact value with no trailing zeros: 3.25 is '3.25', 100 is
// '100'.
function CurrToStr(Value: Currency): string;
var
  T: string;
begin
  Str(Value:0:4, T);
  while T[Length(T)] = '0' do
    Delete(T, Length(T), 1);
  if T[Length(T)] = '.' then
    Delete(T, Length(T), 1);
  CurrToStr := T;
end;

function StrToCurr(const S: string): Currency;
var
  R: Real;
begin
  R := 0.0;
  if not TryStrToFloat(S, R) then
    raise EConvertError.Create('''' + S + ''' is not a valid floating point value');
  StrToCurr := R;
end;

function StrToCurrDef(const S: string; ADefault: Currency): Currency;
var
  R: Real;
begin
  R := 0.0;
  if TryStrToFloat(S, R) then
    StrToCurrDef := R
  else
    StrToCurrDef := ADefault;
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


function FloatToStrF(Value: Double; Fmt: TFloatFormat; Precision, Digits: Integer): string;
begin
  FloatToStrF := __pas_float_to_str_f(Value, Ord(Fmt), Precision, Digits);
end;

end.
