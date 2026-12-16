unit SysUtils;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }
{$MINFPCONSTPREC 64} { real literals are Doubles here, as the code was written for. }

interface

type
  TReplaceFlag = (rfReplaceAll, rfIgnoreCase);
  TReplaceFlags = set of TReplaceFlag;
  TFloatFormat = (ffGeneral, ffExponent, ffFixed, ffNumber, ffCurrency);
  TStringArray = array of string;
  TCharArray = array of Char;

  { Free Pascal's TVarRec, an element of an `array of const` parameter.
    Free Pascal's is a variant record; here each kind has a field of its
    own, so only the one VType names holds the argument. }
  _TVRExt = ^Double;
  _TVRShort = ^ShortString;
  _TVRInt64 = ^Int64;
  _TVRQWord = ^QWord;
  _TVRCurr = ^Currency;
  TVarRec = record
    VType: Integer;
    VInteger: Longint;
    VBoolean: Boolean;
    VChar: Char;
    VWideChar: Char;
    VExtended: _TVRExt;
    VString: _TVRShort;
    VPointer: Pointer;
    VPChar: PChar;
    VAnsiString: AnsiString;
    VCurrency: _TVRCurr;
    VWideString: AnsiString;
    VInt64: _TVRInt64;
    VUnicodeString: AnsiString;
    VQWord: _TVRQWord;
  end;
  PVarRec = ^TVarRec;

const
  vtInteger = 0;
  vtBoolean = 1;
  vtChar = 2;
  vtExtended = 3;
  vtString = 4;
  vtPointer = 5;
  vtPChar = 6;
  vtObject = 7;
  vtClass = 8;
  vtWideChar = 9;
  vtPWideChar = 10;
  vtAnsiString = 11;
  vtCurrency = 12;
  vtVariant = 13;
  vtInterface = 14;
  vtWideString = 15;
  vtInt64 = 16;
  vtQWord = 17;
  vtUnicodeString = 18;

type

  { Free Pascal's TFormatSettings. DefaultFormatSettings starts with fpc's
    values; FloatToStr, FloatToStrF, CurrToStr, StrToFloat, Format,
    FormatFloat and the date and time routines follow it, and each takes a
    TFormatSettings of its own as a last argument too. }
  TFormatSettings = record
    CurrencyFormat: Byte;
    NegCurrFormat: Byte;
    ThousandSeparator: Char;
    DecimalSeparator: Char;
    CurrencyDecimals: Byte;
    DateSeparator: Char;
    TimeSeparator: Char;
    ListSeparator: Char;
    CurrencyString: string;
    ShortDateFormat: string;
    LongDateFormat: string;
    TimeAMString: string;
    TimePMString: string;
    ShortTimeFormat: string;
    LongTimeFormat: string;
    ShortMonthNames: array[1..12] of string;
    LongMonthNames: array[1..12] of string;
    ShortDayNames: array[1..7] of string;
    LongDayNames: array[1..7] of string;
    TwoDigitYearCenturyWindow: Word;
  end;
  PFormatSettings = ^TFormatSettings;

var
  DefaultFormatSettings: TFormatSettings;

// --- String Manipulation ---
function UpperCase(S: string): string;
function LowerCase(S: string): string;
// The Ansi forms change the ASCII letters, as Free Pascal does with no
// widestring manager installed.
function AnsiUpperCase(const S: string): string;
function AnsiLowerCase(const S: string): string;
function AnsiSameText(const S1, S2: string): Boolean;
function AnsiSameStr(const S1, S2: string): Boolean;
{override builtin: Trim}
function Trim(S: string): string;
function TrimLeft(S: string): string;
function TrimRight(S: string): string;
function QuotedStr(S: string): string; // S in single quotes, each ' doubled
function AnsiQuotedStr(const S: string; Quote: Char): string;
function StringReplace(const S, OldPattern, NewPattern: string;
  Flags: TReplaceFlags): string;

// --- File System ---
// FileExists is provided as a VM builtin (False for a directory).
function DirectoryExists(const Directory: string): Boolean;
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
function TryStrToFloat(const S: string; var Value: Real; FS: PFormatSettings = nil): Boolean;
function StrToInt(const S: string): Integer;
function StrToInt64(const S: string): Int64;
function StrToIntDef(const S: string; ADefault: Integer): Integer;
function StrToInt64Def(const S: string; ADefault: Int64): Int64;
function StrToFloat(const S: string; FS: PFormatSettings = nil): Real;
function StrToFloatDef(const S: string; ADefault: Real; FS: PFormatSettings = nil): Real;
function FloatToStr(Value: Real; FS: PFormatSettings = nil): string;
function FloatToStrF(Value: Double; Fmt: TFloatFormat; Precision, Digits: Integer; FS: PFormatSettings = nil): string;
function CurrToStr(Value: Currency; FS: PFormatSettings = nil): string;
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
// IntToHex of an Int64 argument (the compiler calls it): 64-bit two's complement.
function _IntToHex64(Value: Int64; Digits: Integer): string;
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
function FormatDateTime(const FormatStr: string; DateTime: TDateTime; FS: PFormatSettings = nil): string;
function DateToStr(DateTime: TDateTime; FS: PFormatSettings = nil): string;
function TimeToStr(DateTime: TDateTime; FS: PFormatSettings = nil): string;
function DateTimeToStr(DateTime: TDateTime; FS: PFormatSettings = nil): string;
// Sleep pauses for the given milliseconds, as Free Pascal's; ^C still
// interrupts it (it is Crt's Delay).
procedure Sleep(Milliseconds: Cardinal);

// --- Type helpers ---
// Free Pascal's standard helpers (s.PadLeft(5), n.ToString, string.Join,
// ...) are compiled as calls of these, the receiver first. Indexes are
// counted from 0, as the helpers count them.
function _FSPrefix(FS: PFormatSettings): string;
function _HStrPadLeft(const S: string; N: Integer; C: Char = ' '): string;
function _HStrPadRight(const S: string; N: Integer; C: Char = ' '): string;
function _HStrContains(const S, V: string): Boolean;
function _HStrStartsWith(const S, V: string; IgnoreCase: Boolean = False): Boolean;
function _HStrEndsWith(const S, V: string; IgnoreCase: Boolean = False): Boolean;
function _HStrIndexOf(const S, V: string; Start: Integer = 0; Count: Integer = -1): Integer;
function _HStrLastIndexOf(const S, V: string; Start: Integer = -1; Count: Integer = -1): Integer;
function _HStrIndexOfAny(const S: string; const Chars: array of Char; Start: Integer = 0; Count: Integer = -1): Integer;
function _HStrLastIndexOfAny(const S: string; const Chars: array of Char; Start: Integer = -1; Count: Integer = -1): Integer;
function _HStrSubstring(const S: string; Start: Integer; Len: Integer = 2147483647): string;
function _HStrRemove(const S: string; Start: Integer; Count: Integer = -1): string;
function _HStrIsEmpty(const S: string): Boolean;
function _HStrCountChar(const S: string; C: Char): Integer;
function _HStrQuotedString(const S: string; Q: Char = #39): string;
function _HStrDeQuotedString(const S: string; Q: Char = #39): string;
function _HStrEquals(const S, V: string): Boolean;
function _HStrCompareTo(const S, V: string): Integer;
function _HStrCompare(const A, B: string; IgnoreCase: Boolean = False): Integer;
function _HStrToCharArray(const S: string): TCharArray;
function _HStrLastDelimiter(const S, Delims: string): Integer;
function _HStrTrimChars(const S: string; const Chars: array of Char): string;
function _HStrTrimLeftChars(const S: string; const Chars: array of Char): string;
function _HStrTrimRightChars(const S: string; const Chars: array of Char): string;
function _HStrReplace(const S, OldValue, NewValue: string): string;
function _HStrInsert(var S: string; Index: Integer; const V: string): string;
function _HStrInsertValue(const S: string; Index: Integer; const V: string): string;
function _HStrSplitChars(const S: string; const Seps: array of Char): TStringArray;
function _HStrSplitStrings(const S: string; const Seps: array of string): TStringArray;
function _HStrSplitOne(const S: string; const Sep: string): TStringArray;
function _HSplitOpt(Opt: Integer): Integer;
function _VRInt(V: Longint): TVarRec;
function _VRBool(V: Boolean): TVarRec;
function _VRChar(V: Char): TVarRec;
function _VRExt(V: Double): TVarRec;
function _VRAnsi(const V: AnsiString): TVarRec;
function _VRShort(const V: ShortString): TVarRec;
function _VRInt64(V: Int64): TVarRec;
function _VRQWord(V: QWord): TVarRec;
function _VRCurr(V: Currency): TVarRec;
function _VRPtr(V: Pointer): TVarRec;
function _VRPChar(V: PChar): TVarRec;
function _HStrSplitDropEmpty(const A: TStringArray; Opt: Integer): TStringArray;
function _HStrJoin(const Sep: string; const Values: array of string): string;
function _HIntToBoolean(V: Int64): Boolean;
function _HIntToDouble(V: Int64): Double;
function _HSingleToString(V: Single): string;
function _HFloatIsPosInf(V: Real): Boolean;
function _HFloatIsNegInf(V: Real): Boolean;

implementation

function _FS(FS: PFormatSettings): PFormatSettings;
begin
  if FS = nil then
    _FS := @DefaultFormatSettings
  else
    _FS := FS;
end;

// Hands FS's separators and currency fields to the number formatters; the
// result is '' (put in front of a Format or FormatFloat pattern).
function _FSPrefix(FS: PFormatSettings): string;
var
  F: PFormatSettings;
begin
  F := _FS(FS);
  _FSPrefix := __pas_fmt_settings(F^.DecimalSeparator, F^.ThousandSeparator, F^.CurrencyString,
    F^.CurrencyFormat, F^.NegCurrFormat, F^.CurrencyDecimals);
end;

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
  { 1 is Sunday; dates before 1899-12-30 count backwards, so the remainder
    is taken modulo 7 the positive way. }
  DayOfWeek := 1 + (((Trunc(DateTime) - 1) mod 7) + 7) mod 7;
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
function FDTFormat(const Fmt: string; DateTime: TDateTime; Clock12: Boolean; F: PFormatSettings): string;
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
        if Hr < 12 then Res := Res + F^.TimeAMString else Res := Res + F^.TimePMString;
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
      if F^.DateSeparator <> #0 then Res := Res + F^.DateSeparator;
      Inc(i);
    end
    else if c = ':' then
    begin
      if F^.TimeSeparator <> #0 then Res := Res + F^.TimeSeparator;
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
            Res := Res + FDTFormat(F^.ShortDateFormat, DateTime, Clock12, F);
            if Frac(DateTime) <> 0 then
              Res := Res + ' ' + FDTFormat(F^.LongTimeFormat, DateTime, Clock12, F);
          end;
        'D':
          case n of
            1: Res := Res + IntToStr(Dy);
            2: Res := Res + FDTPad(Dy, 2);
            3: Res := Res + F^.ShortDayNames[DayOfWeek(DateTime)];
            4: Res := Res + F^.LongDayNames[DayOfWeek(DateTime)];
            5: Res := Res + FDTFormat(F^.ShortDateFormat, DateTime, Clock12, F);
          else
            Res := Res + FDTFormat(F^.LongDateFormat, DateTime, Clock12, F);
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
              3: Res := Res + F^.ShortMonthNames[Mon];
            else
              Res := Res + F^.LongMonthNames[Mon];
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
            Res := Res + FDTFormat(F^.ShortTimeFormat, DateTime, Clock12, F)
          else
            Res := Res + FDTFormat(F^.LongTimeFormat, DateTime, Clock12, F);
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

function FormatDateTime(const FormatStr: string; DateTime: TDateTime; FS: PFormatSettings = nil): string;
var
  i, Len: Integer;
  q: Char;
  U: string;
  Clock12: Boolean;
begin
  if FormatStr = '' then
  begin
    FormatDateTime := FDTFormat('c', DateTime, False, _FS(FS));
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
  FormatDateTime := FDTFormat(FormatStr, DateTime, Clock12, _FS(FS));
end;

function DateToStr(DateTime: TDateTime; FS: PFormatSettings = nil): string;
begin
  DateToStr := FormatDateTime('ddddd', DateTime, FS);
end;

function TimeToStr(DateTime: TDateTime; FS: PFormatSettings = nil): string;
begin
  TimeToStr := FormatDateTime('tt', DateTime, FS);
end;

function DateTimeToStr(DateTime: TDateTime; FS: PFormatSettings = nil): string;
begin
  DateTimeToStr := FormatDateTime('c', DateTime, FS);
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
  // Leading blanks are skipped, as Val skips them; trailing ones make S no
  // number, as in Free Pascal ('12 ' is not 12).
  T := TrimLeft(S);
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
  // Free Pascal sets Value to 0 when S is not a number.
  if Code = 0 then
    Value := N
  else
    Value := 0;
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
  begin
    Value := 0;
    TryStrToInt := False;
  end;
end;

function TryStrToFloat(const S: string; var Value: Real; FS: PFormatSettings = nil): Boolean;
var
  T: string;
  R: Real;
  Code, I: Integer;
  Dec: Char;
  F: PFormatSettings;
begin
  T := Trim(S);
  R := 0.0;
  Code := 1;
  // The decimal separator is the settings' one; another '.' is not a number.
  F := _FS(FS);
  Dec := F^.DecimalSeparator;
  if Dec <> '.' then
    for I := 1 to Length(T) do
      if T[I] = '.' then
        T[I] := '?'
      else if T[I] = Dec then
        T[I] := '.';
  if Length(T) > 0 then
    Val(T, R, Code);
  if Code = 0 then
    Value := R
  else
    Value := 0;
  TryStrToFloat := Code = 0;
end;

function StrToInt64(const S: string): Int64;
var
  N: Int64;
begin
  N := 0;
  if not TryStrToInt64(S, N) then
    raise EConvertError.Create('"' + S + '" is an invalid integer');
  StrToInt64 := N;
end;

function StrToInt(const S: string): Integer;
var
  N: Integer;
begin
  N := 0;
  if not TryStrToInt(S, N) then
    raise EConvertError.Create('"' + S + '" is an invalid integer');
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

function StrToFloat(const S: string; FS: PFormatSettings = nil): Real;
var
  R: Real;
begin
  R := 0.0;
  if not TryStrToFloat(S, R, FS) then
    raise EConvertError.Create('"' + S + '" is an invalid float');
  StrToFloat := R;
end;

function StrToFloatDef(const S: string; ADefault: Real; FS: PFormatSettings = nil): Real;
var
  R: Real;
begin
  R := 0.0;
  if TryStrToFloat(S, R, FS) then
    StrToFloatDef := R
  else
    StrToFloatDef := ADefault;
end;

// The shortest decimal text that reads back as Value, to 15 digits: 2.5 is
// '2.5' and 3.0 is '3'.
function FloatToStr(Value: Real; FS: PFormatSettings = nil): string;
begin
  FloatToStr := Format(_FSPrefix(FS) + '%.15g', [Value]);
end;

// A Currency's exact value with no trailing zeros: 3.25 is '3.25', 100 is
// '100'.
function CurrToStr(Value: Currency; FS: PFormatSettings = nil): string;
var
  T: string;
  P: Integer;
  F: PFormatSettings;
begin
  Str(Value:0:4, T);
  while T[Length(T)] = '0' do
    Delete(T, Length(T), 1);
  if T[Length(T)] = '.' then
    Delete(T, Length(T), 1);
  P := Pos('.', T);
  F := _FS(FS);
  if P > 0 then
    T[P] := F^.DecimalSeparator;
  CurrToStr := T;
end;

function StrToCurr(const S: string): Currency;
var
  R: Real;
begin
  R := 0.0;
  if not TryStrToFloat(S, R) then
    raise EConvertError.Create('"' + S + '" is an invalid float');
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

function _IntToHex64(Value: Int64; Digits: Integer): string;
{ IntToHex with an Int64 argument, as Free Pascal's Int64 overload: a
  negative value is its 64-bit two's complement. }
var
  Width: Integer;
begin
  if Value < 0 then
    Width := 16
  else begin
    Width := 1;
    while (Width < 16) and ((Value shr (4 * Width)) <> 0) do
      Width := Width + 1;
  end;
  if Digits > Width then
    Width := Digits;
  _IntToHex64 := HexStr(Value, Width);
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

function DirectoryExists(const Directory: string): Boolean;
begin
  DirectoryExists := (GetFAttr(Directory) and 16) <> 0;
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
    raise EConvertError.Create('"' + S + '" is not a valid boolean.');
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
    if S[First] > ' ' then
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
    if S[Last] > ' ' then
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
    if S[First] > ' ' then
      break;
    Inc(First);
  end;

  // Find last non-space character
  Last := Len;
  while Last >= First do
  begin
    if S[Last] > ' ' then
      break;
    Dec(Last);
  end;

  if First > Last then // String was all spaces or empty
    Trim := ''
  else
    Trim := Copy(S, First, Last - First + 1); // Use built-in Copy
end;

function AnsiUpperCase(const S: string): string;
begin
  AnsiUpperCase := UpperCase(S);
end;

function AnsiLowerCase(const S: string): string;
begin
  AnsiLowerCase := LowerCase(S);
end;

function AnsiSameText(const S1, S2: string): Boolean;
begin
  AnsiSameText := SameText(S1, S2);
end;

function AnsiSameStr(const S1, S2: string): Boolean;
begin
  AnsiSameStr := S1 = S2;
end;

function AnsiQuotedStr(const S: string; Quote: Char): string;
var
  i: Integer;
  r: string;
begin
  r := Quote;
  for i := 1 to Length(S) do
  begin
    r := r + S[i];
    if S[i] = Quote then r := r + Quote;
  end;
  AnsiQuotedStr := r + Quote;
end;

function QuotedStr(S: string): string;
begin
  QuotedStr := AnsiQuotedStr(S, '''');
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


function FloatToStrF(Value: Double; Fmt: TFloatFormat; Precision, Digits: Integer; FS: PFormatSettings = nil): string;
var
  Pre: string;
begin
  Pre := _FSPrefix(FS);
  FloatToStrF := Pre + __pas_float_to_str_f(Value, Ord(Fmt), Precision, Digits);
end;

// --- Type helpers ---

function _HStrPadLeft(const S: string; N: Integer; C: Char = ' '): string;
begin
  if Length(S) >= N then
    _HStrPadLeft := S
  else
    _HStrPadLeft := StringOfChar(C, N - Length(S)) + S;
end;

function _HStrPadRight(const S: string; N: Integer; C: Char = ' '): string;
begin
  if Length(S) >= N then
    _HStrPadRight := S
  else
    _HStrPadRight := S + StringOfChar(C, N - Length(S));
end;

function _HStrContains(const S, V: string): Boolean;
begin
  _HStrContains := (V <> '') and (Pos(V, S) > 0);
end;

function _HStrStartsWith(const S, V: string; IgnoreCase: Boolean = False): Boolean;
begin
  if IgnoreCase then
    _HStrStartsWith := LowerCase(Copy(S, 1, Length(V))) = LowerCase(V)
  else
    _HStrStartsWith := Copy(S, 1, Length(V)) = V;
end;

function _HStrEndsWith(const S, V: string; IgnoreCase: Boolean = False): Boolean;
var
  T: string;
begin
  if Length(V) > Length(S) then
  begin
    _HStrEndsWith := False;
    Exit;
  end;
  T := Copy(S, Length(S) - Length(V) + 1, Length(V));
  if IgnoreCase then
    _HStrEndsWith := LowerCase(T) = LowerCase(V)
  else
    _HStrEndsWith := T = V;
end;

function _HStrIndexOf(const S, V: string; Start: Integer = 0; Count: Integer = -1): Integer;
var
  P: Integer;
begin
  _HStrIndexOf := -1;
  if (V = '') or (Start < 0) or (Start >= Length(S)) then Exit;
  if (Count < 0) or (Start + Count > Length(S)) then Count := Length(S) - Start;
  P := Pos(V, Copy(S, Start + 1, Count));
  if P > 0 then _HStrIndexOf := Start + P - 1;
end;

function _HStrLastIndexOf(const S, V: string; Start: Integer = -1; Count: Integer = -1): Integer;
var
  I, Low: Integer;
begin
  _HStrLastIndexOf := -1;
  if V = '' then Exit;
  if (Start < 0) or (Start >= Length(S)) then Start := Length(S) - 1;
  if Count < 0 then Count := Start + 1;
  Low := Start - Count + 1;
  if Low < 0 then Low := 0;
  for I := Start downto Low do
    if Copy(S, I + 1, Length(V)) = V then
    begin
      _HStrLastIndexOf := I;
      Exit;
    end;
end;

function _HCharIn(C: Char; const Chars: array of Char): Boolean;
var
  K: Integer;
begin
  _HCharIn := False;
  for K := 0 to High(Chars) do
    if Chars[K] = C then
    begin
      _HCharIn := True;
      Exit;
    end;
end;

function _HStrIndexOfAny(const S: string; const Chars: array of Char; Start: Integer = 0; Count: Integer = -1): Integer;
var
  I, Last: Integer;
begin
  _HStrIndexOfAny := -1;
  if Start < 0 then Start := 0;
  if (Count < 0) or (Start + Count > Length(S)) then Count := Length(S) - Start;
  Last := Start + Count - 1;
  for I := Start to Last do
    if _HCharIn(S[I + 1], Chars) then
    begin
      _HStrIndexOfAny := I;
      Exit;
    end;
end;

function _HStrLastIndexOfAny(const S: string; const Chars: array of Char; Start: Integer = -1; Count: Integer = -1): Integer;
var
  I, Low: Integer;
begin
  _HStrLastIndexOfAny := -1;
  if (Start < 0) or (Start >= Length(S)) then Start := Length(S) - 1;
  if Count < 0 then Count := Start + 1;
  Low := Start - Count + 1;
  if Low < 0 then Low := 0;
  for I := Start downto Low do
    if _HCharIn(S[I + 1], Chars) then
    begin
      _HStrLastIndexOfAny := I;
      Exit;
    end;
end;

function _HStrSubstring(const S: string; Start: Integer; Len: Integer = 2147483647): string;
begin
  if Start < 0 then Start := 0;
  if Len < 0 then Len := 0;
  _HStrSubstring := Copy(S, Start + 1, Len);
end;

function _HStrRemove(const S: string; Start: Integer; Count: Integer = -1): string;
var
  T: string;
begin
  if Start < 0 then Start := 0;
  if Count < 0 then
    _HStrRemove := Copy(S, 1, Start)
  else
  begin
    T := S;
    Delete(T, Start + 1, Count);
    _HStrRemove := T;
  end;
end;

function _HStrIsEmpty(const S: string): Boolean;
begin
  _HStrIsEmpty := S = '';
end;

function _HStrCountChar(const S: string; C: Char): Integer;
var
  I, N: Integer;
begin
  N := 0;
  for I := 1 to Length(S) do
    if S[I] = C then Inc(N);
  _HStrCountChar := N;
end;

function _HStrQuotedString(const S: string; Q: Char = #39): string;
var
  I: Integer;
  R: string;
begin
  R := Q;
  for I := 1 to Length(S) do
  begin
    R := R + S[I];
    if S[I] = Q then R := R + Q;
  end;
  _HStrQuotedString := R + Q;
end;

function _HStrDeQuotedString(const S: string; Q: Char = #39): string;
var
  I: Integer;
  R: string;
begin
  if (Length(S) < 2) or (S[1] <> Q) or (S[Length(S)] <> Q) then
  begin
    _HStrDeQuotedString := S;
    Exit;
  end;
  R := '';
  I := 2;
  while I < Length(S) do
  begin
    R := R + S[I];
    if (S[I] = Q) and (I + 1 < Length(S)) and (S[I + 1] = Q) then Inc(I);
    Inc(I);
  end;
  _HStrDeQuotedString := R;
end;

function _HStrEquals(const S, V: string): Boolean;
begin
  _HStrEquals := S = V;
end;

// The difference of the first unequal characters, else of the lengths.
function _HStrCompareTo(const S, V: string): Integer;
var
  I, N: Integer;
begin
  N := Length(S);
  if Length(V) < N then N := Length(V);
  for I := 1 to N do
    if S[I] <> V[I] then
    begin
      _HStrCompareTo := Ord(S[I]) - Ord(V[I]);
      Exit;
    end;
  _HStrCompareTo := Length(S) - Length(V);
end;

function _HStrCompare(const A, B: string; IgnoreCase: Boolean = False): Integer;
begin
  if IgnoreCase then
    _HStrCompare := _HStrCompareTo(LowerCase(A), LowerCase(B))
  else
    _HStrCompare := _HStrCompareTo(A, B);
end;

function _HStrToCharArray(const S: string): TCharArray;
var
  R: TCharArray;
  I: Integer;
begin
  SetLength(R, Length(S));
  for I := 1 to Length(S) do
    R[I - 1] := S[I];
  _HStrToCharArray := R;
end;

function _HStrLastDelimiter(const S, Delims: string): Integer;
var
  I: Integer;
begin
  _HStrLastDelimiter := -1;
  for I := Length(S) downto 1 do
    if Pos(S[I], Delims) > 0 then
    begin
      _HStrLastDelimiter := I - 1;
      Exit;
    end;
end;

function _HStrTrimLeftChars(const S: string; const Chars: array of Char): string;
var
  I: Integer;
begin
  I := 1;
  while (I <= Length(S)) and _HCharIn(S[I], Chars) do Inc(I);
  _HStrTrimLeftChars := Copy(S, I, Length(S) - I + 1);
end;

function _HStrTrimRightChars(const S: string; const Chars: array of Char): string;
var
  N: Integer;
begin
  N := Length(S);
  while (N > 0) and _HCharIn(S[N], Chars) do Dec(N);
  _HStrTrimRightChars := Copy(S, 1, N);
end;

function _HStrTrimChars(const S: string; const Chars: array of Char): string;
begin
  _HStrTrimChars := _HStrTrimRightChars(_HStrTrimLeftChars(S, Chars), Chars);
end;

function _HStrReplace(const S, OldValue, NewValue: string): string;
begin
  _HStrReplace := StringReplace(S, OldValue, NewValue, [rfReplaceAll]);
end;

// fpc 3.2.2's Insert changes the string it is called on, and returns it.
function _HStrInsert(var S: string; Index: Integer; const V: string): string;
begin
  if Index < 0 then Index := 0;
  Insert(V, S, Index + 1);
  _HStrInsert := S;
end;

function _HStrInsertValue(const S: string; Index: Integer; const V: string): string;
var
  T: string;
begin
  T := S;
  _HStrInsertValue := _HStrInsert(T, Index, V);
end;

procedure _HAddPart(var R: TStringArray; const Part: string);
begin
  SetLength(R, Length(R) + 1);
  R[High(R)] := Part;
end;

function _HStrSplitChars(const S: string; const Seps: array of Char): TStringArray;
var
  R: TStringArray;
  I, Start: Integer;
begin
  SetLength(R, 0);
  if S <> '' then
  begin
    Start := 1;
    for I := 1 to Length(S) do
      if _HCharIn(S[I], Seps) then
      begin
        _HAddPart(R, Copy(S, Start, I - Start));
        Start := I + 1;
      end;
    _HAddPart(R, Copy(S, Start, Length(S) - Start + 1));
  end;
  _HStrSplitChars := R;
end;

function _HStrSplitStrings(const S: string; const Seps: array of string): TStringArray;
var
  R: TStringArray;
  I, Start, K, Hit: Integer;
begin
  SetLength(R, 0);
  if S <> '' then
  begin
    Start := 1;
    I := 1;
    while I <= Length(S) do
    begin
      Hit := 0;
      for K := 0 to High(Seps) do
        if (Seps[K] <> '') and (Copy(S, I, Length(Seps[K])) = Seps[K]) then
        begin
          Hit := Length(Seps[K]);
          Break;
        end;
      if Hit > 0 then
      begin
        _HAddPart(R, Copy(S, Start, I - Start));
        I := I + Hit;
        Start := I;
      end
      else
        Inc(I);
    end;
    _HAddPart(R, Copy(S, Start, Length(S) - Start + 1));
  end;
  _HStrSplitStrings := R;
end;

function _HStrSplitOne(const S: string; const Sep: string): TStringArray;
var
  Seps: array[0..0] of string;
begin
  Seps[0] := Sep;
  _HStrSplitOne := _HStrSplitStrings(S, Seps);
end;

{ The elements of an `array of const` argument, one per kind. }
function _VRInt(V: Longint): TVarRec;
begin
  Result.VType := vtInteger;
  Result.VInteger := V;
end;

function _VRBool(V: Boolean): TVarRec;
begin
  Result.VType := vtBoolean;
  Result.VBoolean := V;
end;

function _VRChar(V: Char): TVarRec;
begin
  Result.VType := vtChar;
  Result.VChar := V;
end;

function _VRExt(V: Double): TVarRec;
begin
  Result.VType := vtExtended;
  New(Result.VExtended);
  Result.VExtended^ := V;
end;

function _VRAnsi(const V: AnsiString): TVarRec;
begin
  Result.VType := vtAnsiString;
  Result.VAnsiString := V;
end;

function _VRShort(const V: ShortString): TVarRec;
begin
  Result.VType := vtString;
  New(Result.VString);
  Result.VString^ := V;
end;

function _VRInt64(V: Int64): TVarRec;
begin
  Result.VType := vtInt64;
  New(Result.VInt64);
  Result.VInt64^ := V;
end;

function _VRQWord(V: QWord): TVarRec;
begin
  Result.VType := vtQWord;
  New(Result.VQWord);
  Result.VQWord^ := V;
end;

function _VRCurr(V: Currency): TVarRec;
begin
  Result.VType := vtCurrency;
  New(Result.VCurrency);
  Result.VCurrency^ := V;
end;

function _VRPtr(V: Pointer): TVarRec;
begin
  Result.VType := vtPointer;
  Result.VPointer := V;
end;

function _VRPChar(V: PChar): TVarRec;
begin
  Result.VType := vtPChar;
  Result.VPChar := V;
end;
{ TStringSplitOptions.None is 0, .ExcludeEmpty is 1. }
function _HSplitOpt(Opt: Integer): Integer;
begin
  _HSplitOpt := Opt;
end;

function _HStrSplitDropEmpty(const A: TStringArray; Opt: Integer): TStringArray;
var
  R: TStringArray;
  I: Integer;
begin
  if Opt = 0 then
    R := A
  else
  begin
    SetLength(R, 0);
    for I := 0 to High(A) do
      if A[I] <> '' then
        _HAddPart(R, A[I]);
  end;
  _HStrSplitDropEmpty := R;
end;

function _HStrJoin(const Sep: string; const Values: array of string): string;
var
  I: Integer;
  R: string;
begin
  R := '';
  for I := 0 to High(Values) do
  begin
    if I > 0 then R := R + Sep;
    R := R + Values[I];
  end;
  _HStrJoin := R;
end;

function _HIntToBoolean(V: Int64): Boolean;
begin
  _HIntToBoolean := V <> 0;
end;

function _HIntToDouble(V: Int64): Double;
begin
  _HIntToDouble := V;
end;

function _HSingleToString(V: Single): string;
begin
  _HSingleToString := FloatToStrF(V, ffGeneral, 10, 0);
end;

function _HFloatIsPosInf(V: Real): Boolean;
begin
  _HFloatIsPosInf := IsInfinite(V) and (V > 0);
end;

function _HFloatIsNegInf(V: Real): Boolean;
begin
  _HFloatIsNegInf := IsInfinite(V) and (V < 0);
end;

procedure _InitFormatSettings;
const
  SMonths: array[1..12] of string = ('Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec');
  LMonths: array[1..12] of string = ('January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December');
  SDays: array[1..7] of string = ('Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat');
  LDays: array[1..7] of string = ('Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday');
var
  I: Integer;
begin
  DefaultFormatSettings.CurrencyFormat := 1;
  DefaultFormatSettings.NegCurrFormat := 5;
  DefaultFormatSettings.ThousandSeparator := ',';
  DefaultFormatSettings.DecimalSeparator := '.';
  DefaultFormatSettings.CurrencyDecimals := 2;
  DefaultFormatSettings.DateSeparator := '-';
  DefaultFormatSettings.TimeSeparator := ':';
  DefaultFormatSettings.ListSeparator := ',';
  DefaultFormatSettings.CurrencyString := '$';
  DefaultFormatSettings.ShortDateFormat := 'd/m/y';
  DefaultFormatSettings.LongDateFormat := 'dd" "mmmm" "yyyy';
  DefaultFormatSettings.TimeAMString := 'AM';
  DefaultFormatSettings.TimePMString := 'PM';
  DefaultFormatSettings.ShortTimeFormat := 'hh:nn';
  DefaultFormatSettings.LongTimeFormat := 'hh:nn:ss';
  for I := 1 to 12 do
  begin
    DefaultFormatSettings.ShortMonthNames[I] := SMonths[I];
    DefaultFormatSettings.LongMonthNames[I] := LMonths[I];
  end;
  for I := 1 to 7 do
  begin
    DefaultFormatSettings.ShortDayNames[I] := SDays[I];
    DefaultFormatSettings.LongDayNames[I] := LDays[I];
  end;
  DefaultFormatSettings.TwoDigitYearCenturyWindow := 50;
end;

begin
  _InitFormatSettings;
end.

