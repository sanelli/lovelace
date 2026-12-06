with Ada.Directories;
with Ada.Exceptions;
with Ada.Strings.Fixed;
with AUnit.Assertions;

with Lovelace.Main.Integration_Tests.Support;

package body Lovelace.Main.Integration_Tests.Support_Tests is

   package Helpers renames Lovelace.Main.Integration_Tests.Support;

   procedure Test_Locate_And_Compose (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Test_Name       : constant String :=
        "support: locate lovelace and compose paths";
      Io_Path         : constant String :=
        Helpers.Locate_Sample ("io", "Io.love");
      Module_Demo     : constant String :=
        Helpers.Locate_Sample ("module", "ModuleDemo.love");
      Module_Lib      : constant String :=
        Helpers.Locate_Sample ("module", "Lib.love");
      Module_Util     : constant String :=
        Helpers.Compose_Under
          (Helpers.Locate_Sample ("module", "pkg"), "Util.love");
      Export_Demo     : constant String :=
        Helpers.Locate_Sample ("module", "ExportDemo.love");
      Overload_Path   : constant String :=
        Helpers.Locate_Sample ("overload", "Overload.love");
      Overload_Lib    : constant String :=
        Helpers.Locate_Sample ("overload", "OverloadLib.love");
      Overload_Caller : constant String :=
        Helpers.Locate_Sample ("overload", "OverloadCaller.love");
      Flavor_Path     : constant String :=
        Helpers.Locate_Sample ("flavor", "FlavorSelect.love");
      Output_Root     : constant String := Helpers.Locate_Output_Root;
      Modules_Out     : constant String :=
        Helpers.Locate_Output_Root ("modules");
      Nested          : constant String :=
        Helpers.Compose_Under (Output_Root, "bin");
   begin
      AUnit.Assertions.Assert
        (Ada.Directories.Exists (Io_Path), "io Io.love present");
      AUnit.Assertions.Assert
        (Ada.Directories.Exists (Module_Demo),
         "module ModuleDemo.love present");
      AUnit.Assertions.Assert
        (Ada.Directories.Exists (Module_Lib), "module Lib.love present");
      AUnit.Assertions.Assert
        (Ada.Directories.Exists (Module_Util), "module pkg/Util.love present");
      AUnit.Assertions.Assert
        (Ada.Directories.Exists (Export_Demo),
         "module ExportDemo.love present");
      AUnit.Assertions.Assert
        (Ada.Directories.Exists (Overload_Path),
         "overload Overload.love present");
      AUnit.Assertions.Assert
        (Ada.Directories.Exists (Overload_Lib),
         "overload OverloadLib.love present");
      AUnit.Assertions.Assert
        (Ada.Directories.Exists (Overload_Caller),
         "overload OverloadCaller.love present");
      AUnit.Assertions.Assert
        (Ada.Directories.Exists (Flavor_Path),
         "flavor FlavorSelect.love present");
      AUnit.Assertions.Assert
        (Ada.Strings.Fixed.Index (Output_Root, "integration-tests") > 0,
         "output root segment");
      AUnit.Assertions.Assert
        (Ada.Strings.Fixed.Index (Modules_Out, "modules") > 0,
         "modules output subfolder");
      AUnit.Assertions.Assert
        (Ada.Strings.Fixed.Index (Nested, "bin") > 0, "compose under bin");
      AUnit.Assertions.Assert
        (Helpers.Locate_Tool ("definitely-not-a-real-tool-xyz") = "",
         "missing tool");
      Helpers.Report_Test_Result (Test_Name, Helpers.Ok);
   exception
      when Error : others =>
         Helpers.Report_Test_Result (Test_Name, Helpers.Fail);
         Ada.Exceptions.Reraise_Occurrence (Error);
   end Test_Locate_And_Compose;

end Lovelace.Main.Integration_Tests.Support_Tests;
