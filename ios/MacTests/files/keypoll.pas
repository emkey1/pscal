program KeyPoll;
{ PollKeyAny isn't a drawing routine, and so polls from the program's own thread. }
var i, k: integer; c: char;
begin
  InitGraph(320, 240, 'keypoll');
  writeln('polling');
  k := 0;
  for i := 1 to 200 do
  begin
    GraphLoop(20);
    if k = 0 then k := PollKeyAny();
  end;
  writeln('polled ', k);
  c := ReadKey;
  writeln('read ', c);
  CloseGraph;
end.
