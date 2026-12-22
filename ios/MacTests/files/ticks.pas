program Ticks;
{ How late a short Delay ever comes back. The app is behind others here, or the screen is locked. }
var i, t, worst: integer;
begin
  worst := 0;
  for i := 1 to 1500 do begin
    t := GetTicks; Delay(10); t := GetTicks - t;
    if t > worst then worst := t;
  end;
  if worst < 300 then writeln('on time ', worst) else writeln('held up ', worst);
end.
