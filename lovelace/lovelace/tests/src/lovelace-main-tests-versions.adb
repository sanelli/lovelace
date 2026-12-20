with Ada.Command_Line;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with GNAT.OS_Lib;

with Lovelace.Main.Arguments;
with Lovelace.Main.Dispatch;
with Lovelace.Main.Terminal;
with Lovelace.Main.Tests.Support;
with Lovelace.Main.Versions;

package body Lovelace.Main.Tests.Versions is

   package Env renames Ada.Environment_Variables;
   package Cli_Arguments renames Lovelace.Main.Arguments;
   package Cli_Dispatch renames Lovelace.Main.Dispatch;
   package Cli_Terminal renames Lovelace.Main.Terminal;
   package Cli_Versions renames Lovelace.Main.Versions;

   function Capture_Dispatch (Parsed : Cli_Arguments.Parsed_Arguments) return String;
   function Contains (Haystack : String; Needle : String) return Boolean;
   procedure Install_Fake_Version (Root : String; Version : String);
   procedure Restore_Home (Was_Set : Boolean; Value : String);
   procedure Restore_Variable (Name : String; Was_Set : Boolean; Value : String);
   function Temp_Dir (Leaf : String) return String;

   function Capture_Dispatch (Parsed : Cli_Arguments.Parsed_Arguments) return String is
      Out_Path     : constant String :=
        Ada.Directories.Compose (Ada.Directories.Current_Directory, "versions-stdout.txt");
      Err_Path     : constant String :=
        Ada.Directories.Compose (Ada.Directories.Current_Directory, "versions-stderr.txt");
      Saved_Colour : constant Boolean := Cli_Terminal.Colour_Enabled;
   begin
      Cli_Terminal.Set_Colour_Enabled (False);
      Support.Start_Capture (Out_Path, Err_Path);
      begin
         Cli_Dispatch.Run (Parsed);
      exception
         when others =>
            Support.Stop_Capture;
            Cli_Terminal.Set_Colour_Enabled (Saved_Colour);
            raise;
      end;
      Support.Stop_Capture;
      Cli_Terminal.Set_Colour_Enabled (Saved_Colour);
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Success);
      declare
         Combined : constant String := Support.Read_File (Out_Path) & Support.Read_File (Err_Path);
      begin
         if Ada.Directories.Exists (Out_Path) then
            Ada.Directories.Delete_File (Out_Path);
         end if;
         if Ada.Directories.Exists (Err_Path) then
            Ada.Directories.Delete_File (Err_Path);
         end if;
         return Combined;
      end;
   end Capture_Dispatch;

   function Contains (Haystack : String; Needle : String) return Boolean is
   begin
      return Ada.Strings.Fixed.Index (Haystack, Needle) > 0;
   end Contains;

   procedure Install_Fake_Version (Root : String; Version : String) is
      Directory : constant String := Ada.Directories.Compose (Root, Version);
      Target    : constant String := Ada.Directories.Compose (Directory, "lovelace");
      Source    : constant String := Support.Locate_Lovelace_Executable;
   begin
      Ada.Directories.Create_Path (Directory);
      AUnit.Assertions.Assert (Source'Length > 0, "lovelace executable present");
      Ada.Directories.Copy_File (Source_Name => Source, Target_Name => Target);
      GNAT.OS_Lib.Set_Executable (Target);
   end Install_Fake_Version;

   procedure Restore_Home (Was_Set : Boolean; Value : String) is
   begin
      Restore_Variable ("LOVELACE_HOME", Was_Set, Value);
   end Restore_Home;

   procedure Restore_Variable (Name : String; Was_Set : Boolean; Value : String) is
   begin
      if Was_Set then
         Env.Set (Name, Value);
      elsif Env.Exists (Name) then
         Env.Clear (Name);
      end if;
   end Restore_Variable;

   function Temp_Dir (Leaf : String) return String is
      Base   : constant String := Ada.Directories.Compose (Ada.Directories.Compose (".tests", "versions"), Leaf);
      Latest : constant String := Ada.Directories.Compose (Base, "latest");
   begin
      if Ada.Directories.Exists (Latest) and then GNAT.OS_Lib.Is_Symbolic_Link (Latest) then
         Ada.Directories.Delete_File (Latest);
      end if;
      if Ada.Directories.Exists (Base) then
         Ada.Directories.Delete_Tree (Base);
      end if;
      Ada.Directories.Create_Path (Base);
      return Ada.Directories.Full_Name (Base);
   end Temp_Dir;

   procedure Test_List_Versions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Root              : constant String := Temp_Dir ("list");
      Home_Root         : constant String := Temp_Dir ("list-home");
      Default_Install   : constant String := Ada.Directories.Compose (Home_Root, ".lovelace");
      Saved_Set         : constant Boolean := Env.Exists ("LOVELACE_HOME");
      Saved_Value       : constant String := (if Saved_Set then Env.Value ("LOVELACE_HOME") else "");
      Saved_Home_Set    : constant Boolean := Env.Exists ("HOME");
      Saved_Home        : constant String := (if Saved_Home_Set then Env.Value ("HOME") else "");
      Saved_Profile_Set : constant Boolean := Env.Exists ("USERPROFILE");
      Saved_Profile     : constant String := (if Saved_Profile_Set then Env.Value ("USERPROFILE") else "");
      Parsed            : Cli_Arguments.Parsed_Arguments;
      Extra             : Cli_Arguments.Parsed_Arguments;
   begin
      Ada.Directories.Create_Path (Ada.Directories.Compose (Root, "0.0.2"));
      Ada.Directories.Create_Path (Ada.Directories.Compose (Root, "0.0.1"));
      Ada.Directories.Create_Path (Ada.Directories.Compose (Root, "z"));
      Ada.Directories.Create_Path (Ada.Directories.Compose (Root, "a"));
      Ada.Directories.Create_Path (Ada.Directories.Compose (Root, "latest"));
      Ada.Directories.Create_Path (Ada.Directories.Compose (Default_Install, "0.1.0"));
      Env.Set ("LOVELACE_HOME", Root);
      begin
         Parsed :=
           (Ok                => True,
            Show_Logo         => False,
            Colour_Enabled    => False,
            Use_Version       => Ada.Strings.Unbounded.Null_Unbounded_String,
            Command           => Cli_Arguments.List_Versions,
            Command_Arguments => Cli_Arguments.String_Vectors.Empty_Vector);
         declare
            Output : constant String := Capture_Dispatch (Parsed);
         begin
            AUnit.Assertions.Assert (Contains (Output, "0.0.1"), "lists 0.0.1");
            AUnit.Assertions.Assert (Contains (Output, "0.0.2"), "lists 0.0.2");
            AUnit.Assertions.Assert (Contains (Output, "a"), "lists a");
            AUnit.Assertions.Assert (Contains (Output, "z"), "lists z");
            AUnit.Assertions.Assert (not Contains (Output, "latest"), "skips latest link name");
         end;

         Extra :=
           (Ok                => True,
            Show_Logo         => False,
            Colour_Enabled    => False,
            Use_Version       => Ada.Strings.Unbounded.Null_Unbounded_String,
            Command           => Cli_Arguments.List_Versions,
            Command_Arguments => Cli_Arguments.String_Vectors.Empty_Vector);
         Extra.Command_Arguments.Append ("extra");
         declare
            Output : constant String := Capture_Dispatch (Extra);
         begin
            AUnit.Assertions.Assert (Contains (Output, "takes no arguments"), "extra args rejected");
         end;

         Env.Clear ("LOVELACE_HOME");
         Env.Set ("HOME", Home_Root);
         declare
            Output : constant String := Capture_Dispatch (Parsed);
         begin
            AUnit.Assertions.Assert (Contains (Output, "0.1.0"), "lists default ~/.lovelace version");
            AUnit.Assertions.Assert (not Contains (Output, "0.0.1"), "unset LOVELACE_HOME ignores previous root");
         end;

         Env.Set ("LOVELACE_HOME", Ada.Directories.Compose (Root, "missing-root"));
         declare
            Output : constant String := Capture_Dispatch (Parsed);
            pragma Unreferenced (Output);
         begin
            null;
         end;

         Ada.Directories.Copy_File
           (Source_Name => Support.Locate_Lovelace_Executable,
            Target_Name => Ada.Directories.Compose (Root, "not-a-dir"));
         Env.Set ("LOVELACE_HOME", Ada.Directories.Compose (Root, "not-a-dir"));
         declare
            Output : constant String := Capture_Dispatch (Parsed);
            pragma Unreferenced (Output);
         begin
            null;
         end;

         Ada.Directories.Create_Path (Ada.Directories.Compose (Home_Root, "only-one"));
         Env.Set ("LOVELACE_HOME", Ada.Directories.Compose (Home_Root, "only-one"));
         Ada.Directories.Create_Path
           (Ada.Directories.Compose (Ada.Directories.Compose (Home_Root, "only-one"), "solo"));
         declare
            Output : constant String := Capture_Dispatch (Parsed);
         begin
            AUnit.Assertions.Assert (Contains (Output, "solo"), "lists a single version");
         end;

         if Env.Exists ("LOVELACE_HOME") then
            Env.Clear ("LOVELACE_HOME");
         end if;
         Env.Set ("HOME", "");
         if Env.Exists ("USERPROFILE") then
            Env.Clear ("USERPROFILE");
         end if;
         declare
            Output : constant String := Capture_Dispatch (Parsed);
         begin
            AUnit.Assertions.Assert (Contains (Output, "cannot determine the Lovelace install root"), "empty root");
         end;
      exception
         when others =>
            Restore_Home (Saved_Set, Saved_Value);
            Restore_Variable ("HOME", Saved_Home_Set, Saved_Home);
            Restore_Variable ("USERPROFILE", Saved_Profile_Set, Saved_Profile);
            raise;
      end;
      Restore_Home (Saved_Set, Saved_Value);
      Restore_Variable ("HOME", Saved_Home_Set, Saved_Home);
      Restore_Variable ("USERPROFILE", Saved_Profile_Set, Saved_Profile);
   end Test_List_Versions;

   procedure Test_Switch_Version (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Root        : constant String := Temp_Dir ("switch");
      Saved_Set   : constant Boolean := Env.Exists ("LOVELACE_HOME");
      Saved_Value : constant String := (if Saved_Set then Env.Value ("LOVELACE_HOME") else "");
      Parsed      : Cli_Arguments.Parsed_Arguments;
      Missing     : Cli_Arguments.Parsed_Arguments;
      Latest      : constant String := Ada.Directories.Compose (Root, "latest");
   begin
      Install_Fake_Version (Root, "0.0.1");
      Install_Fake_Version (Root, "0.0.2");
      Env.Set ("LOVELACE_HOME", Root);
      begin
         Parsed :=
           (Ok                => True,
            Show_Logo         => False,
            Colour_Enabled    => False,
            Use_Version       => Ada.Strings.Unbounded.Null_Unbounded_String,
            Command           => Cli_Arguments.Switch_Version,
            Command_Arguments => Cli_Arguments.String_Vectors.Empty_Vector);
         Parsed.Command_Arguments.Append ("0.0.1");
         declare
            Ignored : constant String := Capture_Dispatch (Parsed);
            pragma Unreferenced (Ignored);
         begin
            AUnit.Assertions.Assert (GNAT.OS_Lib.Is_Symbolic_Link (Latest), "latest is a link");
         end;

         Parsed.Command_Arguments.Clear;
         Parsed.Command_Arguments.Append ("0.0.2");
         declare
            Ignored : constant String := Capture_Dispatch (Parsed);
            pragma Unreferenced (Ignored);
         begin
            AUnit.Assertions.Assert (GNAT.OS_Lib.Is_Symbolic_Link (Latest), "latest still a link");
         end;

         Missing :=
           (Ok                => True,
            Show_Logo         => False,
            Colour_Enabled    => False,
            Use_Version       => Ada.Strings.Unbounded.Null_Unbounded_String,
            Command           => Cli_Arguments.Switch_Version,
            Command_Arguments => Cli_Arguments.String_Vectors.Empty_Vector);
         Missing.Command_Arguments.Append ("9.9.9");
         declare
            Output : constant String := Capture_Dispatch (Missing);
         begin
            AUnit.Assertions.Assert (Contains (Output, "not available"), "missing version rejected");
         end;

         Missing.Command_Arguments.Clear;
         declare
            Output : constant String := Capture_Dispatch (Missing);
         begin
            AUnit.Assertions.Assert (Contains (Output, "usage: lovelace switch-version"), "usage without version");
         end;

         Missing.Command_Arguments.Append ("a/b");
         declare
            Output : constant String := Capture_Dispatch (Missing);
         begin
            AUnit.Assertions.Assert (Contains (Output, "not available"), "unsafe version rejected");
         end;

         if Ada.Directories.Exists (Latest) then
            Ada.Directories.Delete_File (Latest);
         end if;
         Ada.Directories.Create_Path (Latest);
         Parsed.Command_Arguments.Clear;
         Parsed.Command_Arguments.Append ("0.0.1");
         declare
            Output : constant String := Capture_Dispatch (Parsed);
         begin
            AUnit.Assertions.Assert (Contains (Output, "not a symbolic link"), "directory latest rejected");
         end;
      exception
         when others =>
            Restore_Home (Saved_Set, Saved_Value);
            raise;
      end;
      Restore_Home (Saved_Set, Saved_Value);
   end Test_Switch_Version;

   procedure Test_Use_Version (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Root        : constant String := Temp_Dir ("use");
      Saved_Set   : constant Boolean := Env.Exists ("LOVELACE_HOME");
      Saved_Value : constant String := (if Saved_Set then Env.Value ("LOVELACE_HOME") else "");
      Program     : constant String := Support.Locate_Lovelace_Executable;
      Output_Path : constant String :=
        Ada.Directories.Compose (Ada.Directories.Current_Directory, "use-version-out.txt");
      Args_Ok     : GNAT.OS_Lib.Argument_List_Access;
      Args_Bad    : GNAT.OS_Lib.Argument_List_Access;
      Success     : Boolean;
      Return_Code : Integer;
   begin
      Install_Fake_Version (Root, "0.0.1-alpha.1");
      declare
         Windows_Directory : constant String := Ada.Directories.Compose (Root, "0.0.9");
         Windows_Target    : constant String := Ada.Directories.Compose (Windows_Directory, "lovelace.exe");
      begin
         Ada.Directories.Create_Path (Windows_Directory);
         Ada.Directories.Copy_File (Source_Name => Support.Locate_Lovelace_Executable, Target_Name => Windows_Target);
         GNAT.OS_Lib.Set_Executable (Windows_Target);
      end;
      Env.Set ("LOVELACE_HOME", Root);
      begin
         AUnit.Assertions.Assert
           (Cli_Versions.Version_Is_Available ("0.0.1-alpha.1"), "installed version is available");
         AUnit.Assertions.Assert (not Cli_Versions.Version_Is_Available ("missing"), "missing version is unavailable");
         AUnit.Assertions.Assert (not Cli_Versions.Version_Is_Available (""), "empty version is unavailable");
         AUnit.Assertions.Assert (not Cli_Versions.Version_Is_Available ("a/b"), "slash version is unavailable");
         AUnit.Assertions.Assert (not Cli_Versions.Version_Is_Available ("a\b"), "backslash version is unavailable");
         AUnit.Assertions.Assert (Cli_Versions.Version_Is_Available ("0.0.9"), "windows executable name is available");

         declare
            Tokens : Cli_Arguments.String_Vectors.Vector;
            Status : Integer;
         begin
            Tokens.Append ("--no-logo");
            Tokens.Append ("version");
            Status := Cli_Versions.Invoke_Installed_Version ("0.0.1-alpha.1", Tokens);
            AUnit.Assertions.Assert (Status = 0, "in-process invoke succeeds");
            Status := Cli_Versions.Invoke_Installed_Version ("missing", Tokens);
            AUnit.Assertions.Assert (Status = 1, "in-process invoke missing fails");
            Status :=
              Cli_Versions.Relaunch_Installed_Version
                ((Ok                => True,
                  Show_Logo         => False,
                  Colour_Enabled    => False,
                  Use_Version       => Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1-alpha.1"),
                  Command           => Cli_Arguments.Version,
                  Command_Arguments => Cli_Arguments.String_Vectors.Empty_Vector));
            AUnit.Assertions.Assert (Status = 0, "in-process relaunch succeeds");
            Status :=
              Cli_Versions.Relaunch_Installed_Version
                ((Ok                => True,
                  Show_Logo         => True,
                  Colour_Enabled    => True,
                  Use_Version       => Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1-alpha.1"),
                  Command           => Cli_Arguments.None,
                  Command_Arguments => Cli_Arguments.String_Vectors.Empty_Vector));
            AUnit.Assertions.Assert (Status /= 0, "relaunch with no command fails in the child");
            Status :=
              Cli_Versions.Relaunch_Installed_Version
                ((Ok                => True,
                  Show_Logo         => False,
                  Colour_Enabled    => False,
                  Use_Version       => Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1-alpha.1"),
                  Command           => Cli_Arguments.Help,
                  Command_Arguments => Cli_Arguments.String_Vectors.Empty_Vector));
            AUnit.Assertions.Assert (Status = 0, "relaunch help succeeds");
            Status :=
              Cli_Versions.Relaunch_Installed_Version
                ((Ok                => True,
                  Show_Logo         => False,
                  Colour_Enabled    => False,
                  Use_Version       => Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1-alpha.1"),
                  Command           => Cli_Arguments.List_Versions,
                  Command_Arguments => Cli_Arguments.String_Vectors.Empty_Vector));
            AUnit.Assertions.Assert (Status = 0, "relaunch list-versions succeeds");
            Tokens.Clear;
            Tokens.Append ("missing.love");
            Status :=
              Cli_Versions.Relaunch_Installed_Version
                ((Ok                => True,
                  Show_Logo         => False,
                  Colour_Enabled    => False,
                  Use_Version       => Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1-alpha.1"),
                  Command           => Cli_Arguments.Compile,
                  Command_Arguments => Tokens));
            AUnit.Assertions.Assert (Status /= 0, "relaunch compile without a source fails");
            Tokens.Clear;
            Tokens.Append ("0.0.1-alpha.1");
            Status :=
              Cli_Versions.Relaunch_Installed_Version
                ((Ok                => True,
                  Show_Logo         => False,
                  Colour_Enabled    => False,
                  Use_Version       => Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1-alpha.1"),
                  Command           => Cli_Arguments.Switch_Version,
                  Command_Arguments => Tokens));
            AUnit.Assertions.Assert (Status = 0, "relaunch switch-version succeeds");
         end;

         declare
            Parsed : constant Cli_Arguments.Parsed_Arguments :=
              (Ok                => True,
               Show_Logo         => False,
               Colour_Enabled    => False,
               Use_Version       => Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1-alpha.1"),
               Command           => Cli_Arguments.Version,
               Command_Arguments => Cli_Arguments.String_Vectors.Empty_Vector);
            Output : constant String := Capture_Dispatch (Parsed);
            pragma Unreferenced (Output);
         begin
            null;
         end;

         Args_Ok :=
           new GNAT.OS_Lib.Argument_List'
             (1 => new String'("--no-logo"),
              2 => new String'("--use-version"),
              3 => new String'("0.0.1-alpha.1"),
              4 => new String'("version"));
         GNAT.OS_Lib.Spawn
           (Program_Name => Program,
            Args         => Args_Ok.all,
            Output_File  => Output_Path,
            Success      => Success,
            Return_Code  => Return_Code);
         GNAT.OS_Lib.Free (Args_Ok);
         AUnit.Assertions.Assert (Success, "use-version spawn");
         AUnit.Assertions.Assert (Return_Code = 0, "use-version exit 0");
         AUnit.Assertions.Assert
           (Contains (Support.Read_File (Output_Path), "0.0.1-alpha.1"), "relaunched version output");

         Args_Bad :=
           new GNAT.OS_Lib.Argument_List'
             (1 => new String'("--no-logo"),
              2 => new String'("--use-version"),
              3 => new String'("missing"),
              4 => new String'("version"));
         GNAT.OS_Lib.Spawn
           (Program_Name => Program,
            Args         => Args_Bad.all,
            Output_File  => Output_Path,
            Success      => Success,
            Return_Code  => Return_Code,
            Err_To_Out   => True);
         GNAT.OS_Lib.Free (Args_Bad);
         AUnit.Assertions.Assert (Return_Code /= 0, "missing version fails");
         AUnit.Assertions.Assert
           (Contains (Support.Read_File (Output_Path), "not available"), "missing version message");
      exception
         when others =>
            Restore_Home (Saved_Set, Saved_Value);
            raise;
      end;
      if Ada.Directories.Exists (Output_Path) then
         Ada.Directories.Delete_File (Output_Path);
      end if;
      Restore_Home (Saved_Set, Saved_Value);
   end Test_Use_Version;

end Lovelace.Main.Tests.Versions;
