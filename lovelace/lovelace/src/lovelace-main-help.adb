with Ada.Text_IO;

package body Lovelace.Main.Help is

   procedure Put_Compile (File : Ada.Text_IO.File_Type);
   procedure Put_General (File : Ada.Text_IO.File_Type);
   procedure Put_Line (File : Ada.Text_IO.File_Type; Text : String);

   function Run_To_File
     (Command_Arguments : Arguments.String_Vectors.Vector; File : Ada.Text_IO.File_Type) return Boolean;
   --  Write help for Command_Arguments to File.

   procedure Put_Compile (File : Ada.Text_IO.File_Type) is
   begin
      Put_Line (File, "Usage: lovelace compile <file.love> [options...]");
      Put_Line (File, "");
      Put_Line (File, "Compile a Lovelace source file through tokenize, parse, LIR, and");
      Put_Line (File, "WASM/WAT/WIT backends. The program or module identifier must match");
      Put_Line (File, "the .love basename (excluding the extension; dots are allowed in");
      Put_Line (File, "module names, e.g. Foo.Bar.love).");
      Put_Line (File, "");
      Put_Line (File, "Options:");
      Put_Line (File, "  --force                  Recompile from source; ignore incremental skips");
      Put_Line (File, "  --flavor <name>          wasi (default), native, or web");
      Put_Line (File, "  --generate-tlir          Also write obj/<Unit>.tlir (textual LIR)");
      Put_Line (File, "  -I/--include-path <dir>  Extra module search root (repeatable)");
      Put_Line (File, "  --memory-strategy <name> arena (default) or arena-large");
      Put_Line (File, "  --module-version <ver>   Fallback module version (@version and .loveversion win)");
      Put_Line (File, "  --no-array-bound-checks  Omit INDEX >= length traps on array access");
      Put_Line (File, "  --no-warnings <ids>      Suppress warning codes (comma-separated LV ids)");
      Put_Line (File, "  --no-wit                 Do not write a companion .wit file");
      Put_Line (File, "  --output-format <fmt>    wasm (default), wat, wasm,wat, or wat,wasm");
      Put_Line (File, "  --output-folder <path>   Replace the default .output directory");
      Put_Line (File, "  --warning-as-errors      Promote warnings to errors (fail the compile)");
      Put_Line (File, "");
      Put_Line (File, "Usings resolve under: root-file dir, cwd, each -I, then one Augusta slot");
      Put_Line (File, "(AUGUSTA_HOME, else LOVELACE_HOME/<version>/lib/augusta,");
      Put_Line (File, " else ~/.lovelace/<version>/lib/augusta; version has no git hash).");
      Put_Line (File, "");
      Put_Line (File, "Output layout under the output folder:");
      Put_Line (File, "  obj/<Unit>.lir");
      Put_Line (File, "  obj/<Unit>.tlir           # only with --generate-tlir");
      Put_Line (File, "  bin/<Unit>.wasm and/or .wat, plus .wit unless --no-wit");
      Put_Line (File, "");
      Put_Line (File, "Incremental compiles skip IR/backend when outputs are newer than all");
      Put_Line (File, "loaded .love inputs. Pass --force to recompile every stage.");
      Put_Line (File, ".tlir is never consulted for mtime skips (even with --generate-tlir).");
      Put_Line (File, "");
      Put_Line (File, "Examples:");
      Put_Line (File, "  lovelace compile foo.love");
      Put_Line (File, "  lovelace compile foo.love --force");
      Put_Line (File, "  lovelace compile foo.love --generate-tlir");
      Put_Line (File, "  lovelace compile foo.love -I libs --include-path more");
      Put_Line (File, "  lovelace compile foo.love --memory-strategy arena-large");
      Put_Line (File, "  lovelace compile foo.love --module-version 1.2.3");
      Put_Line (File, "  lovelace compile foo.love --no-array-bound-checks");
      Put_Line (File, "  lovelace compile foo.love --no-wit");
      Put_Line (File, "  lovelace compile foo.love --no-warnings LV00028,LV00029");
      Put_Line (File, "  lovelace compile foo.love --warning-as-errors");
      Put_Line (File, "  lovelace compile foo.love --output-format wat --no-wit");
      Put_Line (File, "  lovelace compile foo.love --no-wit --output-format wasm --output-folder bar");
   end Put_Compile;

   procedure Put_General (File : Ada.Text_IO.File_Type) is
   begin
      Put_Line (File, "Usage: lovelace [global-options...] <command> [command-parameters...]");
      Put_Line (File, "");
      Put_Line (File, "Global options (must appear before the command):");
      Put_Line (File, "  --no-logo              Do not print the startup logo");
      Put_Line (File, "  --no-colour            Disable ANSI colours in output");
      Put_Line (File, "  --use-version <ver>    Run the installed Lovelace version <ver>");
      Put_Line (File, "");
      Put_Line (File, "Commands:");
      Put_Line (File, "  compile         Compile a .love source file");
      Put_Line (File, "  help            Show this help, or help for a command");
      Put_Line (File, "  list-versions   List installed Lovelace versions");
      Put_Line (File, "  switch-version  Point latest at an installed version");
      Put_Line (File, "  version         Print the Lovelace version string");
      Put_Line (File, "");
      Put_Line (File, "Run 'lovelace help <command>' for command details.");
   end Put_General;

   procedure Put_Line (File : Ada.Text_IO.File_Type; Text : String) is
   begin
      Ada.Text_IO.Put_Line (File, Text);
   end Put_Line;

   function Run
     (Command_Arguments : Arguments.String_Vectors.Vector; To_Standard_Error : Boolean := False) return Boolean is
   begin
      if To_Standard_Error then
         --  Current_Error so tests can redirect without printing to the console.
         return Run_To_File (Command_Arguments, Ada.Text_IO.Current_Error);
      else
         --  Current_Output so tests can redirect without printing to the console.
         return Run_To_File (Command_Arguments, Ada.Text_IO.Current_Output);
      end if;
   end Run;

   function Run_To_File
     (Command_Arguments : Arguments.String_Vectors.Vector; File : Ada.Text_IO.File_Type) return Boolean is
   begin
      if Natural (Command_Arguments.Length) = 0 then
         Put_General (File);
         return True;
      end if;

      if Natural (Command_Arguments.Length) = 1 then
         declare
            Topic : constant String := Command_Arguments.Element (1);
         begin
            if Topic = "compile" then
               Put_Compile (File);
               return True;
            elsif Topic = "help" then
               Put_Line (File, "Usage: lovelace help [command]");
               Put_Line (File, "Show general help, or details for compile, help, list-versions,");
               Put_Line (File, "switch-version, or version.");
               return True;
            elsif Topic = "list-versions" then
               Put_Line (File, "Usage: lovelace list-versions");
               Put_Line (File, "List installed versions under LOVELACE_HOME, or ~/.lovelace");
               Put_Line (File, "when LOVELACE_HOME is unset.");
               return True;
            elsif Topic = "switch-version" then
               Put_Line (File, "Usage: lovelace switch-version <version>");
               Put_Line (File, "Point LOVELACE_HOME/latest, or ~/.lovelace/latest, at <version>.");
               return True;
            elsif Topic = "version" then
               Put_Line (File, "Usage: lovelace version");
               Put_Line (File, "Print the product version as 0.0.1-alpha.1 @ <githash>.");
               return True;
            else
               Put_Line (File, "Unknown help topic '" & Topic & "'.");
               return False;
            end if;
         end;
      end if;

      Put_Line (File, "Usage: lovelace help [command]");
      return False;
   end Run_To_File;

end Lovelace.Main.Help;
