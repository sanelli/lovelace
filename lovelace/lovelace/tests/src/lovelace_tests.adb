with Ada.Command_Line;
with AUnit;
with AUnit.Run;

with Lovelace.Main.Tests.Suite;
with Lovelace.Test_Status;

--  AUnit harness for lovelace_tests.

procedure Lovelace_Tests is
   function Runner is new
     AUnit.Run.Test_Runner_With_Status (Lovelace.Main.Tests.Suite.Suite);
   Reporter : Lovelace.Test_Status.Status_Reporter;
   Outcome  : AUnit.Status;
begin
   Lovelace.Test_Status.Report_Suite_Header ("lovelace");
   Outcome := Runner (Reporter);
   Lovelace.Test_Status.Report_Suite_Footer;
   case Outcome is
      when AUnit.Success =>
         null;
      when AUnit.Failure =>
         Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end case;
end Lovelace_Tests;
