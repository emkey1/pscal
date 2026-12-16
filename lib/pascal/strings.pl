unit Strings;
{ Free Pascal's Strings unit. Most of its PChar routines (StrLen, StrPas,
  StrCopy, StrPCopy, StrLCopy, StrPLCopy, StrCat, StrComp, StrIComp,
  StrLComp, StrLIComp, StrEnd, StrScan, StrPos, StrUpper, StrLower, StrNew,
  StrAlloc, StrDispose) are VM builtins; the rest are here, built on them,
  and do what Free Pascal 3.2.2's do. }

interface

const
  __pas_strings_unit = 1;

{ Copies L characters from Source to Dest (a #0 among them included);
  the two may overlap. Returns Dest. }
function StrMove(Dest, Source: PChar; L: SizeInt): PChar;
{ StrCopy, returning the end of the copy (its #0) instead of Dest. }
function StrECopy(Dest, Source: PChar): PChar;
{ Appends Source to Dest while Dest stays at most MaxLen characters long. }
function StrLCat(Dest, Source: PChar; MaxLen: SizeInt): PChar;
{ The last C in P, or nil; for C = #0, P's terminating #0. }
function StrRScan(P: PChar; C: Char): PChar;

implementation

function StrMove(Dest, Source: PChar; L: SizeInt): PChar;
var
  I: SizeInt;
begin
  if PtrUInt(Dest) > PtrUInt(Source) then
    for I := L - 1 downto 0 do
      Dest[I] := Source[I]
  else
    for I := 0 to L - 1 do
      Dest[I] := Source[I];
  StrMove := Dest;
end;

function StrECopy(Dest, Source: PChar): PChar;
begin
  StrCopy(Dest, Source);
  StrECopy := StrEnd(Dest);
end;

function StrLCat(Dest, Source: PChar; MaxLen: SizeInt): PChar;
var
  Len: SizeInt;
begin
  Len := StrLen(Dest);
  if Len < MaxLen then
    StrLCopy(Dest + Len, Source, MaxLen - Len);
  StrLCat := Dest;
end;

function StrRScan(P: PChar; C: Char): PChar;
var
  Found: PChar;
begin
  Found := nil;
  while P^ <> #0 do
  begin
    if P^ = C then
      Found := P;
    P := P + 1;
  end;
  if C = #0 then
    Found := P;
  StrRScan := Found;
end;

begin
end.
