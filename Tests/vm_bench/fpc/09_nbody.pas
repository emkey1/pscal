program BenchNBody;

{$mode fpc}{$H+}

const
  PI_VAL = 3.141592653589793;
  SOLAR_MASS = 4.0 * PI_VAL * PI_VAL;
  DAYS_PER_YEAR = 365.24;
  NUM_BODIES = 5;

type
  TBody = record
    X, Y, Z: Double;
    VX, VY, VZ: Double;
    Mass: Double;
  end;

  TSystem = array[0..NUM_BODIES - 1] of TBody;

function ParsePositiveInt(const S: string; DefaultVal: LongInt): LongInt;
var
  V: LongInt;
  Code: Integer;
begin
  Val(S, V, Code);
  if (Code = 0) and (V > 0) then
    ParsePositiveInt := V
  else
    ParsePositiveInt := DefaultVal;
end;

procedure InitSystem(var Sys: TSystem);
var
  I: LongInt;
  PX, PY, PZ: Double;
begin
  { Sun }
  Sys[0].X := 0.0;
  Sys[0].Y := 0.0;
  Sys[0].Z := 0.0;
  Sys[0].VX := 0.0;
  Sys[0].VY := 0.0;
  Sys[0].VZ := 0.0;
  Sys[0].Mass := SOLAR_MASS;

  { Jupiter }
  Sys[1].X := 4.84143144246472090e+00;
  Sys[1].Y := -1.16032004402742839e+00;
  Sys[1].Z := -1.03622044471123109e-01;
  Sys[1].VX := 1.66007664274403694e-03 * DAYS_PER_YEAR;
  Sys[1].VY := 7.69901118419740425e-03 * DAYS_PER_YEAR;
  Sys[1].VZ := -6.90460016972063023e-05 * DAYS_PER_YEAR;
  Sys[1].Mass := 9.54791938424326609e-04 * SOLAR_MASS;

  { Saturn }
  Sys[2].X := 8.34336671824457987e+00;
  Sys[2].Y := 4.12479856412430479e+00;
  Sys[2].Z := -4.03523417114321381e-01;
  Sys[2].VX := -2.76742510726862411e-03 * DAYS_PER_YEAR;
  Sys[2].VY := 4.99852801234917238e-03 * DAYS_PER_YEAR;
  Sys[2].VZ := 2.30417297573763929e-05 * DAYS_PER_YEAR;
  Sys[2].Mass := 2.85885980666130812e-04 * SOLAR_MASS;

  { Uranus }
  Sys[3].X := 1.28943695621391310e+01;
  Sys[3].Y := -1.51111514016986312e+01;
  Sys[3].Z := -2.23307578892655734e-01;
  Sys[3].VX := 2.96460137564761618e-03 * DAYS_PER_YEAR;
  Sys[3].VY := 2.37847173959480950e-03 * DAYS_PER_YEAR;
  Sys[3].VZ := -2.96589568540237556e-05 * DAYS_PER_YEAR;
  Sys[3].Mass := 4.36624404335156298e-05 * SOLAR_MASS;

  { Neptune }
  Sys[4].X := 1.53796971148509165e+01;
  Sys[4].Y := -2.59193146099879641e+01;
  Sys[4].Z := 1.79258772950371181e-01;
  Sys[4].VX := 2.68067772490389322e-03 * DAYS_PER_YEAR;
  Sys[4].VY := 1.62824170038242295e-03 * DAYS_PER_YEAR;
  Sys[4].VZ := -9.51592254519715870e-05 * DAYS_PER_YEAR;
  Sys[4].Mass := 5.15138902046611451e-05 * SOLAR_MASS;

  { Offset momentum of Sun }
  PX := 0.0;
  PY := 0.0;
  PZ := 0.0;
  for I := 0 to NUM_BODIES - 1 do
  begin
    PX := PX + Sys[I].VX * Sys[I].Mass;
    PY := PY + Sys[I].VY * Sys[I].Mass;
    PZ := PZ + Sys[I].VZ * Sys[I].Mass;
  end;
  Sys[0].VX := -PX / SOLAR_MASS;
  Sys[0].VY := -PY / SOLAR_MASS;
  Sys[0].VZ := -PZ / SOLAR_MASS;
end;

function Energy(const Sys: TSystem): Double;
var
  I, J: LongInt;
  E, DX, DY, DZ, Dist: Double;
begin
  E := 0.0;
  for I := 0 to NUM_BODIES - 1 do
  begin
    E := E + 0.5 * Sys[I].Mass * (
      Sys[I].VX * Sys[I].VX +
      Sys[I].VY * Sys[I].VY +
      Sys[I].VZ * Sys[I].VZ
    );
    for J := I + 1 to NUM_BODIES - 1 do
    begin
      DX := Sys[I].X - Sys[J].X;
      DY := Sys[I].Y - Sys[J].Y;
      DZ := Sys[I].Z - Sys[J].Z;
      Dist := Sqrt(DX * DX + DY * DY + DZ * DZ);
      E := E - (Sys[I].Mass * Sys[J].Mass) / Dist;
    end;
  end;
  Energy := E;
end;

procedure Advance(var Sys: TSystem; DT: Double);
var
  I, J: LongInt;
  DX, DY, DZ, D2, Dist, Mag, MassI, MassJ: Double;
begin
  for I := 0 to NUM_BODIES - 2 do
  begin
    MassI := Sys[I].Mass;
    for J := I + 1 to NUM_BODIES - 1 do
    begin
      DX := Sys[I].X - Sys[J].X;
      DY := Sys[I].Y - Sys[J].Y;
      DZ := Sys[I].Z - Sys[J].Z;

      D2 := DX * DX + DY * DY + DZ * DZ;
      Dist := Sqrt(D2);
      Mag := DT / (D2 * Dist);

      MassJ := Sys[J].Mass;
      Sys[I].VX := Sys[I].VX - DX * MassJ * Mag;
      Sys[I].VY := Sys[I].VY - DY * MassJ * Mag;
      Sys[I].VZ := Sys[I].VZ - DZ * MassJ * Mag;

      Sys[J].VX := Sys[J].VX + DX * MassI * Mag;
      Sys[J].VY := Sys[J].VY + DY * MassI * Mag;
      Sys[J].VZ := Sys[J].VZ + DZ * MassI * Mag;
    end;
  end;

  for I := 0 to NUM_BODIES - 1 do
  begin
    Sys[I].X := Sys[I].X + DT * Sys[I].VX;
    Sys[I].Y := Sys[I].Y + DT * Sys[I].VY;
    Sys[I].Z := Sys[I].Z + DT * Sys[I].VZ;
  end;
end;

var
  Sys: TSystem;
  Steps, Step: LongInt;
  EStart, EEnd: Double;
begin
  Steps := 50000000;
  if ParamCount >= 1 then Steps := ParsePositiveInt(ParamStr(1), Steps);

  InitSystem(Sys);
  EStart := Energy(Sys);

  for Step := 1 to Steps do
    Advance(Sys, 0.01);

  EEnd := Energy(Sys);
  WriteLn('07_nbody   | steps=', Steps, ' e0=', EStart:0:9, ' e1=', EEnd:0:9);
end.
