with AUnit.Test_Fixtures;

--  AUnit fixtures for Lovelace.Compiler.Semantics (environment, DA, types, unused, call resolve).

package Lovelace.Compiler.Tests.Semantics is

   --  Fixture for semantics matrix tests.
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   --  Array locals, SIZE, DA, indexing, whole-array ban, returns, length, unused.
   --  @param The_Test Unused fixture.
   procedure Test_Array_Semantics (The_Test : in out Fixture);

   --  Array_Class From_Expression / Image / assignability / join / same-concrete.
   --  @param The_Test Unused fixture.
   procedure Test_Array_Types (The_Test : in out Fixture);

   --  Integer arithmetic typing: well-typed ops, DA reads in operands, Type_Mismatch on bad operands.
   --  @param The_Test Unused fixture.
   procedure Test_Arithmetic_Typing (The_Test : in out Fixture);

   --  Boolean ops and boolean `=` / `<>` typing; Check_Boolean_Binary / Check_Unary_Not / Check_Equality.
   --  @param The_Test Unused fixture.
   procedure Test_Boolean_Typing (The_Test : in out Fixture);

   --  `cast<>` matrix: legal widen/narrow/sign-change/float<->int, same-type Redundant_Cast, illegal pairs.
   --  @param The_Test Unused fixture.
   procedure Test_Cast_Typing (The_Test : in out Fixture);

   --  Comparison typing: relational/between/spaceship results, Check_* API, Type_Mismatch on bad operands.
   --  @param The_Test Unused fixture.
   procedure Test_Comparison_Typing (The_Test : in out Fixture);

   --  Definite assignment: read of an unassigned local fails; assigned, parameter, and nested reads pass.
   --  @param The_Test Unused fixture.
   procedure Test_Definite_Assignment (The_Test : in out Fixture);

   --  Scope stack: innermost-first lookup, kind filtering, and pop.
   --  @param The_Test Unused fixture.
   procedure Test_Environment_Scopes (The_Test : in out Fixture);

   --  `if` / `elsif` / `else`: boolean conditions, path-sensitive DA join, sibling-arm isolation.
   --  @param The_Test Unused fixture.
   procedure Test_If_Definite_Assignment (The_Test : in out Fixture);

   --  If-expression DA: uses in arms see only Pre; assigned set unchanged after the expression.
   --  @param The_Test Unused fixture.
   procedure Test_If_Expression_Definite_Assignment
     (The_Test : in out Fixture);

   --  If-expression typing: Check_Join arm compatibility, boolean conditions, mismatches.
   --  @param The_Test Unused fixture.
   procedure Test_If_Expression_Typing (The_Test : in out Fixture);

   --  `is` structure: statement procedure bodies, function expression vs Return_Type, program-declare isolation.
   --  @param The_Test Unused fixture.
   procedure Test_Is_Structure_Bodies (The_Test : in out Fixture);

   --  Loop DA / types: while/for zero-trip vs do/repeat >=1; boolean cond; integral for.
   --  @param The_Test Unused fixture.
   procedure Test_Loop_Definite_Assignment (The_Test : in out Fixture);

   --  Missing callees (LV00014), non-exported callees (LV00018), and missing using (LV00017).
   --  @param The_Test Unused fixture.
   procedure Test_Missing_And_Not_Exported_Callees (The_Test : in out Fixture);

   --  Multi-assignment: sequential pair typing / DA; duplicate LHS; arity already at parse.
   --  @param The_Test Unused fixture.
   procedure Test_Multi_Assignment (The_Test : in out Fixture);

   --  Multi-value returns, multi-expr bodies, call expressions, statement LV00040.
   --  @param The_Test Unused fixture.
   procedure Test_Multi_Returns_And_Call_Expressions
     (The_Test : in out Fixture);

   --  Parameters are not assignable; immutable stores / actuals / overload ranking.
   --  @param The_Test Unused fixture.
   procedure Test_Non_Assignable_Parameters (The_Test : in out Fixture);

   --  Overload resolve by parameter types; Ambiguous_Call; export visibility of overloads.
   --  @param The_Test Unused fixture.
   procedure Test_Overload_Resolve (The_Test : in out Fixture);

   --  Semantic codes map to the stable LV labels and severities.
   --  @param The_Test Unused fixture.
   procedure Test_Reporting_Mapping (The_Test : in out Fixture);

   --  Resolve_Call rejects undotted / leading-dot / trailing-dot callee names.
   --  @param The_Test Unused fixture.
   procedure Test_Resolve_Bad_Callee_Names (The_Test : in out Fixture);

   --  Using visibility follows the scope at the call site (unit, procedure, nested block, siblings).
   --  @param The_Test Unused fixture.
   procedure Test_Scoped_Using_Visibility (The_Test : in out Fixture);

   --  Type mismatch on `:=` and on call actuals vs formals, plus arity and literal ranges.
   --  @param The_Test Unused fixture.
   procedure Test_Type_Mismatch (The_Test : in out Fixture);

   --  Lovelace_Type assignability API shared by assignment and call checking.
   --  @param The_Test Unused fixture.
   procedure Test_Typecheck_Api (The_Test : in out Fixture);

   --  Unused_Variable vs Unused_Assignment priority, parameters, and nested scopes.
   --  @param The_Test Unused fixture.
   procedure Test_Unused_Priority (The_Test : in out Fixture);

   --  Unused_Using for unit and block usings; independence from Unused_Variable.
   --  @param The_Test Unused fixture.
   procedure Test_Unused_Using (The_Test : in out Fixture);

   --  Value-yielding blocks/loops: bare := legality, site join, warnings, tuple unpack consumer.
   --  @param The_Test Unused fixture.
   procedure Test_Value_Yielding_Blocks_Loops (The_Test : in out Fixture);

   --  Warnings never fail Analyze; errors in a dependency carry that unit's index.
   --  @param The_Test Unused fixture.
   procedure Test_Warnings_Do_Not_Fail (The_Test : in out Fixture);

end Lovelace.Compiler.Tests.Semantics;
