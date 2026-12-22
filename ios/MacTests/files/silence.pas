program Silence;
{ One second without a sound: it ends on time only if the device takes the samples. }
var f: file of byte; s, t: integer;
  procedure Put(v, n: integer);
  var b: byte;
  begin
    while n > 0 do begin b := v mod 256; write(f, b); v := v div 256; n := n - 1 end;
  end;
  procedure Tag(t: string);
  var i: integer; b: byte;
  begin
    for i := 1 to 4 do begin b := ord(t[i]); write(f, b) end;
  end;
var i: integer;
begin
  Assign(f, 'silence.wav'); Rewrite(f);
  Tag('RIFF'); Put(36 + 44100, 4); Tag('WAVE'); Tag('fmt '); Put(16, 4); Put(1, 2); Put(1, 2);
  Put(22050, 4); Put(44100, 4); Put(2, 2); Put(16, 2); Tag('data'); Put(44100, 4);
  for i := 1 to 44100 do Put(0, 1);
  Close(f);
  InitSoundSystem;
  s := LoadSound('silence.wav');
  t := GetTicks;
  PlaySound(s);
  while IsSoundPlaying and (GetTicks - t < 5000) do Delay(10);
  t := GetTicks - t;
  if (t > 700) and (t < 2000) then writeln('on time') else writeln('took ', t);
  QuitSoundSystem;
end.
