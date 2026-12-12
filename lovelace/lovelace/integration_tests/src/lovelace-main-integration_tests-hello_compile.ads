with AUnit.Test_Fixtures;

--  Compile program samples, validate artifacts, and run entrypoints when tools exist.

package Lovelace.Main.Integration_Tests.Hello_Compile is

   --  Fixture for program sample end-to-end checks.
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   --  Compile samples/io/Io.love with -I Augusta; assert stdout "2052".
   --  @param The_Test Unused fixture.
   procedure Test_Io_Build_Validate_And_Run (The_Test : in out Fixture);

   --  Compile samples/module/ModuleDemo.love (Lib + pkg.Util + program-local Show); assert "13".
   --  @param The_Test Unused fixture.
   procedure Test_Module_Demo_Build_Validate_And_Run
     (The_Test : in out Fixture);

   --  Compile overload/OverloadCaller.love (cross-module Sink overloads via OverloadLib).
   --  @param The_Test Unused fixture.
   procedure Test_Overload_Caller_Build_Validate_And_Run
     (The_Test : in out Fixture);

end Lovelace.Main.Integration_Tests.Hello_Compile;
