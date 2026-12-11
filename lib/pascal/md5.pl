unit md5;
{$H+} { `string` has no length limit here, as in Free Pascal's own units. }
{$MINFPCONSTPREC 64} { real literals are Doubles here, as the code was written for. }

{ Free Pascal's md5 unit: MD5 digests of strings and files. The hashing is
  built into the VM (__pas_md5_into); this unit gives it Free Pascal's names.
  MD5 only: MDString and MDFile with MD_VERSION_2 or MD_VERSION_4 stop with a
  runtime error. No context routines (MD5Init/MD5Update/MD5Final), and MDFile
  has no buffer size argument. }

interface

type
  TMDVersion = (MD_VERSION_2, MD_VERSION_4, MD_VERSION_5);
  TMDDigest = array[0..15] of Byte;
  TMD5Digest = TMDDigest;

function MD5String(const S: string): TMD5Digest;
function MD5File(const Filename: string): TMD5Digest;
function MD5Print(const Digest: TMD5Digest): string;
function MD5Match(const Digest1, Digest2: TMD5Digest): Boolean;

function MDString(const S: string; const Version: TMDVersion): TMDDigest;
function MDFile(const Filename: string; const Version: TMDVersion): TMDDigest;
function MDPrint(const Digest: TMDDigest): string;
function MDMatch(const Digest1, Digest2: TMDDigest): Boolean;

implementation

procedure CheckVersion(const Version: TMDVersion);
begin
  if Version <> MD_VERSION_5 then
    RunError(217);   { only MD5 is here }
end;

function MD5String(const S: string): TMD5Digest;
var
  d: TMD5Digest;
begin
  __pas_md5_into(S, d, False);
  MD5String := d;
end;

function MD5File(const Filename: string): TMD5Digest;
var
  d: TMD5Digest;
  i: Integer;
begin
  if not __pas_md5_into(Filename, d, True) then
    for i := 0 to 15 do d[i] := 0;   { Free Pascal gives a zero digest too }
  MD5File := d;
end;

function MD5Print(const Digest: TMD5Digest): string;
const
  HexDigits: string = '0123456789abcdef';
var
  i: Integer;
  s: string;
begin
  s := '';
  for i := 0 to 15 do
    s := s + HexDigits[(Digest[i] shr 4) + 1] + HexDigits[(Digest[i] and 15) + 1];
  MD5Print := s;
end;

function MD5Match(const Digest1, Digest2: TMD5Digest): Boolean;
var
  i: Integer;
begin
  MD5Match := True;
  for i := 0 to 15 do
    if Digest1[i] <> Digest2[i] then
    begin
      MD5Match := False;
      Exit;
    end;
end;

function MDString(const S: string; const Version: TMDVersion): TMDDigest;
begin
  CheckVersion(Version);
  MDString := MD5String(S);
end;

function MDFile(const Filename: string; const Version: TMDVersion): TMDDigest;
begin
  CheckVersion(Version);
  MDFile := MD5File(Filename);
end;

function MDPrint(const Digest: TMDDigest): string;
begin
  MDPrint := MD5Print(Digest);
end;

function MDMatch(const Digest1, Digest2: TMDDigest): Boolean;
begin
  MDMatch := MD5Match(Digest1, Digest2);
end;

end.
