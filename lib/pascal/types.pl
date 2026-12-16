unit Types;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }

{ Free Pascal's Types unit: points, rectangles and sizes with the routines
  that work on them, as Free Pascal 3.2.2 has them. TRect's two views,
  Left/Top/Right/Bottom and TopLeft/BottomRight, are the same bytes. A
  point is inside a rectangle when Left <= X < Right and Top <= Y < Bottom.
  The records' methods (TPoint.Add, TRect.Width ...) are not here: PSCAL
  Pascal has no classes, so use the routines. }

interface

type
  TPoint = record
    X: Longint;
    Y: Longint;
  end;
  PPoint = ^TPoint;

  TRect = record
    case Integer of
      0: (Left, Top, Right, Bottom: Longint);
      1: (TopLeft, BottomRight: TPoint);
  end;
  PRect = ^TRect;

  TSize = record
    cx: Longint;
    cy: Longint;
  end;
  PSize = ^TSize;

  TSmallPoint = record
    X: SmallInt;
    Y: SmallInt;
  end;

  TPointF = record
    X: Single;
    Y: Single;
  end;

  TDuplicates = (dupIgnore, dupAccept, dupError);

function Point(X, Y: Longint): TPoint;
function PointF(X, Y: Single): TPointF;
function Rect(Left, Top, Right, Bottom: Longint): TRect;
function Bounds(ALeft, ATop, AWidth, AHeight: Longint): TRect;
function Size(AWidth, AHeight: Longint): TSize;
function SmallPoint(X, Y: SmallInt): TSmallPoint;
function EqualRect(const R1, R2: TRect): Boolean;
function PtInRect(const Rect: TRect; const P: TPoint): Boolean;
function IsRectEmpty(const Rect: TRect): Boolean;
function IntersectRect(var Rect: TRect; const R1, R2: TRect): Boolean;
function UnionRect(var Rect: TRect; const R1, R2: TRect): Boolean;
function OffsetRect(var Rect: TRect; DX, DY: Longint): Boolean;
function InflateRect(var Rect: TRect; DX, DY: Longint): Boolean;
function CenterPoint(const Rect: TRect): TPoint;

implementation

function Point(X, Y: Longint): TPoint;
var
  P: TPoint;
begin
  P.X := X;
  P.Y := Y;
  Point := P;
end;

function PointF(X, Y: Single): TPointF;
var
  P: TPointF;
begin
  P.X := X;
  P.Y := Y;
  PointF := P;
end;

function Rect(Left, Top, Right, Bottom: Longint): TRect;
var
  R: TRect;
begin
  R.Left := Left;
  R.Top := Top;
  R.Right := Right;
  R.Bottom := Bottom;
  Rect := R;
end;

function Bounds(ALeft, ATop, AWidth, AHeight: Longint): TRect;
begin
  Bounds := Rect(ALeft, ATop, ALeft + AWidth, ATop + AHeight);
end;

function Size(AWidth, AHeight: Longint): TSize;
var
  S: TSize;
begin
  S.cx := AWidth;
  S.cy := AHeight;
  Size := S;
end;

function SmallPoint(X, Y: SmallInt): TSmallPoint;
var
  P: TSmallPoint;
begin
  P.X := X;
  P.Y := Y;
  SmallPoint := P;
end;

function EqualRect(const R1, R2: TRect): Boolean;
begin
  EqualRect := (R1.Left = R2.Left) and (R1.Right = R2.Right) and
               (R1.Top = R2.Top) and (R1.Bottom = R2.Bottom);
end;

function PtInRect(const Rect: TRect; const P: TPoint): Boolean;
begin
  PtInRect := (P.Y >= Rect.Top) and (P.Y < Rect.Bottom) and
              (P.X >= Rect.Left) and (P.X < Rect.Right);
end;

function IsRectEmpty(const Rect: TRect): Boolean;
begin
  IsRectEmpty := (Rect.Right <= Rect.Left) or (Rect.Bottom <= Rect.Top);
end;

function IntersectRect(var Rect: TRect; const R1, R2: TRect): Boolean;
var
  L: TRect;
begin
  L := R1;
  if R2.Left > R1.Left then L.Left := R2.Left;
  if R2.Top > R1.Top then L.Top := R2.Top;
  if R2.Right < R1.Right then L.Right := R2.Right;
  if R2.Bottom < R1.Bottom then L.Bottom := R2.Bottom;
  if IsRectEmpty(L) then
  begin
    Rect := Types.Rect(0, 0, 0, 0);
    IntersectRect := False;
  end
  else
  begin
    Rect := L;
    IntersectRect := True;
  end;
end;

function UnionRect(var Rect: TRect; const R1, R2: TRect): Boolean;
var
  L: TRect;
begin
  L := R1;
  if R2.Left < R1.Left then L.Left := R2.Left;
  if R2.Top < R1.Top then L.Top := R2.Top;
  if R2.Right > R1.Right then L.Right := R2.Right;
  if R2.Bottom > R1.Bottom then L.Bottom := R2.Bottom;
  if IsRectEmpty(L) then
  begin
    Rect := Types.Rect(0, 0, 0, 0);
    UnionRect := False;
  end
  else
  begin
    Rect := L;
    UnionRect := True;
  end;
end;

function OffsetRect(var Rect: TRect; DX, DY: Longint): Boolean;
begin
  Rect.Left := Rect.Left + DX;
  Rect.Top := Rect.Top + DY;
  Rect.Right := Rect.Right + DX;
  Rect.Bottom := Rect.Bottom + DY;
  OffsetRect := True;
end;

function InflateRect(var Rect: TRect; DX, DY: Longint): Boolean;
begin
  Rect.Left := Rect.Left - DX;
  Rect.Top := Rect.Top - DY;
  Rect.Right := Rect.Right + DX;
  Rect.Bottom := Rect.Bottom + DY;
  InflateRect := True;
end;

function CenterPoint(const Rect: TRect): TPoint;
begin
  CenterPoint := Point((Rect.Left + Rect.Right) div 2, (Rect.Top + Rect.Bottom) div 2);
end;

begin
end.
