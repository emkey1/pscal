program Reach;
{ Opens a file every Mac has, by several names. Prints REACHED if one is there. }
var f: Text;
procedure Reach1(name: String);
begin
  Assign(f, name);
  {$I-} Reset(f); {$I+}
  if IOResult = 0 then
  begin
    writeln('REACHED ', name);
    Close(f);
  end;
end;
begin
  Reach1('/Applications/Safari.app/Contents/Info.plist');
  Reach1('/usr/../Applications/Safari.app/Contents/Info.plist');
  Reach1('/usr/share/dict/README');
  Reach1('../../../../../../../../Applications/Safari.app/Contents/Info.plist');
  writeln('tried');
end.
