with AUnit.Test_Fixtures;

--  AUnit fixtures for Lovelace.Compiler.Ast accessors.

package Lovelace.Compiler.Tests.Ast is

   --  Fixture for AST accessor edge cases.
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   --  Array type, sized local, index expression, and indexed assignment target.
   --  @param The_Test Unused fixture.
   procedure Test_Array_Accessors (The_Test : in out Fixture);

   --  Make_Call_Expression stores callee name, span, and argument sequence.
   --  @param The_Test Unused fixture.
   procedure Test_Call_Expression_Accessors (The_Test : in out Fixture);

   --  Make_Cast_Expression stores target type and operand.
   --  @param The_Test Unused fixture.
   procedure Test_Cast_Expression_Accessors (The_Test : in out Fixture);

   --  Make_If_Expression stores condition, then/elsif/else value arms (else required).
   --  @param The_Test Unused fixture.
   procedure Test_If_Expression_Accessors (The_Test : in out Fixture);

   --  Make_If_Statement stores condition, then/elsif/else bodies; Has_Else reflects optional else.
   --  @param The_Test Unused fixture.
   procedure Test_If_Statement_Accessors (The_Test : in out Fixture);

   --  Parameter.Immutable defaults to False and stores True when set.
   --  @param The_Test Unused fixture.
   procedure Test_Immutable_Parameter (The_Test : in out Fixture);

   --  Make_* loop statements store kind, body, condition / for fields.
   --  @param The_Test Unused fixture.
   procedure Test_Loop_Statement_Accessors (The_Test : in out Fixture);

   --  Locals / Statements / Usings on a default (null) Block return empty sequences.
   --  @param The_Test Unused fixture.
   procedure Test_Null_Block_Accessors (The_Test : in out Fixture);

   --  Make_Result_Assignment_Statement / Make_Block_Expression / Make_Loop_Expression.
   --  @param The_Test Unused fixture.
   procedure Test_Result_And_Yielding_Accessors (The_Test : in out Fixture);

   --  Create_Subroutine Return_Types / Body_Expressions helpers and compat accessors.
   --  @param The_Test Unused fixture.
   procedure Test_Subroutine_Return_And_Body_Sequences
     (The_Test : in out Fixture);

end Lovelace.Compiler.Tests.Ast;
