with Ada.Containers;
with Ada.Directories;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with GNAT.OS_Lib;

with Lovelace.Compiler.Module_Path;

package body Lovelace.Main.Versions is

   package Paths renames Lovelace.Compiler.Module_Path;

   use type Ada.Directories.File_Kind;
   use type Arguments.Command_Kind;
   use type GNAT.OS_Lib.String_Access;

   function Join_Path (Root : String; Relative : String) return String renames Paths.Join_Root;
   function Current_Install_Root return String renames Paths.Install_Root;
   function Entry_Name (Item : Ada.Directories.Directory_Entry_Type) return String renames Ada.Directories.Simple_Name;
   function Is_Executable (Name : String) return Boolean renames GNAT.OS_Lib.Is_Executable_File;
   function Is_Link (Name : String) return Boolean renames GNAT.OS_Lib.Is_Symbolic_Link;
   function Locate_Executable (Name : String; Current_Dir_On_Win : Boolean := False) return GNAT.OS_Lib.String_Access
   renames GNAT.OS_Lib.Locate_Exec_On_Path;
   function Path_Exists (Name : String) return Boolean renames Ada.Directories.Exists;
   function Path_Kind (Name : String) return Ada.Directories.File_Kind renames Ada.Directories.Kind;
   function Spawn_Program (Program_Name : String; Arguments : GNAT.OS_Lib.Argument_List) return Integer
   renames GNAT.OS_Lib.Spawn;
   function Unbounded_Text (Source : Ada.Strings.Unbounded.Unbounded_String) return String
   renames Ada.Strings.Unbounded.To_String;
   function Vector_Length (Items : Arguments.String_Vectors.Vector) return Ada.Containers.Count_Type
   renames Arguments.String_Vectors.Length;
   procedure End_Directory_Search (Search : in out Ada.Directories.Search_Type) renames Ada.Directories.End_Search;
   procedure Free_Arguments (Arguments : in out GNAT.OS_Lib.Argument_List_Access) renames GNAT.OS_Lib.Free;
   procedure Free_String (Item : in out GNAT.OS_Lib.String_Access) renames GNAT.OS_Lib.Free;
   procedure Get_Next_Directory_Entry
     (Search : in out Ada.Directories.Search_Type; Directory_Entry : out Ada.Directories.Directory_Entry_Type)
   renames Ada.Directories.Get_Next_Entry;
   procedure Put_Line (Item : String) renames Ada.Text_IO.Put_Line;
   procedure Report_Cli_Error (Context : String; Description : String) renames Report_Error;
   procedure Start_Directory_Search
     (Search    : in out Ada.Directories.Search_Type;
      Directory : String;
      Pattern   : String;
      Filter    : Ada.Directories.Filter_Type := [others => True])
   renames Ada.Directories.Start_Search;
   function More_Directory_Entries (Search : Ada.Directories.Search_Type) return Boolean
   renames Ada.Directories.More_Entries;
   function Argument_At (Items : Arguments.String_Vectors.Vector; Index : Positive) return String
   renames Arguments.String_Vectors.Element;
   procedure Replace_Argument (Items : in out Arguments.String_Vectors.Vector; Index : Positive; Item : String)
   renames Arguments.String_Vectors.Replace_Element;

   function Command_Token (Command : Arguments.Command_Kind) return String;
   function Executable_Path (Version : String) return String;
   function Existing_Executable (Path : String) return Boolean;
   function Install_Root_Or_Error (Context : String) return String;
   function Latest_Path (Root : String) return String;
   function Version_Directory (Root : String; Version : String) return String;
   function Version_Name_Is_Safe (Version : String) return Boolean;
   procedure Append_Parsed_Tokens
     (Parsed : Arguments.Parsed_Arguments; Tokens : in out Arguments.String_Vectors.Vector);
   procedure Collect_Installed_Versions (Root : String; Names : in out Arguments.String_Vectors.Vector);
   procedure Sort_Names (Names : in out Arguments.String_Vectors.Vector);

   procedure Append_Parsed_Tokens (Parsed : Arguments.Parsed_Arguments; Tokens : in out Arguments.String_Vectors.Vector)
   is
   begin
      if not Parsed.Show_Logo then
         Tokens.Append ("--no-logo");
      end if;
      if not Parsed.Colour_Enabled then
         Tokens.Append ("--no-colour");
      end if;
      if Parsed.Command /= Arguments.None then
         Tokens.Append (Command_Token (Parsed.Command));
      end if;
      for Index in 1 .. Natural (Vector_Length (Parsed.Command_Arguments)) loop
         Tokens.Append (Argument_At (Parsed.Command_Arguments, Index));
      end loop;
   end Append_Parsed_Tokens;

   procedure Collect_Installed_Versions (Root : String; Names : in out Arguments.String_Vectors.Vector) is
      Search : Ada.Directories.Search_Type;
      Item   : Ada.Directories.Directory_Entry_Type;
   begin
      if Root'Length = 0 or else not Path_Exists (Root) then
         return;
      end if;
      if Path_Kind (Root) /= Ada.Directories.Directory then
         return;
      end if;

      Start_Directory_Search
        (Search    => Search,
         Directory => Root,
         Pattern   => "*",
         Filter    => [Ada.Directories.Directory => True, others => False]);
      while More_Directory_Entries (Search) loop
         Get_Next_Directory_Entry (Search, Item);
         declare
            Name : constant String := Entry_Name (Item);
         begin
            if Name /= "." and then Name /= ".." and then Name /= "latest" and then Version_Name_Is_Safe (Name) then
               Names.Append (Name);
            end if;
         end;
      end loop;
      End_Directory_Search (Search);
   end Collect_Installed_Versions;

   function Command_Token (Command : Arguments.Command_Kind) return String is
   begin
      case Command is
         when Arguments.Compile        =>
            return "compile";

         when Arguments.Help           =>
            return "help";

         when Arguments.List_Versions  =>
            return "list-versions";

         when Arguments.Switch_Version =>
            return "switch-version";

         when Arguments.Version        =>
            return "version";

         when Arguments.None           =>
            return "";
      end case;
   end Command_Token;

   function Executable_Path (Version : String) return String is
      Root         : constant String := Current_Install_Root;
      Unix_Path    : Ada.Strings.Unbounded.Unbounded_String;
      Windows_Path : Ada.Strings.Unbounded.Unbounded_String;
   begin
      if Root'Length = 0 or else not Version_Name_Is_Safe (Version) then
         return "";
      end if;
      Unix_Path :=
        Ada.Strings.Unbounded.To_Unbounded_String (Join_Path (Version_Directory (Root, Version), "lovelace"));
      if Existing_Executable (Unbounded_Text (Unix_Path)) then
         return Unbounded_Text (Unix_Path);
      end if;
      Windows_Path :=
        Ada.Strings.Unbounded.To_Unbounded_String (Join_Path (Version_Directory (Root, Version), "lovelace.exe"));
      return Unbounded_Text (Windows_Path);
   end Executable_Path;

   function Existing_Executable (Path : String) return Boolean is
   begin
      return
        Path'Length > 0
        and then Path_Exists (Path)
        and then Path_Kind (Path) = Ada.Directories.Ordinary_File
        and then Is_Executable (Path);
   end Existing_Executable;

   function Install_Root_Or_Error (Context : String) return String is
      Root : constant String := Current_Install_Root;
   begin
      if Root'Length = 0 then
         Report_Cli_Error (Context, "cannot determine the Lovelace install root");
         return "";
      end if;
      return Root;
   end Install_Root_Or_Error;

   function Invoke_Installed_Version (Version : String; Tokens : Arguments.String_Vectors.Vector) return Integer is
      Program : constant String := Executable_Path (Version);
      Args    : GNAT.OS_Lib.Argument_List_Access;
      Status  : Integer;
   begin
      if not Version_Is_Available (Version) then
         Report_Cli_Error ("--use-version", "version '" & Version & "' is not available");
         return 1;
      end if;

      Args := new GNAT.OS_Lib.Argument_List (1 .. Natural (Vector_Length (Tokens)));
      for Index in 1 .. Natural (Vector_Length (Tokens)) loop
         Args (Index) := new String'(Argument_At (Tokens, Index));
      end loop;

      Status := Spawn_Program (Program, Args.all);
      Free_Arguments (Args);
      if Status < 0 then
         Report_Cli_Error ("--use-version", "failed to invoke version '" & Version & "'");
         return 1;
      end if;
      return Status;
   end Invoke_Installed_Version;

   function Latest_Path (Root : String) return String is
   begin
      return Join_Path (Root, "latest");
   end Latest_Path;

   function List_Versions (Command_Arguments : Arguments.String_Vectors.Vector) return Boolean is
      Names : Arguments.String_Vectors.Vector;
      Root  : constant String := Install_Root_Or_Error ("list-versions");
   begin
      if Natural (Vector_Length (Command_Arguments)) > 0 then
         Report_Cli_Error ("list-versions", "list-versions takes no arguments");
         return False;
      end if;
      if Root'Length = 0 then
         return False;
      end if;

      Collect_Installed_Versions (Root, Names);
      Sort_Names (Names);
      for Index in 1 .. Natural (Vector_Length (Names)) loop
         Put_Line (Argument_At (Names, Index));
      end loop;
      return True;
   end List_Versions;

   function Relaunch_Installed_Version (Parsed : Arguments.Parsed_Arguments) return Integer is
      Tokens : Arguments.String_Vectors.Vector;
   begin
      Append_Parsed_Tokens (Parsed, Tokens);
      return Invoke_Installed_Version (Unbounded_Text (Parsed.Use_Version), Tokens);
   end Relaunch_Installed_Version;

   procedure Sort_Names (Names : in out Arguments.String_Vectors.Vector) is
   begin
      if Natural (Vector_Length (Names)) < 2 then
         return;
      end if;
      for Index in 2 .. Natural (Vector_Length (Names)) loop
         declare
            Current : constant String := Argument_At (Names, Index);
            Slot    : Natural := Index;
         begin
            while Slot > 1 and then Argument_At (Names, Slot - 1) > Current loop
               Replace_Argument (Names, Slot, Argument_At (Names, Slot - 1));
               Slot := Slot - 1;
            end loop;
            Replace_Argument (Names, Slot, Current);
         end;
      end loop;
   end Sort_Names;

   function Switch_Version (Command_Arguments : Arguments.String_Vectors.Vector) return Boolean is
      Root    : constant String := Install_Root_Or_Error ("switch-version");
      Version : Ada.Strings.Unbounded.Unbounded_String;
      Latest  : Ada.Strings.Unbounded.Unbounded_String;
      Linker  : GNAT.OS_Lib.String_Access;
      Args    : GNAT.OS_Lib.Argument_List_Access;
      Status  : Integer;
   begin
      if Natural (Vector_Length (Command_Arguments)) /= 1 then
         Report_Cli_Error ("switch-version", "usage: lovelace switch-version <version>");
         return False;
      end if;
      if Root'Length = 0 then
         return False;
      end if;

      Version := Ada.Strings.Unbounded.To_Unbounded_String (Argument_At (Command_Arguments, 1));
      if not Version_Is_Available (Unbounded_Text (Version)) then
         Report_Cli_Error ("switch-version", "version '" & Unbounded_Text (Version) & "' is not available");
         return False;
      end if;

      Latest := Ada.Strings.Unbounded.To_Unbounded_String (Latest_Path (Root));
      if Path_Exists (Unbounded_Text (Latest)) and then not Is_Link (Unbounded_Text (Latest)) then
         Report_Cli_Error ("switch-version", "latest exists and is not a symbolic link");
         return False;
      end if;

      Linker := Locate_Executable ("ln");
      if Linker = null then
         Report_Cli_Error ("switch-version", "cannot create the latest version link");
         return False;
      end if;

      Args :=
        new GNAT.OS_Lib.Argument_List'
          (1 => new String'("-sfn"),
           2 => new String'(Unbounded_Text (Version)),
           3 => new String'(Unbounded_Text (Latest)));
      Status := Spawn_Program (Linker.all, Args.all);
      Free_Arguments (Args);
      Free_String (Linker);
      if Status /= 0 then
         Report_Cli_Error ("switch-version", "cannot create the latest version link");
         return False;
      end if;
      return True;
   end Switch_Version;

   function Version_Directory (Root : String; Version : String) return String is
   begin
      return Join_Path (Root, Version);
   end Version_Directory;

   function Version_Is_Available (Version : String) return Boolean is
      Program : constant String := Executable_Path (Version);
   begin
      return Existing_Executable (Program);
   end Version_Is_Available;

   function Version_Name_Is_Safe (Version : String) return Boolean is
   begin
      if Version'Length = 0 or else Version = "." or else Version = ".." or else Version = "latest" then
         return False;
      end if;
      for Index in Version'Range loop
         if Version (Index) = '/' or else Version (Index) = '\' then
            return False;
         end if;
      end loop;
      return True;
   end Version_Name_Is_Safe;

end Lovelace.Main.Versions;
