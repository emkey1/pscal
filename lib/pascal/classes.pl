unit Classes;
{$H+}
{ Free Pascal's TStringList, without classes.

  PSCAL Pascal has no classes. TStringList here is a pointer to a record
  with methods, and the front end turns the class syntax a Free Pascal
  program uses into calls on it:
    L := TStringList.Create        L := PscalStringListCreate
    L.Free, FreeAndNil(L)          PscalStringListFree(L) (and L := nil)
    L[i], L.Strings[i]             L.PscGet(i), L.PscPut(i, v)
    L.Text, L.Count, L.Sorted ...  L.PscGetText, L.PscSetText(v) ...
    for S in L do                  a counted loop over L.PscGet(i)
  Everything else (Add, Delete, IndexOf, Sort, LoadFromFile ...) is a
  method of the record and is called as written. The behaviour follows
  Free Pascal 3.2.2's TStrings and TStringList: a list that is not case
  sensitive (the default) compares with AnsiCompareText, a sorted list
  keeps its order on Add and refuses Insert, and the errors are the same
  exceptions with the same messages. Sort is a stable merge sort, so
  strings that compare equal keep their order; Free Pascal's quicksort
  picks a random pivot and may order them differently. Objects, owned
  objects and custom sort functions are not supported. }

interface

uses SysUtils;

type
  TDuplicates = (dupIgnore, dupAccept, dupError);

  TStringList = ^TPscalStringListData;
  TStrings = TStringList;

  TPscalStringListData = record
    FList: array of string;
    FCount: Integer;
    FSorted: Boolean;
    FDuplicates: TDuplicates;
    FCaseSensitive: Boolean;
    FDelimiter: Char;
    FQuoteChar: Char;
    FStrictDelimiter: Boolean;
    FNameValueSeparator: Char;

    function Add(const S: string): Integer;
    procedure Append(const S: string);
    function AddPair(const AName, AValue: string): Integer;
    procedure AddStrings(Other: TStringList);
    procedure AddText(const S: string);
    procedure Assign(Other: TStringList);
    procedure Clear;
    procedure Delete(Index: Integer);
    procedure Insert(Index: Integer; const S: string);
    procedure Exchange(Index1, Index2: Integer);
    procedure Move(CurIndex, NewIndex: Integer);
    function IndexOf(const S: string): Integer;
    function IndexOfName(const AName: string): Integer;
    function Find(const S: string; var Index: Integer): Boolean;
    function Equals(Other: TStringList): Boolean;
    procedure Sort;
    procedure LoadFromFile(const FileName: string);
    procedure SaveToFile(const FileName: string);
    procedure BeginUpdate;
    procedure EndUpdate;

    function PscCompare(const S1, S2: string): Integer;
    procedure PscCheckIndex(Index: Integer);
    procedure PscInsertAt(Index: Integer; const S: string);
    procedure PscMergeSort(var Tmp: array of string; Lo, Hi: Integer);

    function PscGet(Index: Integer): string;
    procedure PscPut(Index: Integer; const S: string);
    function PscGetCount: Integer;
    function PscGetCapacity: Integer;
    procedure PscSetCapacity(Value: Integer);
    function PscGetText: string;
    procedure PscSetText(const Value: string);
    function PscGetDelimitedText: string;
    procedure PscSetDelimitedText(const Value: string);
    function PscGetCommaText: string;
    procedure PscSetCommaText(const Value: string);
    function PscGetDelimiter: Char;
    procedure PscSetDelimiter(Value: Char);
    function PscGetQuoteChar: Char;
    procedure PscSetQuoteChar(Value: Char);
    function PscGetStrictDelimiter: Boolean;
    procedure PscSetStrictDelimiter(Value: Boolean);
    function PscGetNameValueSeparator: Char;
    procedure PscSetNameValueSeparator(Value: Char);
    function PscGetSorted: Boolean;
    procedure PscSetSorted(Value: Boolean);
    function PscGetDuplicates: TDuplicates;
    procedure PscSetDuplicates(Value: TDuplicates);
    function PscGetCaseSensitive: Boolean;
    procedure PscSetCaseSensitive(Value: Boolean);
    function PscGetName(Index: Integer): string;
    function PscGetValue(const AName: string): string;
    procedure PscSetValue(const AName, AValue: string);
    function PscGetValueFromIndex(Index: Integer): string;
    procedure PscSetValueFromIndex(Index: Integer; const AValue: string);
  end;

function PscalStringListCreate: TStringList;
procedure PscalStringListFree(L: TStringList);

implementation

function PscalStringListCreate: TStringList;
var
  L: TStringList;
begin
  New(L);
  L^.FCount := 0;
  L^.FSorted := False;
  L^.FDuplicates := dupIgnore;
  L^.FCaseSensitive := False;
  L^.FDelimiter := ',';
  L^.FQuoteChar := '"';
  L^.FStrictDelimiter := False;
  L^.FNameValueSeparator := '=';
  PscalStringListCreate := L;
end;

{ Free on nil does nothing, as in Free Pascal. }
procedure PscalStringListFree(L: TStringList);
begin
  if L <> nil then
  begin
    SetLength(L^.FList, 0);
    Dispose(L);
  end;
end;

function TPscalStringListData.PscCompare(const S1, S2: string): Integer;
begin
  if myself^.FCaseSensitive then
    Result := AnsiCompareStr(S1, S2)
  else
    Result := AnsiCompareText(S1, S2);
end;

procedure TPscalStringListData.PscCheckIndex(Index: Integer);
begin
  if (Index < 0) or (Index >= myself^.FCount) then
    raise EStringListError.CreateFmt('List index (%d) out of bounds', [Index]);
end;

procedure TPscalStringListData.PscInsertAt(Index: Integer; const S: string);
var
  i: Integer;
begin
  if myself^.FCount >= Length(myself^.FList) then
  begin
    if Length(myself^.FList) < 16 then
      SetLength(myself^.FList, 16)
    else
      SetLength(myself^.FList, Length(myself^.FList) * 2);
  end;
  for i := myself^.FCount downto Index + 1 do
    myself^.FList[i] := myself^.FList[i - 1];
  myself^.FList[Index] := S;
  Inc(myself^.FCount);
end;

function TPscalStringListData.Find(const S: string; var Index: Integer): Boolean;
var
  L, R, I, C: Integer;
begin
  Result := False;
  L := 0;
  R := myself^.FCount - 1;
  while L <= R do
  begin
    I := L + (R - L) div 2;
    C := myself^.PscCompare(myself^.FList[I], S);
    if C < 0 then
      L := I + 1
    else
    begin
      R := I - 1;
      if C = 0 then
      begin
        Result := True;
        if myself^.FDuplicates <> dupAccept then
          L := I;
      end;
    end;
  end;
  Index := L;
end;

function TPscalStringListData.Add(const S: string): Integer;
var
  Index: Integer;
begin
  if not myself^.FSorted then
    Index := myself^.FCount
  else if myself^.Find(S, Index) then
  begin
    case myself^.FDuplicates of
      dupIgnore:
        begin
          Result := Index;
          Exit;
        end;
      dupError:
        raise EStringListError.Create('String list does not allow duplicates');
    end;
  end;
  myself^.PscInsertAt(Index, S);
  Result := Index;
end;

procedure TPscalStringListData.Append(const S: string);
begin
  myself^.Add(S);
end;

function TPscalStringListData.AddPair(const AName, AValue: string): Integer;
begin
  Result := myself^.Add(AName + myself^.FNameValueSeparator + AValue);
end;

procedure TPscalStringListData.AddStrings(Other: TStringList);
var
  i, n: Integer;
begin
  n := Other^.FCount;
  for i := 0 to n - 1 do
    myself^.Add(Other^.FList[i]);
end;

procedure TPscalStringListData.Assign(Other: TStringList);
var
  i, n: Integer;
  Copied: array of string;
begin
  n := Other^.FCount;
  SetLength(Copied, n);
  for i := 0 to n - 1 do
    Copied[i] := Other^.FList[i];
  myself^.Clear;
  for i := 0 to n - 1 do
    myself^.Add(Copied[i]);
end;

procedure TPscalStringListData.Clear;
begin
  SetLength(myself^.FList, 0);
  myself^.FCount := 0;
end;

procedure TPscalStringListData.Delete(Index: Integer);
var
  i: Integer;
begin
  myself^.PscCheckIndex(Index);
  for i := Index to myself^.FCount - 2 do
    myself^.FList[i] := myself^.FList[i + 1];
  Dec(myself^.FCount);
  myself^.FList[myself^.FCount] := '';
end;

procedure TPscalStringListData.Insert(Index: Integer; const S: string);
begin
  if myself^.FSorted then
    raise EStringListError.Create('Operation not allowed on sorted list');
  if (Index < 0) or (Index > myself^.FCount) then
    raise EStringListError.CreateFmt('List index (%d) out of bounds', [Index]);
  myself^.PscInsertAt(Index, S);
end;

procedure TPscalStringListData.Exchange(Index1, Index2: Integer);
var
  T: string;
begin
  myself^.PscCheckIndex(Index1);
  myself^.PscCheckIndex(Index2);
  T := myself^.FList[Index1];
  myself^.FList[Index1] := myself^.FList[Index2];
  myself^.FList[Index2] := T;
end;

procedure TPscalStringListData.Move(CurIndex, NewIndex: Integer);
var
  T: string;
begin
  if CurIndex <> NewIndex then
  begin
    T := myself^.PscGet(CurIndex);
    myself^.Delete(CurIndex);
    myself^.Insert(NewIndex, T);
  end;
end;

function TPscalStringListData.IndexOf(const S: string): Integer;
var
  i: Integer;
begin
  if myself^.FSorted then
  begin
    if not myself^.Find(S, Result) then
      Result := -1;
    Exit;
  end;
  for i := 0 to myself^.FCount - 1 do
    if myself^.PscCompare(myself^.FList[i], S) = 0 then
    begin
      Result := i;
      Exit;
    end;
  Result := -1;
end;

function TPscalStringListData.IndexOfName(const AName: string): Integer;
var
  i, P: Integer;
  S: string;
begin
  for i := 0 to myself^.FCount - 1 do
  begin
    S := myself^.FList[i];
    P := Pos(myself^.FNameValueSeparator, S);
    if (P <> 0) and (myself^.PscCompare(Copy(S, 1, P - 1), AName) = 0) then
    begin
      Result := i;
      Exit;
    end;
  end;
  Result := -1;
end;

function TPscalStringListData.Equals(Other: TStringList): Boolean;
var
  i: Integer;
begin
  Result := False;
  if Other^.FCount <> myself^.FCount then
    Exit;
  for i := 0 to myself^.FCount - 1 do
    if myself^.FList[i] <> Other^.FList[i] then
      Exit;
  Result := True;
end;

procedure TPscalStringListData.PscMergeSort(var Tmp: array of string; Lo, Hi: Integer);
var
  Mid, i, j, k: Integer;
begin
  if Hi <= Lo then
    Exit;
  Mid := (Lo + Hi) div 2;
  myself^.PscMergeSort(Tmp, Lo, Mid);
  myself^.PscMergeSort(Tmp, Mid + 1, Hi);
  if myself^.PscCompare(myself^.FList[Mid], myself^.FList[Mid + 1]) <= 0 then
    Exit;
  for k := Lo to Hi do
    Tmp[k] := myself^.FList[k];
  i := Lo;
  j := Mid + 1;
  k := Lo;
  while (i <= Mid) and (j <= Hi) do
  begin
    if myself^.PscCompare(Tmp[i], Tmp[j]) <= 0 then
    begin
      myself^.FList[k] := Tmp[i];
      Inc(i);
    end
    else
    begin
      myself^.FList[k] := Tmp[j];
      Inc(j);
    end;
    Inc(k);
  end;
  while i <= Mid do
  begin
    myself^.FList[k] := Tmp[i];
    Inc(i);
    Inc(k);
  end;
  while j <= Hi do
  begin
    myself^.FList[k] := Tmp[j];
    Inc(j);
    Inc(k);
  end;
end;

procedure TPscalStringListData.Sort;
var
  Tmp: array of string;
begin
  if myself^.FCount > 1 then
  begin
    SetLength(Tmp, myself^.FCount);
    myself^.PscMergeSort(Tmp, 0, myself^.FCount - 1);
  end;
end;

{ The whole file is read and split as Text := is: a line ends at LF, CR or
  CR LF, and a last line break does not start an empty line. }
procedure TPscalStringListData.LoadFromFile(const FileName: string);
var
  F: Text;
  Line: string;
  E, P: Integer;
begin
  Assign(F, FileName);
  {$I-}
  Reset(F);
  {$I+}
  E := IOResult;
  if E <> 0 then
    raise EFOpenError.CreateFmt('Unable to open file "%s": %s', [FileName, SysErrorMessage(E)]);
  myself^.Clear;
  while not Eof(F) do
  begin
    Readln(F, Line);
    P := Pos(#13, Line);
    while P <> 0 do
    begin
      myself^.Add(Copy(Line, 1, P - 1));
      System.Delete(Line, 1, P);
      if Line = '' then
        Break;
      P := Pos(#13, Line);
    end;
    if (P = 0) then
      myself^.Add(Line);
  end;
  Close(F);
end;

procedure TPscalStringListData.SaveToFile(const FileName: string);
var
  F: Text;
  E, i: Integer;
begin
  Assign(F, FileName);
  {$I-}
  Rewrite(F);
  {$I+}
  E := IOResult;
  if E <> 0 then
    raise EFCreateError.CreateFmt('Unable to create file "%s": %s', [FileName, SysErrorMessage(E)]);
  for i := 0 to myself^.FCount - 1 do
    Writeln(F, myself^.FList[i]);
  Close(F);
end;

procedure TPscalStringListData.BeginUpdate;
begin
end;

procedure TPscalStringListData.EndUpdate;
begin
end;

function TPscalStringListData.PscGet(Index: Integer): string;
begin
  myself^.PscCheckIndex(Index);
  Result := myself^.FList[Index];
end;

procedure TPscalStringListData.PscPut(Index: Integer; const S: string);
begin
  if myself^.FSorted then
    raise EStringListError.Create('Operation not allowed on sorted list');
  myself^.PscCheckIndex(Index);
  myself^.FList[Index] := S;
end;

function TPscalStringListData.PscGetCount: Integer;
begin
  Result := myself^.FCount;
end;

function TPscalStringListData.PscGetCapacity: Integer;
begin
  Result := Length(myself^.FList);
end;

procedure TPscalStringListData.PscSetCapacity(Value: Integer);
begin
  if Value < myself^.FCount then
    raise EStringListError.CreateFmt('List capacity (%d) exceeded.', [Value]);
  SetLength(myself^.FList, Value);
end;

function TPscalStringListData.PscGetText: string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to myself^.FCount - 1 do
    Result := Result + myself^.FList[i] + LineEnding;
end;

procedure TPscalStringListData.AddText(const S: string);
var
  i, Start, N: Integer;
begin
  N := Length(S);
  i := 1;
  while i <= N do
  begin
    Start := i;
    while (i <= N) and (S[i] <> #10) and (S[i] <> #13) do
      Inc(i);
    myself^.Add(Copy(S, Start, i - Start));
    if (i <= N) and (S[i] = #13) then
      Inc(i);
    if (i <= N) and (S[i] = #10) then
      Inc(i);
  end;
end;

procedure TPscalStringListData.PscSetText(const Value: string);
begin
  myself^.Clear;
  myself^.AddText(Value);
end;

function TPscalStringListData.PscGetDelimitedText: string;
var
  i, j: Integer;
  S: string;
  DoQuote: Boolean;
  Q: Char;
begin
  Result := '';
  Q := myself^.FQuoteChar;
  for i := 0 to myself^.FCount - 1 do
  begin
    S := myself^.FList[i];
    DoQuote := False;
    for j := 1 to Length(S) do
      if (S[j] = #0) or (S[j] = Q) or (S[j] = myself^.FDelimiter) or
         ((not myself^.FStrictDelimiter) and (S[j] <= ' ')) then
      begin
        DoQuote := True;
        Break;
      end;
    if DoQuote and (Q <> #0) then
    begin
      Result := Result + Q;
      for j := 1 to Length(S) do
      begin
        if S[j] = Q then
          Result := Result + Q;
        Result := Result + S[j];
      end;
      Result := Result + Q;
    end
    else
      Result := Result + S;
    if i < myself^.FCount - 1 then
      Result := Result + myself^.FDelimiter;
  end;
  if (Length(Result) = 0) and (myself^.FCount = 1) then
    Result := Q + Q;
end;

procedure TPscalStringListData.PscSetDelimitedText(const Value: string);
var
  i, j, N: Integer;
  NotFirst: Boolean;
  Q, D: Char;
begin
  myself^.Clear;
  Q := myself^.FQuoteChar;
  D := myself^.FDelimiter;
  N := Length(Value);
  i := 1;
  NotFirst := False;
  while i <= N do
  begin
    if NotFirst and (i <= N) and (Value[i] = D) then
      Inc(i);
    if not myself^.FStrictDelimiter then
      while (i <= N) and (Ord(Value[i]) <= Ord(' ')) do
        Inc(i);
    if i <= N then
    begin
      if Value[i] = Q then
      begin
        j := i + 1;
        while (j <= N) and ((Value[j] <> Q) or ((j + 1 <= N) and (Value[j + 1] = Q))) do
        begin
          if Value[j] = Q then
            Inc(j, 2)
          else
            Inc(j);
        end;
        myself^.Add(StringReplace(Copy(Value, i + 1, j - i - 1), Q + Q, Q, [rfReplaceAll]));
        i := j + 1;
      end
      else
      begin
        j := i;
        if myself^.FStrictDelimiter then
          while (j <= N) and (Value[j] <> D) do
            Inc(j)
        else
          while (j <= N) and (Ord(Value[j]) > Ord(' ')) and (Value[j] <> D) do
            Inc(j);
        myself^.Add(Copy(Value, i, j - i));
        i := j;
      end;
    end
    else if NotFirst then
      myself^.Add('');
    if not myself^.FStrictDelimiter then
      while (i <= N) and (Ord(Value[i]) <= Ord(' ')) do
        Inc(i);
    NotFirst := True;
  end;
end;

function TPscalStringListData.PscGetCommaText: string;
var
  D, Q: Char;
  Strict: Boolean;
begin
  D := myself^.FDelimiter;
  Q := myself^.FQuoteChar;
  Strict := myself^.FStrictDelimiter;
  myself^.FDelimiter := ',';
  myself^.FQuoteChar := '"';
  myself^.FStrictDelimiter := False;
  Result := myself^.PscGetDelimitedText();
  myself^.FDelimiter := D;
  myself^.FQuoteChar := Q;
  myself^.FStrictDelimiter := Strict;
end;

procedure TPscalStringListData.PscSetCommaText(const Value: string);
var
  D, Q: Char;
  Strict: Boolean;
begin
  D := myself^.FDelimiter;
  Q := myself^.FQuoteChar;
  Strict := myself^.FStrictDelimiter;
  myself^.FDelimiter := ',';
  myself^.FQuoteChar := '"';
  myself^.FStrictDelimiter := False;
  myself^.PscSetDelimitedText(Value);
  myself^.FDelimiter := D;
  myself^.FQuoteChar := Q;
  myself^.FStrictDelimiter := Strict;
end;

function TPscalStringListData.PscGetDelimiter: Char;
begin
  Result := myself^.FDelimiter;
end;

procedure TPscalStringListData.PscSetDelimiter(Value: Char);
begin
  myself^.FDelimiter := Value;
end;

function TPscalStringListData.PscGetQuoteChar: Char;
begin
  Result := myself^.FQuoteChar;
end;

procedure TPscalStringListData.PscSetQuoteChar(Value: Char);
begin
  myself^.FQuoteChar := Value;
end;

function TPscalStringListData.PscGetStrictDelimiter: Boolean;
begin
  Result := myself^.FStrictDelimiter;
end;

procedure TPscalStringListData.PscSetStrictDelimiter(Value: Boolean);
begin
  myself^.FStrictDelimiter := Value;
end;

function TPscalStringListData.PscGetNameValueSeparator: Char;
begin
  Result := myself^.FNameValueSeparator;
end;

procedure TPscalStringListData.PscSetNameValueSeparator(Value: Char);
begin
  myself^.FNameValueSeparator := Value;
end;

function TPscalStringListData.PscGetSorted: Boolean;
begin
  Result := myself^.FSorted;
end;

procedure TPscalStringListData.PscSetSorted(Value: Boolean);
begin
  if Value and not myself^.FSorted then
    myself^.Sort;
  myself^.FSorted := Value;
end;

function TPscalStringListData.PscGetDuplicates: TDuplicates;
begin
  Result := myself^.FDuplicates;
end;

procedure TPscalStringListData.PscSetDuplicates(Value: TDuplicates);
begin
  myself^.FDuplicates := Value;
end;

function TPscalStringListData.PscGetCaseSensitive: Boolean;
begin
  Result := myself^.FCaseSensitive;
end;

procedure TPscalStringListData.PscSetCaseSensitive(Value: Boolean);
begin
  if Value <> myself^.FCaseSensitive then
  begin
    myself^.FCaseSensitive := Value;
    if myself^.FSorted then
      myself^.Sort;
  end;
end;

function TPscalStringListData.PscGetName(Index: Integer): string;
var
  S: string;
  P: Integer;
begin
  S := myself^.PscGet(Index);
  P := Pos(myself^.FNameValueSeparator, S);
  if P <> 0 then
    Result := Copy(S, 1, P - 1)
  else
    Result := '';
end;

function TPscalStringListData.PscGetValue(const AName: string): string;
var
  I, P: Integer;
  S: string;
begin
  I := myself^.IndexOfName(AName);
  if I = -1 then
    Result := ''
  else
  begin
    S := myself^.FList[I];
    P := Pos(myself^.FNameValueSeparator, S);
    Result := Copy(S, P + 1, Length(S));
  end;
end;

procedure TPscalStringListData.PscSetValue(const AName, AValue: string);
var
  I: Integer;
begin
  I := myself^.IndexOfName(AName);
  if I = -1 then
    myself^.Add(AName + myself^.FNameValueSeparator + AValue)
  else
    myself^.PscPut(I, AName + myself^.FNameValueSeparator + AValue);
end;

function TPscalStringListData.PscGetValueFromIndex(Index: Integer): string;
var
  S: string;
  P: Integer;
begin
  S := myself^.PscGet(Index);
  P := Pos(myself^.FNameValueSeparator, S);
  if P <> 0 then
    Result := Copy(S, P + 1, Length(S))
  else
    Result := S;
end;

procedure TPscalStringListData.PscSetValueFromIndex(Index: Integer; const AValue: string);
begin
  myself^.PscPut(Index, myself^.PscGetName(Index) + myself^.FNameValueSeparator + AValue);
end;

end.
