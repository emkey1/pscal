unit Dos;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }
{$MINFPCONSTPREC 64} { real literals are Doubles here, as the code was written for. }

interface

{ All DOS routines are now provided as VM builtins. }

const
  myBlack        = 0; // Working around some parser oddness

type
  SearchRec = record
    Name: string;
    Attr: integer;
  end;

implementation
begin
end.
