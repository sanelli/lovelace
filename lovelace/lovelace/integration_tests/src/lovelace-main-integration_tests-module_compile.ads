with AUnit.Test_Fixtures;

--  Compile module samples and validate Wasm/WAT artifacts (no entrypoint run).

package Lovelace.Main.Integration_Tests.Module_Compile is

   --  Fixture for module-only sample builds.
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   --  Compile ExportDemo, Overload, FlavorSelect; assert selected WAT fragments.
   --  @param The_Test Unused fixture.
   procedure Test_Build_And_Validate (The_Test : in out Fixture);

end Lovelace.Main.Integration_Tests.Module_Compile;
