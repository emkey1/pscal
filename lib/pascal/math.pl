unit Math;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }
{$MINFPCONSTPREC 64} { real literals are Doubles here, as the code was written for. }

{ Free Pascal's Math unit, the part PSCAL does not already build in.
  Built in, with no uses clause needed: Power, Log10, Ceil, Floor, Min, Max,
  Tan, ArcSin, ArcCos, Sinh, Cosh, Tanh, IsNaN, IsInfinite, IsZero and
  SameValue. PSCAL has no routine overloading, so where Free Pascal has an
  Integer and a Double form this unit has one: Sign takes a Double. InRange
  and EnsureRange take Int64; a call with a real argument goes to their
  Double forms, _InRangeF and _EnsureRangeF. CompareValue is the same:
  Int64, or _CompareValueF for reals and for a call with a Delta. DivMod
  has Free Pascal's LongInt form. }

interface

type
  TFPUPrecisionMode = (pmSingle, pmReserved, pmDouble, pmExtended);
  TValueRelationship = -1..1;
  { Math's Float, Double as on Free Pascal's 64-bit ARM targets. }
  Float = Double;
  PFloat = ^Float;

const
  LessThanValue = -1;
  EqualsValue = 0;
  GreaterThanValue = 1;
{$MINFPCONSTPREC DEFAULT} { as in Free Pascal these three are Singles, the smallest type that holds them }
  NaN = 0.0 / 0.0;
  Infinity = 1.0 / 0.0;
  NegInfinity = -1.0 / 0.0;
{$MINFPCONSTPREC 64}
  MinFloat = 2.2250738585072014E-308;
  MaxFloat = 1.7976931348623157E+308;

procedure SinCos(Theta: Double; var SinValue, CosValue: Double);
function ArcSinh(X: Double): Double;
function ArcCosh(X: Double): Double;
function ArcTanh(X: Double): Double;

{ Reals here are always computed as Double, as on Free Pascal's 64-bit
  targets: the mode is recorded and returned, and changes no arithmetic. }
function GetPrecisionMode: TFPUPrecisionMode;
function SetPrecisionMode(const Precision: TFPUPrecisionMode): TFPUPrecisionMode;

function IntPower(Base: Double; Exponent: Integer): Double;
function Log2(X: Double): Double;
function LogN(N, X: Double): Double;
function Ldexp(X: Double; P: Integer): Double;
function Hypot(X, Y: Double): Double;
function Sign(X: Double): Integer;
function ArcTan2(Y, X: Double): Double;
function Cot(X: Double): Double;
function Cotan(X: Double): Double;
function Sec(X: Double): Double;
function Csc(X: Double): Double;
function DegToRad(Deg: Double): Double;
function RadToDeg(Rad: Double): Double;
function GradToRad(Grad: Double): Double;
function RadToGrad(Rad: Double): Double;
function CycleToRad(Cycles: Double): Double;
function RadToCycle(Rad: Double): Double;
function Floor64(X: Double): Int64;
function Ceil64(X: Double): Int64;
function InRange(Value, AMin, AMax: Int64): Boolean;
function EnsureRange(Value, AMin, AMax: Int64): Int64;
function _InRangeF(Value, AMin, AMax: Double): Boolean;
function _EnsureRangeF(Value, AMin, AMax: Double): Double;
function CompareValue(A, B: Int64): TValueRelationship;
function _CompareValueF(A, B: Double; Delta: Double = 0): TValueRelationship;
function RandomRange(AFrom, ATo: Integer): Integer;
{ Free Pascal's LongInt form: the quotient truncates toward zero and the
  remainder takes the dividend's sign, as div and mod do. }
procedure DivMod(Dividend, Divisor: LongInt; var Result, Remainder: LongInt);

function Sum(const Data: array of Double): Double;
function SumOfSquares(const Data: array of Double): Double;
function Mean(const Data: array of Double): Double;
function MinValue(const Data: array of Double): Double;
function MaxValue(const Data: array of Double): Double;
function SquaredDeviations(const Data: array of Double): Double;
function Variance(const Data: array of Double): Double;
function StdDev(const Data: array of Double): Double;
function PopnVariance(const Data: array of Double): Double;
function PopnStdDev(const Data: array of Double): Double;
function SumInt(const Data: array of Int64): Int64;
function MinIntValue(const Data: array of Integer): Integer;
function MaxIntValue(const Data: array of Integer): Integer;

implementation

var
  CurrentPrecisionMode: TFPUPrecisionMode = pmDouble;

function GetPrecisionMode: TFPUPrecisionMode;
begin
  GetPrecisionMode := CurrentPrecisionMode;
end;

function SetPrecisionMode(const Precision: TFPUPrecisionMode): TFPUPrecisionMode;
begin
  SetPrecisionMode := CurrentPrecisionMode;
  CurrentPrecisionMode := Precision;
end;

function IntPower(Base: Double; Exponent: Integer): Double;
var
  i: Integer;
  r: Double;
begin
  i := Abs(Exponent);
  r := 1.0;
  while i > 0 do
  begin
    while (i and 1) = 0 do
    begin
      i := i shr 1;
      Base := Base * Base;
    end;
    i := i - 1;
    r := r * Base;
  end;
  if Exponent < 0 then
    r := 1.0 / r;
  IntPower := r;
end;

function Log2(X: Double): Double;
begin
  Log2 := Ln(X) / Ln(2.0);
end;

function LogN(N, X: Double): Double;
begin
  LogN := Ln(X) / Ln(N);
end;

function Ldexp(X: Double; P: Integer): Double;
begin
  Ldexp := X * IntPower(2.0, P);
end;

procedure SinCos(Theta: Double; var SinValue, CosValue: Double);
begin
  SinValue := Sin(Theta);
  CosValue := Cos(Theta);
end;

function ArcSinh(X: Double): Double;
begin
  ArcSinh := Ln(X + Sqrt(X * X + 1));
end;

function ArcCosh(X: Double): Double;
begin
  ArcCosh := Ln(X + Sqrt(X * X - 1));
end;

function ArcTanh(X: Double): Double;
begin
  ArcTanh := 0.5 * Ln((1 + X) / (1 - X));
end;

function Hypot(X, Y: Double): Double;
begin
  X := Abs(X);
  Y := Abs(Y);
  if X > Y then
    Hypot := X * Sqrt(1.0 + Sqr(Y / X))
  else if Y > 0.0 then
    Hypot := Y * Sqrt(1.0 + Sqr(X / Y))
  else
    Hypot := X;
end;

function Sign(X: Double): Integer;
begin
  if X > 0.0 then
    Sign := 1
  else if X < 0.0 then
    Sign := -1
  else
    Sign := 0;
end;

function ArcTan2(Y, X: Double): Double;
begin
  if X > 0.0 then
    ArcTan2 := ArcTan(Y / X)
  else if X < 0.0 then
  begin
    if Y >= 0.0 then
      ArcTan2 := ArcTan(Y / X) + Pi
    else
      ArcTan2 := ArcTan(Y / X) - Pi;
  end
  else if Y > 0.0 then
    ArcTan2 := Pi / 2.0
  else if Y < 0.0 then
    ArcTan2 := -Pi / 2.0
  else
    ArcTan2 := 0.0;
end;

function Cot(X: Double): Double;
begin
  Cot := Cos(X) / Sin(X);
end;

function Cotan(X: Double): Double;
begin
  Cotan := Cos(X) / Sin(X);
end;

function Sec(X: Double): Double;
begin
  Sec := 1.0 / Cos(X);
end;

function Csc(X: Double): Double;
begin
  Csc := 1.0 / Sin(X);
end;

function DegToRad(Deg: Double): Double;
begin
  DegToRad := Deg * (Pi / 180.0);
end;

function RadToDeg(Rad: Double): Double;
begin
  RadToDeg := Rad * (180.0 / Pi);
end;

function GradToRad(Grad: Double): Double;
begin
  GradToRad := Grad * (Pi / 200.0);
end;

function RadToGrad(Rad: Double): Double;
begin
  RadToGrad := Rad * (200.0 / Pi);
end;

function CycleToRad(Cycles: Double): Double;
begin
  CycleToRad := 2.0 * Pi * Cycles;
end;

function RadToCycle(Rad: Double): Double;
begin
  RadToCycle := Rad / (2.0 * Pi);
end;

function Floor64(X: Double): Int64;
begin
  Floor64 := Floor(X);
end;

function Ceil64(X: Double): Int64;
begin
  Ceil64 := Ceil(X);
end;

procedure DivMod(Dividend, Divisor: LongInt; var Result, Remainder: LongInt);
begin
  Result := Dividend div Divisor;
  Remainder := Dividend - Result * Divisor;
end;

function InRange(Value, AMin, AMax: Int64): Boolean;
begin
  InRange := (Value >= AMin) and (Value <= AMax);
end;

function EnsureRange(Value, AMin, AMax: Int64): Int64;
begin
  if Value < AMin then
    EnsureRange := AMin
  else if Value > AMax then
    EnsureRange := AMax
  else
    EnsureRange := Value;
end;

function _InRangeF(Value, AMin, AMax: Double): Boolean;
begin
  _InRangeF := (Value >= AMin) and (Value <= AMax);
end;

function _EnsureRangeF(Value, AMin, AMax: Double): Double;
begin
  if Value < AMin then
    _EnsureRangeF := AMin
  else if Value > AMax then
    _EnsureRangeF := AMax
  else
    _EnsureRangeF := Value;
end;

function CompareValue(A, B: Int64): TValueRelationship;
begin
  if A < B then
    CompareValue := LessThanValue
  else if A > B then
    CompareValue := GreaterThanValue
  else
    CompareValue := EqualsValue;
end;

function _CompareValueF(A, B: Double; Delta: Double = 0): TValueRelationship;
begin
  if Abs(A - B) <= Delta then
    _CompareValueF := EqualsValue
  else if A < B then
    _CompareValueF := LessThanValue
  else
    _CompareValueF := GreaterThanValue;
end;

function RandomRange(AFrom, ATo: Integer): Integer;
begin
  if AFrom < ATo then
    RandomRange := Random(ATo - AFrom) + AFrom
  else
    RandomRange := Random(AFrom - ATo) + ATo;
end;

function Sum(const Data: array of Double): Double;
var
  i: Integer;
  s: Double;
begin
  s := 0.0;
  for i := 0 to High(Data) do
    s := s + Data[i];
  Sum := s;
end;

function SumOfSquares(const Data: array of Double): Double;
var
  i: Integer;
  s: Double;
begin
  s := 0.0;
  for i := 0 to High(Data) do
    s := s + Sqr(Data[i]);
  SumOfSquares := s;
end;

function Mean(const Data: array of Double): Double;
begin
  Mean := Sum(Data) / Length(Data);
end;

function MinValue(const Data: array of Double): Double;
var
  i: Integer;
  m: Double;
begin
  m := Data[0];
  for i := 1 to High(Data) do
    if Data[i] < m then
      m := Data[i];
  MinValue := m;
end;

function MaxValue(const Data: array of Double): Double;
var
  i: Integer;
  m: Double;
begin
  m := Data[0];
  for i := 1 to High(Data) do
    if Data[i] > m then
      m := Data[i];
  MaxValue := m;
end;

{ Sum of squared distances from the mean. }
function SquaredDeviations(const Data: array of Double): Double;
var
  i: Integer;
  m, s: Double;
begin
  m := Mean(Data);
  s := 0.0;
  for i := 0 to High(Data) do
    s := s + Sqr(Data[i] - m);
  SquaredDeviations := s;
end;

function Variance(const Data: array of Double): Double;
begin
  if Length(Data) < 2 then
    Variance := 0.0
  else
    Variance := SquaredDeviations(Data) / (Length(Data) - 1);
end;

function StdDev(const Data: array of Double): Double;
begin
  StdDev := Sqrt(Variance(Data));
end;

function PopnVariance(const Data: array of Double): Double;
begin
  PopnVariance := SquaredDeviations(Data) / Length(Data);
end;

function PopnStdDev(const Data: array of Double): Double;
begin
  PopnStdDev := Sqrt(PopnVariance(Data));
end;

function SumInt(const Data: array of Int64): Int64;
var
  i: Integer;
  s: Int64;
begin
  s := 0;
  for i := 0 to High(Data) do
    s := s + Data[i];
  SumInt := s;
end;

function MinIntValue(const Data: array of Integer): Integer;
var
  i, m: Integer;
begin
  m := Data[0];
  for i := 1 to High(Data) do
    if Data[i] < m then
      m := Data[i];
  MinIntValue := m;
end;

function MaxIntValue(const Data: array of Integer): Integer;
var
  i, m: Integer;
begin
  m := Data[0];
  for i := 1 to High(Data) do
    if Data[i] > m then
      m := Data[i];
  MaxIntValue := m;
end;

end.
