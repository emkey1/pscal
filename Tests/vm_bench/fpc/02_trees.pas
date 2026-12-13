program BenchTrees;

{$mode fpc}{$H+}

type
  PTreeNode = ^TTreeNode;
  TTreeNode = record
    Key: LongInt;
    Payload: QWord;
    Left, Right: PTreeNode;
  end;

  PListNode = ^TListNode;
  TListNode = record
    Value: LongInt;
    Prev, Next: PListNode;
  end;

function ParsePositiveInt(const S: string; DefaultVal: LongInt): LongInt;
var
  V: LongInt;
  Code: Integer;
begin
  Val(S, V, Code);
  if (Code = 0) and (V > 0) then
    ParsePositiveInt := V
  else
    ParsePositiveInt := DefaultVal;
end;

function BuildCompleteTree(Depth, Item: LongInt): PTreeNode;
var
  Node: PTreeNode;
begin
  New(Node);
  Node^.Key := Item;
  Node^.Payload := QWord(Item) * QWord(2654435761);
  if Depth > 0 then
  begin
    Node^.Left := BuildCompleteTree(Depth - 1, 2 * Item - 1);
    Node^.Right := BuildCompleteTree(Depth - 1, 2 * Item);
  end
  else
  begin
    Node^.Left := nil;
    Node^.Right := nil;
  end;
  BuildCompleteTree := Node;
end;

function CheckAndFreeTree(Node: PTreeNode): LongInt;
var
  Total: LongInt;
begin
  if Node = nil then
  begin
    CheckAndFreeTree := 0;
    Exit;
  end;
  Total := Node^.Key + CheckAndFreeTree(Node^.Left) - CheckAndFreeTree(Node^.Right);
  Dispose(Node);
  CheckAndFreeTree := Total;
end;

procedure InsertBST(var Root: PTreeNode; Key: LongInt);
var
  Node: PTreeNode;
begin
  if Root = nil then
  begin
    New(Node);
    Node^.Key := Key;
    Node^.Payload := QWord(Key);
    Node^.Left := nil;
    Node^.Right := nil;
    Root := Node;
  end
  else if Key < Root^.Key then
    InsertBST(Root^.Left, Key)
  else if Key > Root^.Key then
    InsertBST(Root^.Right, Key)
  else
    Inc(Root^.Payload);
end;

function SumAndFreeBST(Root: PTreeNode): QWord;
var
  S: QWord;
begin
  if Root = nil then
  begin
    SumAndFreeBST := 0;
    Exit;
  end;
  S := Root^.Payload + SumAndFreeBST(Root^.Left) + SumAndFreeBST(Root^.Right);
  Dispose(Root);
  SumAndFreeBST := S;
end;

function ChurnDoublyLinkedList(Ops: LongInt): QWord;
var
  Head, Tail, Cur, Temp: PListNode;
  I, Count: LongInt;
  State: DWord;
  Acc: QWord;
begin
  Head := nil;
  Tail := nil;
  Count := 0;
  State := $9E3779B9;
  Acc := 0;

  for I := 1 to Ops do
  begin
    State := State * 1664525 + 1013904223;
    if (Count < 2048) or ((State and 3) <> 0) then
    begin
      New(Cur);
      Cur^.Value := LongInt(State shr 8);
      Cur^.Prev := Tail;
      Cur^.Next := nil;
      if Tail <> nil then
        Tail^.Next := Cur
      else
        Head := Cur;
      Tail := Cur;
      Inc(Count);
    end;

    if (Count > 1024) and (Head <> nil) then
    begin
      Temp := Head;
      Acc := Acc + QWord(Temp^.Value and $FFFF);
      Head := Head^.Next;
      if Head <> nil then
        Head^.Prev := nil
      else
        Tail := nil;
      Dispose(Temp);
      Dec(Count);
    end;
  end;

  while Head <> nil do
  begin
    Temp := Head;
    Acc := Acc + QWord(Temp^.Value and $FFFF);
    Head := Head^.Next;
    Dispose(Temp);
  end;

  ChurnDoublyLinkedList := Acc;
end;

var
  MaxDepth, Depth, Iterations, I, Key: LongInt;
  Root, LongLived: PTreeNode;
  CheckSum: Int64;
  BstRoot: PTreeNode;
  Rng: DWord;
begin
  MaxDepth := 16;
  if ParamCount >= 1 then MaxDepth := ParsePositiveInt(ParamStr(1), MaxDepth);

  CheckSum := 0;
  LongLived := BuildCompleteTree(MaxDepth, 1);

  Depth := 4;
  while Depth <= MaxDepth do
  begin
    Iterations := 1 shl (MaxDepth - Depth + 4);
    for I := 1 to Iterations do
    begin
      Root := BuildCompleteTree(Depth, I);
      CheckSum := CheckSum + CheckAndFreeTree(Root);
    end;
    Inc(Depth, 2);
  end;

  CheckSum := CheckSum + CheckAndFreeTree(LongLived);

  { Randomized BST churn }
  BstRoot := nil;
  Rng := $CAFEBABE;
  for I := 1 to 250000 do
  begin
    Rng := Rng * 1664525 + 1013904223;
    Key := LongInt((Rng shr 4) mod 100000);
    InsertBST(BstRoot, Key);
  end;
  CheckSum := CheckSum + Int64(SumAndFreeBST(BstRoot));

  { Doubly-linked list churn }
  CheckSum := CheckSum + Int64(ChurnDoublyLinkedList(1500000));

  WriteLn('02_trees   | max_depth=', MaxDepth, ' checksum=', CheckSum);
end.
