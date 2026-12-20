with Lovelace.Main.Arguments;

--  Installed Lovelace version listing, switching, and --use-version relaunch.

package Lovelace.Main.Versions is

   --  Spawn the installed executable for Version with Tokens.
   --  @param Version Product version directory name.
   --  @param Tokens Arguments passed to the installed executable.
   --  @return Child exit status, or 1 when the version cannot be invoked.
   function Invoke_Installed_Version (Version : String; Tokens : Arguments.String_Vectors.Vector) return Integer;

   --  Print installed version directory names under the install root.
   --  @param Command_Arguments Must be empty.
   --  @return True on success.
   function List_Versions (Command_Arguments : Arguments.String_Vectors.Vector) return Boolean;

   --  Spawn the installed executable named by Parsed.Use_Version with the
   --  remaining parsed globals, command, and command arguments.
   --  @param Parsed Successful parse that requested --use-version.
   --  @return Child exit status, or 1 when the version cannot be invoked.
   function Relaunch_Installed_Version (Parsed : Arguments.Parsed_Arguments) return Integer;

   --  Point install-root/latest at Version.
   --  @param Command_Arguments Exactly one version name.
   --  @return True on success.
   function Switch_Version (Command_Arguments : Arguments.String_Vectors.Vector) return Boolean;

   --  True when Version names an installed tree that contains the lovelace executable.
   --  @param Version Product version directory name (no git hash).
   --  @return True when that version can be invoked.
   function Version_Is_Available (Version : String) return Boolean;

end Lovelace.Main.Versions;
