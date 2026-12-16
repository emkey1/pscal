unit Dos;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }
{$MINFPCONSTPREC 64} { real literals are Doubles here, as the code was written for. }

interface

{ All DOS routines are now provided as VM builtins. }

const
  myBlack        = 0; // Working around some parser oddness

type
  SearchRec = record
    Name: string;
    Attr: integer;
  end;

  { Free Pascal's path string types, ShortStrings as there. }
  ComStr = string[255];
  PathStr = string[255];
  DirStr = string[255];
  NameStr = string[255];
  ExtStr = string[255];

const
  { File attributes, as Free Pascal's Dos unit has them. }
  ReadOnly = $01;
  Hidden = $02;
  SysFile = $04;
  VolumeID = $08;
  Directory = $10;
  Archive = $20;
  AnyFile = $3F;

{ FSplit cuts a path into its directory (with the last '/'), name and
  extension (from the name's last '.'); '\' counts as '/', as in Free
  Pascal. FExpand gives the absolute path, '.' and '..' worked out and a
  leading '~' as $HOME. FSearch looks for a file in the current directory,
  then in each directory of DirList (separated by ':' or ';'), and gives
  the path it found or ''. SwapVectors does nothing, as on Free Pascal's
  Unix systems. }
procedure FSplit(Path: PathStr; var Dir: DirStr; var Name: NameStr; var Ext: ExtStr);
function FExpand(const Path: PathStr): PathStr;
function FSearch(Path: PathStr; DirList: string): PathStr;
procedure SwapVectors;

implementation

function _DosSlashes(const S: string): string;
var
  I: Integer;
  R: string;
begin
  R := S;
  for I := 1 to Length(R) do
    if R[I] = '\' then R[I] := '/';
  _DosSlashes := R;
end;

procedure FSplit(Path: PathStr; var Dir: DirStr; var Name: NameStr; var Ext: ExtStr);
var
  P, DirEnd, Dot: Integer;
  Rest: string;
begin
  Path := _DosSlashes(Path);
  DirEnd := 0;
  for P := Length(Path) downto 1 do
    if Path[P] = '/' then
    begin
      DirEnd := P;
      Break;
    end;
  Dir := Copy(Path, 1, DirEnd);
  Rest := Copy(Path, DirEnd + 1, 255);
  Dot := 0;
  for P := Length(Rest) downto 1 do
    if Rest[P] = '.' then
    begin
      Dot := P;
      Break;
    end;
  if Dot > 0 then
  begin
    Name := Copy(Rest, 1, Dot - 1);
    Ext := Copy(Rest, Dot, 255);
  end
  else
  begin
    Name := Rest;
    Ext := '';
  end;
end;

function FExpand(const Path: PathStr): PathStr;
var
  S, Part, Res: string;
  Parts: array of string;
  Count, I, J: Integer;
  Trailing: Boolean;
begin
  S := _DosSlashes(Path);
  if (Length(S) >= 1) and (S[1] = '~') and ((Length(S) = 1) or (S[2] = '/')) then
    S := GetEnv('HOME') + Copy(S, 2, Length(S));
  if (Length(S) = 0) or (S[1] <> '/') then
    S := GetCurrentDir + '/' + S;
  Trailing := (Length(S) > 1) and (S[Length(S)] = '/');
  SetLength(Parts, Length(S) + 1);
  Count := 0;
  I := 1;
  while I <= Length(S) do
  begin
    J := I;
    while (J <= Length(S)) and (S[J] <> '/') do Inc(J);
    Part := Copy(S, I, J - I);
    if (Part = '') or (Part = '.') then
      { nothing }
    else if Part = '..' then
    begin
      if Count > 0 then Dec(Count);
    end
    else
    begin
      Parts[Count] := Part;
      Inc(Count);
    end;
    I := J + 1;
  end;
  Res := '';
  for I := 0 to Count - 1 do
    Res := Res + '/' + Parts[I];
  if Res = '' then
    Res := '/'
  else if Trailing then
    Res := Res + '/';
  FExpand := Res;
end;

function FSearch(Path: PathStr; DirList: string): PathStr;
var
  I, J: Integer;
  Dir: string;
begin
  FSearch := '';
  if (Pos('?', Path) > 0) or (Pos('*', Path) > 0) then Exit;
  Path := _DosSlashes(Path);
  if FileExists(Path) then
  begin
    FSearch := Path;
    Exit;
  end;
  if (Length(Path) > 0) and (Path[1] = '/') then Exit;
  I := 1;
  while I <= Length(DirList) do
  begin
    J := I;
    while (J <= Length(DirList)) and (DirList[J] <> ':') and (DirList[J] <> ';') do Inc(J);
    Dir := _DosSlashes(Trim(Copy(DirList, I, J - I)));
    if Dir <> '' then
    begin
      if Dir[Length(Dir)] <> '/' then Dir := Dir + '/';
      if FileExists(Dir + Path) then
      begin
        FSearch := Dir + Path;
        Exit;
      end;
    end;
    I := J + 1;
  end;
end;

procedure SwapVectors;
begin
end;

begin
end.
