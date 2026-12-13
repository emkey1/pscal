program FluidLBM;

{$mode fpc}{$H+}

const
  Q_DIRS = 9;
  PI_VAL = 3.14159265358979323846;

  { D2Q9 discrete lattice velocities:
    0:center, 1:E, 2:N, 3:W, 4:S, 5:NE, 6:NW, 7:SW, 8:SE }
  CX: array[0..8] of LongInt = (0, 1, 0, -1,  0, 1, -1, -1,  1);
  CY: array[0..8] of LongInt = (0, 0, 1,  0, -1, 1,  1, -1, -1);
  OPP: array[0..8] of LongInt = (0, 3, 4,  1,  2, 7,  8,  5,  6);
  WGT: array[0..8] of Double = (
    4.0 / 9.0,
    1.0 / 9.0,  1.0 / 9.0,  1.0 / 9.0,  1.0 / 9.0,
    1.0 / 36.0, 1.0 / 36.0, 1.0 / 36.0, 1.0 / 36.0
  );

type
  TDoubleArray = array of Double;
  TByteArray   = array of Byte;

  TLbmSim = record
    NX, NY, NumCells: LongInt;
    Steps: LongInt;
    U0, Viscosity, Omega: Double;
    ObstX, ObstY, ObstR: Double;
    F, FNext: TDoubleArray; { Size: NumCells * 9 }
    Rho, UX, UY, Curl: TDoubleArray;
    Solid: TByteArray;      { 1 = solid obstacle/wall, 0 = fluid }
  end;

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

function Equilibrium(Dir: LongInt; RhoVal, U, V: Double): Double;
var
  CU, USq: Double;
begin
  CU := 3.0 * (CX[Dir] * U + CY[Dir] * V);
  USq := U * U + V * V;
  Equilibrium := WGT[Dir] * RhoVal * (1.0 + CU + 0.5 * CU * CU - 1.5 * USq);
end;

function InletVelocity(Y, NY: LongInt; UMax: Double): Double;
var
  NormY: Double;
begin
  { Slight vertical asymmetry (0.015 sin perturbation) triggers vortex shedding cleanly }
  NormY := (Y - 0.5) / (NY - 2.0);
  InletVelocity := UMax * (1.0 + 0.015 * Sin(2.0 * PI_VAL * NormY));
end;

procedure InitSim(var Sim: TLbmSim; ANX, ANY, ASteps: LongInt);
var
  X, Y, K, Cell, Base: LongInt;
  DX, DY, R2, UInit: Double;
begin
  Sim.NX := ANX;
  Sim.NY := ANY;
  Sim.NumCells := ANX * ANY;
  Sim.Steps := ASteps;

  { Reynolds number Re = U0 * (2*ObstR) / Viscosity ~ 220 -> crisp von Karman vortex street }
  Sim.U0 := 0.085;
  Sim.ObstX := ANX * 0.22;
  Sim.ObstY := ANY * 0.50;
  Sim.ObstR := ANY * 0.095;
  if Sim.ObstR < 4.0 then
    Sim.ObstR := 4.0;

  Sim.Viscosity := (Sim.U0 * (2.0 * Sim.ObstR)) / 220.0;
  Sim.Omega := 1.0 / (3.0 * Sim.Viscosity + 0.5);

  SetLength(Sim.F,     Sim.NumCells * Q_DIRS);
  SetLength(Sim.FNext, Sim.NumCells * Q_DIRS);
  SetLength(Sim.Rho,   Sim.NumCells);
  SetLength(Sim.UX,    Sim.NumCells);
  SetLength(Sim.UY,    Sim.NumCells);
  SetLength(Sim.Curl,  Sim.NumCells);
  SetLength(Sim.Solid, Sim.NumCells);

  R2 := Sim.ObstR * Sim.ObstR;

  for Y := 0 to Sim.NY - 1 do
  begin
    UInit := InletVelocity(Y, Sim.NY, Sim.U0);
    for X := 0 to Sim.NX - 1 do
    begin
      Cell := Y * Sim.NX + X;
      DX := X - Sim.ObstX;
      DY := Y - Sim.ObstY;

      if (Y = 0) or (Y = Sim.NY - 1) or ((DX * DX + DY * DY) <= R2) then
      begin
        Sim.Solid[Cell] := 1;
        Sim.Rho[Cell] := 1.0;
        Sim.UX[Cell] := 0.0;
        Sim.UY[Cell] := 0.0;
      end
      else
      begin
        Sim.Solid[Cell] := 0;
        Sim.Rho[Cell] := 1.0;
        Sim.UX[Cell] := UInit;
        Sim.UY[Cell] := 0.0;
      end;

      Base := Cell * Q_DIRS;
      for K := 0 to Q_DIRS - 1 do
      begin
        Sim.F[Base + K] := Equilibrium(K, Sim.Rho[Cell], Sim.UX[Cell], Sim.UY[Cell]);
        Sim.FNext[Base + K] := Sim.F[Base + K];
      end;
    end;
  end;
end;

procedure StepSim(var Sim: TLbmSim);
var
  X, Y, K, NX, NY, SrcX, SrcY, Cell, SrcCell, Base, SrcBase: LongInt;
  F0, F1, F2, F3, F4, F5, F6, F7, F8: Double;
  RhoVal, InvRho, U, V, Omg, OneMinusOmg, UIn, RhoIn, USq, CU: Double;
  Tmp: TDoubleArray;
begin
  NX := Sim.NX;
  NY := Sim.NY;
  Omg := Sim.Omega;
  OneMinusOmg := 1.0 - Omg;

  { 1. Pull-scheme streaming + bounce-back on solids + BGK collision in interior }
  for Y := 1 to NY - 2 do
  begin
    for X := 1 to NX - 2 do
    begin
      Cell := Y * NX + X;
      if Sim.Solid[Cell] <> 0 then
        Continue;

      Base := Cell * Q_DIRS;

      { Pull 9 distributions from neighbors; reflect if neighbor is solid }
      for K := 0 to Q_DIRS - 1 do
      begin
        SrcX := X - CX[K];
        SrcY := Y - CY[K];
        SrcCell := SrcY * NX + SrcX;
        if Sim.Solid[SrcCell] <> 0 then
          Sim.FNext[Base + K] := Sim.F[Base + OPP[K]]
        else
          Sim.FNext[Base + K] := Sim.F[SrcCell * Q_DIRS + K];
      end;

      F0 := Sim.FNext[Base + 0];
      F1 := Sim.FNext[Base + 1];
      F2 := Sim.FNext[Base + 2];
      F3 := Sim.FNext[Base + 3];
      F4 := Sim.FNext[Base + 4];
      F5 := Sim.FNext[Base + 5];
      F6 := Sim.FNext[Base + 6];
      F7 := Sim.FNext[Base + 7];
      F8 := Sim.FNext[Base + 8];

      RhoVal := F0 + F1 + F2 + F3 + F4 + F5 + F6 + F7 + F8;
      InvRho := 1.0 / RhoVal;
      U := ((F1 + F5 + F8) - (F3 + F6 + F7)) * InvRho;
      V := ((F2 + F5 + F6) - (F4 + F7 + F8)) * InvRho;

      Sim.Rho[Cell] := RhoVal;
      Sim.UX[Cell]  := U;
      Sim.UY[Cell]  := V;

      USq := 1.5 * (U * U + V * V);

      { Unrolled BGK relaxation toward Maxwell-Boltzmann lattice equilibrium }
      Sim.FNext[Base + 0] := OneMinusOmg * F0 + Omg * (WGT[0] * RhoVal * (1.0 - USq));

      CU := 3.0 * U;
      Sim.FNext[Base + 1] := OneMinusOmg * F1 + Omg * (WGT[1] * RhoVal * (1.0 + CU + 0.5 * CU * CU - USq));
      Sim.FNext[Base + 3] := OneMinusOmg * F3 + Omg * (WGT[3] * RhoVal * (1.0 - CU + 0.5 * CU * CU - USq));

      CU := 3.0 * V;
      Sim.FNext[Base + 2] := OneMinusOmg * F2 + Omg * (WGT[2] * RhoVal * (1.0 + CU + 0.5 * CU * CU - USq));
      Sim.FNext[Base + 4] := OneMinusOmg * F4 + Omg * (WGT[4] * RhoVal * (1.0 - CU + 0.5 * CU * CU - USq));

      CU := 3.0 * (U + V);
      Sim.FNext[Base + 5] := OneMinusOmg * F5 + Omg * (WGT[5] * RhoVal * (1.0 + CU + 0.5 * CU * CU - USq));
      Sim.FNext[Base + 7] := OneMinusOmg * F7 + Omg * (WGT[7] * RhoVal * (1.0 - CU + 0.5 * CU * CU - USq));

      CU := 3.0 * (-U + V);
      Sim.FNext[Base + 6] := OneMinusOmg * F6 + Omg * (WGT[6] * RhoVal * (1.0 + CU + 0.5 * CU * CU - USq));
      Sim.FNext[Base + 8] := OneMinusOmg * F8 + Omg * (WGT[8] * RhoVal * (1.0 - CU + 0.5 * CU * CU - USq));
    end;
  end;

  { 2. Zou-He velocity inlet at X = 0 and zero-gradient open outlet at X = NX - 1 }
  for Y := 1 to NY - 2 do
  begin
    { Left inlet (X = 0) }
    Cell := Y * NX;
    Base := Cell * Q_DIRS;
    SrcBase := (Cell + 1) * Q_DIRS;
    UIn := InletVelocity(Y, NY, Sim.U0);

    { Pull outgoing populations from neighbor before imposing inlet equilibrium }
    F0 := Sim.F[Base + 0];
    F2 := Sim.F[Base + 2];
    F4 := Sim.F[Base + 4];
    F3 := Sim.F[SrcBase + 3];
    F6 := Sim.F[SrcBase + 6];
    F7 := Sim.F[SrcBase + 7];

    RhoIn := (F0 + F2 + F4 + 2.0 * (F3 + F6 + F7)) / (1.0 - UIn);
    Sim.Rho[Cell] := RhoIn;
    Sim.UX[Cell] := UIn;
    Sim.UY[Cell] := 0.0;

    for K := 0 to Q_DIRS - 1 do
      Sim.FNext[Base + K] := Equilibrium(K, RhoIn, UIn, 0.0);

    { Right outlet (X = NX - 1): convective zero-gradient copy from X = NX - 2 }
    Cell := Y * NX + (NX - 1);
    SrcCell := Cell - 1;
    Base := Cell * Q_DIRS;
    SrcBase := SrcCell * Q_DIRS;
    Sim.Rho[Cell] := Sim.Rho[SrcCell];
    Sim.UX[Cell]  := Sim.UX[SrcCell];
    Sim.UY[Cell]  := Sim.UY[SrcCell];
    for K := 0 to Q_DIRS - 1 do
      Sim.FNext[Base + K] := Sim.FNext[SrcBase + K];
  end;

  { Swap populations }
  Tmp := Sim.F;
  Sim.F := Sim.FNext;
  Sim.FNext := Tmp;
end;

procedure ComputeDiagnostics(var Sim: TLbmSim; var KineticEnergy, MaxSpeed, MaxCurl: Double);
var
  X, Y, NX, NY, Cell: LongInt;
  U, V, Spd, DvDx, DuDy, CVal: Double;
begin
  NX := Sim.NX;
  NY := Sim.NY;
  KineticEnergy := 0.0;
  MaxSpeed := 0.0;
  MaxCurl := 0.0;

  for Y := 1 to NY - 2 do
  begin
    for X := 1 to NX - 2 do
    begin
      Cell := Y * NX + X;
      if Sim.Solid[Cell] <> 0 then
      begin
        Sim.Curl[Cell] := 0.0;
        Continue;
      end;

      U := Sim.UX[Cell];
      V := Sim.UY[Cell];
      Spd := Sqrt(U * U + V * V);
      if Spd > MaxSpeed then
        MaxSpeed := Spd;
      KineticEnergy := KineticEnergy + 0.5 * Sim.Rho[Cell] * (U * U + V * V);

      { Central-difference vorticity: curl = dv/dx - du/dy }
      DvDx := 0.5 * (Sim.UY[Cell + 1] - Sim.UY[Cell - 1]);
      DuDy := 0.5 * (Sim.UX[Cell + NX] - Sim.UX[Cell - NX]);
      CVal := DvDx - DuDy;
      Sim.Curl[Cell] := CVal;
      if Abs(CVal) > MaxCurl then
        MaxCurl := Abs(CVal);
    end;
  end;
end;

procedure MapVorticityColor(CurlVal, SpeedVal, RefU: Double; IsSolid: Byte; var R, G, B: Byte);
var
  T, S, Mag: Double;
  CR, CG, CB: Double;
begin
  if IsSolid <> 0 then
  begin
    R := 42;
    G := 46;
    B := 54;
    Exit;
  end;

  { Diverging palette: deep cyan-blue (negative spin) -> dark navy -> fiery orange-gold (positive spin) }
  T := CurlVal / (RefU * 0.28);
  if T > 1.0 then T := 1.0;
  if T < -1.0 then T := -1.0;

  S := SpeedVal / (RefU * 1.6);
  if S > 1.0 then S := 1.0;

  if T >= 0.0 then
  begin
    Mag := Sqrt(T);
    CR := 0.08 + 0.92 * Mag;
    CG := 0.10 + 0.55 * (Mag * Mag);
    CB := 0.18 * (1.0 - 0.7 * Mag) + 0.12 * S;
  end
  else
  begin
    Mag := Sqrt(-T);
    CR := 0.08 * (1.0 - 0.6 * Mag);
    CG := 0.12 + 0.62 * (Mag * Mag);
    CB := 0.18 + 0.82 * Mag;
  end;

  if CR > 1.0 then CR := 1.0;
  if CG > 1.0 then CG := 1.0;
  if CB > 1.0 then CB := 1.0;

  R := Byte(Trunc(CR * 255.0));
  G := Byte(Trunc(CG * 255.0));
  B := Byte(Trunc(CB * 255.0));
end;

function SaveVorticityPpm(const FileName: string; const Sim: TLbmSim; Scale: LongInt): Boolean;
var
  OutW, OutH, X, Y, SX, SY, Cell, RowIdx: LongInt;
  RowBuf: TByteArray;
  Header, WStr, HStr: string;
  F: File;
  IORes: Word;
  R, G, B: Byte;
  Spd: Double;
begin
  SaveVorticityPpm := False;
  OutW := Sim.NX * Scale;
  OutH := Sim.NY * Scale;
  Str(OutW, WStr);
  Str(OutH, HStr);
  Header := 'P6' + #10 + WStr + ' ' + HStr + #10 + '255' + #10;

  Assign(F, FileName);
  {$I-}
  Rewrite(F, 1);
  IORes := IOResult;
  {$I+}
  if IORes <> 0 then
    Exit;

  {$I-}
  BlockWrite(F, Header[1], Length(Header));
  {$I+}
  if IOResult <> 0 then
  begin
    Close(F);
    Exit;
  end;

  SetLength(RowBuf, OutW * 3);

  for Y := Sim.NY - 1 downto 0 do
  begin
    RowIdx := 0;
    for X := 0 to Sim.NX - 1 do
    begin
      Cell := Y * Sim.NX + X;
      Spd := Sqrt(Sim.UX[Cell] * Sim.UX[Cell] + Sim.UY[Cell] * Sim.UY[Cell]);
      MapVorticityColor(Sim.Curl[Cell], Spd, Sim.U0, Sim.Solid[Cell], R, G, B);
      for SX := 1 to Scale do
      begin
        RowBuf[RowIdx]     := R;
        RowBuf[RowIdx + 1] := G;
        RowBuf[RowIdx + 2] := B;
        Inc(RowIdx, 3);
      end;
    end;

    for SY := 1 to Scale do
    begin
      {$I-}
      BlockWrite(F, RowBuf[0], Length(RowBuf));
      IORes := IOResult;
      {$I+}
      if IORes <> 0 then
      begin
        Close(F);
        Exit;
      end;
    end;
  end;

  {$I-}
  Close(F);
  IORes := IOResult;
  {$I+}
  SaveVorticityPpm := (IORes = 0);
end;

var
  Sim: TLbmSim;
  NX, NY, Steps, Step: LongInt;
  OutFile: string;
  KE, MaxSpd, MaxC: Double;
  TotalUpdates: Int64;
begin
  NX := 480;
  NY := 180;
  Steps := 8000;
  OutFile := 'vortex.ppm';

  if ParamCount >= 1 then NX := ParsePositiveInt(ParamStr(1), NX);
  if ParamCount >= 2 then NY := ParsePositiveInt(ParamStr(2), NY);
  if ParamCount >= 3 then Steps := ParsePositiveInt(ParamStr(3), Steps);
  if ParamCount >= 4 then OutFile := ParamStr(4);

  InitSim(Sim, NX, NY, Steps);
  TotalUpdates := Int64(NX) * Int64(NY) * Int64(Steps);

  WriteLn('=== D2Q9 Lattice Boltzmann CFD Solver (von Karman Vortex Street) ===');
  WriteLn('Grid size        : ', NX, ' x ', NY, ' (', Sim.NumCells, ' lattice nodes)');
  WriteLn('Timesteps        : ', Steps, ' (', TotalUpdates, ' cell updates)');
  WriteLn('Inlet velocity   : ', Sim.U0:0:4, ' | Viscosity: ', Sim.Viscosity:0:5, ' | Omega: ', Sim.Omega:0:4);
  WriteLn('Output image     : ', OutFile, ' (2x upscaled vorticity field)');
  WriteLn;

  for Step := 1 to Steps do
  begin
    StepSim(Sim);
    if (Step mod 500 = 0) or (Step = Steps) then
    begin
      ComputeDiagnostics(Sim, KE, MaxSpd, MaxC);
      WriteLn('Step ', Step:6, ' / ', Steps,
              ' | Kinetic E: ', KE:9:2,
              ' | Max |u|: ', MaxSpd:0:4,
              ' | Max |curl|: ', MaxC:0:5);
    end;
  end;

  WriteLn;
  if SaveVorticityPpm(OutFile, Sim, 2) then
    WriteLn('Saved vorticity field to "', OutFile, '".')
  else
  begin
    WriteLn(StdErr, 'Error writing "', OutFile, '".');
    Halt(1);
  end;
end.
