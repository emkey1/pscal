program Sample;
const
  Limit = 5;
type
  TPoint = record
    X, Y: Integer;
  end;
var
  Total, I: Integer;
  P: TPoint;
  Squares: array[1..Limit] of Integer;

{ The square of N, or 0 when it is odd. }
function EvenSquare(N: Integer): Integer;
begin
  if N mod 2 = 0 then
    EvenSquare := N * N
  else
    EvenSquare := 0;
end;

begin
  Total := 0;
  for I := 1 to Limit do
  begin
    Squares[I] := EvenSquare(I);
    Total := Total + Squares[I];
  end;
  P.X := 2 + 3 * 4;
  P.Y := Total;
  WriteLn('Total: ', Total, ' é');
  WriteLn(P.X, ' ', P.Y);
end.
