with AUnit.Test_Caller;

with Lovelace.Main.Integration_Tests.Hello_Compile;
with Lovelace.Main.Integration_Tests.Module_Compile;
with Lovelace.Main.Integration_Tests.Support_Tests;

package body Lovelace.Main.Integration_Tests.Suite is

   package Hello_Caller is new
     AUnit.Test_Caller (Lovelace.Main.Integration_Tests.Hello_Compile.Fixture);
   package Module_Caller is new
     AUnit.Test_Caller
       (Lovelace.Main.Integration_Tests.Module_Compile.Fixture);
   package Support_Caller is new
     AUnit.Test_Caller (Lovelace.Main.Integration_Tests.Support_Tests.Fixture);

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      Result : constant AUnit.Test_Suites.Access_Test_Suite :=
        new AUnit.Test_Suites.Test_Suite;
   begin
      Result.Add_Test
        (Support_Caller.Create
           ("support: locate lovelace and compose paths",
            Lovelace
              .Main
              .Integration_Tests
              .Support_Tests
              .Test_Locate_And_Compose'Access));
      Result.Add_Test
        (Hello_Caller.Create
           ("compile: validate and run program Io",
            Lovelace
              .Main
              .Integration_Tests
              .Hello_Compile
              .Test_Io_Build_Validate_And_Run'Access));
      Result.Add_Test
        (Hello_Caller.Create
           ("compile: validate and run program ModuleDemo",
            Lovelace
              .Main
              .Integration_Tests
              .Hello_Compile
              .Test_Module_Demo_Build_Validate_And_Run'Access));
      Result.Add_Test
        (Hello_Caller.Create
           ("compile: validate and run program OverloadCaller",
            Lovelace
              .Main
              .Integration_Tests
              .Hello_Compile
              .Test_Overload_Caller_Build_Validate_And_Run'Access));
      Result.Add_Test
        (Module_Caller.Create
           ("compile: validate modules ExportDemo Overload FlavorSelect",
            Lovelace
              .Main
              .Integration_Tests
              .Module_Compile
              .Test_Build_And_Validate'Access));
      return Result;
   end Suite;

end Lovelace.Main.Integration_Tests.Suite;
