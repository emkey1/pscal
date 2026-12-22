program WaitK;
var k: Integer;
begin
  InitGraph(480, 320, 'Wait');
  SetRGBColor(48, 148, 255); FillRect(20, 20, 400, 200); UpdateScreen;
  k := 0;
  while (k <> ord('x')) and not QuitRequested do
  begin
    WaitKeyEvent; k := PollKey;
    if k <> 0 then writeln('got ', chr(k));
  end;
  CloseGraph;
  writeln('wait done quit=', QuitRequested);
end.
