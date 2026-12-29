with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;

with Lovelace.Common.Source;
with Lovelace.Compiler.Ast;
with Lovelace.Compiler.Unit_Graph;

--  Semantic analysis between parse and IR generation: scope environment,
--  call-target resolve, definite assignment, Lovelace_Type checks, and unused warnings.
--  IR lowering assumes a unit set that passed this stage without errors.

package Lovelace.Compiler.Semantics is

   package Source renames Lovelace.Common.Source;

   --  Why a semantic diagnostic was produced (map via Reporting to LV labels).
   --  @enum Internal_Error Compiler bug or impossible state (LV00001).
   --  @enum Unresolved_Call Callee subroutine does not exist / no matching overload (LV00014).
   --  @enum Invalid_Arguments Call arity differs from the callee's formal count (LV00015).
   --  @enum Call_Without_Using Callee module prefix is neither the unit itself nor in scope via using (LV00017).
   --  @enum Not_Exported Cross-module callee exists but lacks Export_Flag (LV00018).
   --  @enum Use_Before_Assignment Read of a local that is not definitely assigned (LV00026).
   --  @enum Type_Mismatch Assignment, call actual, or function body is not assignable to the expected type (LV00027).
   --  @enum Unresolved_Name Identifier does not name a visible local or parameter (LV00031).
   --  @enum Ambiguous_Call Two or more overloads match a call equally (LV00033).
   --  @enum Unused_Variable Warning: local is never read (LV00028).
   --  @enum Unused_Assignment Warning: store whose value is never read (LV00029).
   --  @enum Unused_Using Warning: a using was never required for call resolve (LV00032).
   --  @enum Redundant_Cast Warning: cast source already has the target concrete type (LV00035).
   --  @enum Assignment_Arity_Mismatch `A, B := E` where E is not a tuple of matching arity (LV00037).
   --  @enum Illegal_Result_Assignment Bare `:=` outside a value-yielding block/loop (LV00038).
   --  @enum Result_Arity_Mismatch Bare-`:=` arity clash, or multi-expr body vs returns (LV00039).
   --  @enum Unused_Result Warning: statement drops block/loop or valued-function results (LV00040).
   --  @enum Forever_With_Result Warning: `forever` contains bare `:=` (LV00041).
   --  @enum Whole_Array_Assignment `ARRAY := EXPR` is not a valid assignment (LV00043).
   --  @enum Invalid_Array_Length Foldable SIZE is negative or greater than 2^32-1 (LV00044).
   --  @enum Assign_To_Parameter `P := EXPR`, multi-assign / unpack onto `P`, or `for P between ...`
   --  when `P` is a parameter (LV00045).
   --  @enum Store_To_Immutable `X[Y] := Z` when `X` is an immutable array parameter (LV00046).
   --  @enum Immutable_Actual_To_Mutable Immutable actual passed to a non-immutable formal (LV00048).
   --  @enum Unsized_Array_Local Temporary: local declare of unsized `array<T>` (LV90001).
   type Semantics_Error_Code is
     (Internal_Error,
      Unresolved_Call,
      Invalid_Arguments,
      Call_Without_Using,
      Not_Exported,
      Use_Before_Assignment,
      Type_Mismatch,
      Unresolved_Name,
      Ambiguous_Call,
      Unused_Variable,
      Unused_Assignment,
      Unused_Using,
      Redundant_Cast,
      Assignment_Arity_Mismatch,
      Illegal_Result_Assignment,
      Result_Arity_Mismatch,
      Unused_Result,
      Forever_With_Result,
      Whole_Array_Assignment,
      Invalid_Array_Length,
      Assign_To_Parameter,
      Store_To_Immutable,
      Immutable_Actual_To_Mutable,
      Unsized_Array_Local);

   --  True when Code is a warning code (explicit cases; not a contiguous subtype range).
   --  @param Code Semantic diagnostic kind.
   --  @return True iff Code is an unused / redundant / forever-result warning.
   function Is_Warning (Code : Semantics_Error_Code) return Boolean;

   --  One semantic diagnostic (error or warning, by Code).
   --  @field Code Diagnostic kind.
   --  @field Span Source extent of the problem inside the unit's own source.
   --  @field Detail UTF-8 message describing the problem.
   --  @field Unit_Index 1-based index of the unit in the analysed compilation set.
   type Diagnostic is record
      Code       : Semantics_Error_Code := Internal_Error;
      Span       : Source.Source_Span;
      Detail     : Ada.Strings.Unbounded.Unbounded_String;
      Unit_Index : Positive := 1;
   end record;

   package Diagnostic_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Diagnostic);

   --  Ordered list of diagnostics.
   subtype Diagnostic_Sequence is Diagnostic_Vectors.Vector;

   --  Outcome of Analyze.
   --  @field Errors Fatal diagnostics (any entry means the build must fail).
   --  @field Warnings Non-fatal diagnostics (never fail the build by themselves).
   type Analysis_Result is record
      Errors   : Diagnostic_Sequence;
      Warnings : Diagnostic_Sequence;
   end record;

   --  True when Result carries no errors (warnings are ignored).
   --  @param Result Analysis outcome.
   --  @return True iff Errors is empty.
   function Succeeded (Result : Analysis_Result) return Boolean;

   --  Analyse every unit in Units (root first) after parse and before IR.
   --  @param Units Compilation set from Unit_Graph.Load.
   --  @return Errors and warnings in deterministic order (unit order, then source order).
   function Analyze
     (Units : Unit_Graph.Compilation_Set) return Analysis_Result;

   --  Analyse a single already-parsed unit (thin wrap over the multi-unit API).
   --  @param The_Module Frontend compilation-unit AST.
   --  @return Errors and warnings for the unit.
   function Analyze (The_Module : Ast.Module) return Analysis_Result;

end Lovelace.Compiler.Semantics;
