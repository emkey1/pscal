program Anim;
var i, k: Integer;
begin
  InitGraph(480, 320, 'Anim');
  i := 0; k := 0;
  while (k <> ord('x')) and not QuitRequested do
  begin
    SetRGBColor(18, 24, 42); FillRect(0, 0, 480, 320);
    SetRGBColor(250, 220, 96); FillCircle(40 + (i mod 400), 160, 30);
    UpdateScreen; GraphLoop(16);
    k := PollKey;
    if k <> 0 then writeln('key ', chr(k));
    i := i + 3;
  end;
  CloseGraph;
  writeln('anim done quit=', QuitRequested);
end.
