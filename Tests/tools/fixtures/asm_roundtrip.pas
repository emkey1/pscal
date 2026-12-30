program AsmRoundtrip;
{ Extended constants, for run_pscalasm_tests.sh. }
const
  Tenth: Extended = 0.1;
  Third = 1.0 / 3;
var
  one: Extended;
begin
  one := 1;
  writeln(one / 10 = Tenth, ' ', one / 10 = 0.1, ' ', one / 3 = Third);
end.
