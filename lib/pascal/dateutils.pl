unit DateUtils;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }
{$MINFPCONSTPREC 64} { real literals are Doubles here, as the code was written for. }

{ Free Pascal's DateUtils, its routines without overloads (PSCAL has no
  routine overloading): WeekOfTheYear takes only the date, and the *Between
  routines have no AExact form. A TDateTime is SysUtils' (days since
  30 December 1899, the time of day its fraction). DayOfTheWeek counts
  Monday as 1 and Sunday as 7 (ISO 8601), where SysUtils' DayOfWeek counts
  Sunday as 1. Weeks are ISO weeks: week 1 holds the year's first
  Thursday. A span (DaysBetween ...) is whole units, counted as Free Pascal
  counts them: half a millisecond is added before the fraction is cut. }

interface

uses SysUtils;

const
  DaysPerWeek = 7;
  WeeksPerFortnight = 2;
  MonthsPerYear = 12;
  YearsPerDecade = 10;
  YearsPerCentury = 100;
  YearsPerMillennium = 1000;
  DayMonday = 1;
  DayTuesday = 2;
  DayWednesday = 3;
  DayThursday = 4;
  DayFriday = 5;
  DaySaturday = 6;
  DaySunday = 7;
  MonthJanuary = 1;
  MonthFebruary = 2;
  MonthMarch = 3;
  MonthApril = 4;
  MonthMay = 5;
  MonthJune = 6;
  MonthJuly = 7;
  MonthAugust = 8;
  MonthSeptember = 9;
  MonthOctober = 10;
  MonthNovember = 11;
  MonthDecember = 12;
  OneHour = 1 / 24;
  OneMinute = 1 / 1440;
  OneSecond = 1 / 86400;
  OneMillisecond = 1 / 86400000;
  ApproxDaysPerMonth = 30.4375;
  ApproxDaysPerYear = 365.25;
  UnixEpoch = 25569.0;
  RecodeLeaveFieldAsIs = 65535;

{ Parts of a date and time }
function DateOf(const AValue: TDateTime): TDateTime;
function TimeOf(const AValue: TDateTime): TDateTime;
function YearOf(const AValue: TDateTime): Word;
function MonthOf(const AValue: TDateTime): Word;
function WeekOf(const AValue: TDateTime): Word;
function DayOf(const AValue: TDateTime): Word;
function HourOf(const AValue: TDateTime): Word;
function MinuteOf(const AValue: TDateTime): Word;
function SecondOf(const AValue: TDateTime): Word;
function MilliSecondOf(const AValue: TDateTime): Word;
function MonthOfTheYear(const AValue: TDateTime): Word;
function WeekOfTheYear(const AValue: TDateTime): Word;
function DayOfTheYear(const AValue: TDateTime): Word;
function DayOfTheMonth(const AValue: TDateTime): Word;
function DayOfTheWeek(const AValue: TDateTime): Word;
function HourOfTheDay(const AValue: TDateTime): Word;
function MinuteOfTheHour(const AValue: TDateTime): Word;
function MinuteOfTheDay(const AValue: TDateTime): Word;
function SecondOfTheMinute(const AValue: TDateTime): Word;
function SecondOfTheDay(const AValue: TDateTime): LongWord;
function MilliSecondOfTheSecond(const AValue: TDateTime): Word;
function MilliSecondOfTheDay(const AValue: TDateTime): LongWord;
function IsInLeapYear(const AValue: TDateTime): Boolean;
function IsPM(const AValue: TDateTime): Boolean;
function IsAM(const AValue: TDateTime): Boolean;

{ Checks }
function IsValidDate(const AYear, AMonth, ADay: Word): Boolean;
function IsValidTime(const AHour, AMinute, ASecond, AMilliSecond: Word): Boolean;
function IsValidDateTime(const AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond: Word): Boolean;
function IsValidDateDay(const AYear, ADayOfYear: Word): Boolean;

{ Counts }
function WeeksInYear(const AValue: TDateTime): Word;
function WeeksInAYear(const AYear: Word): Word;
function DaysInYear(const AValue: TDateTime): Word;
function DaysInAYear(const AYear: Word): Word;
function DaysInMonth(const AValue: TDateTime): Word;
function DaysInAMonth(const AYear, AMonth: Word): Word;

{ Days }
function Today: TDateTime;
function Yesterday: TDateTime;
function Tomorrow: TDateTime;
function IsToday(const AValue: TDateTime): Boolean;
function IsSameDay(const AValue, ABasis: TDateTime): Boolean;

{ Starts and ends }
function StartOfTheYear(const AValue: TDateTime): TDateTime;
function EndOfTheYear(const AValue: TDateTime): TDateTime;
function StartOfAYear(const AYear: Word): TDateTime;
function EndOfAYear(const AYear: Word): TDateTime;
function StartOfTheMonth(const AValue: TDateTime): TDateTime;
function EndOfTheMonth(const AValue: TDateTime): TDateTime;
function StartOfAMonth(const AYear, AMonth: Word): TDateTime;
function EndOfAMonth(const AYear, AMonth: Word): TDateTime;
function StartOfTheWeek(const AValue: TDateTime): TDateTime;
function EndOfTheWeek(const AValue: TDateTime): TDateTime;
function StartOfTheDay(const AValue: TDateTime): TDateTime;
function EndOfTheDay(const AValue: TDateTime): TDateTime;

{ Spans and differences }
function DateTimeDiff(const ANow, AThen: TDateTime): TDateTime;
function YearsBetween(const ANow, AThen: TDateTime): Integer;
function MonthsBetween(const ANow, AThen: TDateTime): Integer;
function WeeksBetween(const ANow, AThen: TDateTime): Integer;
function DaysBetween(const ANow, AThen: TDateTime): Integer;
function HoursBetween(const ANow, AThen: TDateTime): Int64;
function MinutesBetween(const ANow, AThen: TDateTime): Int64;
function SecondsBetween(const ANow, AThen: TDateTime): Int64;
function MilliSecondsBetween(const ANow, AThen: TDateTime): Int64;
function YearSpan(const ANow, AThen: TDateTime): Double;
function MonthSpan(const ANow, AThen: TDateTime): Double;
function WeekSpan(const ANow, AThen: TDateTime): Double;
function DaySpan(const ANow, AThen: TDateTime): Double;
function HourSpan(const ANow, AThen: TDateTime): Double;
function MinuteSpan(const ANow, AThen: TDateTime): Double;
function SecondSpan(const ANow, AThen: TDateTime): Double;
function MilliSecondSpan(const ANow, AThen: TDateTime): Double;
function WithinPastYears(const ANow, AThen: TDateTime; const AYears: Integer): Boolean;
function WithinPastMonths(const ANow, AThen: TDateTime; const AMonths: Integer): Boolean;
function WithinPastWeeks(const ANow, AThen: TDateTime; const AWeeks: Integer): Boolean;
function WithinPastDays(const ANow, AThen: TDateTime; const ADays: Integer): Boolean;
function WithinPastHours(const ANow, AThen: TDateTime; const AHours: Int64): Boolean;
function WithinPastMinutes(const ANow, AThen: TDateTime; const AMinutes: Int64): Boolean;
function WithinPastSeconds(const ANow, AThen: TDateTime; const ASeconds: Int64): Boolean;

{ Moving a date and time }
function IncYear(const AValue: TDateTime; const ANumberOfYears: Integer = 1): TDateTime;
function IncWeek(const AValue: TDateTime; const ANumberOfWeeks: Integer = 1): TDateTime;
function IncDay(const AValue: TDateTime; const ANumberOfDays: Integer = 1): TDateTime;
function IncHour(const AValue: TDateTime; const ANumberOfHours: Int64 = 1): TDateTime;
function IncMinute(const AValue: TDateTime; const ANumberOfMinutes: Int64 = 1): TDateTime;
function IncSecond(const AValue: TDateTime; const ANumberOfSeconds: Int64 = 1): TDateTime;
function IncMilliSecond(const AValue: TDateTime; const ANumberOfMilliSeconds: Int64 = 1): TDateTime;

{ Making and taking apart; the Encode forms raise EConvertError on parts
  that make no date or time. RecodeLeaveFieldAsIs keeps a part as it is. }
function EncodeDateTime(const AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond: Word): TDateTime;
procedure DecodeDateTime(const AValue: TDateTime; var AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond: Word);
function TryEncodeDateTime(const AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond: Word; var AValue: TDateTime): Boolean;
function EncodeDateDay(const AYear, ADayOfYear: Word): TDateTime;
procedure DecodeDateDay(const AValue: TDateTime; var AYear, ADayOfYear: Word);
function EncodeDateWeek(const AYear, AWeekOfYear: Word; const ADayOfWeek: Word = 1): TDateTime;
procedure DecodeDateWeek(const AValue: TDateTime; var AYear, AWeekOfYear, ADayOfWeek: Word);
function RecodeDateTime(const AValue: TDateTime; const AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond: Word): TDateTime;
function RecodeDate(const AValue: TDateTime; const AYear, AMonth, ADay: Word): TDateTime;
function RecodeTime(const AValue: TDateTime; const AHour, AMinute, ASecond, AMilliSecond: Word): TDateTime;
function RecodeYear(const AValue: TDateTime; const AYear: Word): TDateTime;
function RecodeMonth(const AValue: TDateTime; const AMonth: Word): TDateTime;
function RecodeDay(const AValue: TDateTime; const ADay: Word): TDateTime;
function RecodeHour(const AValue: TDateTime; const AHour: Word): TDateTime;
function RecodeMinute(const AValue: TDateTime; const AMinute: Word): TDateTime;
function RecodeSecond(const AValue: TDateTime; const ASecond: Word): TDateTime;
function RecodeMilliSecond(const AValue: TDateTime; const AMilliSecond: Word): TDateTime;

{ Comparing: equal within a millisecond }
function CompareDateTime(const A, B: TDateTime): Integer;
function CompareDate(const A, B: TDateTime): Integer;
function CompareTime(const A, B: TDateTime): Integer;
function SameDateTime(const A, B: TDateTime): Boolean;
function SameDate(const A, B: TDateTime): Boolean;
function SameTime(const A, B: TDateTime): Boolean;

{ Unix time: seconds since 1 January 1970 }
function DateTimeToUnix(const AValue: TDateTime): Int64;
function UnixToDateTime(const AValue: Int64): TDateTime;

{ The Nth (1..5) given weekday of a month }
function NthDayOfWeek(const AValue: TDateTime): Word;

implementation

const
  HalfMilliSecond = 1 / 172800000;

procedure _Parts(const AValue: TDateTime; var Y, M, D, H, N, S, MS: Word);
begin
  DecodeDate(AValue, Y, M, D);
  DecodeTime(AValue, H, N, S, MS);
end;

function DateOf(const AValue: TDateTime): TDateTime;
begin
  DateOf := Trunc(AValue);
end;

function TimeOf(const AValue: TDateTime): TDateTime;
begin
  TimeOf := Frac(AValue);
end;

function YearOf(const AValue: TDateTime): Word;
var
  Y, M, D: Word;
begin
  DecodeDate(AValue, Y, M, D);
  YearOf := Y;
end;

function MonthOf(const AValue: TDateTime): Word;
var
  Y, M, D: Word;
begin
  DecodeDate(AValue, Y, M, D);
  MonthOf := M;
end;

function DayOf(const AValue: TDateTime): Word;
var
  Y, M, D: Word;
begin
  DecodeDate(AValue, Y, M, D);
  DayOf := D;
end;

function HourOf(const AValue: TDateTime): Word;
var
  H, N, S, MS: Word;
begin
  DecodeTime(AValue, H, N, S, MS);
  HourOf := H;
end;

function MinuteOf(const AValue: TDateTime): Word;
var
  H, N, S, MS: Word;
begin
  DecodeTime(AValue, H, N, S, MS);
  MinuteOf := N;
end;

function SecondOf(const AValue: TDateTime): Word;
var
  H, N, S, MS: Word;
begin
  DecodeTime(AValue, H, N, S, MS);
  SecondOf := S;
end;

function MilliSecondOf(const AValue: TDateTime): Word;
var
  H, N, S, MS: Word;
begin
  DecodeTime(AValue, H, N, S, MS);
  MilliSecondOf := MS;
end;

function MonthOfTheYear(const AValue: TDateTime): Word;
begin
  MonthOfTheYear := MonthOf(AValue);
end;

function DayOfTheWeek(const AValue: TDateTime): Word;
var
  D: Integer;
begin
  D := DayOfWeek(AValue) - 1;   { SysUtils: 1 = Sunday }
  if D = 0 then D := 7;
  DayOfTheWeek := D;
end;

procedure DecodeDateWeek(const AValue: TDateTime; var AYear, AWeekOfYear, ADayOfWeek: Word);
var
  Thursday: TDateTime;
begin
  ADayOfWeek := DayOfTheWeek(AValue);
  Thursday := Trunc(AValue) - ADayOfWeek + DayThursday;
  AYear := YearOf(Thursday);
  AWeekOfYear := (Trunc(Thursday) - Trunc(EncodeDate(AYear, 1, 1))) div 7 + 1;
end;

function WeekOfTheYear(const AValue: TDateTime): Word;
var
  Y, W, D: Word;
begin
  DecodeDateWeek(AValue, Y, W, D);
  WeekOfTheYear := W;
end;

function WeekOf(const AValue: TDateTime): Word;
begin
  WeekOf := WeekOfTheYear(AValue);
end;

function DayOfTheYear(const AValue: TDateTime): Word;
begin
  DayOfTheYear := Trunc(AValue) - Trunc(StartOfTheYear(AValue)) + 1;
end;

function DayOfTheMonth(const AValue: TDateTime): Word;
begin
  DayOfTheMonth := DayOf(AValue);
end;

function HourOfTheDay(const AValue: TDateTime): Word;
begin
  HourOfTheDay := HourOf(AValue);
end;

function MinuteOfTheHour(const AValue: TDateTime): Word;
begin
  MinuteOfTheHour := MinuteOf(AValue);
end;

function MinuteOfTheDay(const AValue: TDateTime): Word;
var
  H, N, S, MS: Word;
begin
  DecodeTime(AValue, H, N, S, MS);
  MinuteOfTheDay := H * 60 + N;
end;

function SecondOfTheMinute(const AValue: TDateTime): Word;
begin
  SecondOfTheMinute := SecondOf(AValue);
end;

function SecondOfTheDay(const AValue: TDateTime): LongWord;
var
  H, N, S, MS: Word;
begin
  DecodeTime(AValue, H, N, S, MS);
  SecondOfTheDay := (LongWord(H) * 60 + N) * 60 + S;
end;

function MilliSecondOfTheSecond(const AValue: TDateTime): Word;
begin
  MilliSecondOfTheSecond := MilliSecondOf(AValue);
end;

function MilliSecondOfTheDay(const AValue: TDateTime): LongWord;
var
  H, N, S, MS: Word;
begin
  DecodeTime(AValue, H, N, S, MS);
  MilliSecondOfTheDay := ((LongWord(H) * 60 + N) * 60 + S) * 1000 + MS;
end;

function IsInLeapYear(const AValue: TDateTime): Boolean;
begin
  IsInLeapYear := IsLeapYear(YearOf(AValue));
end;

function IsPM(const AValue: TDateTime): Boolean;
begin
  IsPM := HourOf(AValue) >= 12;
end;

function IsAM(const AValue: TDateTime): Boolean;
begin
  IsAM := HourOf(AValue) < 12;
end;

function IsValidDate(const AYear, AMonth, ADay: Word): Boolean;
begin
  IsValidDate := (AYear <> 0) and (AYear < 10000) and (AMonth >= 1) and (AMonth <= 12) and
                 (ADay <> 0) and (ADay <= MonthDays[IsLeapYear(AYear)][AMonth]);
end;

function IsValidTime(const AHour, AMinute, ASecond, AMilliSecond: Word): Boolean;
begin
  { 24:00:00.000 is the end of a day, as Free Pascal allows it. }
  IsValidTime := ((AHour = 24) and (AMinute = 0) and (ASecond = 0) and (AMilliSecond = 0)) or
                 ((AHour < 24) and (AMinute < 60) and (ASecond < 60) and (AMilliSecond < 1000));
end;

function IsValidDateTime(const AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond: Word): Boolean;
begin
  IsValidDateTime := IsValidDate(AYear, AMonth, ADay) and IsValidTime(AHour, AMinute, ASecond, AMilliSecond);
end;

function IsValidDateDay(const AYear, ADayOfYear: Word): Boolean;
begin
  IsValidDateDay := (AYear <> 0) and (AYear < 10000) and (ADayOfYear >= 1) and
                    (ADayOfYear <= DaysInAYear(AYear));
end;

function DaysInAYear(const AYear: Word): Word;
begin
  if IsLeapYear(AYear) then DaysInAYear := 366 else DaysInAYear := 365;
end;

function DaysInYear(const AValue: TDateTime): Word;
begin
  DaysInYear := DaysInAYear(YearOf(AValue));
end;

function DaysInAMonth(const AYear, AMonth: Word): Word;
begin
  DaysInAMonth := MonthDays[IsLeapYear(AYear)][AMonth];
end;

function DaysInMonth(const AValue: TDateTime): Word;
var
  Y, M, D: Word;
begin
  DecodeDate(AValue, Y, M, D);
  DaysInMonth := DaysInAMonth(Y, M);
end;

function WeeksInAYear(const AYear: Word): Word;
var
  DOW: Word;
begin
  DOW := DayOfTheWeek(StartOfAYear(AYear));
  if (DOW = DayThursday) or ((DOW = DayWednesday) and IsLeapYear(AYear)) then
    WeeksInAYear := 53
  else
    WeeksInAYear := 52;
end;

function WeeksInYear(const AValue: TDateTime): Word;
begin
  WeeksInYear := WeeksInAYear(YearOf(AValue));
end;

function Today: TDateTime;
begin
  Today := Date;
end;

function Yesterday: TDateTime;
begin
  Yesterday := Date - 1;
end;

function Tomorrow: TDateTime;
begin
  Tomorrow := Date + 1;
end;

function IsSameDay(const AValue, ABasis: TDateTime): Boolean;
var
  D: TDateTime;
begin
  D := AValue - Trunc(ABasis);
  IsSameDay := (D >= 0) and (D < 1);
end;

function IsToday(const AValue: TDateTime): Boolean;
begin
  IsToday := IsSameDay(AValue, Date);
end;

function StartOfAYear(const AYear: Word): TDateTime;
begin
  StartOfAYear := EncodeDate(AYear, 1, 1);
end;

function EndOfAYear(const AYear: Word): TDateTime;
begin
  EndOfAYear := EncodeDateTime(AYear, 12, 31, 23, 59, 59, 999);
end;

function StartOfTheYear(const AValue: TDateTime): TDateTime;
begin
  StartOfTheYear := StartOfAYear(YearOf(AValue));
end;

function EndOfTheYear(const AValue: TDateTime): TDateTime;
begin
  EndOfTheYear := EndOfAYear(YearOf(AValue));
end;

function StartOfAMonth(const AYear, AMonth: Word): TDateTime;
begin
  StartOfAMonth := EncodeDate(AYear, AMonth, 1);
end;

function EndOfAMonth(const AYear, AMonth: Word): TDateTime;
begin
  EndOfAMonth := EncodeDateTime(AYear, AMonth, DaysInAMonth(AYear, AMonth), 23, 59, 59, 999);
end;

function StartOfTheMonth(const AValue: TDateTime): TDateTime;
var
  Y, M, D: Word;
begin
  DecodeDate(AValue, Y, M, D);
  StartOfTheMonth := StartOfAMonth(Y, M);
end;

function EndOfTheMonth(const AValue: TDateTime): TDateTime;
var
  Y, M, D: Word;
begin
  DecodeDate(AValue, Y, M, D);
  EndOfTheMonth := EndOfAMonth(Y, M);
end;

function StartOfTheWeek(const AValue: TDateTime): TDateTime;
begin
  StartOfTheWeek := Trunc(AValue) - DayOfTheWeek(AValue) + 1;
end;

function EndOfTheWeek(const AValue: TDateTime): TDateTime;
begin
  EndOfTheWeek := EndOfTheDay(StartOfTheWeek(AValue) + 6);
end;

function StartOfTheDay(const AValue: TDateTime): TDateTime;
begin
  StartOfTheDay := Trunc(AValue);
end;

function EndOfTheDay(const AValue: TDateTime): TDateTime;
begin
  EndOfTheDay := Trunc(AValue) + EncodeTime(23, 59, 59, 999);
end;

function DateTimeDiff(const ANow, AThen: TDateTime): TDateTime;
var
  R: TDateTime;
begin
  R := ANow - AThen;
  if (ANow > 0) and (AThen < 0) then
    R := R - 0.5
  else if (ANow < -1.0) and (AThen > -1.0) then
    R := R + 0.5;
  DateTimeDiff := R;
end;

function YearsBetween(const ANow, AThen: TDateTime): Integer;
begin
  YearsBetween := Trunc((Abs(DateTimeDiff(ANow, AThen)) + HalfMilliSecond) / ApproxDaysPerYear);
end;

function MonthsBetween(const ANow, AThen: TDateTime): Integer;
begin
  MonthsBetween := Trunc((Abs(DateTimeDiff(ANow, AThen)) + HalfMilliSecond) / ApproxDaysPerMonth);
end;

function WeeksBetween(const ANow, AThen: TDateTime): Integer;
begin
  WeeksBetween := Trunc(Abs(DateTimeDiff(ANow, AThen)) + HalfMilliSecond) div 7;
end;

function DaysBetween(const ANow, AThen: TDateTime): Integer;
begin
  DaysBetween := Trunc(Abs(DateTimeDiff(ANow, AThen)) + HalfMilliSecond);
end;

function HoursBetween(const ANow, AThen: TDateTime): Int64;
begin
  HoursBetween := Trunc((Abs(DateTimeDiff(ANow, AThen)) + HalfMilliSecond) * HoursPerDay);
end;

function MinutesBetween(const ANow, AThen: TDateTime): Int64;
begin
  MinutesBetween := Trunc((Abs(DateTimeDiff(ANow, AThen)) + HalfMilliSecond) * MinsPerDay);
end;

function SecondsBetween(const ANow, AThen: TDateTime): Int64;
begin
  SecondsBetween := Trunc((Abs(DateTimeDiff(ANow, AThen)) + HalfMilliSecond) * SecsPerDay);
end;

function MilliSecondsBetween(const ANow, AThen: TDateTime): Int64;
begin
  MilliSecondsBetween := Trunc((Abs(DateTimeDiff(ANow, AThen)) + HalfMilliSecond) * MSecsPerDay);
end;

function DaySpan(const ANow, AThen: TDateTime): Double;
begin
  DaySpan := Abs(DateTimeDiff(ANow, AThen));
end;

function YearSpan(const ANow, AThen: TDateTime): Double;
begin
  YearSpan := DaySpan(ANow, AThen) / ApproxDaysPerYear;
end;

function MonthSpan(const ANow, AThen: TDateTime): Double;
begin
  MonthSpan := DaySpan(ANow, AThen) / ApproxDaysPerMonth;
end;

function WeekSpan(const ANow, AThen: TDateTime): Double;
begin
  WeekSpan := DaySpan(ANow, AThen) / DaysPerWeek;
end;

function HourSpan(const ANow, AThen: TDateTime): Double;
begin
  HourSpan := DaySpan(ANow, AThen) * HoursPerDay;
end;

function MinuteSpan(const ANow, AThen: TDateTime): Double;
begin
  MinuteSpan := DaySpan(ANow, AThen) * MinsPerDay;
end;

function SecondSpan(const ANow, AThen: TDateTime): Double;
begin
  SecondSpan := DaySpan(ANow, AThen) * SecsPerDay;
end;

function MilliSecondSpan(const ANow, AThen: TDateTime): Double;
begin
  MilliSecondSpan := DaySpan(ANow, AThen) * MSecsPerDay;
end;

function WithinPastYears(const ANow, AThen: TDateTime; const AYears: Integer): Boolean;
begin
  WithinPastYears := YearsBetween(ANow, AThen) <= AYears;
end;

function WithinPastMonths(const ANow, AThen: TDateTime; const AMonths: Integer): Boolean;
begin
  WithinPastMonths := MonthsBetween(ANow, AThen) <= AMonths;
end;

function WithinPastWeeks(const ANow, AThen: TDateTime; const AWeeks: Integer): Boolean;
begin
  WithinPastWeeks := WeeksBetween(ANow, AThen) <= AWeeks;
end;

function WithinPastDays(const ANow, AThen: TDateTime; const ADays: Integer): Boolean;
begin
  WithinPastDays := DaysBetween(ANow, AThen) <= ADays;
end;

function WithinPastHours(const ANow, AThen: TDateTime; const AHours: Int64): Boolean;
begin
  WithinPastHours := HoursBetween(ANow, AThen) <= AHours;
end;

function WithinPastMinutes(const ANow, AThen: TDateTime; const AMinutes: Int64): Boolean;
begin
  WithinPastMinutes := MinutesBetween(ANow, AThen) <= AMinutes;
end;

function WithinPastSeconds(const ANow, AThen: TDateTime; const ASeconds: Int64): Boolean;
begin
  WithinPastSeconds := SecondsBetween(ANow, AThen) <= ASeconds;
end;

function IncYear(const AValue: TDateTime; const ANumberOfYears: Integer = 1): TDateTime;
begin
  IncYear := IncMonth(AValue, ANumberOfYears * MonthsPerYear);
end;

function IncWeek(const AValue: TDateTime; const ANumberOfWeeks: Integer = 1): TDateTime;
begin
  IncWeek := AValue + ANumberOfWeeks * DaysPerWeek;
end;

function IncDay(const AValue: TDateTime; const ANumberOfDays: Integer = 1): TDateTime;
begin
  IncDay := AValue + ANumberOfDays;
end;

{ Moves by a whole number of milliseconds, counted exactly, so a step of
  hours, minutes or seconds lands on the time it names. }
function _IncMSecs(const AValue: TDateTime; const MSecs: Int64): TDateTime;
var
  TS: TTimeStamp;
  Total: Int64;
begin
  TS := DateTimeToTimeStamp(AValue);
  Total := TimeStampToMSecs(TS) + MSecs;
  TS.Date := Total div MSecsPerDay;
  TS.Time := Total mod MSecsPerDay;
  if TS.Time < 0 then
  begin
    TS.Time := TS.Time + MSecsPerDay;
    TS.Date := TS.Date - 1;
  end;
  _IncMSecs := TimeStampToDateTime(TS);
end;

function IncHour(const AValue: TDateTime; const ANumberOfHours: Int64 = 1): TDateTime;
begin
  IncHour := _IncMSecs(AValue, ANumberOfHours * 3600000);
end;

function IncMinute(const AValue: TDateTime; const ANumberOfMinutes: Int64 = 1): TDateTime;
begin
  IncMinute := _IncMSecs(AValue, ANumberOfMinutes * 60000);
end;

function IncSecond(const AValue: TDateTime; const ANumberOfSeconds: Int64 = 1): TDateTime;
begin
  IncSecond := _IncMSecs(AValue, ANumberOfSeconds * 1000);
end;

function IncMilliSecond(const AValue: TDateTime; const ANumberOfMilliSeconds: Int64 = 1): TDateTime;
begin
  IncMilliSecond := _IncMSecs(AValue, ANumberOfMilliSeconds);
end;

function TryEncodeDateTime(const AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond: Word; var AValue: TDateTime): Boolean;
var
  D, T: TDateTime;
  Ok: Boolean;
begin
  Ok := IsValidDateTime(AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond);
  if Ok then
  begin
    D := EncodeDate(AYear, AMonth, ADay);
    if AHour = 24 then
      AValue := D + 1
    else
    begin
      T := EncodeTime(AHour, AMinute, ASecond, AMilliSecond);
      AValue := ComposeDateTime(D, T);
    end;
  end;
  TryEncodeDateTime := Ok;
end;

function EncodeDateTime(const AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond: Word): TDateTime;
var
  V: TDateTime;
begin
  if not TryEncodeDateTime(AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond, V) then
    raise EConvertError.Create(Format('Invalid date/timestamp : "%.4d-%.2d-%.2d %.2d:%.2d:%.2d.%.3d"',
      [AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond]));
  EncodeDateTime := V;
end;

procedure DecodeDateTime(const AValue: TDateTime; var AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond: Word);
begin
  _Parts(AValue, AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond);
end;

function EncodeDateDay(const AYear, ADayOfYear: Word): TDateTime;
begin
  if not IsValidDateDay(AYear, ADayOfYear) then
    raise EConvertError.Create(Format('Year %d does not have a day number %d', [AYear, ADayOfYear]));
  EncodeDateDay := StartOfAYear(AYear) + ADayOfYear - 1;
end;

procedure DecodeDateDay(const AValue: TDateTime; var AYear, ADayOfYear: Word);
begin
  AYear := YearOf(AValue);
  ADayOfYear := DayOfTheYear(AValue);
end;

function EncodeDateWeek(const AYear, AWeekOfYear: Word; const ADayOfWeek: Word = 1): TDateTime;
var
  Jan4: TDateTime;
begin
  { ISO: week 1 holds 4 January. }
  Jan4 := EncodeDate(AYear, 1, 4);
  EncodeDateWeek := Jan4 - DayOfTheWeek(Jan4) + 1 + (AWeekOfYear - 1) * 7 + (ADayOfWeek - 1);
end;

function RecodeDateTime(const AValue: TDateTime; const AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond: Word): TDateTime;
var
  Y, M, D, H, N, S, MS: Word;
  V: TDateTime;
begin
  _Parts(AValue, Y, M, D, H, N, S, MS);
  if AYear <> RecodeLeaveFieldAsIs then Y := AYear;
  if AMonth <> RecodeLeaveFieldAsIs then M := AMonth;
  if ADay <> RecodeLeaveFieldAsIs then D := ADay;
  if AHour <> RecodeLeaveFieldAsIs then H := AHour;
  if AMinute <> RecodeLeaveFieldAsIs then N := AMinute;
  if ASecond <> RecodeLeaveFieldAsIs then S := ASecond;
  if AMilliSecond <> RecodeLeaveFieldAsIs then MS := AMilliSecond;
  if not TryEncodeDateTime(Y, M, D, H, N, S, MS, V) then
    raise EConvertError.Create(Format('Invalid date/timestamp : "%.4d-%.2d-%.2d %.2d:%.2d:%.2d.%.3d"',
      [AYear, AMonth, ADay, AHour, AMinute, ASecond, AMilliSecond]));
  RecodeDateTime := V;
end;

function RecodeDate(const AValue: TDateTime; const AYear, AMonth, ADay: Word): TDateTime;
begin
  RecodeDate := RecodeDateTime(AValue, AYear, AMonth, ADay, RecodeLeaveFieldAsIs,
    RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs);
end;

function RecodeTime(const AValue: TDateTime; const AHour, AMinute, ASecond, AMilliSecond: Word): TDateTime;
begin
  RecodeTime := RecodeDateTime(AValue, RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs,
    RecodeLeaveFieldAsIs, AHour, AMinute, ASecond, AMilliSecond);
end;

function RecodeYear(const AValue: TDateTime; const AYear: Word): TDateTime;
begin
  RecodeYear := RecodeDate(AValue, AYear, RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs);
end;

function RecodeMonth(const AValue: TDateTime; const AMonth: Word): TDateTime;
begin
  RecodeMonth := RecodeDate(AValue, RecodeLeaveFieldAsIs, AMonth, RecodeLeaveFieldAsIs);
end;

function RecodeDay(const AValue: TDateTime; const ADay: Word): TDateTime;
begin
  RecodeDay := RecodeDate(AValue, RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs, ADay);
end;

function RecodeHour(const AValue: TDateTime; const AHour: Word): TDateTime;
begin
  RecodeHour := RecodeTime(AValue, AHour, RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs);
end;

function RecodeMinute(const AValue: TDateTime; const AMinute: Word): TDateTime;
begin
  RecodeMinute := RecodeTime(AValue, RecodeLeaveFieldAsIs, AMinute, RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs);
end;

function RecodeSecond(const AValue: TDateTime; const ASecond: Word): TDateTime;
begin
  RecodeSecond := RecodeTime(AValue, RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs, ASecond, RecodeLeaveFieldAsIs);
end;

function RecodeMilliSecond(const AValue: TDateTime; const AMilliSecond: Word): TDateTime;
begin
  RecodeMilliSecond := RecodeTime(AValue, RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs, RecodeLeaveFieldAsIs, AMilliSecond);
end;

function SameDateTime(const A, B: TDateTime): Boolean;
begin
  SameDateTime := Abs(A - B) < OneMillisecond;
end;

function SameDate(const A, B: TDateTime): Boolean;
begin
  SameDate := Trunc(A) = Trunc(B);
end;

function SameTime(const A, B: TDateTime): Boolean;
begin
  SameTime := MilliSecondOfTheDay(A) = MilliSecondOfTheDay(B);
end;

function CompareDateTime(const A, B: TDateTime): Integer;
begin
  if SameDateTime(A, B) then
    CompareDateTime := 0
  else if A < B then
    CompareDateTime := -1
  else
    CompareDateTime := 1;
end;

function CompareDate(const A, B: TDateTime): Integer;
begin
  if Trunc(A) = Trunc(B) then
    CompareDate := 0
  else if A < B then
    CompareDate := -1
  else
    CompareDate := 1;
end;

function CompareTime(const A, B: TDateTime): Integer;
var
  MA, MB: LongWord;
begin
  MA := MilliSecondOfTheDay(A);
  MB := MilliSecondOfTheDay(B);
  if MA = MB then
    CompareTime := 0
  else if MA < MB then
    CompareTime := -1
  else
    CompareTime := 1;
end;

function DateTimeToUnix(const AValue: TDateTime): Int64;
begin
  DateTimeToUnix := Round(DateTimeDiff(RecodeMilliSecond(AValue, 0), UnixEpoch) * SecsPerDay);
end;

function UnixToDateTime(const AValue: Int64): TDateTime;
begin
  UnixToDateTime := IncSecond(UnixEpoch, AValue);
end;

function NthDayOfWeek(const AValue: TDateTime): Word;
begin
  NthDayOfWeek := (DayOf(AValue) - 1) div 7 + 1;
end;

begin
end.
