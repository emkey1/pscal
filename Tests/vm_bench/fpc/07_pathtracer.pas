program PathTracer;

{$mode fpc}{$H+}

const
  PI_VAL = 3.14159265358979323846;
  INF_DIST = 1.0e20;
  EPSILON = 1.0e-4;
  MAX_BOUNCES = 8;
  NUM_SPHERES = 7;

  MAT_LAMBERT = 0;
  MAT_METAL   = 1;
  MAT_GLASS   = 2;
  MAT_LIGHT   = 3;

type
  TVec3 = record
    X, Y, Z: Double;
  end;

  TRay = record
    Orig: TVec3;
    Dir: TVec3;
  end;

  TSphere = record
    Center: TVec3;
    Radius: Double;
    Albedo: TVec3;
    Emission: TVec3;
    MatKind: LongInt;
    Param: Double; { fuzz for metal, refractive index for glass }
  end;

  THitRecord = record
    Point: TVec3;
    Normal: TVec3;
    T: Double;
    FrontFace: Boolean;
    SphereIdx: LongInt;
  end;

  TRngState = QWord;

  TScene = array[0..NUM_SPHERES - 1] of TSphere;
  TByteBuffer = array of Byte;

function Vec3(AX, AY, AZ: Double): TVec3;
var
  V: TVec3;
begin
  V.X := AX;
  V.Y := AY;
  V.Z := AZ;
  Vec3 := V;
end;

function VecAdd(const A, B: TVec3): TVec3;
var
  V: TVec3;
begin
  V.X := A.X + B.X;
  V.Y := A.Y + B.Y;
  V.Z := A.Z + B.Z;
  VecAdd := V;
end;

function VecSub(const A, B: TVec3): TVec3;
var
  V: TVec3;
begin
  V.X := A.X - B.X;
  V.Y := A.Y - B.Y;
  V.Z := A.Z - B.Z;
  VecSub := V;
end;

function VecMul(const A, B: TVec3): TVec3;
var
  V: TVec3;
begin
  V.X := A.X * B.X;
  V.Y := A.Y * B.Y;
  V.Z := A.Z * B.Z;
  VecMul := V;
end;

function VecScale(const A: TVec3; S: Double): TVec3;
var
  V: TVec3;
begin
  V.X := A.X * S;
  V.Y := A.Y * S;
  V.Z := A.Z * S;
  VecScale := V;
end;

function VecDot(const A, B: TVec3): Double;
begin
  VecDot := A.X * B.X + A.Y * B.Y + A.Z * B.Z;
end;

function VecCross(const A, B: TVec3): TVec3;
var
  V: TVec3;
begin
  V.X := A.Y * B.Z - A.Z * B.Y;
  V.Y := A.Z * B.X - A.X * B.Z;
  V.Z := A.X * B.Y - A.Y * B.X;
  VecCross := V;
end;

function VecLenSq(const A: TVec3): Double;
begin
  VecLenSq := A.X * A.X + A.Y * A.Y + A.Z * A.Z;
end;

function VecNorm(const A: TVec3): TVec3;
var
  Len: Double;
begin
  Len := Sqrt(VecLenSq(A));
  if Len > 0.0 then
    VecNorm := VecScale(A, 1.0 / Len)
  else
    VecNorm := Vec3(0.0, 0.0, 0.0);
end;

function VecNearZero(const A: TVec3): Boolean;
const
  S = 1.0e-8;
begin
  VecNearZero := (Abs(A.X) < S) and (Abs(A.Y) < S) and (Abs(A.Z) < S);
end;

function VecReflect(const V, N: TVec3): TVec3;
begin
  VecReflect := VecSub(V, VecScale(N, 2.0 * VecDot(V, N)));
end;

function VecRefract(const UV, N: TVec3; EtaiOverEtat: Double): TVec3;
var
  CosTheta, PerpLenSq: Double;
  RPerp, RParallel: TVec3;
begin
  CosTheta := -VecDot(UV, N);
  if CosTheta > 1.0 then
    CosTheta := 1.0;
  RPerp := VecScale(VecAdd(UV, VecScale(N, CosTheta)), EtaiOverEtat);
  PerpLenSq := VecLenSq(RPerp);
  RParallel := VecScale(N, -Sqrt(Abs(1.0 - PerpLenSq)));
  VecRefract := VecAdd(RPerp, RParallel);
end;

function SchlickReflectance(Cosine, RefIdx: Double): Double;
var
  R0, OneMinus, P5: Double;
begin
  R0 := (1.0 - RefIdx) / (1.0 + RefIdx);
  R0 := R0 * R0;
  OneMinus := 1.0 - Cosine;
  P5 := OneMinus * OneMinus * OneMinus * OneMinus * OneMinus;
  SchlickReflectance := R0 + (1.0 - R0) * P5;
end;

{ XorShift64* deterministic fast PRNG }
function NextRandU64(var State: TRngState): QWord;
var
  X: QWord;
begin
  X := State;
  X := X xor (X shr 12);
  X := X xor (X shl 25);
  X := X xor (X shr 27);
  State := X;
  NextRandU64 := X * QWord(2685821657736338717);
end;

function RandDouble(var State: TRngState): Double;
begin
  { Convert upper 53 bits to [0, 1) }
  RandDouble := (NextRandU64(State) shr 11) * (1.0 / 9007199254740992.0);
end;

function RandUnitVector(var State: TRngState): TVec3;
var
  Z, A, R: Double;
begin
  Z := 2.0 * RandDouble(State) - 1.0;
  A := 2.0 * PI_VAL * RandDouble(State);
  R := Sqrt(Abs(1.0 - Z * Z));
  RandUnitVector := Vec3(R * Cos(A), R * Sin(A), Z);
end;

function HitSphere(const Sph: TSphere; const R: TRay; TMin, TMax: Double; var Rec: THitRecord): Boolean;
var
  OC, OutNormal: TVec3;
  A, HalfB, C, Disc, SqrtD, Root: Double;
begin
  HitSphere := False;
  OC := VecSub(R.Orig, Sph.Center);
  A := VecLenSq(R.Dir);
  HalfB := VecDot(OC, R.Dir);
  C := VecLenSq(OC) - Sph.Radius * Sph.Radius;
  Disc := HalfB * HalfB - A * C;
  if Disc < 0.0 then
    Exit;

  SqrtD := Sqrt(Disc);
  Root := (-HalfB - SqrtD) / A;
  if (Root < TMin) or (Root > TMax) then
  begin
    Root := (-HalfB + SqrtD) / A;
    if (Root < TMin) or (Root > TMax) then
      Exit;
  end;

  Rec.T := Root;
  Rec.Point := VecAdd(R.Orig, VecScale(R.Dir, Root));
  OutNormal := VecScale(VecSub(Rec.Point, Sph.Center), 1.0 / Sph.Radius);
  Rec.FrontFace := VecDot(R.Dir, OutNormal) < 0.0;
  if Rec.FrontFace then
    Rec.Normal := OutNormal
  else
    Rec.Normal := VecScale(OutNormal, -1.0);
  HitSphere := True;
end;

function HitScene(const Scene: TScene; const R: TRay; TMin, TMax: Double; var OutRec: THitRecord): Boolean;
var
  i: LongInt;
  TempRec: THitRecord;
  Closest: Double;
  HitAny: Boolean;
begin
  HitAny := False;
  Closest := TMax;
  for i := 0 to NUM_SPHERES - 1 do
  begin
    if HitSphere(Scene[i], R, TMin, Closest, TempRec) then
    begin
      HitAny := True;
      Closest := TempRec.T;
      TempRec.SphereIdx := i;
      OutRec := TempRec;
    end;
  end;
  HitScene := HitAny;
end;

function SkyColor(const Dir: TVec3): TVec3;
var
  UnitDir: TVec3;
  T: Double;
begin
  UnitDir := VecNorm(Dir);
  T := 0.5 * (UnitDir.Y + 1.0);
  SkyColor := VecAdd(VecScale(Vec3(0.95, 0.97, 1.0), 1.0 - T),
                     VecScale(Vec3(0.32, 0.52, 0.85), T));
end;

function TraceRay(const Scene: TScene; StartRay: TRay; var Rng: TRngState): TVec3;
var
  CurRay: TRay;
  Throughput, AccumLight, ScatterDir, UnitDir,Reflected: TVec3;
  Rec: THitRecord;
  Sph: TSphere;
  Bounce: LongInt;
  RefRatio, CosTheta, SinTheta: Double;
  CannotRefract: Boolean;
begin
  CurRay := StartRay;
  Throughput := Vec3(1.0, 1.0, 1.0);
  AccumLight := Vec3(0.0, 0.0, 0.0);

  for Bounce := 1 to MAX_BOUNCES do
  begin
    if not HitScene(Scene, CurRay, EPSILON, INF_DIST, Rec) then
    begin
      AccumLight := VecAdd(AccumLight, VecMul(Throughput, SkyColor(CurRay.Dir)));
      Break;
    end;

    Sph := Scene[Rec.SphereIdx];
    AccumLight := VecAdd(AccumLight, VecMul(Throughput, Sph.Emission));

    if Sph.MatKind = MAT_LIGHT then
      Break
    else if Sph.MatKind = MAT_LAMBERT then
    begin
      ScatterDir := VecAdd(Rec.Normal, RandUnitVector(Rng));
      if VecNearZero(ScatterDir) then
        ScatterDir := Rec.Normal;
      CurRay.Orig := Rec.Point;
      CurRay.Dir := ScatterDir;
      Throughput := VecMul(Throughput, Sph.Albedo);
    end
    else if Sph.MatKind = MAT_METAL then
    begin
      Reflected := VecReflect(VecNorm(CurRay.Dir), Rec.Normal);
      ScatterDir := VecAdd(Reflected, VecScale(RandUnitVector(Rng), Sph.Param));
      if VecDot(ScatterDir, Rec.Normal) <= 0.0 then
        Break;
      CurRay.Orig := Rec.Point;
      CurRay.Dir := ScatterDir;
      Throughput := VecMul(Throughput, Sph.Albedo);
    end
    else { MAT_GLASS }
    begin
      if Rec.FrontFace then
        RefRatio := 1.0 / Sph.Param
      else
        RefRatio := Sph.Param;

      UnitDir := VecNorm(CurRay.Dir);
      CosTheta := -VecDot(UnitDir, Rec.Normal);
      if CosTheta > 1.0 then
        CosTheta := 1.0;
      SinTheta := Sqrt(Abs(1.0 - CosTheta * CosTheta));
      CannotRefract := (RefRatio * SinTheta) > 1.0;

      if CannotRefract or (SchlickReflectance(CosTheta, RefRatio) > RandDouble(Rng)) then
        ScatterDir := VecReflect(UnitDir, Rec.Normal)
      else
        ScatterDir := VecRefract(UnitDir, Rec.Normal, RefRatio);

      CurRay.Orig := Rec.Point;
      CurRay.Dir := ScatterDir;
      Throughput := VecMul(Throughput, Sph.Albedo);
    end;
  end;

  TraceRay := AccumLight;
end;

procedure BuildScene(var Scene: TScene);
begin
  { Ground }
  Scene[0].Center := Vec3(0.0, -1000.5, -1.0);
  Scene[0].Radius := 1000.0;
  Scene[0].Albedo := Vec3(0.45, 0.48, 0.44);
  Scene[0].Emission := Vec3(0.0, 0.0, 0.0);
  Scene[0].MatKind := MAT_LAMBERT;
  Scene[0].Param := 0.0;

  { Center dielectric glass sphere }
  Scene[1].Center := Vec3(0.0, 0.0, -1.2);
  Scene[1].Radius := 0.5;
  Scene[1].Albedo := Vec3(0.98, 0.99, 1.0);
  Scene[1].Emission := Vec3(0.0, 0.0, 0.0);
  Scene[1].MatKind := MAT_GLASS;
  Scene[1].Param := 1.52;

  { Hollow inner bubble for realistic thick glass shell }
  Scene[2].Center := Vec3(0.0, 0.0, -1.2);
  Scene[2].Radius := -0.43;
  Scene[2].Albedo := Vec3(1.0, 1.0, 1.0);
  Scene[2].Emission := Vec3(0.0, 0.0, 0.0);
  Scene[2].MatKind := MAT_GLASS;
  Scene[2].Param := 1.52;

  { Left matte terracotta sphere }
  Scene[3].Center := Vec3(-1.1, 0.0, -1.35);
  Scene[3].Radius := 0.5;
  Scene[3].Albedo := Vec3(0.78, 0.28, 0.20);
  Scene[3].Emission := Vec3(0.0, 0.0, 0.0);
  Scene[3].MatKind := MAT_LAMBERT;
  Scene[3].Param := 0.0;

  { Right brushed gold sphere }
  Scene[4].Center := Vec3(1.1, 0.0, -1.15);
  Scene[4].Radius := 0.5;
  Scene[4].Albedo := Vec3(0.88, 0.72, 0.35);
  Scene[4].Emission := Vec3(0.0, 0.0, 0.0);
  Scene[4].MatKind := MAT_METAL;
  Scene[4].Param := 0.06;

  { Small polished chrome accent sphere }
  Scene[5].Center := Vec3(0.45, -0.30, -0.68);
  Scene[5].Radius := 0.20;
  Scene[5].Albedo := Vec3(0.92, 0.93, 0.96);
  Scene[5].Emission := Vec3(0.0, 0.0, 0.0);
  Scene[5].MatKind := MAT_METAL;
  Scene[5].Param := 0.0;

  { Warm overhead area light sphere }
  Scene[6].Center := Vec3(-0.6, 2.2, -0.8);
  Scene[6].Radius := 0.65;
  Scene[6].Albedo := Vec3(0.0, 0.0, 0.0);
  Scene[6].Emission := Vec3(7.5, 6.8, 5.8);
  Scene[6].MatKind := MAT_LIGHT;
  Scene[6].Param := 0.0;
end;

function ClampToByte(X: Double): Byte;
var
  Clamped: Double;
begin
  if X < 0.0 then
    Clamped := 0.0
  else if X > 0.999 then
    Clamped := 0.999
  else
    Clamped := X;
  { Gamma 2.0 correction via Sqrt }
  ClampToByte := Byte(Trunc(256.0 * Sqrt(Clamped)));
end;

function WritePpm(const FileName: string; Width, Height: LongInt; const Pixels: TByteBuffer): Boolean;
var
  F: File;
  Header, WStr, HStr: string;
  IORes: Word;
begin
  WritePpm := False;
  Str(Width, WStr);
  Str(Height, HStr);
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
  BlockWrite(F, Pixels[0], Length(Pixels));
  Close(F);
  IORes := IOResult;
  {$I+}
  WritePpm := (IORes = 0);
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

var
  Scene: TScene;
  Pixels: TByteBuffer;
  Width, Height, Samples, X, Y, S, Idx: LongInt;
  Rng: TRngState;
  CamOrigin, CamTarget, VUp, W, U, V, Horizontal, Vertical, LowerLeft: TVec3;
  PixelColor: TVec3;
  Ray: TRay;
  Aspect, ViewportHeight, ViewportWidth, Theta, HVal, UCoord, VCoord, InvSamples: Double;
  OutFile: string;
  TotalPrimaryRays: Int64;
begin
  Width := 640;
  Height := 360;
  Samples := 120;
  OutFile := 'render.ppm';

  if ParamCount >= 1 then Width := ParsePositiveInt(ParamStr(1), Width);
  if ParamCount >= 2 then Height := ParsePositiveInt(ParamStr(2), Height);
  if ParamCount >= 3 then Samples := ParsePositiveInt(ParamStr(3), Samples);
  if ParamCount >= 4 then OutFile := ParamStr(4);

  BuildScene(Scene);
  SetLength(Pixels, Width * Height * 3);

  { Camera setup }
  CamOrigin := Vec3(-0.35, 0.32, 0.85);
  CamTarget := Vec3(0.0, -0.02, -1.20);
  VUp := Vec3(0.0, 1.0, 0.0);
  Aspect := Width / Height;
  Theta := 38.0 * (PI_VAL / 180.0);
  HVal := Sin(Theta * 0.5) / Cos(Theta * 0.5);
  ViewportHeight := 2.0 * HVal;
  ViewportWidth := Aspect * ViewportHeight;

  W := VecNorm(VecSub(CamOrigin, CamTarget));
  U := VecNorm(VecCross(VUp, W));
  V := VecCross(W, U);

  Horizontal := VecScale(U, ViewportWidth);
  Vertical := VecScale(V, ViewportHeight);
  LowerLeft := VecSub(VecSub(VecSub(CamOrigin, VecScale(Horizontal, 0.5)),
                             VecScale(Vertical, 0.5)), W);

  Rng := QWord($9E3779B97F4A7C15);
  InvSamples := 1.0 / Samples;
  TotalPrimaryRays := Int64(Width) * Int64(Height) * Int64(Samples);

  WriteLn('=== Procedural Monte Carlo Path Tracer ===');
  WriteLn('Resolution    : ', Width, ' x ', Height);
  WriteLn('Samples/pixel : ', Samples, ' (max bounces = ', MAX_BOUNCES, ')');
  WriteLn('Primary rays  : ', TotalPrimaryRays);
  WriteLn('Output file   : ', OutFile);

  Idx := 0;
  for Y := Height - 1 downto 0 do
  begin
    if (Y mod 30 = 0) or (Y = 0) then
      Write(#13, 'Scanlines remaining: ', Y:5, '   ');

    for X := 0 to Width - 1 do
    begin
      PixelColor := Vec3(0.0, 0.0, 0.0);
      for S := 1 to Samples do
      begin
        UCoord := (X + RandDouble(Rng)) / (Width - 1);
        VCoord := (Y + RandDouble(Rng)) / (Height - 1);
        Ray.Orig := CamOrigin;
        Ray.Dir := VecSub(VecAdd(LowerLeft,
                          VecAdd(VecScale(Horizontal, UCoord),
                                 VecScale(Vertical, VCoord))),
                          CamOrigin);
        PixelColor := VecAdd(PixelColor, TraceRay(Scene, Ray, Rng));
      end;

      PixelColor := VecScale(PixelColor, InvSamples);
      Pixels[Idx]     := ClampToByte(PixelColor.X);
      Pixels[Idx + 1] := ClampToByte(PixelColor.Y);
      Pixels[Idx + 2] := ClampToByte(PixelColor.Z);
      Inc(Idx, 3);
    end;
  end;

  WriteLn;
  if WritePpm(OutFile, Width, Height, Pixels) then
    WriteLn('Done! Saved image to "', OutFile, '".')
  else
  begin
    WriteLn(StdErr, 'Failed to write "', OutFile, '".');
    Halt(1);
  end;
end.
