with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Indefinite_Hashed_Sets;
with Ada.Directories;
with Ada.Streams;
with Ada.Strings.Hash;
with GNAT.OS_Lib;

with Lovelace.Compiler.Parser;
with Lovelace.Compiler.Reporting;
with Lovelace.Compiler.Tokenizer;

package body Lovelace.Compiler.Unit_Graph is

   use type GNAT.OS_Lib.File_Descriptor;
   use type Ast.Statement_Kind;
   use type Ast.Unit_Kind;

   package Name_Sets is new
     Ada.Containers.Indefinite_Hashed_Sets
       (Element_Type        => String,
        Hash                => Ada.Strings.Hash,
        Equivalent_Elements => "=");

   package Name_To_Index is new
     Ada.Containers.Indefinite_Hashed_Maps
       (Key_Type        => String,
        Element_Type    => Positive,
        Hash            => Ada.Strings.Hash,
        Equivalent_Keys => "=");

   function Absolute_Path (Path : String) return String;
   --  Full_Name when resolvable; otherwise Path unchanged.

   function Ambiguous_Failure
     (Module_Name   : String;
      Import_Span   : Source.Source_Span;
      Importer_Path : String;
      Importer_Text : String;
      Resolved      : Module_Path.Resolve_Result) return Load_Result;
   --  Ambiguous_Module_Path failure listing every match.

   function Check_Parsed_Unit
     (Module_Name   : String;
      Import_Span   : Source.Source_Span;
      Importer_Path : String;
      Importer_Text : String;
      Dep_Path      : String;
      Source_String : String;
      The_Module    : Ast.Module) return Load_Result;
   --  Ok => True when The_Module is a module named Module_Name.

   function Failure
     (Code          : Unit_Graph_Error_Code;
      Span          : Source.Source_Span;
      Detail        : String;
      Filename      : String;
      Source_Text   : String;
      Frontend_Code : Error_Codes.Error_Code := Error_Codes.Internal_Error)
      return Load_Result;

   procedure Append_Usings_From_Block
     (The_Block : Ast.Block; Into : in out Ast.Using_Sequence);
   --  Append The_Block's usings and recurse into nested blocks / if arms.

   procedure Append_Usings_From_Statement
     (The_Statement : Ast.Statement; Into : in out Ast.Using_Sequence);
   --  Recurse into Nested_Block and If_Statement arms for usings.

   function Collect_Module_Usings
     (The_Module : Ast.Module) return Ast.Using_Sequence;
   --  Unit-level usings plus every nested block using in subroutine bodies.

   function Load_Dependency
     (Module_Name    : String;
      Import_Span    : Source.Source_Span;
      Importer_Path  : String;
      Importer_Text  : String;
      Search_Roots   : Module_Path.Path_Sequence;
      Active_Flavor  : Flavor.Flavor;
      Cli_Version    : Versioning.Version_Option;
      Visiting       : in out Name_Sets.Set;
      Loaded_By_Name : in out Name_To_Index.Map;
      Units          : in out Compilation_Set) return Load_Result;

   function Load_Nested_Usings
     (The_Module     : Ast.Module;
      Dep_Path       : String;
      Source_String  : String;
      Search_Roots   : Module_Path.Path_Sequence;
      Active_Flavor  : Flavor.Flavor;
      Cli_Version    : Versioning.Version_Option;
      Visiting       : in out Name_Sets.Set;
      Loaded_By_Name : in out Name_To_Index.Map;
      Units          : in out Compilation_Set) return Load_Result;
   --  Load every using declared by The_Module (found at Dep_Path).

   function Load_Resolved_Module
     (Module_Name    : String;
      Import_Span    : Source.Source_Span;
      Importer_Path  : String;
      Importer_Text  : String;
      Search_Roots   : Module_Path.Path_Sequence;
      Active_Flavor  : Flavor.Flavor;
      Cli_Version    : Versioning.Version_Option;
      Visiting       : in out Name_Sets.Set;
      Loaded_By_Name : in out Name_To_Index.Map;
      Units          : in out Compilation_Set) return Load_Result;
   --  Resolve Module_Name on Search_Roots and load it when unique.

   function Load_Unique_Module
     (Module_Name    : String;
      Import_Span    : Source.Source_Span;
      Importer_Path  : String;
      Importer_Text  : String;
      Dep_Path       : String;
      Search_Roots   : Module_Path.Path_Sequence;
      Active_Flavor  : Flavor.Flavor;
      Cli_Version    : Versioning.Version_Option;
      Visiting       : in out Name_Sets.Set;
      Loaded_By_Name : in out Name_To_Index.Map;
      Units          : in out Compilation_Set) return Load_Result;
   --  Read, tokenize, parse and register the module file at Dep_Path.

   function Parser_Failure
     (Parse_Result  : Parser.Parse_Result;
      Dep_Path      : String;
      Source_String : String) return Load_Result;
   --  Frontend failure for the first parse error.

   function Read_Entire_File
     (Path : String; Contents : out Ada.Strings.Unbounded.Unbounded_String)
      return Boolean;

   function Register_Unit
     (Module_Name    : String;
      Import_Span    : Source.Source_Span;
      Importer_Path  : String;
      Importer_Text  : String;
      Dep_Path       : String;
      Dep_Text       : Ada.Strings.Unbounded.Unbounded_String;
      The_Module     : Ast.Module;
      Search_Roots   : Module_Path.Path_Sequence;
      Active_Flavor  : Flavor.Flavor;
      Cli_Version    : Versioning.Version_Option;
      Visiting       : in out Name_Sets.Set;
      Loaded_By_Name : in out Name_To_Index.Map;
      Units          : in out Compilation_Set) return Load_Result;
   --  Validate, version, load nested usings of, and append a parsed unit.

   function Tokenizer_Failure
     (Token_Result  : Tokenizer.Tokenize_Result;
      Dep_Path      : String;
      Source_String : String) return Load_Result;
   --  Frontend failure for the first tokenizer error.

   procedure Resolve_Unit_Version
     (The_Module   : Ast.Module;
      Source_Path  : String;
      Search_Roots : Module_Path.Path_Sequence;
      Cli_Version  : Versioning.Version_Option;
      Version      : out Ada.Strings.Unbounded.Unbounded_String;
      Ok           : out Boolean;
      Detail       : out Ada.Strings.Unbounded.Unbounded_String);
   --  Resolve The_Module's version from @version, .loveversion, then Cli_Version.

   function Version_Failure
     (The_Module  : Ast.Module;
      Detail      : String;
      Source_Path : String;
      Source_Text : String) return Load_Result;
   --  Failure for a Resolve_Unit_Version error (Source_File_Io or Invalid_Module_Version).

   function Absolute_Path (Path : String) return String is
   begin
      return Ada.Directories.Full_Name (Path);
   exception
      when Ada.Directories.Use_Error | Ada.Directories.Name_Error =>
         return Path;
   end Absolute_Path;

   function Ambiguous_Failure
     (Module_Name   : String;
      Import_Span   : Source.Source_Span;
      Importer_Path : String;
      Importer_Text : String;
      Resolved      : Module_Path.Resolve_Result) return Load_Result
   is
      Detail : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.To_Unbounded_String
          ("ambiguous module path for '" & Module_Name & "':");
   begin
      for Index in 1 .. Natural (Resolved.Matches.Length) loop
         Ada.Strings.Unbounded.Append (Detail, " ");
         Ada.Strings.Unbounded.Append
           (Detail, Resolved.Matches.Element (Index));
      end loop;
      return
        Failure
          (Ambiguous_Module_Path,
           Import_Span,
           Ada.Strings.Unbounded.To_String (Detail),
           Importer_Path,
           Importer_Text);
   end Ambiguous_Failure;

   procedure Append_Usings_From_Block
     (The_Block : Ast.Block; Into : in out Ast.Using_Sequence)
   is
      Block_Usings : constant Ast.Using_Sequence := Ast.Usings (The_Block);
      Statements   : constant Ast.Statement_Sequence :=
        Ast.Statements (The_Block);
   begin
      for Index in 1 .. Ast.Length (Block_Usings) loop
         Ast.Append (Into, Ast.Element (Block_Usings, Index));
      end loop;

      for Index in 1 .. Ast.Length (Statements) loop
         Append_Usings_From_Statement (Ast.Element (Statements, Index), Into);
      end loop;
   end Append_Usings_From_Block;

   procedure Append_Usings_From_Statement
     (The_Statement : Ast.Statement; Into : in out Ast.Using_Sequence)
   is
      Elsifs : Ast.Elsif_Sequence;
   begin
      case Ast.Kind (The_Statement) is
         when Ast.Nested_Block                                  =>
            Append_Usings_From_Block (Ast.Block_Of (The_Statement), Into);

         when Ast.If_Statement                                  =>
            Append_Usings_From_Statement (Ast.Then_Body (The_Statement), Into);
            Elsifs := Ast.Elsifs (The_Statement);
            for Index in 1 .. Ast.Length (Elsifs) loop
               Append_Usings_From_Statement
                 (Ast.Elsif_Body (Elsifs, Index), Into);
            end loop;
            if Ast.Has_Else (The_Statement) then
               Append_Usings_From_Statement
                 (Ast.Else_Body (The_Statement), Into);
            end if;

         when Ast.Loop_Statement                                =>
            Append_Usings_From_Statement (Ast.Loop_Body (The_Statement), Into);

         when Ast.Call | Ast.Assignment | Ast.Result_Assignment =>
            null;
      end case;
   end Append_Usings_From_Statement;

   function Check_Parsed_Unit
     (Module_Name   : String;
      Import_Span   : Source.Source_Span;
      Importer_Path : String;
      Importer_Text : String;
      Dep_Path      : String;
      Source_String : String;
      The_Module    : Ast.Module) return Load_Result is
   begin
      if Ast.Kind (The_Module) /= Ast.Module_Unit then
         return
           Failure
             (Not_A_Module,
              Import_Span,
              "imported unit '"
              & Module_Name
              & "' must be a module, not a program",
              Importer_Path,
              Importer_Text);
      end if;

      if Ast.Name (The_Module) /= Module_Name then
         return
           Failure
             (Unit_Name_Mismatch,
              Ast.Name_Span (The_Module),
              "module identifier '"
              & Ast.Name (The_Module)
              & "' does not match imported name '"
              & Module_Name
              & "'",
              Dep_Path,
              Source_String);
      end if;

      return (Ok => True, Units => Loaded_Unit_Vectors.Empty_Vector);
   end Check_Parsed_Unit;

   function Collect_Module_Usings
     (The_Module : Ast.Module) return Ast.Using_Sequence
   is
      Result : Ast.Using_Sequence := Ast.Empty_Using_Sequence;
   begin
      for Index in 1 .. Ast.Using_Count (The_Module) loop
         Ast.Append (Result, Ast.Get_Using (The_Module, Index));
      end loop;

      for Sub_Index in 1 .. Ast.Subroutine_Count (The_Module) loop
         Append_Usings_From_Statement
           (Ast.Get_Body_Statement
              (Ast.Get_Subroutine (The_Module, Sub_Index)),
            Result);
      end loop;

      return Result;
   end Collect_Module_Usings;

   function Failure
     (Code          : Unit_Graph_Error_Code;
      Span          : Source.Source_Span;
      Detail        : String;
      Filename      : String;
      Source_Text   : String;
      Frontend_Code : Error_Codes.Error_Code := Error_Codes.Internal_Error)
      return Load_Result is
   begin
      return
        (Ok    => False,
         Error =>
           (Code          => Code,
            Span          => Span,
            Detail        =>
              Ada.Strings.Unbounded.To_Unbounded_String (Detail),
            Filename      =>
              Ada.Strings.Unbounded.To_Unbounded_String (Filename),
            Source_Text   =>
              Ada.Strings.Unbounded.To_Unbounded_String (Source_Text),
            Frontend_Code => Frontend_Code));
   end Failure;

   function Load
     (Root_Module      : Ast.Module;
      Root_Source_Path : String;
      Root_Source_Text : String;
      Search_Roots     : Module_Path.Path_Sequence;
      Active_Flavor    : Flavor.Flavor;
      Cli_Version      : Versioning.Version_Option) return Load_Result
   is
      Units          : Compilation_Set;
      Visiting       : Name_Sets.Set;
      Loaded_By_Name : Name_To_Index.Map;
      Absolute_Root  : constant String := Absolute_Path (Root_Source_Path);
      All_Usings     : constant Ast.Using_Sequence :=
        Collect_Module_Usings (Root_Module);
      Root_Version   : Ada.Strings.Unbounded.Unbounded_String;
      Version_Ok     : Boolean;
      Version_Detail : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Resolve_Unit_Version
        (The_Module   => Root_Module,
         Source_Path  => Absolute_Root,
         Search_Roots => Search_Roots,
         Cli_Version  => Cli_Version,
         Version      => Root_Version,
         Ok           => Version_Ok,
         Detail       => Version_Detail);
      if not Version_Ok then
         return
           Version_Failure
             (Root_Module,
              Ada.Strings.Unbounded.To_String (Version_Detail),
              Absolute_Root,
              Root_Source_Text);
      end if;

      Units.Append
        (Loaded_Unit'
           (The_Module  => Root_Module,
            Source_Path =>
              Ada.Strings.Unbounded.To_Unbounded_String (Absolute_Root),
            Source_Text =>
              Ada.Strings.Unbounded.To_Unbounded_String (Root_Source_Text),
            Version     => Root_Version));
      Loaded_By_Name.Insert (Ast.Name (Root_Module), 1);

      for Index in 1 .. Ast.Length (All_Usings) loop
         declare
            The_Import : constant Ast.Using_Declaration :=
              Ast.Element (All_Usings, Index);
            Nested     : constant Load_Result :=
              Load_Dependency
                (Module_Name    =>
                   Ada.Strings.Unbounded.To_String (The_Import.Module_Name),
                 Import_Span    => The_Import.Name_Span,
                 Importer_Path  => Absolute_Root,
                 Importer_Text  => Root_Source_Text,
                 Search_Roots   => Search_Roots,
                 Active_Flavor  => Active_Flavor,
                 Cli_Version    => Cli_Version,
                 Visiting       => Visiting,
                 Loaded_By_Name => Loaded_By_Name,
                 Units          => Units);
         begin
            if not Nested.Ok then
               return Nested;
            end if;
         end;
      end loop;

      return (Ok => True, Units => Units);
   end Load;

   function Load_Dependency
     (Module_Name    : String;
      Import_Span    : Source.Source_Span;
      Importer_Path  : String;
      Importer_Text  : String;
      Search_Roots   : Module_Path.Path_Sequence;
      Active_Flavor  : Flavor.Flavor;
      Cli_Version    : Versioning.Version_Option;
      Visiting       : in out Name_Sets.Set;
      Loaded_By_Name : in out Name_To_Index.Map;
      Units          : in out Compilation_Set) return Load_Result is
   begin
      if Loaded_By_Name.Contains (Module_Name) then
         return (Ok => True, Units => Loaded_Unit_Vectors.Empty_Vector);
      end if;

      if Visiting.Contains (Module_Name) then
         return
           Failure
             (Circular_Import,
              Import_Span,
              "circular import involving '" & Module_Name & "'",
              Importer_Path,
              Importer_Text);
      end if;

      Visiting.Include (Module_Name);

      declare
         Result : constant Load_Result :=
           Load_Resolved_Module
             (Module_Name    => Module_Name,
              Import_Span    => Import_Span,
              Importer_Path  => Importer_Path,
              Importer_Text  => Importer_Text,
              Search_Roots   => Search_Roots,
              Active_Flavor  => Active_Flavor,
              Cli_Version    => Cli_Version,
              Visiting       => Visiting,
              Loaded_By_Name => Loaded_By_Name,
              Units          => Units);
      begin
         Visiting.Exclude (Module_Name);
         return Result;
      end;
   end Load_Dependency;

   function Load_Nested_Usings
     (The_Module     : Ast.Module;
      Dep_Path       : String;
      Source_String  : String;
      Search_Roots   : Module_Path.Path_Sequence;
      Active_Flavor  : Flavor.Flavor;
      Cli_Version    : Versioning.Version_Option;
      Visiting       : in out Name_Sets.Set;
      Loaded_By_Name : in out Name_To_Index.Map;
      Units          : in out Compilation_Set) return Load_Result
   is
      Dep_Usings : constant Ast.Using_Sequence :=
        Collect_Module_Usings (The_Module);
   begin
      for Index in 1 .. Ast.Length (Dep_Usings) loop
         declare
            The_Import : constant Ast.Using_Declaration :=
              Ast.Element (Dep_Usings, Index);
            Nested     : constant Load_Result :=
              Load_Dependency
                (Module_Name    =>
                   Ada.Strings.Unbounded.To_String (The_Import.Module_Name),
                 Import_Span    => The_Import.Name_Span,
                 Importer_Path  => Dep_Path,
                 Importer_Text  => Source_String,
                 Search_Roots   => Search_Roots,
                 Active_Flavor  => Active_Flavor,
                 Cli_Version    => Cli_Version,
                 Visiting       => Visiting,
                 Loaded_By_Name => Loaded_By_Name,
                 Units          => Units);
         begin
            if not Nested.Ok then
               return Nested;
            end if;
         end;
      end loop;

      return (Ok => True, Units => Loaded_Unit_Vectors.Empty_Vector);
   end Load_Nested_Usings;

   function Load_Resolved_Module
     (Module_Name    : String;
      Import_Span    : Source.Source_Span;
      Importer_Path  : String;
      Importer_Text  : String;
      Search_Roots   : Module_Path.Path_Sequence;
      Active_Flavor  : Flavor.Flavor;
      Cli_Version    : Versioning.Version_Option;
      Visiting       : in out Name_Sets.Set;
      Loaded_By_Name : in out Name_To_Index.Map;
      Units          : in out Compilation_Set) return Load_Result
   is
      Resolved : constant Module_Path.Resolve_Result :=
        Module_Path.Resolve_Module_File (Module_Name, Search_Roots);
   begin
      case Resolved.Status is
         when Module_Path.Not_Found =>
            return
              Failure
                (Unknown_Module,
                 Import_Span,
                 "unknown module '" & Module_Name & "'",
                 Importer_Path,
                 Importer_Text);

         when Module_Path.Ambiguous =>
            return
              Ambiguous_Failure
                (Module_Name,
                 Import_Span,
                 Importer_Path,
                 Importer_Text,
                 Resolved);

         when Module_Path.Unique    =>
            return
              Load_Unique_Module
                (Module_Name    => Module_Name,
                 Import_Span    => Import_Span,
                 Importer_Path  => Importer_Path,
                 Importer_Text  => Importer_Text,
                 Dep_Path       =>
                   Ada.Strings.Unbounded.To_String (Resolved.Path),
                 Search_Roots   => Search_Roots,
                 Active_Flavor  => Active_Flavor,
                 Cli_Version    => Cli_Version,
                 Visiting       => Visiting,
                 Loaded_By_Name => Loaded_By_Name,
                 Units          => Units);
      end case;
   end Load_Resolved_Module;

   function Load_Unique_Module
     (Module_Name    : String;
      Import_Span    : Source.Source_Span;
      Importer_Path  : String;
      Importer_Text  : String;
      Dep_Path       : String;
      Search_Roots   : Module_Path.Path_Sequence;
      Active_Flavor  : Flavor.Flavor;
      Cli_Version    : Versioning.Version_Option;
      Visiting       : in out Name_Sets.Set;
      Loaded_By_Name : in out Name_To_Index.Map;
      Units          : in out Compilation_Set) return Load_Result
   is
      Dep_Text : Ada.Strings.Unbounded.Unbounded_String;
   begin
      if not Read_Entire_File (Dep_Path, Dep_Text) then
         return
           Failure
             (Source_File_Io,
              Import_Span,
              "cannot read module '" & Module_Name & "' from " & Dep_Path,
              Importer_Path,
              Importer_Text);
      end if;

      declare
         Source_String : constant String :=
           Ada.Strings.Unbounded.To_String (Dep_Text);
         Token_Result  : constant Tokenizer.Tokenize_Result :=
           Tokenizer.Tokenize (Source_String, Dep_Path);
      begin
         if not Token_Result.Ok then
            return Tokenizer_Failure (Token_Result, Dep_Path, Source_String);
         end if;

         declare
            Parse_Result : constant Parser.Parse_Result :=
              Parser.Parse (Source_String, Token_Result.Tokens, Active_Flavor);
         begin
            if not Parse_Result.Ok then
               return Parser_Failure (Parse_Result, Dep_Path, Source_String);
            end if;

            return
              Register_Unit
                (Module_Name    => Module_Name,
                 Import_Span    => Import_Span,
                 Importer_Path  => Importer_Path,
                 Importer_Text  => Importer_Text,
                 Dep_Path       => Dep_Path,
                 Dep_Text       => Dep_Text,
                 The_Module     => Parse_Result.The_Module,
                 Search_Roots   => Search_Roots,
                 Active_Flavor  => Active_Flavor,
                 Cli_Version    => Cli_Version,
                 Visiting       => Visiting,
                 Loaded_By_Name => Loaded_By_Name,
                 Units          => Units);
         end;
      end;
   end Load_Unique_Module;

   function Parser_Failure
     (Parse_Result  : Parser.Parse_Result;
      Dep_Path      : String;
      Source_String : String) return Load_Result
   is
      First_Error : constant Parser.Parser_Error :=
        Parser.Element (Parse_Result.Errors, 1);
   begin
      return
        Failure
          (Frontend_Error,
           First_Error.Span,
           Ada.Strings.Unbounded.To_String (First_Error.Detail),
           Dep_Path,
           Source_String,
           Reporting.To_Error_Code (First_Error.Code));
   end Parser_Failure;

   function Read_Entire_File
     (Path : String; Contents : out Ada.Strings.Unbounded.Unbounded_String)
      return Boolean
   is
      Descriptor : constant GNAT.OS_Lib.File_Descriptor :=
        GNAT.OS_Lib.Open_Read (Path, GNAT.OS_Lib.Binary);
   begin
      Contents := Ada.Strings.Unbounded.Null_Unbounded_String;
      if Descriptor = GNAT.OS_Lib.Invalid_FD then
         return False;
      end if;

      declare
         File_Size : constant Long_Integer :=
           GNAT.OS_Lib.File_Length (Descriptor);
      begin
         if File_Size < 0 then
            GNAT.OS_Lib.Close (Descriptor);
            return False;
         end if;

         declare
            Remaining_Bytes : Long_Integer := File_Size;
            Chunk           : Ada.Streams.Stream_Element_Array (1 .. 4096);
            Bytes_Read      : Integer;
         begin
            while Remaining_Bytes > 0 loop
               Bytes_Read :=
                 GNAT.OS_Lib.Read
                   (Descriptor,
                    Chunk'Address,
                    Integer
                      (Long_Integer'Min
                         (Remaining_Bytes, Long_Integer (Chunk'Length))));
               if Bytes_Read <= 0 then
                  GNAT.OS_Lib.Close (Descriptor);
                  return False;
               end if;
               for Offset in 1 .. Bytes_Read loop
                  Ada.Strings.Unbounded.Append
                    (Contents,
                     Character'Val
                       (Natural
                          (Chunk
                             (Ada.Streams.Stream_Element_Offset (Offset)))));
               end loop;
               Remaining_Bytes := Remaining_Bytes - Long_Integer (Bytes_Read);
            end loop;
         end;
      end;

      GNAT.OS_Lib.Close (Descriptor);
      return True;
   end Read_Entire_File;

   function Register_Unit
     (Module_Name    : String;
      Import_Span    : Source.Source_Span;
      Importer_Path  : String;
      Importer_Text  : String;
      Dep_Path       : String;
      Dep_Text       : Ada.Strings.Unbounded.Unbounded_String;
      The_Module     : Ast.Module;
      Search_Roots   : Module_Path.Path_Sequence;
      Active_Flavor  : Flavor.Flavor;
      Cli_Version    : Versioning.Version_Option;
      Visiting       : in out Name_Sets.Set;
      Loaded_By_Name : in out Name_To_Index.Map;
      Units          : in out Compilation_Set) return Load_Result
   is
      Source_String  : constant String :=
        Ada.Strings.Unbounded.To_String (Dep_Text);
      Checked        : constant Load_Result :=
        Check_Parsed_Unit
          (Module_Name,
           Import_Span,
           Importer_Path,
           Importer_Text,
           Dep_Path,
           Source_String,
           The_Module);
      Dep_Version    : Ada.Strings.Unbounded.Unbounded_String;
      Version_Ok     : Boolean;
      Version_Detail : Ada.Strings.Unbounded.Unbounded_String;
   begin
      if not Checked.Ok then
         return Checked;
      end if;

      Resolve_Unit_Version
        (The_Module   => The_Module,
         Source_Path  => Dep_Path,
         Search_Roots => Search_Roots,
         Cli_Version  => Cli_Version,
         Version      => Dep_Version,
         Ok           => Version_Ok,
         Detail       => Version_Detail);
      if not Version_Ok then
         return
           Version_Failure
             (The_Module,
              Ada.Strings.Unbounded.To_String (Version_Detail),
              Dep_Path,
              Source_String);
      end if;

      declare
         Nested : constant Load_Result :=
           Load_Nested_Usings
             (The_Module,
              Dep_Path,
              Source_String,
              Search_Roots,
              Active_Flavor,
              Cli_Version,
              Visiting,
              Loaded_By_Name,
              Units);
      begin
         if not Nested.Ok then
            return Nested;
         end if;
      end;

      Units.Append
        (Loaded_Unit'
           (The_Module  => The_Module,
            Source_Path =>
              Ada.Strings.Unbounded.To_Unbounded_String (Dep_Path),
            Source_Text => Dep_Text,
            Version     => Dep_Version));
      Loaded_By_Name.Insert (Module_Name, Positive (Units.Length));
      return (Ok => True, Units => Loaded_Unit_Vectors.Empty_Vector);
   end Register_Unit;

   procedure Resolve_Unit_Version
     (The_Module   : Ast.Module;
      Source_Path  : String;
      Search_Roots : Module_Path.Path_Sequence;
      Cli_Version  : Versioning.Version_Option;
      Version      : out Ada.Strings.Unbounded.Unbounded_String;
      Ok           : out Boolean;
      Detail       : out Ada.Strings.Unbounded.Unbounded_String)
   is
      File_Version : constant Versioning.Version_Option :=
        (if Ast.Has_Version_Attribute (The_Module)
         then
           (Present => True,
            Value   =>
              Ada.Strings.Unbounded.To_Unbounded_String
                (Ast.Version_Attribute (The_Module)))
         else (Present => False));
   begin
      Versioning.Resolve_Version
        (File_Version => File_Version,
         Library_Root =>
           Versioning.Library_Root_For (Source_Path, Search_Roots),
         Cli_Version  => Cli_Version,
         Version      => Version,
         Ok           => Ok,
         Detail       => Detail);
   end Resolve_Unit_Version;

   function Surface_Error_Code
     (Error : Unit_Graph_Error) return Error_Codes.Error_Code is
   begin
      case Error.Code is
         when Internal_Error        =>
            return Error_Codes.Internal_Error;

         when Unknown_Module        =>
            return Error_Codes.Unknown_Module;

         when Ambiguous_Module_Path =>
            return Error_Codes.Ambiguous_Module_Path;

         when Circular_Import       =>
            return Error_Codes.Circular_Import;

         when Not_A_Module          =>
            return Error_Codes.Invalid_Module;

         when Unit_Name_Mismatch    =>
            return Error_Codes.Program_Name_Filename_Mismatch;

         when Source_File_Io        =>
            return Error_Codes.Source_File_Io;

         when Frontend_Error        =>
            return Error.Frontend_Code;
      end case;
   end Surface_Error_Code;

   function Tokenizer_Failure
     (Token_Result  : Tokenizer.Tokenize_Result;
      Dep_Path      : String;
      Source_String : String) return Load_Result
   is
      First_Error : constant Tokenizer.Tokenizer_Error :=
        Tokenizer.Element (Token_Result.Errors, 1);
   begin
      return
        Failure
          (Frontend_Error,
           First_Error.Span,
           Ada.Strings.Unbounded.To_String (First_Error.Detail),
           Dep_Path,
           Source_String,
           Reporting.To_Error_Code (First_Error.Code));
   end Tokenizer_Failure;

   function Version_Failure
     (The_Module  : Ast.Module;
      Detail      : String;
      Source_Path : String;
      Source_Text : String) return Load_Result
   is
      Read_Prefix : constant String := "cannot read ";
   begin
      return
        Failure
          (Frontend_Error,
           Ast.Name_Span (The_Module),
           Detail,
           Source_Path,
           Source_Text,
           (if Detail'Length >= Read_Prefix'Length
              and then Detail
                         (Detail'First
                          .. Detail'First + Read_Prefix'Length - 1)
                       = Read_Prefix
            then Error_Codes.Source_File_Io
            else Error_Codes.Invalid_Module_Version));
   end Version_Failure;

end Lovelace.Compiler.Unit_Graph;
