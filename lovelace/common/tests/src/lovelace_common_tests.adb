with Ada.Command_Line;
with AUnit;
with AUnit.Run;

with Lovelace.Common.Tests.Suite;
with Lovelace.Test_Status;

--  AUnit harness for lovelace_common_tests.

procedure Lovelace_Common_Tests is
   function Runner is new
     AUnit.Run.Test_Runner_With_Status (Lovelace.Common.Tests.Suite.Suite);
   Reporter : Lovelace.Test_Status.Status_Reporter;
   Outcome  : AUnit.Status;
begin
   Lovelace.Test_Status.Report_Suite_Header ("common");
   Outcome := Runner (Reporter);
   Lovelace.Test_Status.Report_Suite_Footer;
   case Outcome is
      when AUnit.Success =>
         null;
      when AUnit.Failure =>
         Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end case;
end Lovelace_Common_Tests;
