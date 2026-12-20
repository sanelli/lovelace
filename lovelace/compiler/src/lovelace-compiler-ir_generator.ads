with Ada.Strings.Unbounded;

with Lovelace.Common.Source;
with Lovelace.Compiler.Ast;
with Lovelace.Compiler.Unit_Graph;
with Lovelace.Lir.Modules;

--  Lower frontend AST unit(s) into one LIR module (same-unit or multi-unit flatten).

package Lovelace.Compiler.Ir_Generator is

   package Source renames Lovelace.Common.Source;

   --  Why Generate failed. Call-target resolve, arity, and type checks live in Semantics;
   --  IR assumes a resolved, well-typed unit set and reports Internal_Error otherwise.
   --  @enum Internal_Error Compiler bug such as Validate failing, or an AST Semantics should have rejected.
   --  @enum Unknown_Native_Binding Retired path for old native(target, key) closed set (kept for mapping).
   --  @enum Unknown_Intrinsic `@intrinsic` signature is not in the closed intrinsic table.
   type Ir_Generator_Error_Code is (Internal_Error, Unknown_Native_Binding, Unknown_Intrinsic);

   --  One IR Generator failure.
   --  @field Code Predefined error code.
   --  @field Span Source extent of the problem (call name or argument).
   --  @field Detail UTF-8 message describing the failure.
   type Ir_Generator_Error is record
      Code   : Ir_Generator_Error_Code;
      Span   : Source.Source_Span;
      Detail : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   --  LIR module on success, or an error on failure.
   --  Flat record (not Ok-discriminated): gnatcov's (if Witness then F else F)
   --  call wrapping corrupts Ok-discriminated results when Ok is False.
   --  Readers must still honor Ok before using The_Module or Error.
   --  @field Ok True when The_Module is the result; False when Error is.
   --  @field The_Module Generated LIR module (meaningful when Ok is True).
   --  @field Error Failure detail (meaningful when Ok is False).
   type Generate_Result is record
      Ok         : Boolean := True;
      The_Module : Lovelace.Lir.Modules.Module;
      Error      : Ir_Generator_Error :=
        (Code   => Internal_Error,
         Span   =>
           (First => (Byte_Index => 1, Line => 1, Column => 1),
            Last  => (Byte_Index => 1, Line => 1, Column => 1)),
         Detail => Ada.Strings.Unbounded.Null_Unbounded_String);
   end record;

   --  Lower a single compilation-unit AST into LIR (thin wrap over the multi-unit API).
   --  @param The_Module Frontend compilation-unit AST.
   --  @param Bound_Checks True (default) emits unsigned INDEX >= length traps on array access.
   --  @return LIR module, or a located IR error.
   function Generate
     (The_Module : Ast.Module; Bound_Checks : Boolean := True) return Generate_Result;

   --  Flatten Units (root first) into one LIR module; units must have passed Semantics.Analyze.
   --  @param Units Compilation set from Unit_Graph.Load (root at index 1).
   --  @param Bound_Checks True (default) emits unsigned INDEX >= length traps on array access.
   --  @return Combined LIR module, or a located IR error.
   function Generate
     (Units : Unit_Graph.Compilation_Set; Bound_Checks : Boolean := True) return Generate_Result;

end Lovelace.Compiler.Ir_Generator;
