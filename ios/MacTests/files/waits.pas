program Waits;
{ Waits for a pipe that nobody writes to, and ends as its argument says. }
var f, g, h: text; t: longint;
procedure waitsToo; begin assign(g, './q'); reset(g) end;
procedure ends; begin delay(300); halt(3) end;
begin
  writeln('wait', 'ing');
  if paramstr(1) = 'main' then begin
    t := createthread(@waitsToo); delay(300); halt(4)
  end;
  if paramstr(1) = 'file' then begin
    assign(h, './left.txt'); rewrite(h); writeln(h, 'written be', 'fore halt'); halt(5)
  end;
  if paramstr(1) = 'thread' then t := createthread(@ends);
  assign(f, './p'); reset(f);
  writeln('opened');
end.
