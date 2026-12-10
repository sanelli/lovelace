with Ada.Strings.Unbounded;

with AUnit.Assertions;

with Lovelace.Common.Source;
with Lovelace.Compiler.Ast;

package body Lovelace.Compiler.Tests.Ast is

   package Ast renames Lovelace.Compiler.Ast;
   package Source renames Lovelace.Common.Source;

   use type Ast.Statement_Kind;

   function Dummy_Span return Source.Source_Span
   is ((First => (Byte_Index => 1, Line => 1, Column => 1),
        Last  => (Byte_Index => 1, Line => 1, Column => 1)));

   function Name_Expr (Lexeme : String) return Ast.Expression
   is (Ast.Make_Name_Reference (Lexeme, Dummy_Span, Source.Absent_Filename));

   function Assign_Stmt (Target : String) return Ast.Statement
   is (Ast.Make_Assignment_Statement
         ((Target_Name => Ada.Strings.Unbounded.To_Unbounded_String (Target),
           Name_Span   => Dummy_Span,
           Filename    => Source.Absent_Filename,
           Value       =>
             Ast.Make_Integer_Literal
               ("1", Dummy_Span, Source.Absent_Filename))));

   procedure Test_If_Statement_Accessors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Elsifs    : Ast.Elsif_Sequence := Ast.Empty_Elsif_Sequence;
      No_Else   : Ast.Statement;
      With_Else : Ast.Statement;
   begin
      Ast.Append (Elsifs, Name_Expr ("E"), Assign_Stmt ("Y"));
      No_Else :=
        Ast.Make_If_Statement (Name_Expr ("C"), Assign_Stmt ("X"), Elsifs);
      AUnit.Assertions.Assert
        (Ast.Kind (No_Else) = Ast.If_Statement, "no-else kind");
      AUnit.Assertions.Assert (not Ast.Has_Else (No_Else), "no-else Has_Else");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Ast.If_Condition (No_Else).Lexeme)
         = "C",
         "no-else condition");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Assignment_Of (Ast.Then_Body (No_Else)).Target_Name)
         = "X",
         "no-else then");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Elsifs (No_Else)) = 1, "no-else elsif count");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Elsif_Condition (Ast.Elsifs (No_Else), 1).Lexeme)
         = "E",
         "no-else elsif cond");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Assignment_Of (Ast.Elsif_Body (Ast.Elsifs (No_Else), 1))
              .Target_Name)
         = "Y",
         "no-else elsif body");

      With_Else :=
        Ast.Make_If_Statement
          (Name_Expr ("C"),
           Assign_Stmt ("X"),
           Ast.Empty_Elsif_Sequence,
           Assign_Stmt ("Z"));
      AUnit.Assertions.Assert (Ast.Has_Else (With_Else), "with-else Has_Else");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Assignment_Of (Ast.Else_Body (With_Else)).Target_Name)
         = "Z",
         "with-else body");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Elsifs (With_Else)) = 0, "with-else no elsifs");
   end Test_If_Statement_Accessors;

   procedure Test_Null_Block_Accessors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Null_Block : Ast.Block;
   begin
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Locals (Null_Block)) = 0, "null locals empty");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Statements (Null_Block)) = 0,
         "null statements empty");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Usings (Null_Block)) = 0, "null usings empty");
   end Test_Null_Block_Accessors;

end Lovelace.Compiler.Tests.Ast;
