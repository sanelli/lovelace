with AUnit.Test_Fixtures;

--  AUnit fixtures for Lovelace.Compiler.Ir_Generator.

package Lovelace.Compiler.Tests.Ir_Generator is

   --  Fixture for IR Generator matrix tests.
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   --  Integer arithmetic expressions lower to operand instructions then Add/Sub/Mul/Div/Mod/Rem.
   --  @param The_Test Unused fixture.
   procedure Test_Arithmetic_Expressions (The_Test : in out Fixture);

   --  Array locals as i64, Save/Allocate/Restore, indexing, bound checks, and std.arrays.length body.
   --  @param The_Test Unused fixture.
   procedure Test_Array_Ir (The_Test : in out Fixture);

   --  Boolean eager/short-circuit ops and unary not lower to And/Or/Eqz and delimited short-circuit.
   --  @param The_Test Unused fixture.
   procedure Test_Boolean_Expressions (The_Test : in out Fixture);

   --  Comparisons: relational opcodes, between (Le_S, Le_S, And), and spaceship.
   --  @param The_Test Unused fixture.
   procedure Test_Comparison_Expressions (The_Test : in out Fixture);

   --  Assignment + identifier read + call with identifier arg emit Local_Set/Get/Constant/Call.
   --  @param The_Test Unused fixture.
   procedure Test_Assignment_And_Local_Access (The_Test : in out Fixture);

   --  Call actuals: arithmetic, comparison, boolean expressions, and locals lower then Call.
   --  @param The_Test Unused fixture.
   procedure Test_Call_Expression_Actuals (The_Test : in out Fixture);

   --  Canonical program Hello is begin end. lowers to matching LIR structure and origins.
   --  @param The_Test Unused fixture.
   procedure Test_Canonical_Multiline (The_Test : in out Fixture);

   --  Multi-unit flatten lowers resolved exported calls to the flat callee index.
   --  @param The_Test Unused fixture.
   procedure Test_Cross_Module_Calls (The_Test : in out Fixture);

   --  Dotted module name is preserved on the LIR module with zero subroutines.
   --  @param The_Test Unused fixture.
   procedure Test_Dotted_Module_Name (The_Test : in out Fixture);

   --  Empty module Empty is end. lowers to a LIR module with no subroutines.
   --  @param The_Test Unused fixture.
   procedure Test_Empty_Module (The_Test : in out Fixture);

   --  Hand-built AST with export-only flags maps export without entrypoint.
   --  @param The_Test Unused fixture.
   procedure Test_Export_Only_Flags (The_Test : in out Fixture);

   --  export procedure with parameters maps Export_Flag and LIR parameters.
   --  @param The_Test Unused fixture.
   procedure Test_Export_Procedure_Parameters (The_Test : in out Fixture);

   --  Tokenize+Parse with a filename label shares storage on LIR module and subroutine.
   --  @param The_Test Unused fixture.
   procedure Test_Filename_Shared (The_Test : in out Fixture);

   --  Nested declare locals flatten into ordered LIR local slots with mapped types.
   --  @param The_Test Unused fixture.
   procedure Test_Flattened_Locals (The_Test : in out Fixture);

   --  Full-width arithmetic (i64 / narrow i8 / unsigned / f32), cast<> widen / range trap / int->float,
   --  and an i64 valued if lower to the matching typed LIR opcodes.
   --  @param The_Test Unused fixture.
   procedure Test_Full_Numeric_And_Cast (The_Test : in out Fixture);

   --  Unicode and @-prefixed identifiers preserve names into LIR.
   --  @param The_Test Unused fixture.
   procedure Test_Identifier_Names (The_Test : in out Fixture);

   --  Hand-built if-expression edges: float If_Result_*, join failure, missing locals.
   --  @param The_Test Unused fixture.
   procedure Test_If_Expression_Edges (The_Test : in out Fixture);

   --  if-expression lowers to If_Result_I32 / Else_Result / End_If_Result; elsif nests as else-of-if.
   --  @param The_Test Unused fixture.
   procedure Test_If_Expressions (The_Test : in out Fixture);

   --  if / elsif / else nest as If_I32 / Else_Branch / End_If; optional else omits Else_Branch.
   --  @param The_Test Unused fixture.
   procedure Test_If_Statements (The_Test : in out Fixture);

   --  Scalar formals stay value types; array formals stay i64; immutable does not change LIR types.
   --  @param The_Test Unused fixture.
   procedure Test_Immutable_Parameter_Abi (The_Test : in out Fixture);

   --  Leading and nested usings lower to unique LIR Dependencies; empty stay zero.
   --  @param The_Test Unused fixture.
   procedure Test_Import_Dependencies (The_Test : in out Fixture);

   --  Hand-built AST / empty compilation set edges: Find_Local miss, Split_Callee, arity,
   --  native/intrinsic flag conflicts, version attribute, and duplicate usings.
   --  @param The_Test Unused fixture.
   procedure Test_Internal_Edges (The_Test : in out Fixture);

   --  while/for/do-while/repeat-until/forever lower to Block/Begin_Loop/Br/Br_If shapes.
   --  @param The_Test Unused fixture.
   procedure Test_Loop_Statements (The_Test : in out Fixture);

   --  Module procedure parameters lower to named LIR signature entries with mapped types.
   --  @param The_Test Unused fixture.
   procedure Test_Module_Procedure_Parameters (The_Test : in out Fixture);

   --  Multi-assignment A, B := 1, 2 lowers as const; Local_Set; const; Local_Set in order.
   --  @param The_Test Unused fixture.
   procedure Test_Multi_Assignment (The_Test : in out Fixture);

   --  Multi-return function body, call-expression multi-assign unpack, and statement Drop x n.
   --  @param The_Test Unused fixture.
   procedure Test_Multi_Returns_And_Call_Expressions
     (The_Test : in out Fixture);

   --  native("wasi", "native-print-integer") lowers to LIR Native_Flag + binding; unknown keys fail.
   --  @param The_Test Unused fixture.
   procedure Test_Native_Binding (The_Test : in out Fixture);

   --  Overloads select distinct Call targets; LIR names stay the source name.
   --  @param The_Test Unused fixture.
   procedure Test_Overload_Calls (The_Test : in out Fixture);

   --  Integer/float/boolean formals map to matching LIR Value_Type (boolean -> I32).
   --  @param The_Test Unused fixture.
   procedure Test_Parameter_Type_Mapping (The_Test : in out Fixture);

   --  Same-unit calls (integer + boolean literals) lower; unresolved calls are not an IR decision (Internal_Error).
   --  @param The_Test Unused fixture.
   procedure Test_Same_Unit_Calls (The_Test : in out Fixture);

   --  Single-statement procedure bodies lower; ordinary functions lower expression bodies onto the stack.
   --  @param The_Test Unused fixture.
   procedure Test_Statement_And_Function_Bodies (The_Test : in out Fixture);

   --  Value-yielding block/loop: result temps, stores, expression loads / statement drop, tuple unpack.
   --  @param The_Test Unused fixture.
   procedure Test_Value_Yielding_Blocks_Loops (The_Test : in out Fixture);

end Lovelace.Compiler.Tests.Ir_Generator;
