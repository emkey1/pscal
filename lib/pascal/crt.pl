unit CRT;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }
{$MINFPCONSTPREC 64} { real literals are Doubles here, as the code was written for. }

interface

{ All CRT routines are now provided as VM builtins. }

const
  ESC = Chr(27);
  Black        = 0;
  Blue         = 1;
  Green        = 2;
  Cyan         = 3;
  Red          = 4;
  Magenta      = 5;
  Brown        = 6;
  LightGray    = 7;
  DarkGray     = 8;
  LightBlue    = 9;
  LightGreen   = 10;
  LightCyan    = 11;
  LightRed     = 12;
  LightMagenta = 13;
  Yellow       = 14;
  White        = 15;
  Blink        = 128;

var
  TextAttr: byte;

type
  TOSType = (osUnknown, osLinux, osMac);

implementation
begin
end.
