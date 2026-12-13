with Ada.Command_Line;
with AUnit;
with AUnit.Options;
with AUnit.Run;

with Lovelace.Main.Integration_Tests.Suite;
with Lovelace.Main.Integration_Tests.Support;
with Lovelace.Test_Status;

--  AUnit harness for lovelace_integration_tests.

procedure Lovelace_Integration_Tests is
   function Runner is new
     AUnit.Run.Test_Runner_With_Status
       (Lovelace.Main.Integration_Tests.Suite.Suite);

   Reporter : Lovelace.Test_Status.Silent_Reporter;
   Options  : AUnit.Options.AUnit_Options := AUnit.Options.Default_Options;
   Outcome  : AUnit.Status;
begin
   Lovelace.Test_Status.Report_Suite_Header ("lovelace integration tests");
   Lovelace.Main.Integration_Tests.Support.Report_And_Require_Tools;

   --  Per-test lines come from Support.Report_Test_Result.
   Options.Report_Successes := False;
   Outcome := Runner (Reporter, Options);
   Lovelace.Test_Status.Report_Suite_Footer;
   case Outcome is
      when AUnit.Success =>
         null;
      when AUnit.Failure =>
         Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end case;
end Lovelace_Integration_Tests;
