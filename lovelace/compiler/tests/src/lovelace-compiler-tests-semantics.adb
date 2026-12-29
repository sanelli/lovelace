with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Interfaces;

with Lovelace.Common.Source;
with Lovelace.Compiler.Ast;
with Lovelace.Compiler.Error_Codes;
with Lovelace.Compiler.Parser;
with Lovelace.Compiler.Reporting;
with Lovelace.Compiler.Semantics;
with Lovelace.Compiler.Semantics.Environment;
with Lovelace.Compiler.Semantics.Lovelace_Types;
with Lovelace.Compiler.Semantics.Resolve;
with Lovelace.Compiler.Semantics.Typecheck;
with Lovelace.Compiler.Tests.Support;
with Lovelace.Compiler.Types;
with Lovelace.Compiler.Unit_Graph;

package body Lovelace.Compiler.Tests.Semantics is

   package Source renames Lovelace.Common.Source;
   package Compiler_Semantics renames Lovelace.Compiler.Semantics;
   package Environment renames Lovelace.Compiler.Semantics.Environment;
   package Lovelace_Types renames Lovelace.Compiler.Semantics.Lovelace_Types;
   package Resolve renames Lovelace.Compiler.Semantics.Resolve;
   package Typecheck renames Lovelace.Compiler.Semantics.Typecheck;

   use type Compiler_Semantics.Semantics_Error_Code;
   use type Lovelace_Types.Type_Class;
   use type Error_Codes.Error_Code;
   use type Error_Codes.Severity;
   use type Interfaces.Integer_32;

   Origin : constant Source.Source_Span :=
     (First => (Byte_Index => 1, Line => 1, Column => 1), Last => (Byte_Index => 1, Line => 1, Column => 1));

   --  Exported callee used by most matrices.
   Sink_Module : constant String := "module M is export procedure Sink(V : integer) is begin end; ";

   function Analyze_Pair
     (Caller_Text : String; Library_Text : String; Message : String) return Compiler_Semantics.Analysis_Result;

   function Analyze_Text (Source_Text : String; Message : String) return Compiler_Semantics.Analysis_Result;

   procedure Assert_Clean (Result : Compiler_Semantics.Analysis_Result; Message : String);

   procedure Assert_Only_Error
     (Result : Compiler_Semantics.Analysis_Result; Code : Compiler_Semantics.Semantics_Error_Code; Message : String);

   procedure Assert_Warnings
     (Result            : Compiler_Semantics.Analysis_Result;
      Unused_Variables  : Natural;
      Unused_Assignment : Natural;
      Message           : String);

   function Count_Code
     (Items : Compiler_Semantics.Diagnostic_Sequence; Code : Compiler_Semantics.Semantics_Error_Code) return Natural;

   function Make_Entity
     (Kind : Environment.Entity_Kind; Name : String; Variable_Id : Natural) return Environment.Entity;

   function Analyze_Pair
     (Caller_Text : String; Library_Text : String; Message : String) return Compiler_Semantics.Analysis_Result
   is
      Units : Unit_Graph.Compilation_Set;
   begin
      Units.Append
        (Unit_Graph.Loaded_Unit'
           (The_Module  => Support.Must_Parse (Caller_Text, Message & ": caller"),
            Source_Path => Ada.Strings.Unbounded.To_Unbounded_String ("Caller.love"),
            Source_Text => Ada.Strings.Unbounded.To_Unbounded_String (Caller_Text),
            Version     => Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1")));
      Units.Append
        (Unit_Graph.Loaded_Unit'
           (The_Module  => Support.Must_Parse (Library_Text, Message & ": library"),
            Source_Path => Ada.Strings.Unbounded.To_Unbounded_String ("Lib.love"),
            Source_Text => Ada.Strings.Unbounded.To_Unbounded_String (Library_Text),
            Version     => Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1")));
      return Compiler_Semantics.Analyze (Units);
   end Analyze_Pair;

   function Analyze_Text (Source_Text : String; Message : String) return Compiler_Semantics.Analysis_Result is
   begin
      return Compiler_Semantics.Analyze (Support.Must_Parse (Source_Text, Message));
   end Analyze_Text;

   procedure Assert_Clean (Result : Compiler_Semantics.Analysis_Result; Message : String) is
   begin
      AUnit.Assertions.Assert
        (Compiler_Semantics.Succeeded (Result),
         Message & ": expected no errors, found " & Natural'Image (Natural (Result.Errors.Length)));
   end Assert_Clean;

   procedure Assert_Only_Error
     (Result : Compiler_Semantics.Analysis_Result; Code : Compiler_Semantics.Semantics_Error_Code; Message : String) is
   begin
      AUnit.Assertions.Assert
        (Natural (Result.Errors.Length) = 1,
         Message & ": expected exactly one error, found " & Natural'Image (Natural (Result.Errors.Length)));
      AUnit.Assertions.Assert (Result.Errors.Element (1).Code = Code, Message & ": error code");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.Length (Result.Errors.Element (1).Detail) > 0, Message & ": error detail present");
   end Assert_Only_Error;

   procedure Assert_Warnings
     (Result            : Compiler_Semantics.Analysis_Result;
      Unused_Variables  : Natural;
      Unused_Assignment : Natural;
      Message           : String) is
   begin
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Result), Message & ": no errors");
      AUnit.Assertions.Assert
        (Count_Code (Result.Warnings, Compiler_Semantics.Unused_Variable) = Unused_Variables,
         Message & ": Unused_Variable count");
      AUnit.Assertions.Assert
        (Count_Code (Result.Warnings, Compiler_Semantics.Unused_Assignment) = Unused_Assignment,
         Message & ": Unused_Assignment count");
      AUnit.Assertions.Assert
        (Natural (Result.Warnings.Length) = Unused_Variables + Unused_Assignment, Message & ": no other warnings");
   end Assert_Warnings;

   function Count_Code
     (Items : Compiler_Semantics.Diagnostic_Sequence; Code : Compiler_Semantics.Semantics_Error_Code) return Natural
   is
      Total : Natural := 0;
   begin
      for Index in 1 .. Natural (Items.Length) loop
         if Items.Element (Index).Code = Code then
            Total := Total + 1;
         end if;
      end loop;
      return Total;
   end Count_Code;

   function Make_Entity (Kind : Environment.Entity_Kind; Name : String; Variable_Id : Natural) return Environment.Entity
   is
   begin
      return
        (Kind             => Kind,
         Name             => Ada.Strings.Unbounded.To_Unbounded_String (Name),
         Span             => Origin,
         Value_Type       => Lovelace_Types.Unknown_Type,
         Variable_Id      => Variable_Id,
         Unit_Index       => 0,
         Subroutine_Index => 0,
         Used             => False,
         Is_Immutable     => False);
   end Make_Entity;

   procedure Test_Arithmetic_Typing (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Ok_Ops       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X, A, B : integer; begin A := 1; B := 2; X := A + B * 3 - -A mod B rem 1; end.",
           "well-typed arithmetic");
      Bool_Op      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; F : boolean; begin F := true; X := F + 1; end.",
           "boolean arithmetic operand");
      Unsigned_Ok  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare U, V, W : unsigned integer; begin U := 1; V := 2; W := U + V * 3; end.",
           "unsigned arithmetic");
      Mixed_Width  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; N : integer<8>; begin N := 1; X := N + 1; end.", "mixed integer widths");
      Assign_Cross : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; U : unsigned integer; begin U := 1; X := U + 1; end.",
           "unsigned result into signed");
      Narrow_Ok    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B, C : integer<8>; begin A := 1; B := 2; C := A + B; end.",
           "integer<8> arithmetic");
      Wide_Ok      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B, C : integer<64>; begin A := 1; B := 2; C := A + B; end.",
           "integer<64> arithmetic");
      Float_Ok     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F, G, H : float; begin F := cast<float>(1); G :="
           & "cast<float>(2); H := F + G * F; end.",
           "float arithmetic");
      Float_Mod    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F, G : float; begin F := cast<float>(1); G := F mod F; end.", "float mod rejected");
      Float_Lit    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : float; begin F := cast<float>(1); F := F + 1; end.", "float plus integer literal");
      Grouped_Ok   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X : integer; begin X := (1); end.", "grouped integer literal");
      Unassigned   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X, A : integer; begin X := A + 1; end.", "unassigned operand read");
      Unary_Bool   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; F : boolean; begin F := false; X := -F; end.", "unary boolean operand");
   begin
      Assert_Clean (Ok_Ops, "well-typed arithmetic");
      Assert_Only_Error (Bool_Op, Compiler_Semantics.Type_Mismatch, "boolean arithmetic operand");
      Assert_Clean (Unsigned_Ok, "unsigned arithmetic");
      Assert_Only_Error (Mixed_Width, Compiler_Semantics.Type_Mismatch, "mixed integer widths");
      Assert_Only_Error (Assign_Cross, Compiler_Semantics.Type_Mismatch, "unsigned result into signed");
      Assert_Clean (Narrow_Ok, "integer<8> arithmetic");
      Assert_Clean (Wide_Ok, "integer<64> arithmetic");
      Assert_Clean (Float_Ok, "float arithmetic");
      Assert_Only_Error (Float_Mod, Compiler_Semantics.Type_Mismatch, "float mod rejected");
      Assert_Only_Error (Float_Lit, Compiler_Semantics.Type_Mismatch, "float plus integer literal");
      Assert_Clean (Grouped_Ok, "grouped integer literal");
      Assert_Only_Error (Unassigned, Compiler_Semantics.Use_Before_Assignment, "unassigned operand read");
      Assert_Only_Error (Unary_Bool, Compiler_Semantics.Type_Mismatch, "unary boolean operand");
   end Test_Arithmetic_Typing;

   procedure Test_Array_Semantics (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Length_Lib     : constant String :=
        "module std.arrays is export @intrinsic function length"
        & "(values : array<integer>) returns unsigned integer<32>; end.";
      Clean          : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; X : integer; I : unsigned integer<8>; begin "
           & "I := 0; A[I] := 1; X := A[0]; A[1] := X; end.",
           "well-typed array program");
      Size_Zero      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[0]; begin A[0] := 1; end.", "SIZE 0 is legal");
      Size_Param     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Run(N : integer) is declare A : array<integer>[N]; begin A[0] := 1; end; end.",
           "SIZE from parameter");
      Size_Group     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : array<integer>[3]; begin A[0] := 1; B[0] := A[0]; end.",
           "declaration group shares SIZE");
      Size_From_Len  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("using std.arrays; program Caller is declare A : array<integer>[2]; "
           & "B : array<integer>[std.arrays.length(A)]; begin B[0] := 1; end.",
           Length_Lib,
           "SIZE from earlier array length");
      Unsized_Local  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A : array<integer>; begin end.", "unsized array local");
      Size_Negative  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A : array<integer>[-1]; begin end.", "negative SIZE");
      Size_Fold_Neg  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A : array<integer>[0 - 1]; begin end.", "foldable negative SIZE");
      Size_Boolean   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A : array<integer>[true]; begin end.", "boolean SIZE");
      Size_Unassigned : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare N : integer; A : array<integer>[N]; begin end.", "SIZE uses unassigned local");
      Whole_Assign   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : array<integer>[2]; begin A := B; end.", "whole-array assignment");
      Whole_Param    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(V : array<integer>) is begin V := V; end; end.",
           "whole-array assignment of parameter");
      Signed_Index   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; I : integer; begin I := 0; A[I] := 1; end.",
           "signed integer index");
      Wide_Index     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; I : unsigned integer<64>; begin I := 0; A[I] := 1; end.",
           "unsigned integer<64> index");
      Bool_Index     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; begin A[true] := 1; end.", "boolean index");
      Neg_Index      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; begin A[-1] := 1; end.", "negative literal index");
      Fold_Neg_Index : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; begin A[0 - 1] := 1; end.", "foldable negative index");
      Scalar_Index   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; begin X := 1; X[0] := 1; end.", "index a scalar");
      Elem_Mismatch  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; begin A[0] := true; end.", "indexed store type mismatch");
      Return_Array   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function F(A : array<integer>) returns array<integer> is A; end.",
           "function returns array");
      Array_If       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[1]; F : boolean; begin F := A; end.",
           "array in boolean context");
      Array_Arith    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[1]; X : integer; begin X := A + 1; end.",
           "array in arithmetic");
      Array_Eq       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : array<integer>[1]; F : boolean; begin F := A = B; end.",
           "array equality");
      Bare_Array     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[1]; begin begin := A; end; end.", "bare := yields array");
      Pass_Array     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(V : array<integer>) is begin V[0] := 1; end; "
           & "procedure Run() is declare A : array<integer>[2]; begin M.Sink(A); end; end.",
           "sized local assignable to unsized formal");
      Pass_Mismatch  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(V : array<boolean>) is begin end; "
           & "procedure Run() is declare A : array<integer>[2]; begin M.Sink(A); end; end.",
           "array actual element mismatch");
      Length_Ok      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("using std.arrays; program Caller is declare A : array<boolean>[3]; N : unsigned integer; begin "
           & "N := std.arrays.length(A); N := N + 0; end.",
           Length_Lib,
           "length accepts any array element type");
      Length_Scalar  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("using std.arrays; program Caller is declare N : unsigned integer; begin "
           & "N := std.arrays.length(1); end.",
           Length_Lib,
           "length rejects scalar actual");
      Length_Assign  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("using std.arrays; program Caller is declare A : array<integer>[1]; N : integer; begin "
           & "N := std.arrays.length(A); end.",
           Length_Lib,
           "length result is unsigned integer<32>");
      Unused_Array   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A : array<integer>[1]; begin end.", "unused array local");
      Used_By_Store  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[1]; begin A[0] := 1; end.", "indexed store uses array");
      Missing_Index  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; begin X := Missing[0]; end.",
           "unresolved index name");
      Unassigned_Idx : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; I : unsigned integer; X : integer; begin X := A[I]; end.",
           "unassigned index local");
      Fold_Fail_Idx  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; I : unsigned integer;"
           & " X : integer; begin I := 0; X := A[I + 1]; end.",
           "non-foldable index");
      Group_Fold_Idx : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; I : unsigned integer;"
           & " X : integer; begin I := 0; X := A[(I)]; end.",
           "grouped non-foldable index");
      Unary_Fold_Idx : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; I : unsigned integer;"
           & " X : integer; begin I := 0; X := A[+I]; end.",
           "unary non-foldable index");
      Indexed_Unpack : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is function Pair(Dummy : integer) returns integer,"
           & " integer is 1, 2; declare A : array<integer>[2]; X : integer;"
           & " begin A[0], X := P.Pair(0); end.",
           "indexed unpack assignment");
      Empty_Fun      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function F() returns integer is true; end.",
           "function body type mismatch");
      Size_Add       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[1 + 1]; begin A[0] := 1; end.",
           "foldable add SIZE");
      Size_Mul       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2 * 2]; begin A[0] := 1; end.",
           "foldable multiply SIZE");
      Size_Div       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[8 / 2]; begin A[0] := 1; end.",
           "foldable divide SIZE");
      Size_Div_Zero  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[8 / 0]; begin A[0] := 1; end.",
           "divide-by-zero SIZE is not folded");
      Size_Mod       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[5 mod 2]; begin A[0] := 1; end.",
           "modulo SIZE is not folded");
      Size_Plus      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[+2]; begin A[0] := 1; end.",
           "unary plus SIZE");
      Size_Minus     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[-(1)]; begin A[0] := 1; end.",
           "unary minus SIZE");
      Size_Huge      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2147483648]; begin A[0] := 1; end.",
           "SIZE literal outside Integer_32");
      Size_Not       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[not 1]; begin end.",
           "boolean-not SIZE");
      Index_Plus     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; X : integer; begin"
           & " X := A[+0]; end.",
           "unary plus index");
      Index_Add      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; X : integer; begin"
           & " X := A[1 + 0]; end.",
           "foldable add index");
      Index_Not      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : array<integer>[2]; X : integer; begin"
           & " X := A[not 0]; end.",
           "boolean-not index");
      Index_Unsigned : constant Typecheck.Assign_Result :=
        Typecheck.Check_Index
          (Lovelace_Types.From_Expression (Types.Integer_Type (Types.Unsigned, Types.Bits_16)));
      Index_Signed   : constant Typecheck.Assign_Result :=
        Typecheck.Check_Index
          (Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_32)));
      Index_Lit      : constant Typecheck.Assign_Result :=
        Typecheck.Check_Index (Lovelace_Types.Integer_Literal_Type (0));
      Index_Neg_Lit  : constant Typecheck.Assign_Result :=
        Typecheck.Check_Index (Lovelace_Types.Integer_Literal_Type (-1));
   begin
      Assert_Clean (Clean, "well-typed array program");
      Assert_Clean (Size_Zero, "SIZE 0 is legal");
      Assert_Clean (Size_Param, "SIZE from parameter");
      Assert_Clean (Size_Group, "declaration group shares SIZE");
      Assert_Clean (Size_From_Len, "SIZE from earlier array length");
      Assert_Only_Error (Unsized_Local, Compiler_Semantics.Unsized_Array_Local, "unsized array local");
      Assert_Only_Error (Size_Negative, Compiler_Semantics.Invalid_Array_Length, "negative SIZE");
      Assert_Only_Error (Size_Fold_Neg, Compiler_Semantics.Invalid_Array_Length, "foldable negative SIZE");
      Assert_Only_Error (Size_Boolean, Compiler_Semantics.Type_Mismatch, "boolean SIZE");
      Assert_Only_Error (Size_Unassigned, Compiler_Semantics.Use_Before_Assignment, "SIZE uses unassigned local");
      Assert_Only_Error (Whole_Assign, Compiler_Semantics.Whole_Array_Assignment, "whole-array assignment");
      Assert_Only_Error (Whole_Param, Compiler_Semantics.Whole_Array_Assignment, "whole-array assignment of parameter");
      Assert_Only_Error (Signed_Index, Compiler_Semantics.Type_Mismatch, "signed integer index");
      Assert_Only_Error (Wide_Index, Compiler_Semantics.Type_Mismatch, "unsigned integer<64> index");
      Assert_Only_Error (Bool_Index, Compiler_Semantics.Type_Mismatch, "boolean index");
      Assert_Only_Error (Neg_Index, Compiler_Semantics.Type_Mismatch, "negative literal index");
      Assert_Only_Error (Fold_Neg_Index, Compiler_Semantics.Type_Mismatch, "foldable negative index");
      Assert_Only_Error (Scalar_Index, Compiler_Semantics.Type_Mismatch, "index a scalar");
      Assert_Only_Error (Elem_Mismatch, Compiler_Semantics.Type_Mismatch, "indexed store type mismatch");
      Assert_Only_Error (Return_Array, Compiler_Semantics.Type_Mismatch, "function returns array");
      Assert_Only_Error (Array_If, Compiler_Semantics.Type_Mismatch, "array in boolean context");
      Assert_Only_Error (Array_Arith, Compiler_Semantics.Type_Mismatch, "array in arithmetic");
      Assert_Only_Error (Array_Eq, Compiler_Semantics.Type_Mismatch, "array equality");
      Assert_Only_Error (Bare_Array, Compiler_Semantics.Type_Mismatch, "bare := yields array");
      Assert_Clean (Pass_Array, "sized local assignable to unsized formal");
      Assert_Only_Error (Pass_Mismatch, Compiler_Semantics.Unresolved_Call, "array actual element mismatch");
      Assert_Clean (Length_Ok, "length accepts any array element type");
      Assert_Only_Error (Length_Scalar, Compiler_Semantics.Unresolved_Call, "length rejects scalar actual");
      Assert_Only_Error (Length_Assign, Compiler_Semantics.Type_Mismatch, "length result is unsigned integer<32>");
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Unused_Array), "unused array: no errors");
      AUnit.Assertions.Assert
        (Count_Code (Unused_Array.Warnings, Compiler_Semantics.Unused_Variable) = 1, "unused array warning");
      Assert_Clean (Used_By_Store, "indexed store uses array");
      Assert_Only_Error
        (Missing_Index, Compiler_Semantics.Unresolved_Name, "unresolved index name");
      Assert_Only_Error
        (Unassigned_Idx,
         Compiler_Semantics.Use_Before_Assignment,
         "unassigned index local");
      Assert_Clean (Fold_Fail_Idx, "non-foldable index");
      Assert_Clean (Group_Fold_Idx, "grouped non-foldable index");
      Assert_Clean (Unary_Fold_Idx, "unary non-foldable index");
      Assert_Clean (Indexed_Unpack, "indexed unpack assignment");
      AUnit.Assertions.Assert
        (not Compiler_Semantics.Succeeded (Empty_Fun),
         "function body type mismatch rejected");
      Assert_Clean (Size_Add, "foldable add SIZE");
      Assert_Clean (Size_Mul, "foldable multiply SIZE");
      Assert_Clean (Size_Div, "foldable divide SIZE");
      Assert_Clean (Size_Div_Zero, "divide-by-zero SIZE is not folded");
      Assert_Clean (Size_Mod, "modulo SIZE is not folded");
      Assert_Clean (Size_Plus, "unary plus SIZE");
      Assert_Only_Error
        (Size_Minus, Compiler_Semantics.Invalid_Array_Length, "unary minus SIZE");
      Assert_Only_Error
        (Size_Huge, Compiler_Semantics.Type_Mismatch, "SIZE literal outside Integer_32");
      Assert_Only_Error (Size_Not, Compiler_Semantics.Type_Mismatch, "boolean-not SIZE");
      Assert_Clean (Index_Plus, "unary plus index");
      Assert_Clean (Index_Add, "foldable add index");
      Assert_Only_Error
        (Index_Not, Compiler_Semantics.Type_Mismatch, "boolean-not index");
      AUnit.Assertions.Assert (Index_Unsigned.Ok, "unsigned integer<16> index accepted");
      AUnit.Assertions.Assert (not Index_Signed.Ok, "signed integer index rejected");
      AUnit.Assertions.Assert (Index_Lit.Ok, "literal 0 index accepted");
      AUnit.Assertions.Assert (not Index_Neg_Lit.Ok, "literal -1 index rejected");
   end Test_Array_Semantics;

   procedure Test_Array_Types (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      use type Types.Type_Expression;
      Int_32     : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression
          (Types.Integer_Type (Types.Signed, Types.Bits_32));
      Flag       : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.Boolean_Type;
      Array_Int  : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression
          (Types.Array_Type (Types.Integer_Type (Types.Signed, Types.Bits_32)));
      Array_Int2 : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression
          (Types.Array_Type (Types.Integer_Type (Types.Signed, Types.Bits_32)));
      Array_Flag : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression
          (Types.Array_Type (Types.Boolean_Type));
      Missing    : constant Types.Type_Expression :=
        (Kind             => Types.Array_Kind,
         The_Signedness   => Types.Signed,
         Integer_Bit_Size => Types.Bits_32,
         Float_Bit_Size   => Types.Bits_32,
         Element          => null);
      Join_Same  : constant Typecheck.Type_Result :=
        Typecheck.Check_Join (Array_Int, Array_Int2);
      Join_Diff  : constant Typecheck.Type_Result :=
        Typecheck.Check_Join (Array_Int, Array_Flag);
   begin
      AUnit.Assertions.Assert
        (Array_Int.Class = Lovelace_Types.Array_Class, "from array expression");
      AUnit.Assertions.Assert
        (Lovelace_Types.Array_Element (Array_Int).Class
         = Lovelace_Types.Integer_Class,
         "array element integer");
      AUnit.Assertions.Assert
        (Lovelace_Types.Image (Array_Int) = "array<integer>",
         "image array<integer>");
      AUnit.Assertions.Assert
        (Lovelace_Types.Image (Array_Flag) = "array<boolean>",
         "image array<boolean>");
      AUnit.Assertions.Assert
        (not Lovelace_Types.Is_Integral (Array_Int), "array not integral");
      AUnit.Assertions.Assert
        (not Lovelace_Types.Is_Numeric (Array_Int), "array not numeric");
      AUnit.Assertions.Assert
        (Lovelace_Types.From_Expression (Missing).Class
         = Lovelace_Types.Unknown_Class,
         "array without element is unknown");
      AUnit.Assertions.Assert
        (Lovelace_Types.Array_Element (Int_32).Class
         = Lovelace_Types.Unknown_Class,
         "scalar array element is unknown");
      AUnit.Assertions.Assert
        (Typecheck.Is_Assignable (Array_Int, Array_Int2),
         "same array assignable");
      AUnit.Assertions.Assert
        (not Typecheck.Is_Assignable (Array_Int, Array_Flag),
         "distinct array element not assignable");
      AUnit.Assertions.Assert
        (not Typecheck.Is_Assignable (Array_Int, Int_32),
         "scalar not assignable to array");
      AUnit.Assertions.Assert
        (not Typecheck.Is_Assignable (Int_32, Array_Int),
         "array not assignable to scalar");
      AUnit.Assertions.Assert
        (Typecheck.Is_Same_Concrete_Type (Array_Int, Array_Int2),
         "same array concrete");
      AUnit.Assertions.Assert
        (not Typecheck.Is_Same_Concrete_Type (Array_Int, Array_Flag),
         "array element types differ");
      AUnit.Assertions.Assert
        (Join_Same.Ok
         and then Join_Same.The_Type.Class = Lovelace_Types.Array_Class,
         "join same arrays");
      AUnit.Assertions.Assert (not Join_Diff.Ok, "join distinct arrays");
      AUnit.Assertions.Assert
        (not Typecheck.Is_Assignable (Flag, Array_Int),
         "array not assignable to boolean");
      AUnit.Assertions.Assert
        (Types.Unit_Type = Types.Unit_Type, "unit types equal");
      AUnit.Assertions.Assert
        (Types.Boolean_Type = Types.Boolean_Type, "boolean types equal");
      AUnit.Assertions.Assert
        (Types.Float_Type (Types.Bits_32) = Types.Float_Type (Types.Bits_32),
         "float types equal");
      AUnit.Assertions.Assert
        (Types.Float_Type (Types.Bits_32) /= Types.Float_Type (Types.Bits_64),
         "float sizes differ");
      AUnit.Assertions.Assert
        (Types.Integer_Type (Types.Signed, Types.Bits_32)
         /= Types.Integer_Type (Types.Unsigned, Types.Bits_32),
         "integer signedness differs");
      AUnit.Assertions.Assert
        (Types.Unit_Type /= Types.Boolean_Type, "unit differs from boolean");
      AUnit.Assertions.Assert (Missing = Missing, "null array elements equal");
      AUnit.Assertions.Assert
        (Missing
         /= Types.Array_Type (Types.Integer_Type (Types.Signed, Types.Bits_32)),
         "null array element differs from integer array");
      AUnit.Assertions.Assert
        (Types.Array_Type (Types.Integer_Type (Types.Signed, Types.Bits_32))
         = Types.Array_Type (Types.Integer_Type (Types.Signed, Types.Bits_32)),
         "integer arrays equal");
   end Test_Array_Types;

   procedure Test_Boolean_Typing (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Flag    : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Boolean_Type;
      Int_32  : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_32));
      Unknown : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Unknown_Type;

      Eager    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; begin F := true and false; F := true or false; F := not true; end.",
           "eager boolean");
      Short    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; begin F := true and then false; F := false or else true; end.",
           "short-circuit boolean");
      Equality : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; begin F := true = false; F := true" & "<> false; end.", "bool =");
      Mixed    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare F : boolean; begin F := true and 1; end.", "bool and int");
      Not_Int  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare F : boolean; begin F := not 1; end.", "not int");

      And_Ok  : constant Typecheck.Type_Result := Typecheck.Check_Boolean_Binary (Flag, Flag);
      And_Bad : constant Typecheck.Type_Result := Typecheck.Check_Boolean_Binary (Flag, Int_32);
      Not_Ok  : constant Typecheck.Type_Result := Typecheck.Check_Unary_Not (Flag);
      Not_Bad : constant Typecheck.Type_Result := Typecheck.Check_Unary_Not (Int_32);
      Eq_Ok   : constant Typecheck.Type_Result := Typecheck.Check_Equality (Flag, Flag);
      Eq_Unk  : constant Typecheck.Type_Result := Typecheck.Check_Equality (Unknown, Flag);
   begin
      Assert_Clean (Eager, "eager boolean");
      Assert_Clean (Short, "short-circuit boolean");
      Assert_Clean (Equality, "bool =");
      Assert_Only_Error (Mixed, Compiler_Semantics.Type_Mismatch, "bool and int");
      Assert_Only_Error (Not_Int, Compiler_Semantics.Type_Mismatch, "not int");

      AUnit.Assertions.Assert (And_Ok.Ok, "Check_Boolean_Binary ok");
      AUnit.Assertions.Assert (And_Ok.The_Type.Class = Lovelace_Types.Boolean_Class, "Check_Boolean_Binary type");
      AUnit.Assertions.Assert (not And_Bad.Ok, "Check_Boolean_Binary bad");
      AUnit.Assertions.Assert (Not_Ok.Ok, "Check_Unary_Not ok");
      AUnit.Assertions.Assert (not Not_Bad.Ok, "Check_Unary_Not bad");
      AUnit.Assertions.Assert (Eq_Ok.Ok, "Check_Equality bool");
      AUnit.Assertions.Assert (Eq_Unk.Ok, "Check_Equality unknown");
   end Test_Boolean_Typing;

   procedure Test_Cast_Typing (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Int_32  : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_32));
      Int_8   : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_8));
      Int_64  : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_64));
      Uint_32 : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Unsigned, Types.Bits_32));
      Real    : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Float_Type (Types.Bits_32));
      Real_64 : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Float_Type (Types.Bits_64));
      Flag    : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Boolean_Type;
      Lit     : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Integer_Literal_Type (5);
      Lit_Oor : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Integer_Literal_Type (128);

      Widen         : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; Y : integer<64>; begin X := 1; Y := cast<integer<64>>(X); end.",
           "widen cast");
      Narrow_Ok     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; Y : integer<8>; begin X := 1; Y := cast<integer<8>>(X); end.",
           "narrow cast");
      Sign_Change   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; U : unsigned integer; begin X := 1; U :="
           & "cast<unsigned integer>(X); end.",
           "signed to unsigned cast");
      To_Float      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; F : float; begin X := 1; F := cast<float>(X); end.", "int to float cast");
      From_Float    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; F : float; begin F := cast<float>(3); X := cast<integer>(F); end.",
           "float to int cast");
      Same_Type     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X : integer; begin X := 1; X := cast<integer>(X); end.", "same-type cast");
      Bool_Cast     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; F : boolean; begin X := 1; F := cast<boolean>(X); end.",
           "boolean cast rejected");
      Bool_Lit_Cast : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; begin F := cast<boolean>(1); end.", "boolean literal cast rejected");
      Oor_Literal   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare Y : integer<8>; begin Y := cast<integer<8>>(128); end.", "literal OOR cast");

      Unknown : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Unknown_Type;
      Uint_64 : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Unsigned, Types.Bits_64));
      Neg_Lit : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Integer_Literal_Type (-1);

      Cast_Widen   : constant Typecheck.Type_Result := Typecheck.Check_Cast (Int_32, Int_64);
      Cast_Same    : constant Typecheck.Type_Result := Typecheck.Check_Cast (Int_32, Int_32);
      Cast_Float   : constant Typecheck.Type_Result := Typecheck.Check_Cast (Int_32, Real);
      Cast_F2I     : constant Typecheck.Type_Result := Typecheck.Check_Cast (Real, Int_32);
      Cast_F64     : constant Typecheck.Type_Result := Typecheck.Check_Cast (Real, Real_64);
      Cast_Sign    : constant Typecheck.Type_Result := Typecheck.Check_Cast (Int_32, Uint_32);
      Cast_Lit     : constant Typecheck.Type_Result := Typecheck.Check_Cast (Lit, Int_8);
      Cast_Lit_Bad : constant Typecheck.Type_Result := Typecheck.Check_Cast (Lit_Oor, Int_8);
      Cast_Bool    : constant Typecheck.Type_Result := Typecheck.Check_Cast (Int_32, Flag);
      Cast_Unk_Src : constant Typecheck.Type_Result := Typecheck.Check_Cast (Unknown, Int_32);
      Cast_Unk_Tgt : constant Typecheck.Type_Result := Typecheck.Check_Cast (Int_32, Unknown);
      Cast_Neg_U64 : constant Typecheck.Type_Result := Typecheck.Check_Cast (Neg_Lit, Uint_64);
   begin
      Assert_Clean (Widen, "widen cast");
      Assert_Clean (Narrow_Ok, "narrow cast");
      Assert_Clean (Sign_Change, "signed to unsigned cast");
      Assert_Clean (To_Float, "int to float cast");
      Assert_Clean (From_Float, "float to int cast");
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Same_Type), "same-type cast succeeds");
      AUnit.Assertions.Assert
        (Count_Code (Same_Type.Warnings, Compiler_Semantics.Redundant_Cast) = 1, "same-type Redundant_Cast");
      Assert_Only_Error (Bool_Cast, Compiler_Semantics.Type_Mismatch, "boolean cast rejected");
      Assert_Only_Error (Bool_Lit_Cast, Compiler_Semantics.Type_Mismatch, "boolean literal cast rejected");
      Assert_Only_Error (Oor_Literal, Compiler_Semantics.Type_Mismatch, "literal OOR cast");

      AUnit.Assertions.Assert
        (Cast_Widen.Ok and then Typecheck.Is_Assignable (Int_64, Cast_Widen.The_Type), "Check_Cast widen");
      AUnit.Assertions.Assert
        (Cast_Same.Ok and then Typecheck.Is_Same_Concrete_Type (Int_32, Cast_Same.The_Type), "Check_Cast same");
      AUnit.Assertions.Assert
        (Cast_Float.Ok and then Typecheck.Is_Assignable (Real, Cast_Float.The_Type), "Check_Cast int->float");
      AUnit.Assertions.Assert
        (Cast_F2I.Ok and then Typecheck.Is_Assignable (Int_32, Cast_F2I.The_Type), "Check_Cast float->int");
      AUnit.Assertions.Assert
        (Cast_F64.Ok and then Typecheck.Is_Assignable (Real_64, Cast_F64.The_Type), "Check_Cast float widen");
      AUnit.Assertions.Assert
        (Cast_Sign.Ok and then Typecheck.Is_Assignable (Uint_32, Cast_Sign.The_Type), "Check_Cast sign change");
      AUnit.Assertions.Assert
        (Cast_Lit.Ok and then Typecheck.Is_Assignable (Int_8, Cast_Lit.The_Type), "Check_Cast literal fit");
      AUnit.Assertions.Assert (not Cast_Lit_Bad.Ok, "Check_Cast literal OOR");
      AUnit.Assertions.Assert (not Cast_Bool.Ok, "Check_Cast boolean rejected");
      AUnit.Assertions.Assert
        (Cast_Unk_Src.Ok and then Typecheck.Is_Assignable (Int_32, Cast_Unk_Src.The_Type), "Check_Cast unknown source");
      AUnit.Assertions.Assert
        (Cast_Unk_Tgt.Ok and then Cast_Unk_Tgt.The_Type.Class = Lovelace_Types.Unknown_Class,
         "Check_Cast unknown target");
      AUnit.Assertions.Assert (not Cast_Neg_U64.Ok, "Check_Cast negative to unsigned i64");
   end Test_Cast_Typing;

   procedure Test_Comparison_Typing (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Int_32  : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_32));
      Int_8   : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_8));
      Flag    : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Boolean_Type;
      Unknown : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Unknown_Type;
      Lit     : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Integer_Literal_Type (1);

      Relational   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; begin "
           & "F := 1 < 2; F := 1 <= 2; F := 1 > 2; F := 1 >= 2; F := 1 = 2; F := 1 <> 2; end.",
           "well-typed relational");
      Between_Ok   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; X : integer; begin X := 5; F := X between 1 and 10; end.",
           "well-typed between");
      Spaceship_Ok : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare S : integer<8>; begin S := 1 <=> 2; end.", "well-typed spaceship");
      Spaceship_32 : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare S : integer; begin S := 1 <=> 2; end.", "spaceship into integer");
      Bool_Compare : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare F : boolean; begin F := true < false; end.", "boolean comparison");
      Bool_Equal   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare F : boolean; begin F := true = false; end.", "boolean equality");
      Bool_Between : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; begin F := true between 1 and 2; end.", "boolean between subject");
      Int_Target   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X : integer; begin X := 1 < 2; end.", "boolean into integer");
      Unassigned   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; X : integer; begin F := X < 1; end.", "unassigned comparison operand");

      Cmp_Ok      : constant Typecheck.Type_Result := Typecheck.Check_Comparison (Int_32, Lit);
      Cmp_Bad     : constant Typecheck.Type_Result := Typecheck.Check_Comparison (Flag, Int_32);
      Cmp_Narrow  : constant Typecheck.Type_Result := Typecheck.Check_Comparison (Int_8, Int_32);
      Cmp_Unknown : constant Typecheck.Type_Result := Typecheck.Check_Comparison (Unknown, Flag);
      Btw_Ok      : constant Typecheck.Type_Result := Typecheck.Check_Between (Int_32, Lit, Lit);
      Btw_Bad     : constant Typecheck.Type_Result := Typecheck.Check_Between (Int_32, Flag, Lit);
      Btw_Unknown : constant Typecheck.Type_Result := Typecheck.Check_Between (Unknown, Lit, Lit);
      Ship_Ok     : constant Typecheck.Type_Result := Typecheck.Check_Spaceship (Int_32, Lit);
      Ship_Bad    : constant Typecheck.Type_Result := Typecheck.Check_Spaceship (Int_32, Flag);
      Ship_Unk    : constant Typecheck.Type_Result := Typecheck.Check_Spaceship (Lit, Unknown);
   begin
      Assert_Clean (Relational, "well-typed relational");
      Assert_Clean (Between_Ok, "well-typed between");
      Assert_Clean (Spaceship_Ok, "well-typed spaceship");
      Assert_Only_Error (Spaceship_32, Compiler_Semantics.Type_Mismatch, "spaceship into integer");
      Assert_Only_Error (Bool_Compare, Compiler_Semantics.Type_Mismatch, "boolean comparison");
      Assert_Clean (Bool_Equal, "boolean equality");
      Assert_Only_Error (Bool_Between, Compiler_Semantics.Type_Mismatch, "boolean between subject");
      Assert_Only_Error (Int_Target, Compiler_Semantics.Type_Mismatch, "boolean into integer");
      Assert_Only_Error (Unassigned, Compiler_Semantics.Use_Before_Assignment, "unassigned comparison operand");

      AUnit.Assertions.Assert
        (Cmp_Ok.Ok and then Cmp_Ok.The_Type.Class = Lovelace_Types.Boolean_Class, "comparison yields boolean");
      AUnit.Assertions.Assert (not Cmp_Bad.Ok, "comparison rejects boolean operand");
      AUnit.Assertions.Assert (not Cmp_Narrow.Ok, "comparison rejects mismatched widths");
      AUnit.Assertions.Assert
        (Cmp_Unknown.Ok and then Cmp_Unknown.The_Type.Class = Lovelace_Types.Unknown_Class,
         "comparison propagates unknown");
      AUnit.Assertions.Assert
        (Btw_Ok.Ok and then Btw_Ok.The_Type.Class = Lovelace_Types.Boolean_Class, "between yields boolean");
      AUnit.Assertions.Assert (not Btw_Bad.Ok, "between rejects boolean bound");
      AUnit.Assertions.Assert
        (Btw_Unknown.Ok and then Btw_Unknown.The_Type.Class = Lovelace_Types.Unknown_Class,
         "between propagates unknown");
      AUnit.Assertions.Assert
        (Ship_Ok.Ok
         and then Ship_Ok.The_Type.Class = Lovelace_Types.Integer_Class
         and then Typecheck.Is_Assignable (Int_8, Ship_Ok.The_Type)
         and then not Typecheck.Is_Assignable (Int_32, Ship_Ok.The_Type),
         "spaceship yields signed integer<8>");
      AUnit.Assertions.Assert (not Ship_Bad.Ok, "spaceship rejects boolean operand");
      AUnit.Assertions.Assert
        (Ship_Unk.Ok and then Ship_Unk.The_Type.Class = Lovelace_Types.Unknown_Class, "spaceship propagates unknown");
   end Test_Comparison_Typing;

   procedure Test_Definite_Assignment (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Before_Assign         : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X, Y : integer; begin Y := X; end.", "read unassigned");
      Assigned_Read         : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X, Y : integer; begin X := 1; Y := X; end.", "read assigned");
      Parameter_Read        : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Run(A : integer) is declare B : integer; begin B := A; end; end.", "read parameter");
      Call_Argument         : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          (Sink_Module & "procedure Run() is declare X : integer; begin" & " M.Sink(X); end; end.",
           "unassigned call actual");
      Nested_Outer_Ok       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X, Y : integer; begin X"
           & " := 1; "
           & "declare Z : integer; begin Z := X; Y := Z;"
           & " end; end.",
           "nested read of assigned outer");
      Nested_Outer_Bad      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X, Y : integer; begin declare Z : integer; begin Z := X; end; end.",
           "nested read of unassigned outer");
      Nested_Inner_Bad      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; begin X := 1; declare Z : integer; begin X := Z; end; end.",
           "nested read of unassigned inner");
      Nested_Assign_Visible : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X, Y : integer; begin declare Z : integer; begin Z := 1; X := Z; end; Y := X; end.",
           "assignment in nested block reaches outer read");
      Unknown_Rhs           : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X : integer; begin X := Y; end.", "unknown rhs name");
      Unknown_Lhs           : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is begin Q := 1; end.", "unknown lhs name");
   begin
      Assert_Only_Error (Before_Assign, Compiler_Semantics.Use_Before_Assignment, "read unassigned");
      AUnit.Assertions.Assert (Before_Assign.Errors.Element (1).Span.First.Line = 1, "read unassigned: span line");
      AUnit.Assertions.Assert
        (Before_Assign.Errors.Element (1).Span.First.Byte_Index
         = Ada.Strings.Fixed.Index ("program P is declare X, Y : integer; begin Y := X; end.", "X; end"),
         "read unassigned: span points at the read");
      Assert_Clean (Assigned_Read, "read assigned");
      Assert_Clean (Parameter_Read, "read parameter");
      Assert_Only_Error (Call_Argument, Compiler_Semantics.Use_Before_Assignment, "unassigned call actual");
      Assert_Clean (Nested_Outer_Ok, "nested read of assigned outer");
      Assert_Only_Error (Nested_Outer_Bad, Compiler_Semantics.Use_Before_Assignment, "nested read of unassigned outer");
      Assert_Only_Error (Nested_Inner_Bad, Compiler_Semantics.Use_Before_Assignment, "nested read of unassigned inner");
      Assert_Clean (Nested_Assign_Visible, "assignment in nested block reaches outer read");
      Assert_Only_Error (Unknown_Rhs, Compiler_Semantics.Unresolved_Name, "unknown rhs name");
      Assert_Only_Error (Unknown_Lhs, Compiler_Semantics.Unresolved_Name, "unknown lhs name");
   end Test_Definite_Assignment;

   procedure Test_Environment_Scopes (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Stack : Environment.Scope_Stack;
   begin
      AUnit.Assertions.Assert (Environment.Depth (The_Stack) = 0, "empty depth");
      AUnit.Assertions.Assert (not Environment.Lookup_Variable (The_Stack, "X").Found, "empty lookup");
      AUnit.Assertions.Assert (Environment.Innermost_Length (The_Stack) = 0, "empty innermost length");
      Environment.Pop_Scope (The_Stack);
      AUnit.Assertions.Assert (Environment.Depth (The_Stack) = 0, "pop on empty is a no-op");
      Environment.Declare_Entity (The_Stack, Make_Entity (Environment.Local_Entity, "Auto", 1));
      AUnit.Assertions.Assert (Environment.Depth (The_Stack) = 1, "declare on empty pushes a scope");
      AUnit.Assertions.Assert (Environment.Innermost_Length (The_Stack) = 1, "auto-pushed length");
      Environment.Pop_Scope (The_Stack);
      AUnit.Assertions.Assert (Environment.Depth (The_Stack) = 0, "cleared after auto-push pop");

      Environment.Push_Scope (The_Stack);
      Environment.Declare_Entity (The_Stack, Make_Entity (Environment.Local_Entity, "X", 1));
      Environment.Declare_Entity (The_Stack, Make_Entity (Environment.Module_Entity, "Lib", 0));
      Environment.Declare_Entity (The_Stack, Make_Entity (Environment.Subroutine_Entity, "Run", 0));

      Environment.Push_Scope (The_Stack);
      Environment.Declare_Entity (The_Stack, Make_Entity (Environment.Parameter_Entity, "X", 2));
      declare
         Frozen : Environment.Entity :=
           Make_Entity (Environment.Parameter_Entity, "Frozen", 3);
      begin
         Frozen.Is_Immutable := True;
         Environment.Declare_Entity (The_Stack, Frozen);
      end;

      AUnit.Assertions.Assert (Environment.Depth (The_Stack) = 2, "two scopes");
      AUnit.Assertions.Assert
        (not Environment.Lookup_Variable (The_Stack, "X").Value.Is_Immutable,
         "mutable parameter default");
      AUnit.Assertions.Assert
        (Environment.Lookup_Variable (The_Stack, "Frozen").Found
         and then Environment.Lookup_Variable (The_Stack, "Frozen").Value
                    .Is_Immutable,
         "immutable parameter flag");
      AUnit.Assertions.Assert
        (Environment.Lookup_Variable (The_Stack, "X").Found
         and then Environment.Lookup_Variable (The_Stack, "X").Value.Variable_Id = 2,
         "innermost wins");
      AUnit.Assertions.Assert (Environment.Lookup_Module (The_Stack, "Lib").Found, "outer module visible inside");
      AUnit.Assertions.Assert (not Environment.Lookup_Variable (The_Stack, "Lib").Found, "module is not a variable");
      AUnit.Assertions.Assert (not Environment.Lookup_Module (The_Stack, "X").Found, "variable is not a module");
      AUnit.Assertions.Assert (Environment.Lookup_Subroutine (The_Stack, "Run").Found, "subroutine found");
      AUnit.Assertions.Assert
        (not Environment.Lookup_Subroutine (The_Stack, "X").Found, "variable is not a subroutine");

      Environment.Pop_Scope (The_Stack);
      AUnit.Assertions.Assert (Environment.Depth (The_Stack) = 1, "one scope after pop");
      AUnit.Assertions.Assert
        (Environment.Lookup_Variable (The_Stack, "X").Value.Variable_Id = 1, "outer binding restored after pop");
      Environment.Pop_Scope (The_Stack);
      AUnit.Assertions.Assert (not Environment.Lookup_Module (The_Stack, "Lib").Found, "nothing visible after pops");
   end Test_Environment_Scopes;

   procedure Test_If_Definite_Assignment (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Both_Arms     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : boolean; X, Y : integer; begin A := true; "
           & "if A then X := 1; else X := 2; Y := X; end.",
           "assign both arms");
      Then_Only     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : boolean; X, Y : integer; begin A := true; " & "if A then X := 1; Y := X; end.",
           "assign then only");
      Then_And_Else : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : boolean; X, Y, Z : integer; begin A := true; "
           & "if A then X := 1; else Y := 2; Z := X; end.",
           "assign then not else");
      All_Branches  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : boolean; X, Y : integer; begin A := true; B := false; "
           & "if A then X := 1; elsif B then X := 2; else X := 3; Y := X; end.",
           "assign then elsif else");
      Sibling_Use   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : boolean; X, Y : integer;"
           & " begin A := true; "
           & "if A then X := 1; else Y := X; end.",
           "use in else without prior assign");
      Bad_Condition : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; begin X := 1; if X then X := 2; end.", "non-boolean if condition");
      Nested_Inner  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : boolean; X, Y : integer; begin A := true; B := false; "
           & "if A then if B then X := 1; else X := 2; else X := 3; Y := X; end.",
           "nested if else binds inner; outer join");
   begin
      Assert_Clean (Both_Arms, "assign both arms");
      Assert_Only_Error (Then_Only, Compiler_Semantics.Use_Before_Assignment, "assign then only");
      Assert_Only_Error (Then_And_Else, Compiler_Semantics.Use_Before_Assignment, "assign then not else");
      Assert_Clean (All_Branches, "assign then elsif else");
      Assert_Only_Error (Sibling_Use, Compiler_Semantics.Use_Before_Assignment, "use in else without prior assign");
      Assert_Only_Error (Bad_Condition, Compiler_Semantics.Type_Mismatch, "non-boolean if condition");
      Assert_Clean (Nested_Inner, "nested if else binds inner; outer join");
   end Test_If_Definite_Assignment;

   procedure Test_If_Expression_Definite_Assignment (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Use_Unassigned : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : boolean; X, Y : integer; begin A := true; " & "Y := if A then X else 1; end.",
           "if-expr use unassigned in then");
      Clean_Use      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : boolean; X, Y : integer; begin A := true; X := 1; "
           & "Y := if A then X else 2; Y := X; end.",
           "if-expr use assigned; still assigned after");
      Elsif_Cond     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : boolean; Y : integer; begin A := true; "
           & "Y := if A then 1 elsif B then 2 else 3; end.",
           "if-expr elsif condition unassigned");
   begin
      Assert_Only_Error (Use_Unassigned, Compiler_Semantics.Use_Before_Assignment, "if-expr use unassigned in then");
      Assert_Clean (Clean_Use, "if-expr use assigned; still assigned after");
      Assert_Only_Error (Elsif_Cond, Compiler_Semantics.Use_Before_Assignment, "if-expr elsif condition unassigned");
   end Test_If_Expression_Definite_Assignment;

   procedure Test_If_Expression_Typing (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Literals_Ok   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : boolean; X : integer; begin A := true; " & "X := if A then 1 else 2; end.",
           "if-expr literal arms");
      Bool_Ok       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : boolean; begin A := true; " & "B := if A then true else false; end.",
           "if-expr boolean arms");
      Literal_Var   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : boolean; X, Y : integer; begin A := true; X := 1; "
           & "Y := if A then X else 2; end.",
           "if-expr literal joins integer");
      Elsif_Ok      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : boolean; X : integer; begin A := true; B := false; "
           & "X := if A then 1 elsif B then 2 else 3; end.",
           "if-expr elsif arms");
      Mismatch_Arms : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : boolean; X : integer; begin A := true; " & "X := if A then 1 else true; end.",
           "if-expr arm mismatch");
      Bad_Condition : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X, Y : integer; begin X := 1; " & "Y := if X then 1 else 2; end.",
           "if-expr non-boolean condition");
      Width_Clash   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : boolean; X : integer; Y : integer<8>; Z : integer; "
           & "begin A := true; X := 1; Y := 1s8; Z := if A then X else Y; end.",
           "if-expr distinct integer widths");
   begin
      Assert_Clean (Literals_Ok, "if-expr literal arms");
      Assert_Clean (Bool_Ok, "if-expr boolean arms");
      Assert_Clean (Literal_Var, "if-expr literal joins integer");
      Assert_Clean (Elsif_Ok, "if-expr elsif arms");
      Assert_Only_Error (Mismatch_Arms, Compiler_Semantics.Type_Mismatch, "if-expr arm mismatch");
      Assert_Only_Error (Bad_Condition, Compiler_Semantics.Type_Mismatch, "if-expr non-boolean condition");
      Assert_Only_Error (Width_Clash, Compiler_Semantics.Type_Mismatch, "if-expr distinct integer widths");
   end Test_If_Expression_Typing;

   procedure Test_Is_Structure_Bodies (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Stmt_Call      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Sink_Module & "procedure Run() is M.Sink(1); end.", "single-statement call body");
      Stmt_If        : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Sink_Module & "procedure Run() is if true then M.Sink(1); end.", "single-statement if body");
      Fun_Ok         : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Double(X : integer) returns integer is X * 2; end.",
           "function body matches return type");
      Fun_Mismatch   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Bad(X : integer) returns integer is true; end.", "function body type mismatch");
      Fun_Unassigned : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("module M is function Bad() returns integer is Y; end.", "function unresolved name");
      Isolation_Bad  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program Host is procedure Helper() is begin X := 1; end; " & "declare X : integer; begin X := 1; end.",
           "program-local cannot see program declare");
      Isolation_Ok   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program Host is procedure Helper() is declare Y : integer; begin Y := 1; end; "
           & "declare X : integer; begin X := 1; Host.Helper(); end.",
           "program-local own declare plus entrypoint");
      Intrinsic_Fun  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is export @intrinsic function Id(X : integer) returns integer; end.",
           "intrinsic function signature only");
   begin
      Assert_Clean (Stmt_Call, "single-statement call body");
      Assert_Clean (Stmt_If, "single-statement if body");
      Assert_Clean (Fun_Ok, "function body matches return type");
      Assert_Only_Error (Fun_Mismatch, Compiler_Semantics.Type_Mismatch, "function body type mismatch");
      Assert_Only_Error (Fun_Unassigned, Compiler_Semantics.Unresolved_Name, "function unresolved name");
      Assert_Only_Error (Isolation_Bad, Compiler_Semantics.Unresolved_Name, "program-local cannot see program declare");
      Assert_Clean (Isolation_Ok, "program-local own declare plus entrypoint");
      Assert_Clean (Intrinsic_Fun, "intrinsic function signature only");
   end Test_Is_Structure_Bodies;

   procedure Test_Loop_Definite_Assignment (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      While_Escape : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; X, Y : integer; begin F := true; " & "while F do X := 1; Y := X; end.",
           "while body assign does not escape");
      Do_Escape    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; X, Y : integer; begin F := true; " & "do X := 1; while F; Y := X; end.",
           "do/while body assign escapes");
      Repeat_Esc   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; X, Y : integer; begin F := false; "
           & "repeat X := 1; until F; Y := X; end.",
           "repeat body assign escapes");
      Forever_Esc  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X, Y : integer; begin forever X := 1; Y := X; end.",
           "forever body assign does not escape");
      For_Index_Ok : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare I, A, B : integer; begin A := 1; B := 2; " & "for I between A and B do I := I; end.",
           "for index used in body");
      For_After    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare I, A, B, Y : integer; begin A := 1; B := 2; "
           & "for I between A and B do I := I; Y := I; end.",
           "for index not assigned after");
      Bad_Cond     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X : integer; begin X := 1; while X do X := 2; end.", "non-boolean while");
      Bad_For_Type : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; begin " & "for F between true and false do F := true; end.",
           "non-integral for index");
      Missing_Idx  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : integer; begin A := 1; B := 2; "
           & "for Missing between A and B do A := A; end.",
           "unresolved for index");
      Bad_From     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare I, B : integer; F : boolean; begin "
           & "F := true; B := 2; for I between F and B do I := I; end.",
           "for from type mismatch");
      Bad_To       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare I, A : integer; F : boolean; begin "
           & "A := 1; F := true; for I between A and F do I := I; end.",
           "for to type mismatch");
      For_Step_Ok  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare I, A, B, S : integer; begin "
           & "A := 1; B := 3; S := 1; "
           & "for I between A and B with step S do I := I; end.",
           "for with step");
      Bad_Step     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare I, A, B : integer; F : boolean; begin "
           & "A := 1; B := 3; F := true; "
           & "for I between A and B with step F do I := I; end.",
           "for step type mismatch");
   begin
      Assert_Only_Error (While_Escape, Compiler_Semantics.Use_Before_Assignment, "while body assign does not escape");
      Assert_Clean (Do_Escape, "do/while body assign escapes");
      Assert_Clean (Repeat_Esc, "repeat body assign escapes");
      Assert_Only_Error (Forever_Esc, Compiler_Semantics.Use_Before_Assignment, "forever body assign does not escape");
      Assert_Clean (For_Index_Ok, "for index used in body");
      Assert_Only_Error (For_After, Compiler_Semantics.Use_Before_Assignment, "for index not assigned after");
      Assert_Only_Error (Bad_Cond, Compiler_Semantics.Type_Mismatch, "non-boolean while");
      Assert_Only_Error (Bad_For_Type, Compiler_Semantics.Type_Mismatch, "non-integral for index");
      Assert_Only_Error (Missing_Idx, Compiler_Semantics.Unresolved_Name, "unresolved for index");
      Assert_Only_Error (Bad_From, Compiler_Semantics.Type_Mismatch, "for from type mismatch");
      Assert_Only_Error (Bad_To, Compiler_Semantics.Type_Mismatch, "for to type mismatch");
      Assert_Clean (For_Step_Ok, "for with step");
      Assert_Only_Error (Bad_Step, Compiler_Semantics.Type_Mismatch, "for step type mismatch");
   end Test_Loop_Definite_Assignment;

   procedure Test_Missing_And_Not_Exported_Callees (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Lib_Text      : constant String := "module Lib is export procedure Sink(Value : integer) is begin end; end.";
      Hidden_Text   : constant String := "module Lib is procedure Sink(Value : integer) is begin end; end.";
      Same_Missing  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("module Calls is procedure Run() is begin Calls.Missing(42); end; end.", "same-unit missing");
      Used_Missing  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("using Lib; program Caller is begin" & " Lib.Nope(1); end.", Lib_Text, "used module, missing procedure");
      Used_Absent   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("using Lib; program Caller is begin Lib.Sink(1); end.", "used module not loaded");
      Not_Exported  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("using Lib; program Caller is begin Lib.Sink(7); end.", Hidden_Text, "not exported");
      No_Using      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("program Caller is begin Lib.Sink(7); end.", Lib_Text, "no using, module loaded");
      No_Using_Gone : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("module Calls is procedure Run() is begin Other.Sink(42); end; end.", "no using, module absent");
      Same_Hidden   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module Calls is procedure Sink(Value : integer) is begin end; "
           & "procedure Run() is begin Calls.Sink(1); end; end.",
           "same-unit non-exported is fine");
      Cross_Ok      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("using Lib; program Caller is begin Lib.Sink(7); end.", Lib_Text, "exported cross-module call");
      Cascade       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; begin Nope.Missing(X); end.", "unresolved call still analyses actuals");
   begin
      Assert_Only_Error (Same_Missing, Compiler_Semantics.Unresolved_Call, "same-unit missing");
      Assert_Only_Error (Used_Missing, Compiler_Semantics.Unresolved_Call, "used module, missing procedure");
      Assert_Only_Error (Used_Absent, Compiler_Semantics.Unresolved_Call, "used module not loaded");
      Assert_Only_Error (Not_Exported, Compiler_Semantics.Not_Exported, "not exported");
      Assert_Only_Error (No_Using, Compiler_Semantics.Call_Without_Using, "no using, module loaded");
      Assert_Only_Error (No_Using_Gone, Compiler_Semantics.Call_Without_Using, "no using, module absent");
      Assert_Clean (Same_Hidden, "same-unit non-exported is fine");
      Assert_Clean (Cross_Ok, "exported cross-module call");
      AUnit.Assertions.Assert (Natural (Cascade.Errors.Length) = 2, "cascade: two errors");
      AUnit.Assertions.Assert
        (Count_Code (Cascade.Errors, Compiler_Semantics.Call_Without_Using) = 1, "cascade: call without using");
      AUnit.Assertions.Assert
        (Count_Code (Cascade.Errors, Compiler_Semantics.Use_Before_Assignment) = 1, "cascade: actual still checked");
   end Test_Missing_And_Not_Exported_Callees;

   procedure Test_Multi_Assignment (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Clean_Multi    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B, C : integer; begin A, B := 1, 2; C := A; C := B; end.", "multi clean");
      Sequential_Ok  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A, B : integer; begin A, B := 1, A; end.", "multi sequential DA");
      Sequential_Bad : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A, B : integer; begin A, B := B, 1; end.", "multi read unassigned first");
      Type_Bad       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A, B : integer; begin A, B := 1, true; end.", "multi type mismatch");
      Dup_Lhs        : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A, B : integer; begin A, A := 1, 2; B := A; end.", "multi duplicate lhs");
      Unresolved_Lhs : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A : integer; begin A, Missing := 1, 2; end.", "multi unresolved lhs");
   begin
      Assert_Clean (Clean_Multi, "multi clean");
      Assert_Clean (Sequential_Ok, "multi sequential DA");
      Assert_Only_Error (Sequential_Bad, Compiler_Semantics.Use_Before_Assignment, "multi read unassigned first");
      Assert_Only_Error (Type_Bad, Compiler_Semantics.Type_Mismatch, "multi type mismatch");
      Assert_Clean (Dup_Lhs, "multi duplicate lhs");
      Assert_Only_Error (Unresolved_Lhs, Compiler_Semantics.Unresolved_Name, "multi unresolved lhs");
   end Test_Multi_Assignment;

   procedure Test_Multi_Returns_And_Call_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Multi_Ok    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Pair(X : integer) returns integer, integer " & "is X, X + 1; end.",
           "multi-expr body matches returns");
      Multi_Arity : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Bad(X : integer) returns integer, integer " & "is X; end.",
           "multi returns vs single body expr (unit vs tuple)");
      Multi_Types : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Bad(X : integer) returns integer, integer " & "is X, true; end.",
           "multi-expr component type mismatch");
      Multi_Count : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Bad(X : integer) returns integer, integer " & "is X, X + 1, X + 2; end.",
           "multi-expr arity mismatch");
      Call_Ok     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Double(X : integer) returns integer is X * 2; "
           & "procedure Run() is declare Y : integer; begin "
           & "Y := M.Double(21); end; end.",
           "call expression assigns scalar");
      Call_Bad    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Double(X : integer) returns integer is X * 2; "
           & "procedure Run() is declare B : boolean; begin "
           & "B := M.Double(21); end; end.",
           "call expression type mismatch");
      Stmt_Drop   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Double(X : integer) returns integer is X * 2; "
           & "procedure Run() is M.Double(21); end.",
           "statement call of valued function");
      Unpack_Ok   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Pair(X : integer) returns integer, integer "
           & "is X, X + 1; procedure Run() is declare A, B : integer; begin "
           & "A, B := M.Pair(1); end; end.",
           "multi-assign unpack from call");
   begin
      Assert_Clean (Multi_Ok, "multi-expr body matches returns");
      Assert_Only_Error (Multi_Arity, Compiler_Semantics.Type_Mismatch, "single body vs multi returns");
      Assert_Only_Error (Multi_Types, Compiler_Semantics.Type_Mismatch, "multi-expr component type mismatch");
      Assert_Only_Error (Multi_Count, Compiler_Semantics.Result_Arity_Mismatch, "multi-expr arity mismatch");
      Assert_Clean (Call_Ok, "call expression assigns scalar");
      Assert_Only_Error (Call_Bad, Compiler_Semantics.Type_Mismatch, "call expression type mismatch");
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Stmt_Drop), "statement valued call: no errors");
      AUnit.Assertions.Assert
        (Count_Code (Stmt_Drop.Warnings, Compiler_Semantics.Unused_Result) = 1, "statement valued call: Unused_Result");
      Assert_Clean (Unpack_Ok, "multi-assign unpack from call");
   end Test_Multi_Returns_And_Call_Expressions;

   procedure Test_Non_Assignable_Parameters (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Length_Lib      : constant String :=
        "module std.arrays is export @intrinsic function length"
        & "(values : array<integer>) returns unsigned integer<32>; end.";
      Assign_Param    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Run(P : integer) is begin P := 1; end; end.",
           "assign to parameter");
      Multi_Param     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Run(P : integer; Q : integer) is begin "
           & "P, Q := 1, 2; end; end.",
           "multi-assign onto parameters");
      Unpack_Param    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is function Pair() returns integer, integer is 1, 2; "
           & "procedure Run(P : integer; Q : integer) is begin "
           & "P, Q := M.Pair(); end; end.",
           "tuple unpack onto parameters");
      For_Param       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Run(P : integer) is begin "
           & "for P between 1 and 2 do begin end; end; end.",
           "for INDEX is a parameter");
      Mutable_Store   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(A : array<integer>) is begin "
           & "A[0] := 1; end; end.",
           "mutable array parameter indexed store");
      Immutable_Store : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(A : immutable array<integer>) is begin "
           & "A[0] := 1; end; end.",
           "immutable array parameter indexed store");
      Immutable_Read  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(A : immutable array<integer>) is "
           & "declare N : integer; begin N := A[0]; end; end.",
           "read of immutable array parameter");
      Whole_Param     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(A : array<integer>) is begin "
           & "A := A; end; end.",
           "whole-array assignment of parameter");
      Imm_To_Mutable  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(A : array<integer>) is begin end; "
           & "procedure Run(A : immutable array<integer>) is begin "
           & "M.Sink(A); end; end.",
           "immutable actual to mutable formal");
      Imm_Grouped     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(A : array<integer>) is begin end; "
           & "procedure Run(A : immutable array<integer>) is begin "
           & "M.Sink((A)); end; end.",
           "parenthesized immutable actual");
      Mut_To_Imm      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(A : immutable array<integer>) is begin end; "
           & "procedure Run() is declare A : array<integer>[2]; begin "
           & "A[0] := 1; M.Sink(A); end; end.",
           "mutable local to immutable formal");
      Index_Copy      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(N : integer) is begin end; "
           & "procedure Run(A : immutable array<integer>) is begin "
           & "M.Sink(A[0]); end; end.",
           "index of immutable array to integer formal");
      Rank_Mutable    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(A : array<integer>) is begin end; "
           & "procedure Sink(A : immutable array<integer>) is begin end; "
           & "procedure Run() is declare A : array<integer>[2]; begin "
           & "A[0] := 1; M.Sink(A); end; end.",
           "mutable actual prefers mutable formal");
      Rank_Immutable  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(A : array<integer>) is begin end; "
           & "procedure Sink(A : immutable array<integer>) is begin end; "
           & "procedure Run(A : immutable array<integer>) is begin "
           & "M.Sink(A); end; end.",
           "immutable actual prefers immutable formal");
      Only_Mutable    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Sink(A : array<integer>) is begin end; "
           & "procedure Run(A : immutable array<integer>) is begin "
           & "M.Sink(A); end; end.",
           "only mutable formal with immutable actual");
      Length_Imm      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("using std.arrays; module M is procedure Run"
           & "(A : immutable array<integer>) is declare "
           & "N : unsigned integer; begin "
           & "N := std.arrays.length(A); N := N + 0; end; end.",
           Length_Lib,
           "length of immutable array");
      Rhs_Read        : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module M is procedure Run(P : integer) is declare X : integer; "
           & "begin X := 1; P := X; end; end.",
           "rejected store still reads RHS");
   begin
      Assert_Only_Error
        (Assign_Param, Compiler_Semantics.Assign_To_Parameter, "assign to parameter");
      AUnit.Assertions.Assert
        (Natural (Multi_Param.Errors.Length) = 2,
         "multi-assign onto parameters: two errors");
      AUnit.Assertions.Assert
        (Multi_Param.Errors.Element (1).Code
         = Compiler_Semantics.Assign_To_Parameter,
         "multi-assign first parameter");
      AUnit.Assertions.Assert
        (Multi_Param.Errors.Element (2).Code
         = Compiler_Semantics.Assign_To_Parameter,
         "multi-assign second parameter");
      AUnit.Assertions.Assert
        (Natural (Unpack_Param.Errors.Length) = 2,
         "tuple unpack onto parameters: two errors");
      AUnit.Assertions.Assert
        (Unpack_Param.Errors.Element (1).Code
         = Compiler_Semantics.Assign_To_Parameter,
         "unpack first parameter");
      Assert_Only_Error
        (For_Param, Compiler_Semantics.Assign_To_Parameter, "for INDEX is a parameter");
      Assert_Clean (Mutable_Store, "mutable array parameter indexed store");
      Assert_Only_Error
        (Immutable_Store,
         Compiler_Semantics.Store_To_Immutable,
         "immutable array parameter indexed store");
      Assert_Clean (Immutable_Read, "read of immutable array parameter");
      Assert_Only_Error
        (Whole_Param,
         Compiler_Semantics.Whole_Array_Assignment,
         "whole-array assignment of parameter");
      Assert_Only_Error
        (Imm_To_Mutable,
         Compiler_Semantics.Immutable_Actual_To_Mutable,
         "immutable actual to mutable formal");
      Assert_Only_Error
        (Imm_Grouped,
         Compiler_Semantics.Immutable_Actual_To_Mutable,
         "parenthesized immutable actual");
      Assert_Clean (Mut_To_Imm, "mutable local to immutable formal");
      Assert_Clean (Index_Copy, "index of immutable array to integer formal");
      Assert_Clean (Rank_Mutable, "mutable actual prefers mutable formal");
      Assert_Clean (Rank_Immutable, "immutable actual prefers immutable formal");
      Assert_Only_Error
        (Only_Mutable,
         Compiler_Semantics.Immutable_Actual_To_Mutable,
         "only mutable formal with immutable actual");
      Assert_Clean (Length_Imm, "length of immutable array");
      Assert_Only_Error
        (Rhs_Read, Compiler_Semantics.Assign_To_Parameter, "rejected store still reads RHS");
      AUnit.Assertions.Assert
        (Count_Code (Rhs_Read.Warnings, Compiler_Semantics.Unused_Variable) = 0,
         "rejected store still reads RHS: X is used");
   end Test_Non_Assignable_Parameters;

   procedure Test_Overload_Resolve (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Overloads       : constant String :=
        "module M is export procedure Sink(V : integer) is begin end; "
        & "export procedure Sink(V : boolean) is begin end; end.";
      Pick_Bool       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("using M; program Caller is begin M.Sink(true); end.", Overloads, "pick boolean");
      Pick_Int        : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("using M; program Caller is begin M.Sink(1); end.", Overloads, "pick integer");
      Wrong_Arity     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("using M; program Caller is begin M.Sink(1, true); end.", Overloads, "wrong arity");
      Width_Overloads : constant String :=
        "module Calls is procedure Sink(V : integer) is begin end; " & "procedure Sink(V : integer<8>) is begin end; ";
      Ambiguous       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Width_Overloads & "procedure Run() is begin Calls.Sink(1); end; end.", "ambiguous literal");
      Suffix_I8       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Width_Overloads & "procedure Run() is begin Calls.Sink(1s8); end; end.", "suffix picks i8");
      Suffix_I32      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Width_Overloads & "procedure Run() is begin Calls.Sink(1s32); end; end.", "suffix picks i32");
      Suffix_Bad      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Width_Overloads & "procedure Run() is begin Calls.Sink(300s8); end; end.", "suffix out of range");
      Export_Mix      : constant String :=
        "module Lib is export procedure Sink(V : boolean)"
        & " is begin end; "
        & "procedure Sink(V : integer) is begin end;"
        & " end.";
      Export_Ok       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("using Lib; program Caller is begin Lib.Sink(true); end.", Export_Mix, "exported overload");
      Export_Hidden   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("using Lib; program Caller is begin Lib.Sink(1); end.", Export_Mix, "non-exported overload");
      Same_Sig        : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure Sink(V : integer) is begin end; " & "procedure Sink(V : integer) is begin end; end.",
           "identical signature");
   begin
      Assert_Clean (Pick_Bool, "pick boolean");
      Assert_Clean (Pick_Int, "pick integer");
      Assert_Only_Error (Wrong_Arity, Compiler_Semantics.Unresolved_Call, "wrong arity");
      Assert_Only_Error (Ambiguous, Compiler_Semantics.Ambiguous_Call, "ambiguous literal");
      Assert_Clean (Suffix_I8, "suffix picks i8");
      Assert_Clean (Suffix_I32, "suffix picks i32");
      Assert_Only_Error (Suffix_Bad, Compiler_Semantics.Type_Mismatch, "suffix out of range");
      Assert_Clean (Export_Ok, "exported overload");
      Assert_Only_Error (Export_Hidden, Compiler_Semantics.Unresolved_Call, "non-exported overload");
      Support.Assert_Parser_Error_Code (Same_Sig, 1, Lovelace.Compiler.Parser.Name_Clash, "identical signature");
   end Test_Overload_Resolve;

   procedure Test_Reporting_Mapping (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
   begin
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Unresolved_Call)) = "LV00014", "LV00014");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Invalid_Arguments)) = "LV00015", "LV00015");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Call_Without_Using)) = "LV00017", "LV00017");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Not_Exported)) = "LV00018", "LV00018");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Use_Before_Assignment)) = "LV00026", "LV00026");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Type_Mismatch)) = "LV00027", "LV00027");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Unused_Variable)) = "LV00028", "LV00028");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Unused_Assignment)) = "LV00029", "LV00029");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Unresolved_Name)) = "LV00031", "LV00031");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Unused_Using)) = "LV00032", "LV00032");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Ambiguous_Call)) = "LV00033", "LV00033");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Redundant_Cast)) = "LV00035", "LV00035");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Illegal_Result_Assignment)) = "LV00038",
         "LV00038");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Result_Arity_Mismatch)) = "LV00039", "LV00039");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Unused_Result)) = "LV00040", "LV00040");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Forever_With_Result)) = "LV00041", "LV00041");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Whole_Array_Assignment)) = "LV00043",
         "LV00043");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Invalid_Array_Length)) = "LV00044",
         "LV00044");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Assign_To_Parameter)) = "LV00045",
         "LV00045");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Store_To_Immutable)) = "LV00046",
         "LV00046");
      AUnit.Assertions.Assert
        (Error_Codes.Label
           (Reporting.To_Error_Code (Compiler_Semantics.Immutable_Actual_To_Mutable))
         = "LV00048",
         "LV00048");
      AUnit.Assertions.Assert
        (Error_Codes.Label (Reporting.To_Error_Code (Compiler_Semantics.Unsized_Array_Local)) = "LV90001",
         "LV90001");
      AUnit.Assertions.Assert
        (Reporting.To_Error_Code (Compiler_Semantics.Internal_Error) = Error_Codes.Internal_Error, "internal error");
      AUnit.Assertions.Assert
        (Compiler_Semantics.Is_Warning (Compiler_Semantics.Unused_Using), "Unused_Using is warning");
      AUnit.Assertions.Assert
        (Compiler_Semantics.Is_Warning (Compiler_Semantics.Redundant_Cast), "Redundant_Cast is warning");
      AUnit.Assertions.Assert
        (Compiler_Semantics.Is_Warning (Compiler_Semantics.Unused_Result), "Unused_Result is warning");
      AUnit.Assertions.Assert
        (Compiler_Semantics.Is_Warning (Compiler_Semantics.Forever_With_Result), "Forever_With_Result is warning");
      AUnit.Assertions.Assert
        (not Compiler_Semantics.Is_Warning (Compiler_Semantics.Ambiguous_Call), "Ambiguous_Call is error");
      AUnit.Assertions.Assert
        (not Compiler_Semantics.Is_Warning (Compiler_Semantics.Illegal_Result_Assignment),
         "Illegal_Result_Assignment is error");
      AUnit.Assertions.Assert
        (not Compiler_Semantics.Is_Warning (Compiler_Semantics.Whole_Array_Assignment),
         "Whole_Array_Assignment is error");
      AUnit.Assertions.Assert
        (not Compiler_Semantics.Is_Warning (Compiler_Semantics.Invalid_Array_Length),
         "Invalid_Array_Length is error");
      AUnit.Assertions.Assert
        (not Compiler_Semantics.Is_Warning (Compiler_Semantics.Assign_To_Parameter),
         "Assign_To_Parameter is error");
      AUnit.Assertions.Assert
        (not Compiler_Semantics.Is_Warning (Compiler_Semantics.Store_To_Immutable),
         "Store_To_Immutable is error");
      AUnit.Assertions.Assert
        (not Compiler_Semantics.Is_Warning (Compiler_Semantics.Immutable_Actual_To_Mutable),
         "Immutable_Actual_To_Mutable is error");
      AUnit.Assertions.Assert
        (not Compiler_Semantics.Is_Warning (Compiler_Semantics.Unsized_Array_Local),
         "Unsized_Array_Local is error");

      for Code in Compiler_Semantics.Semantics_Error_Code loop
         declare
            Message : constant String :=
              "severity agrees with Is_Warning for " & Compiler_Semantics.Semantics_Error_Code'Image (Code);
         begin
            AUnit.Assertions.Assert
              ((Error_Codes.Default_Severity (Reporting.To_Error_Code (Code)) = Error_Codes.Warning)
               = Compiler_Semantics.Is_Warning (Code),
               Message);
         end;
      end loop;
   end Test_Reporting_Mapping;

   procedure Test_Resolve_Bad_Callee_Names (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Units       : Unit_Graph.Compilation_Set;
      Scope       : Environment.Scope_Stack;
      Actuals     : Resolve.Actual_Type_Sequence;
      Immutables  : Resolve.Actual_Immutable_Sequence;
      Result      : Resolve.Resolve_Result;
      Module  : constant Ast.Module :=
        Support.Must_Parse ("module Host is procedure Run() is begin end; end.", "resolve host");
   begin
      Units.Append
        (Unit_Graph.Loaded_Unit'
           (The_Module  => Module,
            Source_Path => Ada.Strings.Unbounded.To_Unbounded_String ("Host.love"),
            Source_Text =>
              Ada.Strings.Unbounded.To_Unbounded_String ("module Host is procedure Run() is begin" & " end; end."),
            Version     => Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1")));

      Result :=
        Resolve.Resolve_Call (Units, 1, Scope, "NoDot", Actuals, Immutables);
      AUnit.Assertions.Assert (not Result.Ok, "undotted fails");
      AUnit.Assertions.Assert (Result.Code = Compiler_Semantics.Unresolved_Call, "undotted code");

      Result :=
        Resolve.Resolve_Call (Units, 1, Scope, ".Run", Actuals, Immutables);
      AUnit.Assertions.Assert (not Result.Ok, "leading dot fails");
      AUnit.Assertions.Assert (Result.Code = Compiler_Semantics.Unresolved_Call, "leading dot code");

      Result :=
        Resolve.Resolve_Call (Units, 1, Scope, "Host.", Actuals, Immutables);
      AUnit.Assertions.Assert (not Result.Ok, "trailing dot fails");
      AUnit.Assertions.Assert (Result.Code = Compiler_Semantics.Unresolved_Call, "trailing dot code");
   end Test_Resolve_Bad_Callee_Names;

   procedure Test_Scoped_Using_Visibility (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Lib_Text    : constant String := "module Lib is export procedure Sink(Value : integer) is begin end; end.";
      Dotted_Text : constant String := "module Aug.Io is export procedure Print(Value : integer) is begin end; end.";
      In_Block    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("program Caller is begin using Lib; begin Lib.Sink(1); end; end.", Lib_Text, "call inside block");
      After_Block : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("program Caller is begin using Lib; begin Lib.Sink(1);" & " end; Lib.Sink(2); end.",
           Lib_Text,
           "call after block");
      Siblings    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("program Caller is begin using Lib; begin Lib.Sink(1); end; using Lib; begin Lib.Sink(2); end; end.",
           Lib_Text,
           "sibling blocks");
      Unit_Level  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("using Lib; program Caller is begin begin Lib.Sink(1); end; Lib.Sink(2); end.",
           Lib_Text,
           "unit-level using reaches nested blocks");
      Per_Routine : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("module Caller is procedure A() is using Lib; begin Lib.Sink(1); end; "
           & "procedure B() is begin Lib.Sink(2); end; end.",
           Lib_Text,
           "procedure-level using");
      Dotted      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("program Caller is begin using Aug.Io; begin Aug.Io.Print(1); end; Aug.Io.Print(2); end.",
           Dotted_Text,
           "dotted module using scope");
   begin
      Assert_Clean (In_Block, "call inside block");
      Assert_Only_Error (After_Block, Compiler_Semantics.Call_Without_Using, "call after block");
      Assert_Clean (Siblings, "sibling blocks");
      Assert_Clean (Unit_Level, "unit-level using reaches nested blocks");
      Assert_Only_Error (Per_Routine, Compiler_Semantics.Call_Without_Using, "procedure-level using");
      AUnit.Assertions.Assert
        (Ada.Strings.Fixed.Index (Ada.Strings.Unbounded.To_String (Per_Routine.Errors.Element (1).Detail), "Lib") > 0,
         "procedure-level using: detail names the module");
      Assert_Only_Error (Dotted, Compiler_Semantics.Call_Without_Using, "dotted module using scope");
   end Test_Scoped_Using_Visibility;

   procedure Test_Type_Mismatch (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Int_Bool       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X : integer; begin X := true; end.", "assign boolean to integer");
      Bool_Int       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare F : boolean; begin F := 1; end.", "assign literal to boolean");
      Bool_From_Var  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare F : boolean; X : integer; begin X" & " := 1; F := X; end.",
           "assign integer var to boolean");
      Unsigned_Neg   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare U : unsigned integer; begin U := -1; end.", "negative into unsigned");
      Narrow_Literal : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare B : integer<8>; begin B := 300; end.", "literal out of range");
      Mid_Literal    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare B : integer<16>; begin B := 1; end.", "literal into 16-bit");
      Wide_Literal   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare L : integer<64>; begin L := 1; end.", "literal into 64-bit");
      Narrowing      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A : integer; B : integer<8>; begin A := 1; B := A; end.", "no implicit narrowing");
      Assign_Ok      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : integer; F, G : boolean; U : unsigned integer<8>; begin "
           & "A := 1; B := A; F := true; G := F; U := 255; A := B; end.",
           "well-typed assignments");
      Call_Int_Bool  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module Calls is procedure Sink(Value : integer) is begin end; "
           & "procedure Run() is begin Calls.Sink(true); end; end.",
           "boolean literal to integer formal");
      Call_Bool_Int  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module Calls is procedure Sink(Flag : boolean) is begin end; "
           & "procedure Run() is begin Calls.Sink(1); end; end.",
           "integer literal to boolean formal");
      Call_Unsigned  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module Calls is procedure Sink(Value : unsigned integer) is begin end; "
           & "procedure Run() is begin Calls.Sink(-1); end; end.",
           "negative literal to unsigned formal");
      Call_Wide      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module Calls is procedure Sink(Value : integer<64>) is begin end; "
           & "procedure Run() is begin Calls.Sink(1); end; end.",
           "literal to 64-bit formal");
      Call_Var       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module Calls is procedure Sink(Flag : boolean) is begin end; "
           & "procedure Run() is declare X : integer; begin X := 1; Calls.Sink(X); end; end.",
           "integer variable to boolean formal");
      Call_Arity     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module Calls is procedure Sink(Value : integer) is begin end; "
           & "procedure Run() is begin Calls.Sink(1, 2); end; end.",
           "arity mismatch");
      Call_Two_Wrong : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module Calls is procedure Sink(A : integer; B : boolean) is begin end; "
           & "procedure Run() is begin Calls.Sink(true, 1); end; end.",
           "two wrong actuals");
      Call_Ok        : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module Calls is procedure Sink(Value : integer) is begin end; "
           & "procedure FlagSink(Flag : boolean) is begin end; "
           & "procedure Run() is declare X : integer; F : boolean; begin "
           & "X := 3; F := true; "
           & "Calls.Sink(1 + 2); Calls.FlagSink(1 < 2); Calls.FlagSink(true and false); "
           & "Calls.Sink(X); Calls.FlagSink(F); end; end.",
           "well-typed calls");
      Call_Expr_Bad  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("module Calls is procedure Sink(Value : integer) is begin end; "
           & "procedure Run() is begin Calls.Sink(1 < 2); end; end.",
           "boolean expression to integer formal");
   begin
      Assert_Only_Error (Int_Bool, Compiler_Semantics.Type_Mismatch, "assign boolean to integer");
      Assert_Only_Error (Bool_Int, Compiler_Semantics.Type_Mismatch, "assign literal to boolean");
      Assert_Only_Error (Bool_From_Var, Compiler_Semantics.Type_Mismatch, "assign integer var to boolean");
      Assert_Only_Error (Unsigned_Neg, Compiler_Semantics.Type_Mismatch, "negative into unsigned");
      Assert_Only_Error (Narrow_Literal, Compiler_Semantics.Type_Mismatch, "literal out of range");
      Assert_Clean (Mid_Literal, "literal into 16-bit");
      Assert_Clean (Wide_Literal, "literal into 64-bit");
      Assert_Only_Error (Narrowing, Compiler_Semantics.Type_Mismatch, "no implicit narrowing");
      Assert_Clean (Assign_Ok, "well-typed assignments");
      Assert_Only_Error (Call_Int_Bool, Compiler_Semantics.Unresolved_Call, "boolean literal to integer formal");
      Assert_Only_Error (Call_Bool_Int, Compiler_Semantics.Unresolved_Call, "integer literal to boolean formal");
      Assert_Only_Error (Call_Unsigned, Compiler_Semantics.Unresolved_Call, "negative literal to unsigned formal");
      Assert_Clean (Call_Wide, "literal to 64-bit formal");
      Assert_Only_Error (Call_Var, Compiler_Semantics.Unresolved_Call, "integer variable to boolean formal");
      Assert_Only_Error (Call_Arity, Compiler_Semantics.Unresolved_Call, "arity mismatch");
      Assert_Only_Error (Call_Two_Wrong, Compiler_Semantics.Unresolved_Call, "two wrong actuals");
      Assert_Only_Error (Call_Expr_Bad, Compiler_Semantics.Unresolved_Call, "boolean expression to integer formal");
      Assert_Clean (Call_Ok, "well-typed calls");
   end Test_Type_Mismatch;

   procedure Test_Typecheck_Api (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Int_32  : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_32));
      Int_8   : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_8));
      Uint_8  : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Unsigned, Types.Bits_8));
      Int_64  : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_64));
      Flag    : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Boolean_Type;
      Nothing : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.From_Expression (Types.Unit_Type);
      Real    : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Types.Float_Type (Types.Bits_32));
      Unknown : constant Lovelace_Types.Lovelace_Type := Lovelace_Types.Unknown_Type;
      Failure : constant Typecheck.Assign_Result := Typecheck.Check_Assignable (Int_32, Flag);

      function Literal (Value : Interfaces.Integer_32) return Lovelace_Types.Lovelace_Type
      is (Lovelace_Types.Integer_Literal_Type (Value));

      Valid_Literal      : constant Ast.Expression :=
        (Kind     => Ast.Integer_Literal,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String ("42"),
         Span     => Origin,
         Filename => Source.Absent_Filename,
         others   => <>);
      Suffixed_I8        : constant Ast.Expression :=
        (Kind     => Ast.Integer_Literal,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String ("1s8"),
         Span     => Origin,
         Filename => Source.Absent_Filename,
         others   => <>);
      Suffixed_U8        : constant Ast.Expression :=
        (Kind     => Ast.Integer_Literal,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String ("255u8"),
         Span     => Origin,
         Filename => Source.Absent_Filename,
         others   => <>);
      Sign_Only          : constant Ast.Expression :=
        (Kind     => Ast.Integer_Literal,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String ("8u"),
         Span     => Origin,
         Filename => Source.Absent_Filename,
         others   => <>);
      Invalid_Literal    : constant Ast.Expression :=
        (Kind     => Ast.Integer_Literal,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String ("99999999999"),
         Span     => Origin,
         Filename => Source.Absent_Filename,
         others   => <>);
      Bad_Lexeme         : constant Ast.Expression :=
        (Kind     => Ast.Integer_Literal,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String ("xyz"),
         Span     => Origin,
         Filename => Source.Absent_Filename,
         others   => <>);
      Not_Literal        : constant Ast.Expression :=
        (Kind     => Ast.Name_Reference,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String ("X"),
         Span     => Origin,
         Filename => Source.Absent_Filename,
         others   => <>);
      Boolean_Literal    : constant Ast.Expression :=
        (Kind     => Ast.Boolean_Literal,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String ("true"),
         Span     => Origin,
         Filename => Source.Absent_Filename,
         others   => <>);
      Valid_Result       : constant Typecheck.Type_Result := Typecheck.Type_Of_Literal (Valid_Literal);
      Suffixed_I8_Res    : constant Typecheck.Type_Result := Typecheck.Type_Of_Literal (Suffixed_I8);
      Suffixed_U8_Res    : constant Typecheck.Type_Result := Typecheck.Type_Of_Literal (Suffixed_U8);
      Sign_Only_Res      : constant Typecheck.Type_Result := Typecheck.Type_Of_Literal (Sign_Only);
      Invalid_Result     : constant Typecheck.Type_Result := Typecheck.Type_Of_Literal (Invalid_Literal);
      Bad_Lexeme_Result  : constant Typecheck.Type_Result := Typecheck.Type_Of_Literal (Bad_Lexeme);
      Not_Literal_Result : constant Typecheck.Type_Result := Typecheck.Type_Of_Literal (Not_Literal);
      Boolean_Result     : constant Typecheck.Type_Result := Typecheck.Type_Of_Literal (Boolean_Literal);
   begin
      AUnit.Assertions.Assert (Typecheck.Is_Assignable (Int_32, Literal (5)), "literal into integer");
      AUnit.Assertions.Assert (Typecheck.Is_Assignable (Int_8, Literal (127)), "127 into i8");
      AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Int_8, Literal (128)), "128 not into i8");
      AUnit.Assertions.Assert (Typecheck.Is_Assignable (Int_8, Literal (-128)), "-128 into i8");
      AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Int_8, Literal (-129)), "-129 not into i8");
      AUnit.Assertions.Assert (Typecheck.Is_Assignable (Uint_8, Literal (255)), "255 into u8");
      AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Uint_8, Literal (256)), "256 not into u8");
      AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Uint_8, Literal (-1)), "-1 not into u8");
      AUnit.Assertions.Assert (Typecheck.Is_Assignable (Int_64, Literal (5)), "literal into i64");
      AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Flag, Literal (1)), "literal not into boolean");
      AUnit.Assertions.Assert (Typecheck.Is_Assignable (Flag, Flag), "boolean into boolean");
      AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Int_32, Flag), "boolean not into integer");
      AUnit.Assertions.Assert (Typecheck.Is_Assignable (Int_32, Int_32), "same integer");
      AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Int_32, Int_8), "different widths");
      AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Int_8, Uint_8), "different signedness");
      AUnit.Assertions.Assert (Typecheck.Is_Assignable (Real, Real), "same float");
      AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Real, Literal (1)), "literal not into float");
      AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Nothing, Flag), "nothing takes no value");
      AUnit.Assertions.Assert (Typecheck.Is_Assignable (Unknown, Flag), "unknown target avoids cascade");
      AUnit.Assertions.Assert (Typecheck.Is_Assignable (Int_32, Unknown), "unknown source avoids cascade");

      declare
         Join_Bools         : constant Typecheck.Type_Result := Typecheck.Check_Join (Flag, Flag);
         Join_Lit_Int       : constant Typecheck.Type_Result := Typecheck.Check_Join (Literal (1), Int_32);
         Join_Lits          : constant Typecheck.Type_Result := Typecheck.Check_Join (Literal (1), Literal (2));
         Join_Unknown       : constant Typecheck.Type_Result := Typecheck.Check_Join (Unknown, Flag);
         Join_Unknown_Right : constant Typecheck.Type_Result := Typecheck.Check_Join (Flag, Unknown);
         Join_Bad           : constant Typecheck.Type_Result := Typecheck.Check_Join (Flag, Int_32);
         Join_Widths        : constant Typecheck.Type_Result := Typecheck.Check_Join (Int_32, Int_8);
      begin
         AUnit.Assertions.Assert
           (Join_Bools.Ok and then Join_Bools.The_Type.Class = Lovelace_Types.Boolean_Class, "join boolean");
         AUnit.Assertions.Assert
           (Join_Lit_Int.Ok and then Join_Lit_Int.The_Type.Class = Lovelace_Types.Integer_Class,
            "join literal into integer");
         AUnit.Assertions.Assert
           (Join_Lits.Ok and then Join_Lits.The_Type.Class = Lovelace_Types.Integer_Literal_Class, "join two literals");
         AUnit.Assertions.Assert
           (Join_Unknown.Ok and then Join_Unknown.The_Type.Class = Lovelace_Types.Boolean_Class, "join unknown");
         AUnit.Assertions.Assert
           (Join_Unknown_Right.Ok and then Join_Unknown_Right.The_Type.Class = Lovelace_Types.Boolean_Class,
            "join unknown right");
         AUnit.Assertions.Assert (not Join_Bad.Ok, "join bool/int rejected");
         AUnit.Assertions.Assert (not Join_Widths.Ok, "join distinct widths rejected");
      end;

      declare
         Unary_Ok         : constant Typecheck.Type_Result := Typecheck.Check_Unary_Arithmetic (Literal (3));
         Unary_Bad        : constant Typecheck.Type_Result := Typecheck.Check_Unary_Arithmetic (Flag);
         Unary_Unknown    : constant Typecheck.Type_Result := Typecheck.Check_Unary_Arithmetic (Unknown);
         Unary_Float      : constant Typecheck.Type_Result := Typecheck.Check_Unary_Arithmetic (Real);
         Not_Unknown      : constant Typecheck.Type_Result := Typecheck.Check_Unary_Not (Unknown);
         Bool_Unknown     : constant Typecheck.Type_Result := Typecheck.Check_Boolean_Binary (Unknown, Flag);
         Bool_Left_Bad    : constant Typecheck.Type_Result := Typecheck.Check_Boolean_Binary (Int_32, Flag);
         Bool_Right_Bad   : constant Typecheck.Type_Result := Typecheck.Check_Boolean_Binary (Flag, Int_32);
         Binary_Ok        : constant Typecheck.Type_Result :=
           Typecheck.Check_Binary_Arithmetic (Int_32, Literal (1), Ast.Add);
         Binary_Lit_Left  : constant Typecheck.Type_Result :=
           Typecheck.Check_Binary_Arithmetic (Literal (1), Int_32, Ast.Add);
         Binary_Both_Lit  : constant Typecheck.Type_Result :=
           Typecheck.Check_Binary_Arithmetic (Literal (1), Literal (2), Ast.Add);
         Binary_Lit_Oor   : constant Typecheck.Type_Result :=
           Typecheck.Check_Binary_Arithmetic (Int_8, Literal (128), Ast.Add);
         Binary_Bad       : constant Typecheck.Type_Result := Typecheck.Check_Binary_Arithmetic (Flag, Int_32, Ast.Add);
         Binary_Unknown   : constant Typecheck.Type_Result :=
           Typecheck.Check_Binary_Arithmetic (Unknown, Int_32, Ast.Add);
         Binary_Unsigned  : constant Typecheck.Type_Result :=
           Typecheck.Check_Binary_Arithmetic (Uint_8, Uint_8, Ast.Multiply);
         Binary_Float     : constant Typecheck.Type_Result :=
           Typecheck.Check_Binary_Arithmetic (Real, Real, Ast.Divide);
         Binary_Float_Mod : constant Typecheck.Type_Result :=
           Typecheck.Check_Binary_Arithmetic (Real, Real, Ast.Modulo);
         Binary_Mismatch  : constant Typecheck.Type_Result :=
           Typecheck.Check_Binary_Arithmetic (Int_32, Int_8, Ast.Add);
         Binary_Float_Int : constant Typecheck.Type_Result := Typecheck.Check_Binary_Arithmetic (Real, Int_32, Ast.Add);
         Binary_Float_Lit : constant Typecheck.Type_Result :=
           Typecheck.Check_Binary_Arithmetic (Real, Literal (1), Ast.Add);
         Ship_Unknown     : constant Typecheck.Type_Result := Typecheck.Check_Spaceship (Unknown, Int_32);
         Between_Second   : constant Typecheck.Type_Result := Typecheck.Check_Between (Int_32, Int_32, Flag);
         Float_64         : constant Lovelace_Types.Lovelace_Type :=
           Lovelace_Types.From_Expression (Types.Float_Type (Types.Bits_64));
      begin
         AUnit.Assertions.Assert
           (Unary_Ok.Ok and then Unary_Ok.The_Type.Class = Lovelace_Types.Integer_Literal_Class, "unary arithmetic ok");
         AUnit.Assertions.Assert (not Unary_Bad.Ok, "unary boolean rejected");
         AUnit.Assertions.Assert
           (Unary_Unknown.Ok and then Unary_Unknown.The_Type.Class = Lovelace_Types.Unknown_Class, "unary unknown");
         AUnit.Assertions.Assert
           (Unary_Float.Ok and then Unary_Float.The_Type.Class = Lovelace_Types.Float_Class, "unary float");
         AUnit.Assertions.Assert
           (Not_Unknown.Ok and then Not_Unknown.The_Type.Class = Lovelace_Types.Unknown_Class, "not unknown");
         AUnit.Assertions.Assert
           (Bool_Unknown.Ok and then Bool_Unknown.The_Type.Class = Lovelace_Types.Unknown_Class, "boolean unknown");
         AUnit.Assertions.Assert (not Bool_Left_Bad.Ok, "boolean left not boolean");
         AUnit.Assertions.Assert (not Bool_Right_Bad.Ok, "boolean right not boolean");
         AUnit.Assertions.Assert
           (Binary_Ok.Ok and then Binary_Ok.The_Type.Class = Lovelace_Types.Integer_Class, "binary arithmetic ok");
         AUnit.Assertions.Assert
           (Binary_Lit_Left.Ok and then Binary_Lit_Left.The_Type.Class = Lovelace_Types.Integer_Class,
            "binary literal left");
         AUnit.Assertions.Assert
           (Binary_Both_Lit.Ok and then Binary_Both_Lit.The_Type.Class = Lovelace_Types.Integer_Literal_Class,
            "binary both literals");
         AUnit.Assertions.Assert (not Binary_Lit_Oor.Ok, "binary literal out of range");
         AUnit.Assertions.Assert (not Binary_Bad.Ok, "binary boolean rejected");
         AUnit.Assertions.Assert
           (Binary_Unknown.Ok and then Binary_Unknown.The_Type.Class = Lovelace_Types.Unknown_Class, "binary unknown");
         AUnit.Assertions.Assert
           (Binary_Unsigned.Ok and then Binary_Unsigned.The_Type.Class = Lovelace_Types.Integer_Class,
            "binary unsigned");
         AUnit.Assertions.Assert
           (Binary_Float.Ok and then Binary_Float.The_Type.Class = Lovelace_Types.Float_Class, "binary float");
         AUnit.Assertions.Assert (not Binary_Float_Mod.Ok, "float mod rejected");
         AUnit.Assertions.Assert (not Binary_Mismatch.Ok, "mismatched widths rejected");
         AUnit.Assertions.Assert (not Binary_Float_Int.Ok, "float/int arithmetic rejected");
         AUnit.Assertions.Assert (not Binary_Float_Lit.Ok, "float/literal arithmetic rejected");
         AUnit.Assertions.Assert
           (Ship_Unknown.Ok and then Ship_Unknown.The_Type.Class = Lovelace_Types.Unknown_Class, "spaceship unknown");
         AUnit.Assertions.Assert (not Between_Second.Ok, "between high not integer");
         AUnit.Assertions.Assert (Lovelace_Types.Image (Float_64) = "float<64>", "image float<64>");
         AUnit.Assertions.Assert (not Typecheck.Is_Same_Concrete_Type (Real, Float_64), "float widths differ");
      end;

      AUnit.Assertions.Assert (not Failure.Ok, "check reports failure");
      AUnit.Assertions.Assert (Ada.Strings.Unbounded.Length (Failure.Detail) > 0, "failure carries detail");

      AUnit.Assertions.Assert (Lovelace_Types.Image (Int_32) = "integer", "image integer");
      AUnit.Assertions.Assert (Lovelace_Types.Image (Uint_8) = "unsigned integer<8>", "image unsigned integer<8>");
      AUnit.Assertions.Assert
        (Lovelace_Types.Image
           (Lovelace_Types.From_Expression
              (Types.Integer_Type (Types.Signed, Types.Bits_16)))
         = "integer<16>",
         "image integer<16>");
      AUnit.Assertions.Assert
        (Lovelace_Types.Image
           (Lovelace_Types.From_Expression
              (Types.Integer_Type (Types.Signed, Types.Bits_64)))
         = "integer<64>",
         "image integer<64>");
      AUnit.Assertions.Assert (Lovelace_Types.Image (Flag) = "boolean", "image boolean");
      AUnit.Assertions.Assert (Lovelace_Types.Is_Integral (Literal (3)), "literal is integral");
      AUnit.Assertions.Assert (Lovelace_Types.Is_Numeric (Real), "float is numeric");
      AUnit.Assertions.Assert (not Lovelace_Types.Is_Numeric (Flag), "boolean is not numeric");

      AUnit.Assertions.Assert
        (Valid_Result.Ok
         and then Valid_Result.The_Type.Class = Lovelace_Types.Integer_Literal_Class
         and then Valid_Result.The_Type.Literal_Value = 42,
         "literal 42 typed");
      AUnit.Assertions.Assert
        (Suffixed_I8_Res.Ok
         and then Suffixed_I8_Res.The_Type.Class = Lovelace_Types.Integer_Class
         and then Typecheck.Is_Assignable (Int_8, Suffixed_I8_Res.The_Type)
         and then not Typecheck.Is_Assignable (Int_32, Suffixed_I8_Res.The_Type),
         "1s8 is concrete integer<8>");
      AUnit.Assertions.Assert
        (Suffixed_U8_Res.Ok
         and then Suffixed_U8_Res.The_Type.Class = Lovelace_Types.Integer_Class
         and then Typecheck.Is_Assignable (Uint_8, Suffixed_U8_Res.The_Type),
         "255u8 is concrete unsigned integer<8>");
      declare
         Uint_32 : constant Lovelace_Types.Lovelace_Type :=
           Lovelace_Types.From_Expression (Types.Integer_Type (Types.Unsigned, Types.Bits_32));
      begin
         AUnit.Assertions.Assert
           (Sign_Only_Res.Ok
            and then Sign_Only_Res.The_Type.Class = Lovelace_Types.Integer_Class
            and then Typecheck.Is_Assignable (Uint_32, Sign_Only_Res.The_Type),
            "8u defaults size to Bits_32");
      end;
      AUnit.Assertions.Assert (not Invalid_Result.Ok, "out-of-range literal rejected");
      AUnit.Assertions.Assert (not Bad_Lexeme_Result.Ok, "non-integer lexeme rejected");
      AUnit.Assertions.Assert (not Not_Literal_Result.Ok, "name reference is not a literal");
      AUnit.Assertions.Assert
        (Boolean_Result.Ok and then Boolean_Result.The_Type.Class = Lovelace_Types.Boolean_Class, "true is boolean");

      declare
         Components : Lovelace_Types.Component_Sequence := Lovelace_Types.Empty_Component_Sequence;
         Pair       : Lovelace_Types.Lovelace_Type;
         Pair_Dup   : Lovelace_Types.Lovelace_Type;
         Mixed      : Lovelace_Types.Lovelace_Type;
         Join_Ok    : Typecheck.Type_Result;
         Join_Bad   : Typecheck.Type_Result;
      begin
         Lovelace_Types.Append (Components, Int_32);
         Lovelace_Types.Append (Components, Flag);
         Pair := Lovelace_Types.Tuple_Type (Components);
         AUnit.Assertions.Assert
           (Pair.Class = Lovelace_Types.Tuple_Class and then Lovelace_Types.Component_Count (Pair) = 2,
            "tuple (integer, boolean)");
         AUnit.Assertions.Assert (Typecheck.Is_Assignable (Pair, Pair), "tuple assignable to self");

         Components := Lovelace_Types.Empty_Component_Sequence;
         Lovelace_Types.Append (Components, Int_32);
         Lovelace_Types.Append (Components, Flag);
         Pair_Dup := Lovelace_Types.Tuple_Type (Components);
         Join_Ok := Typecheck.Check_Join (Pair, Pair_Dup);
         AUnit.Assertions.Assert
           (Join_Ok.Ok and then Join_Ok.The_Type.Class = Lovelace_Types.Tuple_Class, "join equal tuples");

         Components := Lovelace_Types.Empty_Component_Sequence;
         Lovelace_Types.Append (Components, Int_32);
         Lovelace_Types.Append (Components, Int_8);
         Mixed := Lovelace_Types.Tuple_Type (Components);
         AUnit.Assertions.Assert
           (not Typecheck.Is_Assignable (Pair, Mixed), "tuple arity/types must match for assignability");
         Join_Bad := Typecheck.Check_Join (Pair, Mixed);
         AUnit.Assertions.Assert (not Join_Bad.Ok, "join mismatched tuples");
         AUnit.Assertions.Assert (not Typecheck.Is_Assignable (Pair, Int_32), "tuple not assignable from scalar");
         declare
            Join_Scalar_Right : constant Typecheck.Type_Result := Typecheck.Check_Join (Pair, Int_32);
            Join_Scalar_Left  : constant Typecheck.Type_Result := Typecheck.Check_Join (Int_32, Pair);
         begin
            AUnit.Assertions.Assert (not Join_Scalar_Right.Ok, "join tuple with scalar fails");
            AUnit.Assertions.Assert (not Join_Scalar_Left.Ok, "join scalar with tuple fails");
         end;
         AUnit.Assertions.Assert (Typecheck.Is_Same_Concrete_Type (Pair, Pair_Dup), "same concrete tuple");
         AUnit.Assertions.Assert
           (not Typecheck.Is_Same_Concrete_Type (Pair, Mixed), "mismatched tuple components differ");
         AUnit.Assertions.Assert (Lovelace_Types.Image (Pair) = "(integer, boolean)", "tuple image");
         declare
            Triple_Components : Lovelace_Types.Component_Sequence := Lovelace_Types.Empty_Component_Sequence;
            Triple            : Lovelace_Types.Lovelace_Type;
            Too_Short         : Lovelace_Types.Lovelace_Type;
            Missing           : Lovelace_Types.Lovelace_Type;
         begin
            Lovelace_Types.Append (Triple_Components, Int_32);
            Lovelace_Types.Append (Triple_Components, Flag);
            Lovelace_Types.Append (Triple_Components, Int_8);
            Triple := Lovelace_Types.Tuple_Type (Triple_Components);
            AUnit.Assertions.Assert
              (not Typecheck.Is_Same_Concrete_Type (Pair, Triple), "tuple arity mismatch is not same concrete");
            Components := Lovelace_Types.Empty_Component_Sequence;
            Lovelace_Types.Append (Components, Int_32);
            Too_Short := Lovelace_Types.Tuple_Type (Components);
            AUnit.Assertions.Assert
              (Too_Short.Class = Lovelace_Types.Unknown_Class, "tuple type needs at least two components");
            AUnit.Assertions.Assert
              (Lovelace_Types.Component (Int_32, 1).Class = Lovelace_Types.Unknown_Class,
               "component of non-tuple is unknown");
            Missing := Lovelace_Types.Component (Pair, 99);
            AUnit.Assertions.Assert (Missing.Class = Lovelace_Types.Unknown_Class, "out-of-range component is unknown");
         end;
      end;
   end Test_Typecheck_Api;

   procedure Test_Unused_Priority (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Run_Open            : constant String := "procedure Run() is declare X : integer; begin ";
      Run_Done            : constant String := " end; end.";
      Never_Read          : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Sink_Module & Run_Open & "X := 1;" & Run_Done, "assigned but never read");
      Never_Touched       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Sink_Module & Run_Open & Run_Done, "declared but never touched");
      Many_Stores         : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Sink_Module & Run_Open & "X := 1; X := 2;" & Run_Done, "stores without any read");
      Dead_Then_Read_Text : constant String := Sink_Module & Run_Open & "X := 1; X := 2; M.Sink(X);" & Run_Done;
      Dead_Then_Read      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Dead_Then_Read_Text, "overwritten store, later read");
      Read_Then_Store     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Sink_Module & Run_Open & "X := 1; M.Sink(X); X := 2;" & Run_Done, "final store never read");
      All_Used            : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Sink_Module & Run_Open & "X := 1; M.Sink(X); X := 2; M.Sink(X);" & Run_Done, "every store read");
      Self_Assign         : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text (Sink_Module & Run_Open & "X := 1; X := X;" & Run_Done, "self assignment");
      Param_Unread        : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("module M is procedure Run(A : integer) is begin end; end.", "parameter never read");
      Param_Dead          : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          (Sink_Module & "procedure Run(A : integer) is begin M.Sink(A); end; end.",
           "parameter read is not unused");
      Nested_Unread       : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          (Sink_Module & Run_Open & "declare Y : integer; begin Y := 1; X := 1; M.Sink(X); end;" & Run_Done,
           "nested local never read");
      Nested_Dead         : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          (Sink_Module
           & Run_Open
           & "X := 1; M.Sink(X); declare Y : integer; begin Y := 1; M.Sink(Y); Y := 2; end;"
           & Run_Done,
           "store dead at nested block end");
      First_Store         : constant Natural := Ada.Strings.Fixed.Index (Dead_Then_Read_Text, "X := 1");
   begin
      Assert_Warnings (Never_Read, 1, 0, "assigned but never read");
      Assert_Warnings (Never_Touched, 1, 0, "declared but never touched");
      Assert_Warnings (Many_Stores, 1, 0, "stores without any read: only Unused_Variable");
      Assert_Warnings (Dead_Then_Read, 0, 1, "overwritten store, later read");
      AUnit.Assertions.Assert
        (Dead_Then_Read.Warnings.Element (1).Span.First.Byte_Index = First_Store,
         "dead store is reported at the overwritten assignment");
      Assert_Warnings (Read_Then_Store, 0, 1, "final store never read");
      Assert_Warnings (All_Used, 0, 0, "every store read");
      Assert_Warnings (Self_Assign, 0, 1, "self assignment: trailing store is dead");
      Assert_Warnings (Param_Unread, 0, 0, "parameters never get Unused_Variable");
      Assert_Warnings (Param_Dead, 0, 0, "parameter read is not unused");
      Assert_Warnings (Nested_Unread, 1, 0, "nested local never read");
      Assert_Warnings (Nested_Dead, 0, 1, "store dead at nested block end");
   end Test_Unused_Priority;

   procedure Test_Unused_Using (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Lib_Text       : constant String := "module Lib is export procedure Sink(Value : integer) is begin end; end.";
      Unit_Unused    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("using Lib; program Caller is begin end.", Lib_Text, "unit using unused");
      Unit_Used      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("using Lib; program Caller is begin Lib.Sink(1); end.", Lib_Text, "unit using used");
      Block_Unused   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair ("program Caller is begin using Lib; begin end; end.", Lib_Text, "block using unused");
      Sibling_Blocks : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("program Caller is begin using Lib; begin Lib.Sink(1); end; using Lib; begin end; end.",
           Lib_Text,
           "sibling unused independent");
      With_Variable  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("using Lib; program Caller is declare X : integer; begin X := 1; end.",
           Lib_Text,
           "unused using and unused variable");
      Same_Unit      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("using Lib; module Calls is procedure Sink(V : integer) is begin end; "
           & "procedure Run() is begin Calls.Sink(1); end; end.",
           "same-unit call does not use using");
   begin
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Unit_Unused), "unit unused: no errors");
      AUnit.Assertions.Assert
        (Count_Code (Unit_Unused.Warnings, Compiler_Semantics.Unused_Using) = 1, "unit unused: one Unused_Using");
      Assert_Clean (Unit_Used, "unit using used");
      AUnit.Assertions.Assert (Unit_Used.Warnings.Is_Empty, "unit using used: no warnings");
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Block_Unused), "block unused: no errors");
      AUnit.Assertions.Assert
        (Count_Code (Block_Unused.Warnings, Compiler_Semantics.Unused_Using) = 1, "block unused: one Unused_Using");
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Sibling_Blocks), "siblings: no errors");
      AUnit.Assertions.Assert
        (Count_Code (Sibling_Blocks.Warnings, Compiler_Semantics.Unused_Using) = 1,
         "siblings: only the unused block using");
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (With_Variable), "combined: no errors");
      AUnit.Assertions.Assert
        (Count_Code (With_Variable.Warnings, Compiler_Semantics.Unused_Using) = 1, "combined: Unused_Using");
      AUnit.Assertions.Assert
        (Count_Code (With_Variable.Warnings, Compiler_Semantics.Unused_Variable) = 1, "combined: Unused_Variable");
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Same_Unit), "same-unit: no errors");
      AUnit.Assertions.Assert
        (Count_Code (Same_Unit.Warnings, Compiler_Semantics.Unused_Using) = 1,
         "same-unit call does not mark using used");
   end Test_Unused_Using;

   procedure Test_Value_Yielding_Blocks_Loops (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Illegal_Toplevel  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is begin := 1; end.", "illegal toplevel bare :=");
      Unused_Stmt_Block : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is begin begin := 1; end; end.", "statement block drops result");
      Forever_Result    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is begin forever begin := 1; end; end.", "forever with result");
      Loop_Expr_Clean   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; begin X := forever begin := 1; end; end.",
           "forever loop expression consumer");
      Join_Mismatch     : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; begin " & "X := begin := 1; := true; end; end.",
           "result site type mismatch");
      Block_Expr_Clean  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; begin X := begin := 1; end; end.", "block expression consumer");
      Multi_Site_Join   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; begin " & "X := begin := 1; := 2; end; end.",
           "matching result sites join");
      Unit_Yield_Expr   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X, Y : integer; begin " & "X := begin Y := 1; end; end.",
           "unit-yielding block expression");
      Arity_Mismatch    : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare X : integer; begin X := begin := 1; := 1, 2; end; end.", "result arity mismatch");
      Tuple_Unpack      : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B : integer; begin A, B := begin := 1, 2; end; end.",
           "tuple unpack from block expr");
      Unpack_Arity_Bad  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text
          ("program P is declare A, B, C : integer; begin " & "A, B, C := begin := 1, 2; end; end.",
           "tuple unpack arity mismatch");
      Unpack_Scalar_Bad : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare A, B : integer; begin A, B := 1; end.", "scalar unpack arity mismatch");
   begin
      Assert_Only_Error (Illegal_Toplevel, Compiler_Semantics.Illegal_Result_Assignment, "illegal toplevel bare :=");

      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Unused_Stmt_Block), "statement block: no errors");
      AUnit.Assertions.Assert
        (Count_Code (Unused_Stmt_Block.Warnings, Compiler_Semantics.Unused_Result) = 1,
         "statement block: Unused_Result");

      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Forever_Result), "forever: no errors");
      AUnit.Assertions.Assert
        (Count_Code (Forever_Result.Warnings, Compiler_Semantics.Forever_With_Result) = 1,
         "forever: Forever_With_Result");
      AUnit.Assertions.Assert
        (Count_Code (Forever_Result.Warnings, Compiler_Semantics.Unused_Result) = 1, "forever: Unused_Result");

      Assert_Clean (Block_Expr_Clean, "block expression consumer");
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Loop_Expr_Clean), "forever expression: no errors");
      Assert_Only_Error (Join_Mismatch, Compiler_Semantics.Type_Mismatch, "result site type mismatch");
      Assert_Clean (Multi_Site_Join, "matching result sites join");

      Assert_Only_Error (Unit_Yield_Expr, Compiler_Semantics.Type_Mismatch, "unit-yielding block expression");

      Assert_Only_Error (Arity_Mismatch, Compiler_Semantics.Result_Arity_Mismatch, "result arity mismatch");

      Assert_Clean (Tuple_Unpack, "tuple unpack from block expr");

      Assert_Only_Error (Unpack_Arity_Bad, Compiler_Semantics.Assignment_Arity_Mismatch, "tuple unpack arity mismatch");

      Assert_Only_Error
        (Unpack_Scalar_Bad, Compiler_Semantics.Assignment_Arity_Mismatch, "scalar unpack arity mismatch");
   end Test_Value_Yielding_Blocks_Loops;

   procedure Test_Warnings_Do_Not_Fail (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Warn_Only   : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X : integer; begin X := 1; end.", "warning only");
      Error_Quiet : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Text ("program P is declare X, Y : integer; begin X := true; end.", "errors suppress unused warnings");
      Dependency  : constant Compiler_Semantics.Analysis_Result :=
        Analyze_Pair
          ("using Lib; program Caller is begin Lib.Sink(1); end.",
           "module Lib is export procedure Sink(Value : integer) is declare X : boolean; begin X := 1; end; end.",
           "error in dependency");
   begin
      AUnit.Assertions.Assert (Compiler_Semantics.Succeeded (Warn_Only), "warnings alone succeed");
      AUnit.Assertions.Assert (Natural (Warn_Only.Warnings.Length) = 1, "one warning");
      AUnit.Assertions.Assert
        (Warn_Only.Warnings.Element (1).Code = Compiler_Semantics.Unused_Variable, "warning code");
      AUnit.Assertions.Assert (Compiler_Semantics.Is_Warning (Warn_Only.Warnings.Element (1).Code), "is warning");

      Assert_Only_Error (Error_Quiet, Compiler_Semantics.Type_Mismatch, "errors suppress unused warnings");
      AUnit.Assertions.Assert (Error_Quiet.Warnings.Is_Empty, "no unused warnings next to errors");

      Assert_Only_Error (Dependency, Compiler_Semantics.Type_Mismatch, "error in dependency");
      AUnit.Assertions.Assert (Dependency.Errors.Element (1).Unit_Index = 2, "dependency error carries unit index");
   end Test_Warnings_Do_Not_Fail;

end Lovelace.Compiler.Tests.Semantics;
