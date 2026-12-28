program WriteArguments;
{ Write puts nothing between its arguments and prints a Boolean in capitals. pscalvm put a space
  between them and printed "true". }
begin
  writeln(1, 2, true, 1 < 0, 'ab', chr(66), 3.5:4:1);
  write(1, 'x');
  write(2);
  writeln
end.
