with Ada.Strings;
with Ada.Strings.Fixed;

with Lovelace.Compiler.Semantics.Typecheck;
with Lovelace.Compiler.Types;

package body Lovelace.Compiler.Semantics.Resolve is

   use type Lovelace_Types.Type_Class;

   type Candidate is record
      Unit_Index       : Positive := 1;
      Subroutine_Index : Positive := 1;
      The_Subroutine   : Ast.Subroutine;
   end record;

   package Candidate_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Candidate);

   --  Simple-name renames / wrappers so gnatcov can instrument call coverage.
   function Ast_Parameter_Element
     (Sequence : Ast.Parameter_Sequence; Index : Positive) return Ast.Parameter
   renames Ast.Element;
   function From_Expression
     (Expression : Lovelace.Compiler.Types.Type_Expression)
      return Lovelace_Types.Lovelace_Type
   renames Lovelace_Types.From_Expression;
   function Is_Assignable
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Boolean
   renames Typecheck.Is_Assignable;
   function Lookup_Module
     (The_Stack : Environment.Scope_Stack; Name : String)
      return Environment.Lookup_Result
   renames Environment.Lookup_Module;

   function Unit_At
     (Units : Unit_Graph.Compilation_Set; Index : Positive)
      return Unit_Graph.Loaded_Unit;
   --  Wrapper so call sites are not dotted (gnatcov call coverage).

   function Actual_At
     (Sequence : Actual_Type_Sequence; Index : Positive)
      return Lovelace_Types.Lovelace_Type;
   --  Wrapper so call sites are not dotted (gnatcov call coverage).

   function Actual_Immutable_At
     (Sequence : Actual_Immutable_Sequence; Index : Positive) return Boolean;
   --  True when the actual at Index is an immutable name; missing slots count as mutable.

   procedure Collect_Compatible
     (Candidates         : Candidate_Vectors.Vector;
      Actual_Immutables  : Actual_Immutable_Sequence;
      Compatible         : out Candidate_Vectors.Vector;
      Rejected_Formal    : out Ada.Strings.Unbounded.Unbounded_String);
   --  Keep type-matching candidates whose formals accept Actual_Immutables.

   procedure Collect_Exact
     (Compatible        : Candidate_Vectors.Vector;
      Actual_Immutables : Actual_Immutable_Sequence;
      Exact             : out Candidate_Vectors.Vector);
   --  Keep Compatible candidates that bind every mutable actual to a mutable formal.

   procedure Collect_Exported_Candidates
     (Candidate_Unit  : Ast.Module;
      Unit_Index      : Positive;
      Procedure_Text  : String;
      Actual_Types    : Actual_Type_Sequence;
      Matching        : in out Candidate_Vectors.Vector;
      Same_Name_Count : in out Natural;
      Exported_Count  : in out Natural);
   --  Scan Candidate_Unit for exported subroutines named Procedure_Text.

   procedure Collect_Local_Candidates
     (Caller_Unit    : Ast.Module;
      Unit_Index     : Positive;
      Procedure_Text : String;
      Actual_Types   : Actual_Type_Sequence;
      Matching       : in out Candidate_Vectors.Vector);
   --  Same-unit subroutines named Procedure_Text whose formals accept Actual_Types.

   function Failure
     (Code : Semantics_Error_Code; Detail : String) return Resolve_Result;

   function Formals_Accept_Immutables
     (The_Subroutine     : Ast.Subroutine;
      Actual_Immutables  : Actual_Immutable_Sequence;
      Rejected_Formal    : out Ada.Strings.Unbounded.Unbounded_String)
      return Boolean;
   --  False when an immutable actual is passed to a mutable formal (length always True).

   function Formals_Match
     (The_Subroutine : Ast.Subroutine; Actual_Types : Actual_Type_Sequence)
      return Boolean;

   function Is_Arrays_Length (The_Subroutine : Ast.Subroutine) return Boolean;
   --  True when The_Subroutine is the compiler-matched std.arrays.length family.

   function Is_Exact_Immutable_Match
     (The_Subroutine    : Ast.Subroutine;
      Actual_Immutables : Actual_Immutable_Sequence) return Boolean;
   --  True when every mutable actual is bound to a mutable formal.

   function Length_Actual_Matches
     (Formal_Type : Lovelace_Types.Lovelace_Type;
      Actual_Type : Lovelace_Types.Lovelace_Type) return Boolean;
   --  std.arrays.length accepts any array actual for an array formal.

   function Pick_Overload
     (Candidates        : Candidate_Vectors.Vector;
      Callee_Name       : String;
      Actual_Immutables : Actual_Immutable_Sequence) return Resolve_Result;

   function Resolve_Imported
     (Units              : Unit_Graph.Compilation_Set;
      Prefix_Text        : String;
      Procedure_Text     : String;
      Callee_Name        : String;
      Actual_Types       : Actual_Type_Sequence;
      Actual_Immutables  : Actual_Immutable_Sequence) return Resolve_Result;
   --  Resolve Prefix_Text.Procedure_Text among exported subroutines of Units.

   function Split_Callee
     (Callee_Name    : String;
      Module_Prefix  : out Ada.Strings.Unbounded.Unbounded_String;
      Procedure_Name : out Ada.Strings.Unbounded.Unbounded_String)
      return Boolean;

   function Actual_At
     (Sequence : Actual_Type_Sequence; Index : Positive)
      return Lovelace_Types.Lovelace_Type is
   begin
      return Sequence.Element (Index);
   end Actual_At;

   function Actual_Immutable_At
     (Sequence : Actual_Immutable_Sequence; Index : Positive) return Boolean is
   begin
      if Index > Natural (Sequence.Length) then
         return False;
      end if;
      return Sequence.Element (Index);
   end Actual_Immutable_At;

   procedure Collect_Compatible
     (Candidates         : Candidate_Vectors.Vector;
      Actual_Immutables  : Actual_Immutable_Sequence;
      Compatible         : out Candidate_Vectors.Vector;
      Rejected_Formal    : out Ada.Strings.Unbounded.Unbounded_String)
   is
      function Candidate_Count return Natural;
      --  Number of type-matching candidates.

      function Candidate_Count return Natural is
      begin
         return Natural (Candidates.Length);
      end Candidate_Count;
   begin
      Compatible.Clear;
      Rejected_Formal := Ada.Strings.Unbounded.Null_Unbounded_String;
      for Index in 1 .. Candidate_Count loop
         declare
            Candidate_Item : constant Candidate := Candidates.Element (Index);
            Formal_Name    : Ada.Strings.Unbounded.Unbounded_String;
            Accepts        : Boolean;
         begin
            Accepts :=
              Formals_Accept_Immutables
                (Candidate_Item.The_Subroutine,
                 Actual_Immutables,
                 Formal_Name);
            case Accepts is
               when True  =>
                  Compatible.Append (Candidate_Item);

               when False =>
                  if Ada.Strings.Unbounded.Length (Rejected_Formal) = 0 then
                     Rejected_Formal := Formal_Name;
                  end if;
            end case;
         end;
      end loop;
   end Collect_Compatible;

   procedure Collect_Exact
     (Compatible        : Candidate_Vectors.Vector;
      Actual_Immutables : Actual_Immutable_Sequence;
      Exact             : out Candidate_Vectors.Vector)
   is
      function Candidate_Count return Natural;
      --  Number of immutable-compatible candidates.

      function Candidate_Count return Natural is
      begin
         return Natural (Compatible.Length);
      end Candidate_Count;
   begin
      Exact.Clear;
      for Index in 1 .. Candidate_Count loop
         declare
            Candidate_Item : constant Candidate := Compatible.Element (Index);
         begin
            if Is_Exact_Immutable_Match
                 (Candidate_Item.The_Subroutine, Actual_Immutables)
            then
               Exact.Append (Candidate_Item);
            end if;
         end;
      end loop;
   end Collect_Exact;

   procedure Collect_Exported_Candidates
     (Candidate_Unit  : Ast.Module;
      Unit_Index      : Positive;
      Procedure_Text  : String;
      Actual_Types    : Actual_Type_Sequence;
      Matching        : in out Candidate_Vectors.Vector;
      Same_Name_Count : in out Natural;
      Exported_Count  : in out Natural) is
   begin
      for Candidate_Index in 1 .. Ast.Subroutine_Count (Candidate_Unit) loop
         declare
            Candidate_Subroutine : constant Ast.Subroutine :=
              Ast.Get_Subroutine (Candidate_Unit, Candidate_Index);
         begin
            if Ast.Name (Candidate_Subroutine) = Procedure_Text then
               Same_Name_Count := Same_Name_Count + 1;
               if Ast.Has_Export (Ast.Get_Flags (Candidate_Subroutine)) then
                  Exported_Count := Exported_Count + 1;
                  if Formals_Match (Candidate_Subroutine, Actual_Types) then
                     Matching.Append
                       (Candidate'
                          (Unit_Index       => Unit_Index,
                           Subroutine_Index => Candidate_Index,
                           The_Subroutine   => Candidate_Subroutine));
                  end if;
               end if;
            end if;
         end;
      end loop;
   end Collect_Exported_Candidates;

   procedure Collect_Local_Candidates
     (Caller_Unit    : Ast.Module;
      Unit_Index     : Positive;
      Procedure_Text : String;
      Actual_Types   : Actual_Type_Sequence;
      Matching       : in out Candidate_Vectors.Vector) is
   begin
      for Candidate_Index in 1 .. Ast.Subroutine_Count (Caller_Unit) loop
         declare
            Candidate_Subroutine : constant Ast.Subroutine :=
              Ast.Get_Subroutine (Caller_Unit, Candidate_Index);
         begin
            if Ast.Name (Candidate_Subroutine) = Procedure_Text
              and then Formals_Match (Candidate_Subroutine, Actual_Types)
            then
               Matching.Append
                 (Candidate'
                    (Unit_Index       => Unit_Index,
                     Subroutine_Index => Candidate_Index,
                     The_Subroutine   => Candidate_Subroutine));
            end if;
         end;
      end loop;
   end Collect_Local_Candidates;

   function Failure
     (Code : Semantics_Error_Code; Detail : String) return Resolve_Result is
   begin
      return
        (Ok     => False,
         Code   => Code,
         Detail => Ada.Strings.Unbounded.To_Unbounded_String (Detail));
   end Failure;

   function Formals_Accept_Immutables
     (The_Subroutine     : Ast.Subroutine;
      Actual_Immutables  : Actual_Immutable_Sequence;
      Rejected_Formal    : out Ada.Strings.Unbounded.Unbounded_String)
      return Boolean
   is
      Formals     : constant Ast.Parameter_Sequence :=
        Ast.Parameters (The_Subroutine);
      Length_Call : constant Boolean := Is_Arrays_Length (The_Subroutine);

      function Parameter_Immutable
        (The_Parameter : Ast.Parameter) return Boolean;
      --  True when the formal was written immutable.

      function Parameter_Immutable
        (The_Parameter : Ast.Parameter) return Boolean is
      begin
         return The_Parameter.Immutable;
      end Parameter_Immutable;
   begin
      Rejected_Formal := Ada.Strings.Unbounded.Null_Unbounded_String;
      case Length_Call is
         when True  =>
            return True;

         when False =>
            null;
      end case;

      for Index in 1 .. Ast.Length (Formals) loop
         declare
            Formal_Param : constant Ast.Parameter :=
              Ast_Parameter_Element (Formals, Index);
         begin
            if Actual_Immutable_At (Actual_Immutables, Index)
              and then not Parameter_Immutable (Formal_Param)
            then
               Rejected_Formal := Formal_Param.Parameter_Name;
               return False;
            end if;
         end;
      end loop;

      return True;
   end Formals_Accept_Immutables;

   function Formals_Match
     (The_Subroutine : Ast.Subroutine; Actual_Types : Actual_Type_Sequence)
      return Boolean
   is
      Formals     : constant Ast.Parameter_Sequence :=
        Ast.Parameters (The_Subroutine);
      Length_Call : constant Boolean := Is_Arrays_Length (The_Subroutine);

      function Formal_Type
        (The_Parameter : Ast.Parameter) return Lovelace_Types.Lovelace_Type;
      --  Lovelace type of one formal.

      function Formal_Type
        (The_Parameter : Ast.Parameter) return Lovelace_Types.Lovelace_Type is
      begin
         return From_Expression (The_Parameter.Parameter_Type);
      end Formal_Type;
   begin
      if Ast.Length (Formals) /= Natural (Actual_Types.Length) then
         return False;
      end if;

      for Index in 1 .. Ast.Length (Formals) loop
         declare
            Formal_Param    : constant Ast.Parameter :=
              Ast_Parameter_Element (Formals, Index);
            The_Formal_Type : constant Lovelace_Types.Lovelace_Type :=
              Formal_Type (Formal_Param);
            Actual_Type     : constant Lovelace_Types.Lovelace_Type :=
              Actual_At (Actual_Types, Index);
         begin
            if Length_Call then
               if not Length_Actual_Matches (The_Formal_Type, Actual_Type) then
                  return False;
               end if;
            elsif not Is_Assignable (The_Formal_Type, Actual_Type) then
               return False;
            end if;
         end;
      end loop;

      return True;
   end Formals_Match;

   function Is_Arrays_Length (The_Subroutine : Ast.Subroutine) return Boolean
   is
      function Full_Name (The_Subroutine : Ast.Subroutine) return String
      renames Ast.Full_Name;
   begin
      return Full_Name (The_Subroutine) = "std.arrays.length";
   end Is_Arrays_Length;

   function Is_Exact_Immutable_Match
     (The_Subroutine    : Ast.Subroutine;
      Actual_Immutables : Actual_Immutable_Sequence) return Boolean
   is
      Formals : constant Ast.Parameter_Sequence :=
        Ast.Parameters (The_Subroutine);

      function Parameter_Immutable
        (The_Parameter : Ast.Parameter) return Boolean;
      --  True when the formal was written immutable.

      function Parameter_Immutable
        (The_Parameter : Ast.Parameter) return Boolean is
      begin
         return The_Parameter.Immutable;
      end Parameter_Immutable;
   begin
      for Index in 1 .. Ast.Length (Formals) loop
         declare
            Formal_Param : constant Ast.Parameter :=
              Ast_Parameter_Element (Formals, Index);
         begin
            if not Actual_Immutable_At (Actual_Immutables, Index)
              and then Parameter_Immutable (Formal_Param)
            then
               return False;
            end if;
         end;
      end loop;

      return True;
   end Is_Exact_Immutable_Match;

   function Length_Actual_Matches
     (Formal_Type : Lovelace_Types.Lovelace_Type;
      Actual_Type : Lovelace_Types.Lovelace_Type) return Boolean is
   begin
      return
        Formal_Type.Class = Lovelace_Types.Array_Class
        and then (Actual_Type.Class = Lovelace_Types.Array_Class
                  or else Actual_Type.Class = Lovelace_Types.Unknown_Class);
   end Length_Actual_Matches;

   function Pick_Overload
     (Candidates        : Candidate_Vectors.Vector;
      Callee_Name       : String;
      Actual_Immutables : Actual_Immutable_Sequence) return Resolve_Result
   is
      Compatible      : Candidate_Vectors.Vector;
      Exact           : Candidate_Vectors.Vector;
      Rejected_Formal : Ada.Strings.Unbounded.Unbounded_String;
      Chosen_Set      : Candidate_Vectors.Vector;

      function Candidate_Count
        (Sequence : Candidate_Vectors.Vector) return Natural;
      --  Number of overload candidates in Sequence.

      function Candidate_Count
        (Sequence : Candidate_Vectors.Vector) return Natural is
      begin
         return Natural (Sequence.Length);
      end Candidate_Count;
   begin
      Collect_Compatible
        (Candidates, Actual_Immutables, Compatible, Rejected_Formal);

      case Candidate_Count (Compatible) is
         when 0      =>
            if Candidate_Count (Candidates) > 0 then
               return
                 Failure
                   (Immutable_Actual_To_Mutable,
                    "immutable value cannot be passed to mutable formal '"
                    & Ada.Strings.Unbounded.To_String (Rejected_Formal)
                    & "'");
            end if;
            return
              Failure
                (Unresolved_Call,
                 "unresolved call '"
                 & Callee_Name
                 & "': no matching overload");

         when others =>
            Collect_Exact (Compatible, Actual_Immutables, Exact);
            if Candidate_Count (Exact) > 0 then
               Chosen_Set := Exact;
            else
               Chosen_Set := Compatible;
            end if;
      end case;

      case Candidate_Count (Chosen_Set) is
         when 1      =>
            declare
               Chosen : constant Candidate := Chosen_Set.Element (1);
            begin
               return
                 (Ok     => True,
                  Callee =>
                    (Unit_Index       => Chosen.Unit_Index,
                     Subroutine_Index => Chosen.Subroutine_Index,
                     The_Subroutine   => Chosen.The_Subroutine));
            end;

         when others =>
            return
              Failure (Ambiguous_Call, "ambiguous call '" & Callee_Name & "'");
      end case;
   end Pick_Overload;

   function Resolve_Call
     (Units              : Unit_Graph.Compilation_Set;
      Caller_Unit_Index  : Positive;
      Scope              : in out Environment.Scope_Stack;
      Callee_Name        : String;
      Actual_Types       : Actual_Type_Sequence;
      Actual_Immutables  : Actual_Immutable_Sequence) return Resolve_Result
   is
      Caller_Loaded  : constant Unit_Graph.Loaded_Unit :=
        Unit_At (Units, Caller_Unit_Index);
      Caller_Unit    : constant Ast.Module := Caller_Loaded.The_Module;
      Module_Prefix  : Ada.Strings.Unbounded.Unbounded_String;
      Procedure_Name : Ada.Strings.Unbounded.Unbounded_String;
   begin
      if not Split_Callee (Callee_Name, Module_Prefix, Procedure_Name) then
         return
           Failure (Unresolved_Call, "unresolved call '" & Callee_Name & "'");
      end if;

      declare
         Prefix_Text    : constant String :=
           Ada.Strings.Unbounded.To_String (Module_Prefix);
         Procedure_Text : constant String :=
           Ada.Strings.Unbounded.To_String (Procedure_Name);
         Matching       : Candidate_Vectors.Vector;
         Module_Lookup  : constant Environment.Lookup_Result :=
           Lookup_Module (Scope, Prefix_Text);
      begin
         if Prefix_Text = Ast.Name (Caller_Unit) then
            Collect_Local_Candidates
              (Caller_Unit,
               Caller_Unit_Index,
               Procedure_Text,
               Actual_Types,
               Matching);
            return
              Pick_Overload (Matching, Callee_Name, Actual_Immutables);
         end if;

         if not Module_Lookup.Found then
            return
              Failure
                (Call_Without_Using,
                 "call '" & Callee_Name & "' requires using " & Prefix_Text);
         end if;

         Environment.Note_Module_Used (Scope, Prefix_Text);

         return
           Resolve_Imported
             (Units,
              Prefix_Text,
              Procedure_Text,
              Callee_Name,
              Actual_Types,
              Actual_Immutables);
      end;
   end Resolve_Call;

   function Resolve_Imported
     (Units              : Unit_Graph.Compilation_Set;
      Prefix_Text        : String;
      Procedure_Text     : String;
      Callee_Name        : String;
      Actual_Types       : Actual_Type_Sequence;
      Actual_Immutables  : Actual_Immutable_Sequence) return Resolve_Result
   is
      Matching          : Candidate_Vectors.Vector;
      Same_Name_Count   : Natural := 0;
      Exported_Count    : Natural := 0;
      Target_Unit_Index : Natural := 0;
   begin
      for Unit_Index in 1 .. Natural (Units.Length) loop
         declare
            Loaded_Unit    : constant Unit_Graph.Loaded_Unit :=
              Unit_At (Units, Unit_Index);
            Candidate_Unit : constant Ast.Module := Loaded_Unit.The_Module;
         begin
            if Ast.Name (Candidate_Unit) = Prefix_Text then
               Target_Unit_Index := Unit_Index;
               Collect_Exported_Candidates
                 (Candidate_Unit,
                  Unit_Index,
                  Procedure_Text,
                  Actual_Types,
                  Matching,
                  Same_Name_Count,
                  Exported_Count);
            end if;
         end;
      end loop;

      if Same_Name_Count = 0 or else Target_Unit_Index = 0 then
         return
           Failure (Unresolved_Call, "unresolved call '" & Callee_Name & "'");
      end if;

      if Exported_Count = 0 then
         return
           Failure
             (Not_Exported, "procedure '" & Callee_Name & "' is not exported");
      end if;

      return Pick_Overload (Matching, Callee_Name, Actual_Immutables);
   end Resolve_Imported;

   function Split_Callee
     (Callee_Name    : String;
      Module_Prefix  : out Ada.Strings.Unbounded.Unbounded_String;
      Procedure_Name : out Ada.Strings.Unbounded.Unbounded_String)
      return Boolean
   is
      Dot : Natural;
   begin
      Module_Prefix := Ada.Strings.Unbounded.Null_Unbounded_String;
      Procedure_Name := Ada.Strings.Unbounded.Null_Unbounded_String;
      Dot :=
        Ada.Strings.Fixed.Index
          (Callee_Name, ".", Going => Ada.Strings.Backward);
      if Dot = 0 or else Dot = Callee_Name'First or else Dot = Callee_Name'Last
      then
         return False;
      end if;
      Module_Prefix :=
        Ada.Strings.Unbounded.To_Unbounded_String
          (Callee_Name (Callee_Name'First .. Dot - 1));
      Procedure_Name :=
        Ada.Strings.Unbounded.To_Unbounded_String
          (Callee_Name (Dot + 1 .. Callee_Name'Last));
      return True;
   end Split_Callee;

   function Unit_At
     (Units : Unit_Graph.Compilation_Set; Index : Positive)
      return Unit_Graph.Loaded_Unit is
   begin
      return Units.Element (Index);
   end Unit_At;

end Lovelace.Compiler.Semantics.Resolve;
