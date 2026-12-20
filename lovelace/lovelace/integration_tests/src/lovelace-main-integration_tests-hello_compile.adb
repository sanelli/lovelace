with Ada.Exceptions;
with AUnit.Assertions;

with Lovelace.Main.Integration_Tests.Support;

package body Lovelace.Main.Integration_Tests.Hello_Compile is

   package Helpers renames Lovelace.Main.Integration_Tests.Support;

   use type Helpers.Tool_Status;

   function Augusta_Lovelace_Root return String;
   --  Absolute path to <repo>/augusta/lovelace.

   function Augusta_Lovelace_Root return String is
   begin
      return
        Helpers.Compose_Under
          (Helpers.Compose_Under (Helpers.Locate_Repository_Root, "augusta"),
           "lovelace");
   end Augusta_Lovelace_Root;

   procedure Test_Io_Build_Validate_And_Run (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Test_Name       : constant String :=
        "compile: validate and run program Io";
      Lovelace_Path   : constant String := Helpers.Locate_Lovelace;
      Sample_Path     : constant String :=
        Helpers.Locate_Sample ("io", "Io.love");
      Output_Root     : constant String := Helpers.Locate_Output_Root ("io");
      Augusta_Root    : constant String := Augusta_Lovelace_Root;
      Validate_Status : Helpers.Tool_Status;
      Run_Status      : Helpers.Tool_Status;
      Outcome         : Helpers.Test_Outcome := Helpers.Ok;
   begin
      AUnit.Assertions.Assert
        (Lovelace_Path'Length > 0, "lovelace executable present");

      Helpers.Reset_Output_Root (Output_Root);
      Helpers.Compile_Sample
        (Lovelace_Path => Lovelace_Path,
         Sample_Path   => Sample_Path,
         Output_Root   => Output_Root,
         Message       => "Io",
         Include_Path  => Augusta_Root);
      Helpers.Assert_Build_Artifacts
        (Output_Root => Output_Root, Unit_Name => "Io", Message => "Io");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Fragment    => "wasi:cli/stdout@0.3.0",
         Message     => "Io stdout import");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Fragment    => "i32.add",
         Message     => "Io add");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Fragment    => "i32.rem_s",
         Message     => "Io rem");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Fragment    => "i64.add",
         Message     => "Io i64 widen path");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Fragment    => "i32.extend8_s",
         Message     => "Io i8 narrow");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Fragment    => "f32.add",
         Message     => "Io float arith");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Fragment    => "unreachable",
         Message     => "Io cast range trap");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Fragment    => "if (result i32)",
         Message     => "Io valued if");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Fragment    => "block",
         Message     => "Io loop block");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Fragment    => "loop",
         Message     => "Io loop");

      Helpers.Validate_Unit_Artifacts
        (Output_Root => Output_Root,
         Unit_Name   => "Io",
         Message     => "Io",
         Status      => Validate_Status);
      Helpers.Run_Unit_Entrypoint
        (Output_Root     => Output_Root,
         Unit_Name       => "Io",
         Message         => "Io",
         Status          => Run_Status,
         Expected_Stdout => "20527");

      if Validate_Status = Helpers.Missing or else Run_Status = Helpers.Missing
      then
         Outcome := Helpers.Inconclusive;
      end if;

      Helpers.Report_Test_Result (Test_Name, Outcome);
   exception
      when Error : others =>
         Helpers.Report_Test_Result (Test_Name, Helpers.Fail);
         Ada.Exceptions.Reraise_Occurrence (Error);
   end Test_Io_Build_Validate_And_Run;

   procedure Test_Module_Demo_Build_Validate_And_Run
     (The_Test : in out Fixture)
   is
      pragma Unreferenced (The_Test);
      Test_Name       : constant String :=
        "compile: validate and run program ModuleDemo";
      Lovelace_Path   : constant String := Helpers.Locate_Lovelace;
      Sample_Path     : constant String :=
        Helpers.Locate_Sample ("module", "ModuleDemo.love");
      Output_Root     : constant String :=
        Helpers.Locate_Output_Root ("module-demo");
      Augusta_Root    : constant String := Augusta_Lovelace_Root;
      Validate_Status : Helpers.Tool_Status;
      Run_Status      : Helpers.Tool_Status;
      Outcome         : Helpers.Test_Outcome := Helpers.Ok;
   begin
      AUnit.Assertions.Assert
        (Lovelace_Path'Length > 0, "lovelace executable present");

      Helpers.Reset_Output_Root (Output_Root);
      Helpers.Compile_Sample
        (Lovelace_Path => Lovelace_Path,
         Sample_Path   => Sample_Path,
         Output_Root   => Output_Root,
         Message       => "ModuleDemo",
         Include_Path  => Augusta_Root);
      Helpers.Assert_Build_Artifacts
        (Output_Root => Output_Root,
         Unit_Name   => "ModuleDemo",
         Message     => "ModuleDemo");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "ModuleDemo",
         Fragment    => "call $Lib_2ePass",
         Message     => "ModuleDemo Lib.Pass");

      Helpers.Validate_Unit_Artifacts
        (Output_Root => Output_Root,
         Unit_Name   => "ModuleDemo",
         Message     => "ModuleDemo",
         Status      => Validate_Status);
      Helpers.Run_Unit_Entrypoint
        (Output_Root     => Output_Root,
         Unit_Name       => "ModuleDemo",
         Message         => "ModuleDemo",
         Status          => Run_Status,
         Expected_Stdout => "13");

      if Validate_Status = Helpers.Missing or else Run_Status = Helpers.Missing
      then
         Outcome := Helpers.Inconclusive;
      end if;

      Helpers.Report_Test_Result (Test_Name, Outcome);
   exception
      when Error : others =>
         Helpers.Report_Test_Result (Test_Name, Helpers.Fail);
         Ada.Exceptions.Reraise_Occurrence (Error);
   end Test_Module_Demo_Build_Validate_And_Run;

   procedure Test_Overload_Caller_Build_Validate_And_Run
     (The_Test : in out Fixture)
   is
      pragma Unreferenced (The_Test);
      Test_Name       : constant String :=
        "compile: validate and run program OverloadCaller";
      Lovelace_Path   : constant String := Helpers.Locate_Lovelace;
      Sample_Path     : constant String :=
        Helpers.Locate_Sample ("overload", "OverloadCaller.love");
      Output_Root     : constant String :=
        Helpers.Locate_Output_Root ("overload");
      Validate_Status : Helpers.Tool_Status;
      Run_Status      : Helpers.Tool_Status;
      Outcome         : Helpers.Test_Outcome := Helpers.Ok;
   begin
      AUnit.Assertions.Assert
        (Lovelace_Path'Length > 0, "lovelace executable present");

      Helpers.Reset_Output_Root (Output_Root);
      Helpers.Compile_Sample
        (Lovelace_Path => Lovelace_Path,
         Sample_Path   => Sample_Path,
         Output_Root   => Output_Root,
         Message       => "OverloadCaller");
      Helpers.Assert_Build_Artifacts
        (Output_Root => Output_Root,
         Unit_Name   => "OverloadCaller",
         Message     => "OverloadCaller");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "OverloadCaller",
         Fragment    => "call $OverloadLib_2eSink_2",
         Message     => "OverloadCaller integer Sink");
      Helpers.Assert_Wat_Contains
        (Output_Root => Output_Root,
         Unit_Name   => "OverloadCaller",
         Fragment    => "call $OverloadLib_2eSink_3",
         Message     => "OverloadCaller boolean Sink");

      Helpers.Validate_Unit_Artifacts
        (Output_Root => Output_Root,
         Unit_Name   => "OverloadCaller",
         Message     => "OverloadCaller",
         Status      => Validate_Status);
      Helpers.Run_Unit_Entrypoint
        (Output_Root => Output_Root,
         Unit_Name   => "OverloadCaller",
         Message     => "OverloadCaller",
         Status      => Run_Status);

      if Validate_Status = Helpers.Missing or else Run_Status = Helpers.Missing
      then
         Outcome := Helpers.Inconclusive;
      end if;

      Helpers.Report_Test_Result (Test_Name, Outcome);
   exception
      when Error : others =>
         Helpers.Report_Test_Result (Test_Name, Helpers.Fail);
         Ada.Exceptions.Reraise_Occurrence (Error);
   end Test_Overload_Caller_Build_Validate_And_Run;

end Lovelace.Main.Integration_Tests.Hello_Compile;
