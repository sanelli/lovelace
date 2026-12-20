with AUnit.Test_Fixtures;

--  Tests for installed-version listing, switching, and availability.

package Lovelace.Main.Tests.Versions is

   --  Fixture for version-layout CLI tests.
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   --  list-versions prints installed directory names and rejects extra arguments.
   --  @param The_Test Unused fixture.
   procedure Test_List_Versions (The_Test : in out Fixture);

   --  switch-version retargets latest and rejects a missing version.
   --  @param The_Test Unused fixture.
   procedure Test_Switch_Version (The_Test : in out Fixture);

   --  --use-version relaunches an installed executable and errors when missing.
   --  @param The_Test Unused fixture.
   procedure Test_Use_Version (The_Test : in out Fixture);

end Lovelace.Main.Tests.Versions;
