unit Dos;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }
{$MINFPCONSTPREC 64} { real literals are Doubles here, as the code was written for. }

interface

{ All DOS routines are now provided as VM builtins. }

const
  myBlack        = 0; // Working around some parser oddness

type
  { What FindFirst and FindNext found. Those that begin with _ are the search's own. }
  SearchRec = record
    Name: string[255];
    Attr: Byte;
    Time: LongInt; { as UnpackTime takes it }
    Size: Int64;
    _Names, _Folder: AnsiString;
    _At: Int64;
    _Without: LongInt;
  end;

  DateTime = record
    Year, Month, Day, Hour, Min, Sec: Word;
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

{ FindFirst(Path, Attr, Rec) looks for the files whose names fit Path, in which
  the last part may have '*' and '?'. FindNext(Rec) goes on to the next and
  FindClose(Rec) ends it. DosError is 0 when one was found and 18 when there is
  none (or none left). Directories, hidden files (.name) and sockets, pipes and
  devices are found only when Attr has Directory, Hidden and SysFile. }
var
  DosError: Integer = 0;

procedure _DFindFirst(const Path: string; Attr: Word; var F: SearchRec);
procedure _DFindNext(var F: SearchRec);
procedure _DFindClose(var F: SearchRec);
procedure UnpackTime(P: LongInt; var T: DateTime);
procedure PackTime(var T: DateTime; var P: LongInt);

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

{ Days from 1970-01-01, and back. }
function _DosDate(Seconds: Int64): LongInt;
var
  Days, Era, D, Y, M: Int64;
  Left: LongInt;
  T: DateTime;
begin
  Days := Seconds div 86400;
  Left := Seconds mod 86400;
  if Left < 0 then
  begin
    Left := Left + 86400;
    Dec(Days);
  end;
  D := Days + 719468;
  Era := D div 146097;
  D := D mod 146097;
  Y := (D - D div 1460 + D div 36524 - D div 146096) div 365;
  D := D - (365 * Y + Y div 4 - Y div 100);
  M := (5 * D + 2) div 153;
  T.Day := D - (153 * M + 2) div 5 + 1;
  if M < 10 then T.Month := M + 3 else T.Month := M - 9;
  T.Year := Y + Era * 400 + Ord(T.Month <= 2);
  T.Hour := Left div 3600;
  T.Min := Left div 60 mod 60;
  T.Sec := Left mod 60;
  PackTime(T, _DosDate);
end;

procedure UnpackTime(P: LongInt; var T: DateTime);
begin
  T.Sec := (P and 31) * 2;
  T.Min := (P shr 5) and 63;
  T.Hour := (P shr 11) and 31;
  T.Day := (P shr 16) and 31;
  T.Month := (P shr 21) and 15;
  T.Year := ((P shr 25) and 127) + 1980;
end;

procedure PackTime(var T: DateTime; var P: LongInt);
begin
  P := LongInt((Int64(T.Year - 1980) and 127) shl 25 + T.Month shl 21 + T.Day shl 16 + T.Hour shl 11 + T.Min shl 5 + T.Sec shr 1);
end;

{ Fills F in for the file, unless F leaves such files out. }
function _DFound(const Path: AnsiString; const Name: string; var F: SearchRec): Boolean;
var
  Mode, Kind: Int64;
  A: Word;
begin
  _DFound := False;
  Mode := __pas_file_info(Path, False, 2);
  if Mode < 0 then Exit;
  Kind := Mode and $F000;
  A := 0;
  if Kind = $4000 then A := Directory;
  if (Mode and 128) = 0 then A := A or ReadOnly;
  if (Kind = $C000) or (Kind = $6000) or (Kind = $2000) or (Kind = $1000) then A := A or SysFile;
  if (Length(Name) > 1) and (Name[1] = '.') and (Name <> '..') then A := A or Hidden;
  if (A and F._Without) <> 0 then Exit;
  F.Name := Name;
  F.Attr := A;
  F.Size := __pas_file_info(Path, False, 0);
  F.Time := _DosDate(__pas_local_seconds(__pas_file_info(Path, False, 1)));
  _DFound := True;
end;

procedure _DFindNext(var F: SearchRec);
var
  From: Int64;
  Name: string;
begin
  while F._At <= Length(F._Names) do
  begin
    From := F._At;
    while F._Names[F._At] <> '/' do Inc(F._At);
    Name := Copy(F._Names, From, F._At - From);
    Inc(F._At);
    if _DFound(F._Folder + Name, Name, F) then
    begin
      DosError := 0;
      Exit;
    end;
  end;
  DosError := 18;
end;

procedure _DFindFirst(const Path: string; Attr: Word; var F: SearchRec);
var
  I: Integer;
  Last: string;
begin
  F._Without := (not LongInt(Attr)) and $1E;
  F._Names := '';
  F._At := 1;
  I := Length(Path);
  while (I > 0) and (Path[I] <> '/') do Dec(I);
  F._Folder := Copy(Path, 1, I);
  Last := Copy(Path, I + 1, Length(Path));
  if (Pos('*', Last) = 0) and (Pos('?', Last) = 0) then
  begin
    if (Path <> '') and _DFound(Path, Last, F) then DosError := 0 else DosError := 18;
    Exit;
  end;
  if F._Folder = '' then F._Names := __pas_find_names('.', Last)
  else F._Names := __pas_find_names(F._Folder, Last);
  _DFindNext(F);
end;

procedure _DFindClose(var F: SearchRec);
begin
  F._Names := '';
  F._At := 1;
end;

begin
end.
