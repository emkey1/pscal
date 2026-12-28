program RoutinesAndTypes;
{ What the tree says besides its shape: parameters by reference and const, an exit from a routine,
  enumerations and records, a forward routine, constants made of others, for, repeat and case. }
const
  Base = 4;
  Twice = Base * 2;
type
  TColour = (Red, Green, Blue);
  TPoint = record
    X, Y: Integer;
  end;
  TRow = array[1..Twice] of Integer;
var
  Points: array[0..2] of TPoint;
  Row: TRow;
  C: TColour;
  I, Sum: Integer;

function Later(N: Integer): Integer; forward;

procedure Move(var P: TPoint; const By: TPoint);
begin
  P.X := P.X + By.X;
  P.Y := P.Y + By.Y;
end;

function FirstOver(Limit: Integer): Integer;
var
  K: Integer;
begin
  FirstOver := -1;
  for K := 1 to Twice do
    if Row[K] > Limit then
    begin
      FirstOver := K;
      Exit;
    end;
end;

function Later(N: Integer): Integer;
begin
  if N <= 1 then Later := 1 else Later := N * Later(N - 1);
end;

begin
  for I := 0 to 2 do
  begin
    Points[I].X := I;
    Points[I].Y := 10 * I;
  end;
  Move(Points[1], Points[2]);
  WriteLn(Points[1].X, ',', Points[1].Y);
  for I := 1 to Twice do Row[I] := I * I;
  WriteLn(FirstOver(20), ' ', FirstOver(1000), ' ', Later(5));
  Sum := 0;
  I := Twice;
  repeat
    Sum := Sum + Row[I];
    Dec(I, 2);
  until I <= 0;
  WriteLn(Sum);
  for C := Red to Blue do
    case C of
      Red: Write('stop ');
      Green, Blue: Write(Ord(C), ' ');
    end;
  WriteLn;
  WriteLn('a \n stays as it is', True);
end.
