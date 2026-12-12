unit StrUtils;
{ Free Pascal's StrUtils unit. Most of its routines are VM builtins; the
  ones written here in Pascal follow Free Pascal's own definitions. }

interface

function Numb2USA(const S: string): string;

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

begin
end.
