program UntilGo;
{ Runs until the file `go` is there. Named with a word: waits between its looks, in place of a loop. }
var i: longint; seen: boolean;
begin
  writeln('run', 'ning');
  i := 0; seen := false;
  repeat
    i := i + 1;
    if paramcount > 0 then begin delay(50); seen := fileexists('go') end
    else if i mod 200000 = 0 then seen := fileexists('go');
  until seen;
  writeln('went ', 'on');
end.
