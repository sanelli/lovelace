with Ada.Exceptions;
with AUnit.Assertions;

with Lovelace.Main.Integration_Tests.Support;

package body Lovelace.Main.Integration_Tests.Module_Compile is

   package Helpers renames Lovelace.Main.Integration_Tests.Support;

   use type Helpers.Tool_Status;

   procedure Compile_Validate_Unit
     (Lovelace_Path : String;
      Sample_Path   : String;
      Output_Root   : String;
      Unit_Name     : String;
      Message       : String;
      Status        : in out Helpers.Tool_Status);
   --  Compile Sample_Path, assert artifacts, and validate .wasm/.wat.
   --  Status becomes Missing if any validate step is Missing; Failed if any Failed.

   procedure Compile_Validate_Unit
     (Lovelace_Path : String;
      Sample_Path   : String;
      Output_Root   : String;
      Unit_Name     : String;
      Message       : String;
      Status        : in out Helpers.Tool_Status)
   is
      Validate_Status : Helpers.Tool_Status;
   begin
      Helpers.Compile_Sample
        (Lovelace_Path => Lovelace_Path,
         Sample_Path   => Sample_Path,
         Output_Root   => Output_Root,
         Message       => Message);
      Helpers.Assert_Build_Artifacts
        (Output_Root => Output_Root,
         Unit_Name   => Unit_Name,
         Message     => Message);
      Helpers.Validate_Unit_Artifacts
        (Output_Root => Output_Root,
         Unit_Name   => Unit_Name,
         Message     => Message,
         Status      => Validate_Status);

      case Validate_Status is
         when Helpers.Missing   =>
            Status := Helpers.Missing;

         when Helpers.Failed    =>
            Status := Helpers.Failed;

         when Helpers.Succeeded =>
            null;
      end case;
   end Compile_Validate_Unit;

   procedure Test_Build_And_Validate (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Test_Name        : constant String :=
        "compile: validate modules ExportDemo, Overload, FlavorSelect";
      Lovelace_Path    : constant String := Helpers.Locate_Lovelace;
      Output_Root      : constant String :=
        Helpers.Locate_Output_Root ("modules");
      Export_Sample    : constant String :=
        Helpers.Locate_Sample ("module", "ExportDemo.love");
      Overload_Sample  : constant String :=
        Helpers.Locate_Sample ("overload", "Overload.love");
      Flavor_Sample    : constant String :=
        Helpers.Locate_Sample ("flavor", "FlavorSelect.love");
      Aggregate_Status : Helpers.Tool_Status := Helpers.Succeeded;
      Outcome          : Helpers.Test_Outcome := Helpers.Ok;
   begin
      AUnit.Assertions.Assert
        (Lovelace_Path'Length > 0, "lovelace executable present");

      Helpers.Reset_Output_Root (Output_Root);

      Compile_Validate_Unit
        (Lovelace_Path => Lovelace_Path,
         Sample_Path   => Export_Sample,
         Output_Root   => Output_Root,
         Unit_Name     => "ExportDemo",
         Message       => "ExportDemo",
         Status        => Aggregate_Status);
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "ExportDemo",
         Fragment    => "(func $ExportDemo_2ePrint (param i32)",
         Message     => "ExportDemo Print");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "ExportDemo",
         Fragment    => "(func $ExportDemo_2eInternalHelper (param i32)",
         Message     => "ExportDemo InternalHelper");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "ExportDemo",
         Fragment    => "(func $ExportDemo_2eSized (param i32 i64 f64)",
         Message     => "ExportDemo Sized");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "ExportDemo",
         Fragment    => "i32.const 42",
         Message     => "ExportDemo const");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "ExportDemo",
         Fragment    => "call $ExportDemo_2ePrint",
         Message     => "ExportDemo call Print");

      Compile_Validate_Unit
        (Lovelace_Path => Lovelace_Path,
         Sample_Path   => Overload_Sample,
         Output_Root   => Output_Root,
         Unit_Name     => "Overload",
         Message       => "Overload",
         Status        => Aggregate_Status);
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Overload",
         Fragment    => "call $Overload_2eSink_1",
         Message     => "Overload integer call");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Overload",
         Fragment    => "call $Overload_2eSink_2",
         Message     => "Overload boolean call");

      Compile_Validate_Unit
        (Lovelace_Path => Lovelace_Path,
         Sample_Path   => Flavor_Sample,
         Output_Root   => Output_Root,
         Unit_Name     => "FlavorSelect",
         Message       => "FlavorSelect",
         Status        => Aggregate_Status);
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "FlavorSelect",
         Fragment    => "(func $FlavorSelect_2eWasiOnly",
         Message     => "FlavorSelect wasi arm");

      if Aggregate_Status = Helpers.Missing then
         Outcome := Helpers.Inconclusive;
      end if;

      Helpers.Report_Test_Result (Test_Name, Outcome);
   exception
      when Error : others =>
         Helpers.Report_Test_Result (Test_Name, Helpers.Fail);
         Ada.Exceptions.Reraise_Occurrence (Error);
   end Test_Build_And_Validate;

end Lovelace.Main.Integration_Tests.Module_Compile;
