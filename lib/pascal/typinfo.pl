unit TypInfo;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }

{ Free Pascal's TypInfo unit, the part for enumerations. PSCAL has no
  run-time type information: GetEnumName(TypeInfo(T), N) and
  GetEnumValue(TypeInfo(T), S), for an enumerated type T, are rewritten when
  the program is compiled into calls of the routines below, with T's value
  names, spelled as T's declaration spells them, as Names. }

interface

{ The name of ordinal N, or '' when N is not one of the type's ordinals. }
function _TIEnumName(N: Int64; const Names: array of string): string;

{ The ordinal of the value named S, the case ignored, or -1. }
function _TIEnumValue(const S: string; const Names: array of string): Integer;

implementation

function _TILower(const S: string): string;
var
  I: Integer;
begin
  Result := S;
  for I := 1 to Length(Result) do
    if (Result[I] >= 'A') and (Result[I] <= 'Z') then
      Result[I] := Chr(Ord(Result[I]) + 32);
end;

function _TIEnumName(N: Int64; const Names: array of string): string;
begin
  if (N >= 0) and (N <= High(Names)) then
    Result := Names[N]
  else
    Result := '';
end;

function _TIEnumValue(const S: string; const Names: array of string): Integer;
var
  I: Integer;
  Wanted: string;
begin
  Wanted := _TILower(S);
  Result := -1;
  for I := 0 to High(Names) do
    if _TILower(Names[I]) = Wanted then
    begin
      Result := I;
      Exit;
    end;
end;

end.
