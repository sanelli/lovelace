with AUnit.Test_Fixtures;

--  AUnit fixtures for Lovelace.Compiler.Parser.

package Lovelace.Compiler.Tests.Parser is

   --  Fixture for parser matrix tests.
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   --  Unsupported type sizes yield Unexpected_Token.
   --  @param The_Test Unused fixture.
   procedure Test_Bad_Type_Size (The_Test : in out Fixture);

   --  Boolean `and`/`or`/`and then`/`or else`/`not` precedence and forms.
   --  @param The_Test Unused fixture.
   procedure Test_Boolean_Expressions (The_Test : in out Fixture);

   --  `boolean` parameters and `true`/`false` call args parse; bad boolean spellings fail.
   --  @param The_Test Unused fixture.
   procedure Test_Boolean_Type (The_Test : in out Fixture);

   --  Canonical module Empty is end.
   --  @param The_Test Unused fixture.
   procedure Test_Canonical_Module (The_Test : in out Fixture);

   --  Canonical multiline program Hello is begin end.
   --  @param The_Test Unused fixture.
   procedure Test_Canonical_Multiline (The_Test : in out Fixture);

   --  `{ ... }` comments in program/module sources parse like the comment-free forms.
   --  @param The_Test Unused fixture.
   procedure Test_Comments (The_Test : in out Fixture);

   --  `declare` locals, nested blocks, clashes, empty declare, emoji names.
   --  @param The_Test Unused fixture.
   procedure Test_Declare_Locals (The_Test : in out Fixture);

   --  Dotted module name Foo.Bar is one qualified identifier.
   --  @param The_Test Unused fixture.
   procedure Test_Dotted_Module_Name (The_Test : in out Fixture);

   --  Duplicate parameter names yield Name_Clash.
   --  @param The_Test Unused fixture.
   procedure Test_Duplicate_Parameter (The_Test : in out Fixture);

   --  Empty token list yields Unexpected_End_Of_Input.
   --  @param The_Test Unused fixture.
   procedure Test_Empty_Tokens (The_Test : in out Fixture);

   --  end; after end is Unexpected_Token (Full_Stop required).
   --  @param The_Test Unused fixture.
   procedure Test_End_Semicolon (The_Test : in out Fixture);

   --  export procedure sets Export_Flag; plain procedure does not; lone export fails.
   --  @param The_Test Unused fixture.
   procedure Test_Export_Procedure (The_Test : in out Fixture);

   --  Duplicate procedure names in the active flavor path yield Name_Clash.
   --  @param The_Test Unused fixture.
   procedure Test_Flavor_Active_Clash (The_Test : in out Fixture);

   --  Same procedure name in mutually exclusive arms succeeds.
   --  @param The_Test Unused fixture.
   procedure Test_Flavor_Exclusive_Names (The_Test : in out Fixture);

   --  Syntax error in an inactive arm still fails parse.
   --  @param The_Test Unused fixture.
   procedure Test_Flavor_Inactive_Syntax_Error (The_Test : in out Fixture);

   --  `#if $flavor = "nope"` yields Invalid_Flavor_Condition.
   --  @param The_Test Unused fixture.
   procedure Test_Flavor_Invalid_Condition (The_Test : in out Fixture);

   --  Flavor.Name returns wasi/native/web for each Flavor literal.
   --  @param The_Test Unused fixture.
   procedure Test_Flavor_Names (The_Test : in out Fixture);

   --  Nested `#if` keeps only the active nested arm.
   --  @param The_Test Unused fixture.
   procedure Test_Flavor_Nested (The_Test : in out Fixture);

   --  `#if` inside a procedure body is Unexpected_Token.
   --  @param The_Test Unused fixture.
   procedure Test_Flavor_Placement_In_Procedure (The_Test : in out Fixture);

   --  `#if` in a program unit is Unexpected_Token.
   --  @param The_Test Unused fixture.
   procedure Test_Flavor_Placement_In_Program (The_Test : in out Fixture);

   --  Same source with wasi/native/web yields different surviving procedures.
   --  @param The_Test Unused fixture.
   procedure Test_Flavor_Selection (The_Test : in out Fixture);

   --  Unicode and @-prefixed identifiers name module and subroutine.
   --  @param The_Test Unused fixture.
   procedure Test_Identifier_Names (The_Test : in out Fixture);

   --  Leading usings before program/module; placement and clash failures.
   --  @param The_Test Unused fixture.
   procedure Test_Using_Declarations (The_Test : in out Fixture);

   --  `import` as a declaration introducer fails as Unexpected_Token (ordinary identifier).
   --  @param The_Test Unused fixture.
   procedure Test_Obsolete_Import (The_Test : in out Fixture);

   --  Same name + same parameter types -> Name_Clash; different parameter types -> OK.
   --  @param The_Test Unused fixture.
   procedure Test_Overload_Signatures (The_Test : in out Fixture);

   --  Block usings with declare/nesting, clashes, and sibling reuse.
   --  @param The_Test Unused fixture.
   procedure Test_Block_Usings (The_Test : in out Fixture);

   --  Arithmetic expression trees: precedence, parentheses, unary, mod/rem, errors.
   --  @param The_Test Unused fixture.
   procedure Test_Arithmetic_Expressions (The_Test : in out Fixture);

   --  Array types, sized locals, unsized params, VARIABLE[INDEX], indexed assignment.
   --  @param The_Test Unused fixture.
   procedure Test_Array_Syntax (The_Test : in out Fixture);

   --  Relational / spaceship / between expression trees, precedence, and non-associativity.
   --  @param The_Test Unused fixture.
   procedure Test_Comparison_Expressions (The_Test : in out Fixture);

   --  `Name := expression;` and identifier call arguments.
   --  @param The_Test Unused fixture.
   procedure Test_Assignment_Statements (The_Test : in out Fixture);

   --  module with begin is Unexpected_Token (no begin in module_unit).
   --  @param The_Test Unused fixture.
   procedure Test_Module_Begin_Rejected (The_Test : in out Fixture);

   --  Module (identifier) as first keyword fails.
   --  @param The_Test Unused fixture.
   procedure Test_Module_Keyword_Case (The_Test : in out Fixture);

   --  Module with a multi-parameter empty procedure parses successfully.
   --  @param The_Test Unused fixture.
   procedure Test_Module_Procedure (The_Test : in out Fixture);

   --  `@intrinsic` / `@native("...","...")` procedure headers; reject obsolete `native(...)` / bad forms.
   --  @param The_Test Unused fixture.
   procedure Test_Native_Procedure (The_Test : in out Fixture);

   --  `cast<TYPE>(EXPR)` at unary precedence: `*`, unary `-`, nested cast; parse errors.
   --  @param The_Test Unused fixture.
   procedure Test_Cast_Expressions (The_Test : in out Fixture);

   --  `if` / `then` / `elsif` / `else` expressions: required else, elsif, nesting, paren under or.
   --  @param The_Test Unused fixture.
   procedure Test_If_Expressions (The_Test : in out Fixture);

   --  `if` / `then` / `elsif` / `else` statements: optional else, nesting binds innermost, errors.
   --  @param The_Test Unused fixture.
   procedure Test_If_Statements (The_Test : in out Fixture);

   --  `NAME : immutable TYPE` stores Immutable; `immutable` subroutine headers -> LV00047.
   --  @param The_Test Unused fixture.
   procedure Test_Immutable_Parameters (The_Test : in out Fixture);

   --  Trailing dot in a qualified name is Unexpected_Token or end of input.
   --  @param The_Test Unused fixture.
   procedure Test_Module_Trailing_Dot (The_Test : in out Fixture);

   --  Spaced module forms parse the same empty Module_Unit.
   --  @param The_Test Unused fixture.
   procedure Test_Module_Whitespace (The_Test : in out Fixture);

   --  Qualified calls with integer literal args in program/module bodies; failures.
   --  @param The_Test Unused fixture.
   procedure Test_Qualified_Calls (The_Test : in out Fixture);

   --  Trailing tokens and Program (identifier) as keyword fail.
   --  @param The_Test Unused fixture.
   procedure Test_Trailing_And_Keyword_Case (The_Test : in out Fixture);

   --  Glued and heavily spaced one-line program forms parse the same.
   --  @param The_Test Unused fixture.
   procedure Test_Whitespace_Variants (The_Test : in out Fixture);

   --  Wrong order and incomplete units fail.
   --  @param The_Test Unused fixture.
   procedure Test_Wrong_Order_And_Incomplete (The_Test : in out Fixture);

   --  Call statements: empty argument list, missing punctuation, bad arguments, end of input.
   --  Call arguments may be arithmetic, comparison, or boolean expressions.
   --  @param The_Test Unused fixture.
   procedure Test_Call_Expression_Actuals (The_Test : in out Fixture);

   --  @param The_Test Unused fixture.
   procedure Test_Call_Syntax_Errors (The_Test : in out Fixture);

   --  Malformed `declare` parts and nested blocks fail with token or end-of-input errors.
   --  @param The_Test Unused fixture.
   procedure Test_Declare_Syntax_Errors (The_Test : in out Fixture);

   --  Unexpected integer, float, and string literals are described in the error detail.
   --  @param The_Test Unused fixture.
   procedure Test_Describe_Literal_Tokens (The_Test : in out Fixture);

   --  Malformed `#if` / `#elsif` / `#else` / `#end` forms and inactive stub arms.
   --  @param The_Test Unused fixture.
   procedure Test_Flavor_Syntax_Errors (The_Test : in out Fixture);

   --  Truncated units, procedures, types, native bindings, and `@version` attributes.
   --  @param The_Test Unused fixture.
   procedure Test_Incomplete_Input (The_Test : in out Fixture);

   --  `is` structure: reject old headers; program-local; LV00036; functions; no shadowing.
   --  @param The_Test Unused fixture.
   procedure Test_Is_Structure (The_Test : in out Fixture);

   --  Loop statements: while/for/do-while/repeat-until/forever; for with/without step.
   --  @param The_Test Unused fixture.
   procedure Test_Loop_Statements (The_Test : in out Fixture);

   --  Multi-value `returns`, multi-expr `is` bodies, and call expressions as primaries.
   --  @param The_Test Unused fixture.
   procedure Test_Multi_Returns_And_Call_Expressions (The_Test : in out Fixture);

   --  Parameter, procedure, local, and block-using names that clash with enclosing names.
   --  @param The_Test Unused fixture.
   procedure Test_Name_Clashes (The_Test : in out Fixture);

   --  Malformed `@native` and `@intrinsic` markers and stub signatures.
   --  @param The_Test Unused fixture.
   procedure Test_Native_Syntax_Errors (The_Test : in out Fixture);

   --  Malformed procedure headers, parameter groups, and procedure bodies.
   --  @param The_Test Unused fixture.
   procedure Test_Procedure_Syntax_Errors (The_Test : in out Fixture);

   --  Bare `:=` result assignments (single / multi, nested, top-level, loop body) and single-RHS unpack.
   --  @param The_Test Unused fixture.
   procedure Test_Result_Assignments (The_Test : in out Fixture);

   --  Block and loop expressions as RHS / function body; shared `;` after a loop expression.
   --  @param The_Test Unused fixture.
   procedure Test_Value_Yielding_Expressions (The_Test : in out Fixture);

   --  Integer and float size clauses and malformed type names.
   --  @param The_Test Unused fixture.
   procedure Test_Type_Syntax_Errors (The_Test : in out Fixture);

   --  `@version` attribute success and failure forms.
   --  @param The_Test Unused fixture.
   procedure Test_Version_Attribute (The_Test : in out Fixture);

   --  A version string token without quote characters keeps its lexeme as the version text.
   --  @param The_Test Unused fixture.
   procedure Test_Version_Unquoted_String (The_Test : in out Fixture);

end Lovelace.Compiler.Tests.Parser;
