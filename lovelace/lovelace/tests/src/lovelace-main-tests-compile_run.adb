with Ada.Directories;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with AUnit.Assertions;
with GNAT.OS_Lib;

with Lovelace.Lir.Binary;
with Lovelace.Lir.Modules;
with Lovelace.Lir.Subroutines;
with Lovelace.Lir.Types;
with Lovelace.Main.Arguments;
with Lovelace.Main.Compile;
with Lovelace.Main.Terminal;
with Lovelace.Main.Tests.Support;

package body Lovelace.Main.Tests.Compile_Run is

   package Cli_Arguments renames Lovelace.Main.Arguments;
   package Cli_Compile renames Lovelace.Main.Compile;
   package Cli_Terminal renames Lovelace.Main.Terminal;
   package Modules renames Lovelace.Lir.Modules;
   package Subroutines renames Lovelace.Lir.Subroutines;
   package Types renames Lovelace.Lir.Types;

   Minimal_Name : constant String := "Minimal";

   type Run_Result is record
      Ok     : Boolean;
      Stdout : Ada.Strings.Unbounded.Unbounded_String;
      Stderr : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   function Work_Dir (Case_Name : String) return String;
   --  Fresh (deleted and recreated) directory under Current_Directory.

   function Out_Dir (Work : String) return String;
   --  Output folder passed with --output-folder.

   function Bin_File (Work : String; Name : String) return String;
   --  Path of Name under the output bin directory.

   function Obj_File (Work : String; Name : String) return String;
   --  Path of Name under the output obj directory.

   procedure Write_Source (Path : String; Lines : String);
   --  Write Lines (already containing LF separators) to Path.

   function Minimal_Source return String;
   --  program Minimal is begin end.

   procedure Write_Minimal (Work : String);
   --  Create Work/Minimal.love.

   function Source_Path (Work : String) return String;
   --  Path of Work/Minimal.love.

   function Make_Args
     (A1 : String := "";
      A2 : String := "";
      A3 : String := "";
      A4 : String := "";
      A5 : String := "";
      A6 : String := "";
      A7 : String := "";
      A8 : String := "") return Cli_Arguments.String_Vectors.Vector;
   --  Argument vector from the non-empty arguments, in order.

   function Run_Compile (Work : String; Args : Cli_Arguments.String_Vectors.Vector) return Run_Result;
   --  Call Compile.Run in-process with colour off and both streams captured.

   function Contains (Text : String; Pattern : String) return Boolean;

   procedure Remove (Work : String);

   procedure Write_Unread_Local (Work : String);
   --  Create Work/WarnUnused.love with one unread local (LV00028).

   function Bin_File (Work : String; Name : String) return String
   is (Ada.Directories.Compose (Ada.Directories.Compose (Out_Dir (Work), "bin"), Name));

   function Contains (Text : String; Pattern : String) return Boolean
   is (Ada.Strings.Fixed.Index (Text, Pattern) > 0);

   function Make_Args
     (A1 : String := "";
      A2 : String := "";
      A3 : String := "";
      A4 : String := "";
      A5 : String := "";
      A6 : String := "";
      A7 : String := "";
      A8 : String := "") return Cli_Arguments.String_Vectors.Vector
   is
      Result : Cli_Arguments.String_Vectors.Vector;

      procedure Add (Item : String);

      procedure Add (Item : String) is
      begin
         if Item'Length > 0 then
            Result.Append (Item);
         end if;
      end Add;
   begin
      Add (A1);
      Add (A2);
      Add (A3);
      Add (A4);
      Add (A5);
      Add (A6);
      Add (A7);
      Add (A8);
      return Result;
   end Make_Args;

   function Minimal_Source return String
   is ("program " & Minimal_Name & " is" & ASCII.LF & "begin" & ASCII.LF & "end." & ASCII.LF);

   function Obj_File (Work : String; Name : String) return String
   is (Ada.Directories.Compose (Ada.Directories.Compose (Out_Dir (Work), "obj"), Name));

   function Out_Dir (Work : String) return String
   is (Ada.Directories.Compose (Work, "out"));

   procedure Remove (Work : String) is
   begin
      if Ada.Directories.Exists (Work) then
         Ada.Directories.Delete_Tree (Work);
      end if;
   end Remove;

   function Run_Compile (Work : String; Args : Cli_Arguments.String_Vectors.Vector) return Run_Result is
      Out_Path : constant String := Ada.Directories.Compose (Work, "captured-stdout.txt");
      Err_Path : constant String := Ada.Directories.Compose (Work, "captured-stderr.txt");
      Saved    : constant Boolean := Cli_Terminal.Colour_Enabled;
      Ok       : Boolean := False;
   begin
      Cli_Terminal.Set_Colour_Enabled (False);
      Support.Start_Capture (Out_Path, Err_Path);
      begin
         Ok := Cli_Compile.Run (Args);
      exception
         when others =>
            Support.Stop_Capture;
            Cli_Terminal.Set_Colour_Enabled (Saved);
            raise;
      end;
      Support.Stop_Capture;
      Cli_Terminal.Set_Colour_Enabled (Saved);

      return
        (Ok     => Ok,
         Stdout => Ada.Strings.Unbounded.To_Unbounded_String (Support.Read_File (Out_Path)),
         Stderr => Ada.Strings.Unbounded.To_Unbounded_String (Support.Read_File (Err_Path)));
   end Run_Compile;

   function Source_Path (Work : String) return String
   is (Ada.Directories.Compose (Work, Minimal_Name & ".love"));

   procedure Test_Array_Bound_Checks (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work      : constant String := Work_Dir ("array-bound-checks");
      Source    : constant String := Ada.Directories.Compose (Work, "Arrays.love");
      Stamp     : constant String := Obj_File (Work, "Arrays.array-bound-checks");
      Tlir      : constant String := Obj_File (Work, "Arrays.tlir");
      First     : Run_Result;
      Cached    : Run_Result;
      Unchecked : Run_Result;
      Restored  : Run_Result;
   begin
      Write_Source
        (Source,
         "program Arrays is"
         & ASCII.LF
         & "declare"
         & ASCII.LF
         & "   A : array<integer>[2];"
         & ASCII.LF
         & "begin"
         & ASCII.LF
         & "   A[0] := 1;"
         & ASCII.LF
         & "end."
         & ASCII.LF);
      First :=
        Run_Compile
          (Work, Make_Args (Source, "--force", "--generate-tlir", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (First.Ok, "default bound checks succeed: " & Ada.Strings.Unbounded.To_String (First.Stderr));
      AUnit.Assertions.Assert (Ada.Directories.Exists (Stamp), "bound-check stamp exists");
      AUnit.Assertions.Assert (Contains (Support.Read_File (Stamp), "on"), "default stamp is on");
      AUnit.Assertions.Assert (Contains (Support.Read_File (Tlir), "(i32.ge_u)"), "default TLIR has bound check");

      Cached :=
        Run_Compile (Work, Make_Args (Source, "--generate-tlir", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Cached.Ok, "unchanged bound checks succeed: " & Ada.Strings.Unbounded.To_String (Cached.Stderr));
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Cached.Stdout), "up to date, skipping backend"),
         "unchanged bound checks skip backend");

      Unchecked :=
        Run_Compile
          (Work,
           Make_Args
             (Source,
              "--generate-tlir",
              "--no-array-bound-checks",
              "--no-wit",
              "--output-folder",
              Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Unchecked.Ok, "no-array-bound-checks succeeds: " & Ada.Strings.Unbounded.To_String (Unchecked.Stderr));
      AUnit.Assertions.Assert (Contains (Support.Read_File (Stamp), "off"), "flag stamp is off");
      AUnit.Assertions.Assert
        (not Contains (Support.Read_File (Tlir), "(i32.ge_u)"), "unchecked TLIR omits bound check");
      AUnit.Assertions.Assert
        (not Contains (Ada.Strings.Unbounded.To_String (Unchecked.Stdout), "up to date, skipping backend"),
         "bound-check mode change rebuilds");

      Restored :=
        Run_Compile (Work, Make_Args (Source, "--generate-tlir", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Restored.Ok, "restored bound checks succeed: " & Ada.Strings.Unbounded.To_String (Restored.Stderr));
      AUnit.Assertions.Assert (Contains (Support.Read_File (Stamp), "on"), "restored stamp is on");
      AUnit.Assertions.Assert (Contains (Support.Read_File (Tlir), "(i32.ge_u)"), "restored TLIR has bound check");
      AUnit.Assertions.Assert
        (not Contains (Ada.Strings.Unbounded.To_String (Restored.Stdout), "LIR up to date, skipping frontend"),
         "returning to default regenerates LIR");

      Write_Source (Stamp, "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" & ASCII.LF);
      declare
         Long_Stamp : constant Run_Result :=
           Run_Compile
             (Work, Make_Args (Source, "--generate-tlir", "--no-wit", "--output-folder", Out_Dir (Work)));
      begin
         AUnit.Assertions.Assert
           (Long_Stamp.Ok,
            "overlong stamp rebuilds: " & Ada.Strings.Unbounded.To_String (Long_Stamp.Stderr));
         AUnit.Assertions.Assert (Contains (Support.Read_File (Stamp), "on"), "overlong stamp rewritten");
      end;

      Ada.Directories.Delete_File (Stamp);
      Write_Source (Stamp, "on" & ASCII.LF);
      GNAT.OS_Lib.Set_Non_Readable (Stamp);
      if not GNAT.OS_Lib.Is_Readable_File (Stamp) then
         declare
            Unreadable : constant Run_Result :=
              Run_Compile
                (Work,
                 Make_Args
                   (Source, "--generate-tlir", "--no-wit", "--output-folder", Out_Dir (Work)));
         begin
            AUnit.Assertions.Assert
              (not Contains
                 (Ada.Strings.Unbounded.To_String (Unreadable.Stdout),
                  "up to date, skipping backend"),
               "unreadable stamp does not skip backend");
         end;
      end if;
      GNAT.OS_Lib.Set_Readable (Stamp);
      Ada.Directories.Delete_File (Stamp);
      Ada.Directories.Create_Directory (Stamp);
      declare
         Dir_Stamp : constant Run_Result :=
           Run_Compile
             (Work, Make_Args (Source, "--generate-tlir", "--no-wit", "--output-folder", Out_Dir (Work)));
      begin
         AUnit.Assertions.Assert (not Dir_Stamp.Ok, "stamp directory fails write");
         AUnit.Assertions.Assert
           (Contains (Ada.Strings.Unbounded.To_String (Dir_Stamp.Stderr), "failed to write"),
            "reports stamp write failure");
      end;
      Remove (Work);
   end Test_Array_Bound_Checks;

   procedure Test_Backend_Emit_Failure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work     : constant String := Work_Dir ("backend-emit-fail");
      First    : Run_Result;
      Second   : Run_Result;
      Lir_Path : constant String := Obj_File (Work, "Minimal.lir");
      Bad      : Modules.Module := Modules.Create ("Minimal");
      Written  : Lovelace.Lir.Binary.Write_Result;
      Params   : Types.Parameter_Sequence := Types.Empty_Sequence;
      Sig      : Subroutines.Signature;
   begin
      Write_Minimal (Work);
      First := Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (First.Ok, "first compile succeeds");

      --  Validate accepts entrypoint+params; Emit rejects (Unsupported_Type).
      Types.Append (Params, "x", Types.I32);
      Sig :=
        (Name         => Ada.Strings.Unbounded.To_Unbounded_String ("Main"),
         Return_Types => Types.Empty_Sequence,
         Parameters   => Params);
      Modules.Append_Subroutine (Bad, Subroutines.Create (The_Signature => Sig, Flags => Subroutines.Entrypoint_Flag));
      Written := Lovelace.Lir.Binary.Write (Bad, Lir_Path);
      AUnit.Assertions.Assert (Written.Ok, "write unsupported-type lir");
      if Ada.Directories.Exists (Bin_File (Work, "Minimal.wasm")) then
         Ada.Directories.Delete_File (Bin_File (Work, "Minimal.wasm"));
      end if;
      if Ada.Directories.Exists (Bin_File (Work, "Minimal.wat")) then
         Ada.Directories.Delete_File (Bin_File (Work, "Minimal.wat"));
      end if;
      if Ada.Directories.Exists (Bin_File (Work, "Minimal.wit")) then
         Ada.Directories.Delete_File (Bin_File (Work, "Minimal.wit"));
      end if;

      Second := Run_Compile (Work, Make_Args (Source_Path (Work), "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Second.Ok, "backend emit failure fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Second.Stderr), "[LV"), "reports located backend diagnostic");
      Remove (Work);
   end Test_Backend_Emit_Failure;

   procedure Test_Bad_No_Warnings (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("no-warnings-bad");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result :=
        Run_Compile
          (Work, Make_Args (Source_Path (Work), "--no-warnings", "LV00027", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "bad suppression fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "LV00030"), "reports LV00030");
      Remove (Work);
   end Test_Bad_No_Warnings;

   procedure Test_Corrupt_Lir (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("corrupt-lir");
      First  : Run_Result;
      Second : Run_Result;
      Lir    : constant String := Obj_File (Work, "Minimal.lir");
   begin
      Write_Minimal (Work);
      First := Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (First.Ok, "first compile succeeds");
      Write_Source (Lir, "not a valid lir file");
      Second := Run_Compile (Work, Make_Args (Source_Path (Work), "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Second.Ok, "corrupt lir fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Second.Stderr), "failed to read LIR"), "reports lir read failure");
      Remove (Work);
   end Test_Corrupt_Lir;

   procedure Test_Empty_No_Warnings_Entry (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("no-warnings-empty");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--no-warnings", "LV00028,,LV00028", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "empty no-warnings entry fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "--no-warnings entry is empty"),
         "reports empty entry");
      Remove (Work);
   end Test_Empty_No_Warnings_Entry;

   procedure Test_Empty_Source (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("empty-source");
      Path   : constant String := Ada.Directories.Compose (Work, "Empty.love");
      Result : Run_Result;
   begin
      Write_Source (Path, "");
      Result := Run_Compile (Work, Make_Args (Path, "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "empty source fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "[LV"), "reports located diagnostic");
      Remove (Work);
   end Test_Empty_Source;

   procedure Test_Extra_Positional (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("extra-positional");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result := Run_Compile (Work, Make_Args (Source_Path (Work), "Other.love", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "extra argument fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "unexpected extra argument"),
         "reports extra argument");
      Remove (Work);
   end Test_Extra_Positional;

   procedure Test_Flavor_Native_Web (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("flavor-native-web");
      Native : Run_Result;
      Web    : Run_Result;
   begin
      Write_Minimal (Work);
      Native :=
        Run_Compile
          (Work,
           Make_Args
             (Source_Path (Work), "--force", "--flavor", "native", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (Native.Ok, "native flavor succeeds: " & Ada.Strings.Unbounded.To_String (Native.Stderr));
      Web :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--force", "--flavor", "web", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (Web.Ok, "web flavor succeeds: " & Ada.Strings.Unbounded.To_String (Web.Stderr));
      Remove (Work);
   end Test_Flavor_Native_Web;

   procedure Test_Flavor_Option (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work : constant String := Work_Dir ("flavor");
      Bad  : Run_Result;
      Good : Run_Result;
   begin
      Write_Minimal (Work);
      Bad := Run_Compile (Work, Make_Args (Source_Path (Work), "--flavor", "bogus", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Bad.Ok, "invalid flavor fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Bad.Stderr), "invalid --flavor"), "reports invalid flavor");

      Good :=
        Run_Compile
          (Work, Make_Args (Source_Path (Work), "--force", "--flavor", "wasi", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (Good.Ok, "wasi flavor succeeds: " & Ada.Strings.Unbounded.To_String (Good.Stderr));
      Remove (Work);
   end Test_Flavor_Option;

   procedure Test_Generate_Error (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("generate-error");
      Path   : constant String := Ada.Directories.Compose (Work, "Lib.love");
      Result : Run_Result;
   begin
      Write_Source
        (Path,
         "module Lib is"
         & ASCII.LF
         & "export @intrinsic procedure print(value : integer);"
         & ASCII.LF
         & "end."
         & ASCII.LF);
      Result := Run_Compile (Work, Make_Args (Path, "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "generate error fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "[LV"), "reports located diagnostic");
      Remove (Work);
   end Test_Generate_Error;

   procedure Test_Generate_Tlir (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("tlir");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--force", "--generate-tlir", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (Result.Ok, "tlir compile succeeds: " & Ada.Strings.Unbounded.To_String (Result.Stderr));
      AUnit.Assertions.Assert (Ada.Directories.Exists (Obj_File (Work, "Minimal.tlir")), "tlir exists");
      Remove (Work);
   end Test_Generate_Tlir;

   procedure Test_Include_Path_Options (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("include-path");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result :=
        Run_Compile
          (Work,
           Make_Args
             (Source_Path (Work), "-I", Work, "-I" & Work, "--include-path", Work, "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Result.Ok, "include path options accepted: " & Ada.Strings.Unbounded.To_String (Result.Stderr));
      Remove (Work);
   end Test_Include_Path_Options;

   procedure Test_Invalid_Module_Version (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("bad-module-version");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--module-version", "not-a-version", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "invalid module version fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "invalid --module-version"),
         "reports invalid module version");
      Remove (Work);
   end Test_Invalid_Module_Version;

   procedure Test_Invalid_Output_Format (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("bad-format");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result :=
        Run_Compile
          (Work, Make_Args (Source_Path (Work), "--output-format", "bogus", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "invalid output format fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "invalid --output-format"),
         "reports invalid format");
      Remove (Work);
   end Test_Invalid_Output_Format;

   procedure Test_Lir_Write_Failure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("lir-write-fail");
      First  : Run_Result;
      Second : Run_Result;
      Lir    : constant String := Obj_File (Work, "Minimal.lir");
   begin
      Write_Minimal (Work);
      First :=
        Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (First.Ok, "seed compile succeeds");
      Ada.Directories.Delete_File (Lir);
      Ada.Directories.Create_Directory (Lir);
      Second :=
        Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Second.Ok, "lir write failure fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Second.Stderr), "failed to write LIR"),
         "reports lir write failure");
      Remove (Work);
   end Test_Lir_Write_Failure;

   procedure Test_Load_Error (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("load-error");
      Path   : constant String := Ada.Directories.Compose (Work, "LoadFail.love");
      Result : Run_Result;
   begin
      Write_Source
        (Path, "using Missing;" & ASCII.LF & "program LoadFail is" & ASCII.LF & "begin" & ASCII.LF & "end." & ASCII.LF);
      Result := Run_Compile (Work, Make_Args (Path, "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "load error fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "[LV"), "reports located diagnostic");
      Remove (Work);
   end Test_Load_Error;

   procedure Test_Loaded_Dependency (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("loaded-dependency");
      Lib    : constant String := Ada.Directories.Compose (Work, "Lib.love");
      Path   : constant String := Ada.Directories.Compose (Work, "Caller.love");
      Result : Run_Result;
   begin
      Write_Source
        (Lib,
         "module Lib is"
         & ASCII.LF
         & "export procedure Sink(Value : integer) is begin end;"
         & ASCII.LF
         & "end."
         & ASCII.LF);
      Write_Source
        (Path,
         "using Lib;"
         & ASCII.LF
         & "program Caller is"
         & ASCII.LF
         & "begin"
         & ASCII.LF
         & "   Lib.Sink(1);"
         & ASCII.LF
         & "end."
         & ASCII.LF);
      Result :=
        Run_Compile (Work, Make_Args (Path, "--force", "--no-wit", "-I", Work, "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Result.Ok, "loaded dependency compile: " & Ada.Strings.Unbounded.To_String (Result.Stderr));
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stdout), "Loaded "), "reports Loaded dependency");
      Remove (Work);
   end Test_Loaded_Dependency;

   procedure Test_Memory_Strategy (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work     : constant String := Work_Dir ("memory-strategy");
      Default  : Run_Result;
      Arena    : Run_Result;
      Large    : Run_Result;
      Switched : Run_Result;
      Bad      : Run_Result;
   begin
      Write_Minimal (Work);
      Default := Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Default.Ok, "default arena succeeds: " & Ada.Strings.Unbounded.To_String (Default.Stderr));

      Arena :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--force", "--memory-strategy", "arena", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (Arena.Ok, "arena strategy succeeds: " & Ada.Strings.Unbounded.To_String (Arena.Stderr));

      Large :=
        Run_Compile
          (Work, Make_Args (Source_Path (Work), "--memory-strategy", "arena-large", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Large.Ok, "arena-large strategy succeeds: " & Ada.Strings.Unbounded.To_String (Large.Stderr));
      AUnit.Assertions.Assert
        (not Contains (Ada.Strings.Unbounded.To_String (Large.Stdout), "up to date, skipping backend"),
         "strategy change rebuilds backend");

      Switched := Run_Compile (Work, Make_Args (Source_Path (Work), "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Switched.Ok, "default after arena-large succeeds: " & Ada.Strings.Unbounded.To_String (Switched.Stderr));
      AUnit.Assertions.Assert
        (not Contains (Ada.Strings.Unbounded.To_String (Switched.Stdout), "up to date, skipping backend"),
         "returning to default rebuilds backend");

      Bad :=
        Run_Compile
          (Work, Make_Args (Source_Path (Work), "--memory-strategy", "freelist", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Bad.Ok, "invalid memory strategy fails");
      AUnit.Assertions.Assert (Contains (Ada.Strings.Unbounded.To_String (Bad.Stderr), "[err]"), "reports CLI error");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Bad.Stderr), "invalid --memory-strategy"),
         "reports invalid memory strategy");
      Remove (Work);
   end Test_Memory_Strategy;

   procedure Test_Missing_Output_Folder_Value (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("missing-value");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result := Run_Compile (Work, Make_Args (Source_Path (Work), "--output-folder"));
      AUnit.Assertions.Assert (not Result.Ok, "missing option value fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "--output-folder"), "names the option");
      Remove (Work);
   end Test_Missing_Output_Folder_Value;

   procedure Test_Missing_Source_File (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("missing-source");
      Result : Run_Result;
   begin
      Result :=
        Run_Compile (Work, Make_Args (Ada.Directories.Compose (Work, "Nope.love"), "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "missing source fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "cannot read source file"),
         "missing source reports read failure");
      Remove (Work);
   end Test_Missing_Source_File;

   procedure Test_Missing_Value_Options (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work : constant String := Work_Dir ("missing-values");
      Src  : constant String := Source_Path (Work);

      procedure Expect_Fail (Args : Cli_Arguments.String_Vectors.Vector; Needle : String; Label : String);

      procedure Expect_Fail (Args : Cli_Arguments.String_Vectors.Vector; Needle : String; Label : String) is
         Result : constant Run_Result := Run_Compile (Work, Args);
      begin
         AUnit.Assertions.Assert (not Result.Ok, Label & " fails");
         AUnit.Assertions.Assert
           (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), Needle), Label & " message");
      end Expect_Fail;
   begin
      Write_Minimal (Work);
      Expect_Fail (Make_Args (Src, "--no-warnings"), "comma-separated LV list", "missing --no-warnings");
      Expect_Fail (Make_Args (Src, "--flavor"), "requires a value", "missing --flavor");
      Expect_Fail (Make_Args (Src, "--memory-strategy"), "requires a value", "missing --memory-strategy");
      Expect_Fail (Make_Args (Src, "--module-version"), "requires a version", "missing --module-version");
      Expect_Fail (Make_Args (Src, "--output-format"), "requires a value", "missing --output-format");
      Expect_Fail (Make_Args (Src, "-I"), "requires a directory path", "missing -I");
      Expect_Fail (Make_Args (Src, "--include-path"), "requires a directory path", "missing --include-path");
      Remove (Work);
   end Test_Missing_Value_Options;

   procedure Test_Module_Version_Accepted (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("module-version-ok");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--force", "--module-version", "1.2.3", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Result.Ok, "module-version accepted: " & Ada.Strings.Unbounded.To_String (Result.Stderr));
      Remove (Work);
   end Test_Module_Version_Accepted;

   procedure Test_No_Positional_Source (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("no-positional");
      Result : Run_Result;
   begin
      Result := Run_Compile (Work, Make_Args ("--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "missing source argument fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "missing .love source"), "reports missing source");
      Remove (Work);
   end Test_No_Positional_Source;

   procedure Test_No_Warnings_Accepted (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("no-warnings-ok");
      Path   : constant String := Ada.Directories.Compose (Work, "WarnUnused.love");
      Result : Run_Result;
   begin
      Write_Unread_Local (Work);
      Result :=
        Run_Compile
          (Work,
           Make_Args
             (Path, "--force", "--no-warnings", "LV00028", "--warning-as-errors", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Result.Ok, "suppressed warning does not fail: " & Ada.Strings.Unbounded.To_String (Result.Stderr));
      Remove (Work);
   end Test_No_Warnings_Accepted;

   procedure Test_No_Wit (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("no-wit");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result :=
        Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (Result.Ok, "compile succeeds");
      AUnit.Assertions.Assert (Ada.Directories.Exists (Bin_File (Work, "Minimal.wasm")), "wasm exists");
      AUnit.Assertions.Assert (not Ada.Directories.Exists (Bin_File (Work, "Minimal.wit")), "wit skipped");
      Remove (Work);
   end Test_No_Wit;

   procedure Test_Output_Format_Both (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("format-both");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--force", "--output-format", "wasm,wat", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (Result.Ok, "wasm,wat compile succeeds");
      AUnit.Assertions.Assert (Ada.Directories.Exists (Bin_File (Work, "Minimal.wat")), "wat exists");
      AUnit.Assertions.Assert (Ada.Directories.Exists (Bin_File (Work, "Minimal.wasm")), "wasm exists");
      Remove (Work);
   end Test_Output_Format_Both;

   procedure Test_Output_Format_Wat (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("format-wat");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--force", "--output-format", "wat", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (Result.Ok, "wat compile succeeds: " & Ada.Strings.Unbounded.To_String (Result.Stderr));
      AUnit.Assertions.Assert (Ada.Directories.Exists (Bin_File (Work, "Minimal.wat")), "wat exists");
      AUnit.Assertions.Assert (not Ada.Directories.Exists (Bin_File (Work, "Minimal.wasm")), "wasm not requested");
      Remove (Work);
   end Test_Output_Format_Wat;

   procedure Test_Parse_Error (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("parse-error");
      Path   : constant String := Ada.Directories.Compose (Work, "BadParse.love");
      Result : Run_Result;
   begin
      Write_Source (Path, "program BadParse is" & ASCII.LF & "begin begin" & ASCII.LF);
      Result := Run_Compile (Work, Make_Args (Path, "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "parse error fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "[LV"), "reports located diagnostic");
      Remove (Work);
   end Test_Parse_Error;

   procedure Test_Reserved_Memory_Native (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("reserved-memory-native");
      Path   : constant String := Ada.Directories.Compose (Work, "std.memory.native.love");
      Result : Run_Result;
   begin
      Write_Source (Path, "module std.memory.native is" & ASCII.LF & "end." & ASCII.LF);
      Result := Run_Compile (Work, Make_Args (Path, "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "reserved unit name fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "reserved"), "reports reserved unit name");
      Remove (Work);
   end Test_Reserved_Memory_Native;

   procedure Test_Semantic_Error (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("semantic-error");
      Path   : constant String := Ada.Directories.Compose (Work, "TypeBad.love");
      Result : Run_Result;
   begin
      Write_Source
        (Path,
         "program TypeBad is"
         & ASCII.LF
         & "declare"
         & ASCII.LF
         & "   X : integer;"
         & ASCII.LF
         & "begin"
         & ASCII.LF
         & "   X := true;"
         & ASCII.LF
         & "end."
         & ASCII.LF);
      Result := Run_Compile (Work, Make_Args (Path, "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "semantic error fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "LV00027"), "reports type mismatch");
      Remove (Work);
   end Test_Semantic_Error;

   procedure Test_Success_Artifacts (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("success");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result := Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (Result.Ok, "compile succeeds: " & Ada.Strings.Unbounded.To_String (Result.Stderr));
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stdout), "Compile succeeded"), "reports success");
      AUnit.Assertions.Assert (Ada.Directories.Exists (Obj_File (Work, "Minimal.lir")), "lir exists");
      AUnit.Assertions.Assert (Ada.Directories.Exists (Bin_File (Work, "Minimal.wasm")), "wasm exists");
      AUnit.Assertions.Assert (Ada.Directories.Exists (Bin_File (Work, "Minimal.wit")), "wit exists");
      AUnit.Assertions.Assert (not Ada.Directories.Exists (Bin_File (Work, "Minimal.wat")), "wat not requested");
      Remove (Work);
   end Test_Success_Artifacts;

   procedure Test_Tlir_Write_Failure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("tlir-write-fail");
      First  : Run_Result;
      Second : Run_Result;
      Tlir   : constant String := Obj_File (Work, "Minimal.tlir");
   begin
      Write_Minimal (Work);
      First :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--force", "--generate-tlir", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (First.Ok, "seed compile succeeds");
      Ada.Directories.Delete_File (Tlir);
      Ada.Directories.Create_Directory (Tlir);
      Second :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--force", "--generate-tlir", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Second.Ok, "tlir write failure fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Second.Stderr), "failed to write textual LIR"),
         "reports tlir write failure");
      Remove (Work);
   end Test_Tlir_Write_Failure;

   procedure Test_Tokenize_Error (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("tokenize-error");
      Path   : constant String := Ada.Directories.Compose (Work, "TokErr.love");
      Result : Run_Result;
   begin
      Write_Source (Path, "program TokErr is" & ASCII.LF & "begin" & ASCII.LF & "   $" & ASCII.LF & "end." & ASCII.LF);
      Result := Run_Compile (Work, Make_Args (Path, "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "tokenize error fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "[LV"), "reports located diagnostic");
      Remove (Work);
   end Test_Tokenize_Error;

   procedure Test_Unit_Name_Mismatch (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("name-mismatch");
      Path   : constant String := Ada.Directories.Compose (Work, "OtherName.love");
      Result : Run_Result;
   begin
      Write_Source (Path, Minimal_Source);
      Result := Run_Compile (Work, Make_Args (Path, "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "name mismatch fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "does not match file stem"),
         "reports name mismatch");
      Remove (Work);
   end Test_Unit_Name_Mismatch;

   procedure Test_Unknown_Option (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("unknown-option");
      Result : Run_Result;
   begin
      Write_Minimal (Work);
      Result := Run_Compile (Work, Make_Args (Source_Path (Work), "--bogus", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Result.Ok, "unknown option fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Result.Stderr), "unknown compile option '--bogus'"),
         "reports unknown option");
      Remove (Work);
   end Test_Unknown_Option;

   procedure Test_Up_To_Date (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("up-to-date");
      First  : Run_Result;
      Second : Run_Result;
   begin
      Write_Minimal (Work);
      First := Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (First.Ok, "first compile succeeds");

      Second := Run_Compile (Work, Make_Args (Source_Path (Work), "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Second.Ok, "second compile succeeds: " & Ada.Strings.Unbounded.To_String (Second.Stderr));
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Second.Stdout), "up to date, skipping backend"),
         "second compile skips backend");
      Remove (Work);
   end Test_Up_To_Date;

   procedure Test_Warning_Policy (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work    : constant String := Work_Dir ("warning-policy");
      Path    : constant String := Ada.Directories.Compose (Work, "WarnUnused.love");
      Default : Run_Result;
      Strict  : Run_Result;
   begin
      Write_Unread_Local (Work);
      Default := Run_Compile (Work, Make_Args (Path, "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert
        (Default.Ok, "warning alone succeeds: " & Ada.Strings.Unbounded.To_String (Default.Stderr));
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Default.Stderr), "LV00028"), "default compile surfaces LV00028");

      Strict :=
        Run_Compile (Work, Make_Args (Path, "--force", "--warning-as-errors", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Strict.Ok, "warning-as-errors fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Strict.Stderr), "LV00028"), "strict compile reports LV00028");
      Remove (Work);
   end Test_Warning_Policy;

   procedure Test_Wasm_Write_Failure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("wasm-write-fail");
      First  : Run_Result;
      Second : Run_Result;
      Wasm   : constant String := Bin_File (Work, "Minimal.wasm");
   begin
      Write_Minimal (Work);
      First :=
        Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (First.Ok, "seed compile succeeds");
      Ada.Directories.Delete_File (Wasm);
      Ada.Directories.Create_Directory (Wasm);
      Second :=
        Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Second.Ok, "wasm write failure fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Second.Stderr), "failed to write"), "reports write failure");
      Remove (Work);
   end Test_Wasm_Write_Failure;

   procedure Test_Wat_Emit_Failure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work     : constant String := Work_Dir ("wat-emit-fail");
      First    : Run_Result;
      Second   : Run_Result;
      Lir_Path : constant String := Obj_File (Work, "Minimal.lir");
      Bad      : Modules.Module := Modules.Create ("Minimal");
      Written  : Lovelace.Lir.Binary.Write_Result;
      Params   : Types.Parameter_Sequence := Types.Empty_Sequence;
      Sig      : Subroutines.Signature;
   begin
      Write_Minimal (Work);
      First :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--force", "--output-format", "wat", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (First.Ok, "first wat compile succeeds");

      --  Validate accepts entrypoint+params; Emit_Wat rejects (Unsupported_Type).
      Types.Append (Params, "x", Types.I32);
      Sig :=
        (Name         => Ada.Strings.Unbounded.To_Unbounded_String ("Main"),
         Return_Types => Types.Empty_Sequence,
         Parameters   => Params);
      Modules.Append_Subroutine (Bad, Subroutines.Create (The_Signature => Sig, Flags => Subroutines.Entrypoint_Flag));
      Written := Lovelace.Lir.Binary.Write (Bad, Lir_Path);
      AUnit.Assertions.Assert (Written.Ok, "write unsupported-type lir");
      if Ada.Directories.Exists (Bin_File (Work, "Minimal.wat")) then
         Ada.Directories.Delete_File (Bin_File (Work, "Minimal.wat"));
      end if;
      if Ada.Directories.Exists (Bin_File (Work, "Minimal.wit")) then
         Ada.Directories.Delete_File (Bin_File (Work, "Minimal.wit"));
      end if;

      Second :=
        Run_Compile (Work, Make_Args (Source_Path (Work), "--output-format", "wat", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Second.Ok, "wat emit failure fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Second.Stderr), "[LV"), "reports located wat backend diagnostic");
      Remove (Work);
   end Test_Wat_Emit_Failure;

   procedure Test_Wat_Write_Failure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("wat-write-fail");
      First  : Run_Result;
      Second : Run_Result;
      Wat    : constant String := Bin_File (Work, "Minimal.wat");
   begin
      Write_Minimal (Work);
      First :=
        Run_Compile
          (Work,
           Make_Args
             (Source_Path (Work), "--force", "--output-format", "wat", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (First.Ok, "seed compile succeeds");
      Ada.Directories.Delete_File (Wat);
      Ada.Directories.Create_Directory (Wat);
      Second :=
        Run_Compile
          (Work,
           Make_Args
             (Source_Path (Work), "--force", "--output-format", "wat", "--no-wit", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Second.Ok, "wat write failure fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Second.Stderr), "failed to write"), "reports write failure");
      Remove (Work);
   end Test_Wat_Write_Failure;

   procedure Test_Wit_Refresh_Without_Wasm (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("wit-refresh");
      First  : Run_Result;
      Second : Run_Result;
      Wit    : constant String := Bin_File (Work, "Minimal.wit");
   begin
      Write_Minimal (Work);
      First :=
        Run_Compile
          (Work,
           Make_Args (Source_Path (Work), "--force", "--output-format", "wat", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (First.Ok, "first wat compile succeeds");
      AUnit.Assertions.Assert (Ada.Directories.Exists (Wit), "wit exists after first");
      AUnit.Assertions.Assert (not Ada.Directories.Exists (Bin_File (Work, "Minimal.wasm")), "no wasm after first");
      Ada.Directories.Delete_File (Wit);
      Second :=
        Run_Compile (Work, Make_Args (Source_Path (Work), "--output-format", "wat", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (Second.Ok, "wit refresh succeeds: " & Ada.Strings.Unbounded.To_String (Second.Stderr));
      AUnit.Assertions.Assert (Ada.Directories.Exists (Wit), "wit restored");
      AUnit.Assertions.Assert (not Ada.Directories.Exists (Bin_File (Work, "Minimal.wasm")), "still no wasm");
      Remove (Work);
   end Test_Wit_Refresh_Without_Wasm;

   procedure Test_Wit_Write_Failure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Work   : constant String := Work_Dir ("wit-write-fail");
      First  : Run_Result;
      Second : Run_Result;
      Wit    : constant String := Bin_File (Work, "Minimal.wit");
   begin
      Write_Minimal (Work);
      First := Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (First.Ok, "seed compile succeeds");
      Ada.Directories.Delete_File (Wit);
      Ada.Directories.Create_Directory (Wit);
      Second := Run_Compile (Work, Make_Args (Source_Path (Work), "--force", "--output-folder", Out_Dir (Work)));
      AUnit.Assertions.Assert (not Second.Ok, "wit write failure fails");
      AUnit.Assertions.Assert
        (Contains (Ada.Strings.Unbounded.To_String (Second.Stderr), "failed to write"), "reports write failure");
      Remove (Work);
   end Test_Wit_Write_Failure;

   function Work_Dir (Case_Name : String) return String is
      Path : constant String := Ada.Directories.Compose (Ada.Directories.Current_Directory, "compile-run-" & Case_Name);
   begin
      if Ada.Directories.Exists (Path) then
         Ada.Directories.Delete_Tree (Path);
      end if;
      Ada.Directories.Create_Path (Path);
      return Path;
   end Work_Dir;

   procedure Write_Minimal (Work : String) is
   begin
      Write_Source (Source_Path (Work), Minimal_Source);
   end Write_Minimal;

   procedure Write_Source (Path : String; Lines : String) is
      File : Ada.Text_IO.File_Type;
   begin
      Ada.Text_IO.Create (File, Ada.Text_IO.Out_File, Path);
      Ada.Text_IO.Put (File, Lines);
      Ada.Text_IO.Close (File);
   end Write_Source;

   procedure Write_Unread_Local (Work : String) is
   begin
      Write_Source
        (Ada.Directories.Compose (Work, "WarnUnused.love"),
         "program WarnUnused is"
         & ASCII.LF
         & "declare"
         & ASCII.LF
         & "   Unused : integer;"
         & ASCII.LF
         & "begin"
         & ASCII.LF
         & "end."
         & ASCII.LF);
   end Write_Unread_Local;

end Lovelace.Main.Tests.Compile_Run;
