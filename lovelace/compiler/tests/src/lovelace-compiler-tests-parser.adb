with Ada.Strings.Unbounded;
with AUnit.Assertions;

with Lovelace.Compiler.Ast;
with Lovelace.Compiler.Flavor;
with Lovelace.Compiler.Parser;
with Lovelace.Compiler.Tests.Support;
with Lovelace.Compiler.Tokens;
with Lovelace.Compiler.Types;

package body Lovelace.Compiler.Tests.Parser is

   use type Lovelace.Compiler.Ast.Binary_Operator;
   use type Lovelace.Compiler.Ast.Expression_Kind;
   use type Lovelace.Compiler.Ast.Loop_Kind;
   use type Lovelace.Compiler.Ast.Statement_Kind;
   use type Lovelace.Compiler.Ast.Unary_Operator;
   use type Lovelace.Compiler.Ast.Unit_Kind;
   use type Lovelace.Compiler.Parser.Parser_Error_Code;
   use type Lovelace.Compiler.Types.Float_Size;
   use type Lovelace.Compiler.Types.Integer_Size;
   use type Lovelace.Compiler.Types.Signedness;
   use type Lovelace.Compiler.Types.Type_Kind;

   package Compiler_Parser renames Lovelace.Compiler.Parser;

   procedure Assert_Empty_Module
     (The_Module : Ast.Module; Expected_Name : String; Message : String);
   --  Assert Module_Unit with Expected_Name and zero subroutines.

   procedure Assert_Entrypoint_Module
     (The_Module : Ast.Module; Expected_Name : String; Message : String);
   --  Assert Program_Unit with one entrypoint+export subroutine named Expected_Name.

   procedure Assert_Parse_Detail
     (Source_Text     : String;
      Expected_Code   : Compiler_Parser.Parser_Error_Code;
      Expected_Detail : String;
      Message         : String);
   --  Assert Source_Text fails with exactly one error carrying Expected_Code and Expected_Detail.

   procedure Assert_Parse_Error
     (Source_Text   : String;
      Expected_Code : Compiler_Parser.Parser_Error_Code;
      Message       : String;
      Active_Flavor : Flavor.Flavor := Flavor.Default);
   --  Assert Source_Text fails with exactly one error carrying Expected_Code.

   procedure Assert_Empty_Module
     (The_Module : Ast.Module; Expected_Name : String; Message : String) is
   begin
      AUnit.Assertions.Assert
        (Ast.Kind (The_Module) = Ast.Module_Unit, Message & ": module unit");
      AUnit.Assertions.Assert
        (Ast.Name (The_Module) = Expected_Name, Message & ": module name");
      AUnit.Assertions.Assert
        (Ast.Using_Count (The_Module) = 0, Message & ": no usings");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (The_Module) = 0, Message & ": no subroutines");
      AUnit.Assertions.Assert
        (Ast.Span (The_Module).Last.Byte_Index
         >= Ast.Span (The_Module).First.Byte_Index,
         Message & ": unit span bounds");
   end Assert_Empty_Module;

   procedure Assert_Entrypoint_Module
     (The_Module : Ast.Module; Expected_Name : String; Message : String) is
   begin
      AUnit.Assertions.Assert
        (Ast.Kind (The_Module) = Ast.Program_Unit, Message & ": program unit");
      AUnit.Assertions.Assert
        (Ast.Name (The_Module) = Expected_Name, Message & ": module name");
      AUnit.Assertions.Assert
        (Ast.Using_Count (The_Module) = 0, Message & ": no usings");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (The_Module) = 1, Message & ": one subroutine");
      declare
         The_Subroutine : constant Ast.Subroutine :=
           Ast.Get_Subroutine (The_Module, 1);
         Flags          : constant Ast.Subroutine_Flags :=
           Ast.Get_Flags (The_Subroutine);
         Return_Type    : constant Types.Type_Expression :=
           Ast.Return_Type (The_Subroutine);
      begin
         AUnit.Assertions.Assert
           (Ast.Name (The_Subroutine) = Expected_Name,
            Message & ": subroutine name");
         AUnit.Assertions.Assert
           (Ast.Full_Name (The_Subroutine)
            = Expected_Name & "." & Expected_Name,
            Message & ": full name");
         AUnit.Assertions.Assert
           (Return_Type.Kind = Types.Unit, Message & ": return Unit");
         AUnit.Assertions.Assert
           (Ast.Has_Export (Flags), Message & ": export");
         AUnit.Assertions.Assert
           (Ast.Has_Entrypoint (Flags), Message & ": entrypoint");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Statements (Ast.Get_Body (The_Subroutine))) = 0,
            Message & ": empty body");
         AUnit.Assertions.Assert
           (Ast.Span (The_Module).Last.Byte_Index
            >= Ast.Span (The_Module).First.Byte_Index,
            Message & ": unit span bounds");
      end;
   end Assert_Entrypoint_Module;

   procedure Assert_Parse_Detail
     (Source_Text     : String;
      Expected_Code   : Compiler_Parser.Parser_Error_Code;
      Expected_Detail : String;
      Message         : String)
   is
      Errors : constant Compiler_Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse (Source_Text, Message);
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, Message);
      Support.Assert_Parser_Error_Code
        (Errors, 1, Expected_Code, Message & " code");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Compiler_Parser.Element (Errors, 1).Detail)
         = Expected_Detail,
         Message & ": detail");
   end Assert_Parse_Detail;

   procedure Assert_Parse_Error
     (Source_Text   : String;
      Expected_Code : Compiler_Parser.Parser_Error_Code;
      Message       : String;
      Active_Flavor : Flavor.Flavor := Flavor.Default)
   is
      Errors : constant Compiler_Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse (Source_Text, Message, Active_Flavor);
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, Message);
      Support.Assert_Parser_Error_Code
        (Errors, 1, Expected_Code, Message & " code");
   end Assert_Parse_Error;

   procedure Test_Arithmetic_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      function Assignment_Rhs
        (Source_Text : String; Message : String) return Ast.Expression;
      --  Parse Source_Text and return the sole assignment RHS.

      function Assignment_Rhs
        (Source_Text : String; Message : String) return Ast.Expression
      is
         The_Module : constant Ast.Module :=
           Support.Must_Parse (Source_Text, Message);
         Statements : constant Ast.Statement_Sequence :=
           Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (The_Module, 1)));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Statements) = 1, Message & ": one statement");
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Element (Statements, 1)) = Ast.Assignment,
            Message & ": assignment");
         return
           Ast.Element
             (Ast.Assignment_Of (Ast.Element (Statements, 1)).Values, 1);
      end Assignment_Rhs;

      Precedence : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare X : integer; begin X := 1+2*3; end.",
           "precedence");
      Parens     : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare X : integer; begin X := (1+2)*3; end.",
           "parens");
      Unary_Name : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare X, Y : integer; begin X := -Y; end.",
           "unary");
      Mod_Expr   : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare X, A, B : integer; begin X := A mod B; end.",
           "mod");
      Rem_Expr   : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare X, A, B : integer; begin X := A rem B; end.",
           "rem");
      Chain      : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare X : integer; begin X := 1-2-3; end.",
           "left assoc");
      Missing_Op : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is declare X : integer; begin X := 1+; end.",
           "missing operand");
      Open_Paren : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is declare X : integer; begin X := (1+2; end.",
           "unclosed paren");
   begin
      AUnit.Assertions.Assert
        (Precedence.Kind = Ast.Binary_Expression, "precedence: binary root");
      AUnit.Assertions.Assert
        (Precedence.Binary_Op = Ast.Add, "precedence: + at root");
      AUnit.Assertions.Assert
        (Precedence.Left.all.Kind = Ast.Integer_Literal,
         "precedence: left leaf");
      AUnit.Assertions.Assert
        (Precedence.Right.all.Kind = Ast.Binary_Expression,
         "precedence: right binary");
      AUnit.Assertions.Assert
        (Precedence.Right.all.Binary_Op = Ast.Multiply,
         "precedence: * binds tighter");

      AUnit.Assertions.Assert
        (Parens.Kind = Ast.Binary_Expression, "parens: binary root");
      AUnit.Assertions.Assert
        (Parens.Binary_Op = Ast.Multiply, "parens: * at root");
      AUnit.Assertions.Assert
        (Parens.Left.all.Kind = Ast.Group_Expression, "parens: grouped left");
      AUnit.Assertions.Assert
        (Parens.Left.all.Operand.all.Kind = Ast.Binary_Expression,
         "parens: inner +");
      AUnit.Assertions.Assert
        (Parens.Left.all.Operand.all.Binary_Op = Ast.Add, "parens: inner add");

      AUnit.Assertions.Assert
        (Unary_Name.Kind = Ast.Unary_Expression, "unary: root");
      AUnit.Assertions.Assert
        (Unary_Name.Unary_Op = Ast.Unary_Minus, "unary: minus");
      AUnit.Assertions.Assert
        (Unary_Name.Operand.all.Kind = Ast.Name_Reference,
         "unary: name operand");

      AUnit.Assertions.Assert
        (Mod_Expr.Kind = Ast.Binary_Expression, "mod: binary");
      AUnit.Assertions.Assert (Mod_Expr.Binary_Op = Ast.Modulo, "mod: op");
      AUnit.Assertions.Assert
        (Rem_Expr.Kind = Ast.Binary_Expression, "rem: binary");
      AUnit.Assertions.Assert (Rem_Expr.Binary_Op = Ast.Remainder, "rem: op");

      AUnit.Assertions.Assert
        (Chain.Kind = Ast.Binary_Expression, "assoc: binary root");
      AUnit.Assertions.Assert
        (Chain.Binary_Op = Ast.Subtract, "assoc: outer -");
      AUnit.Assertions.Assert
        (Chain.Left.all.Kind = Ast.Binary_Expression, "assoc: left binary");
      AUnit.Assertions.Assert
        (Chain.Left.all.Binary_Op = Ast.Subtract, "assoc: left-assoc -");

      Support.Assert_Parser_Error_Count (Missing_Op, 1, "missing operand");
      Support.Assert_Parser_Error_Code
        (Missing_Op,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "missing operand code");
      Support.Assert_Parser_Error_Count (Open_Paren, 1, "unclosed paren");
      Support.Assert_Parser_Error_Code
        (Open_Paren,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "unclosed paren code");
   end Test_Arithmetic_Expressions;

   procedure Test_Array_Syntax (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Local_Source      : constant String :=
        "program P is declare A, B : array<integer>[4]; U : array<boolean>;"
        & " begin A[0] := 1; B[1] := A[0]; end.";
      Param_Source      : constant String :=
        "module M is procedure Take(V : array<unsigned integer<8>>) is begin"
        & " end; end.";
      Nested_Source     : constant String :=
        "program P is begin declare Inner : array<float<32>>[2]; begin"
        & " Inner[0] := 1; end; end.";
      Multi_Source      : constant String :=
        "program P is declare A : array<integer>[2]; X : integer; begin"
        & " A[0], X := 1, 2; end.";
      Local_Mod         : constant Ast.Module :=
        Support.Must_Parse (Local_Source, "array locals");
      Param_Mod         : constant Ast.Module :=
        Support.Must_Parse (Param_Source, "array param");
      Nested_Mod        : constant Ast.Module :=
        Support.Must_Parse (Nested_Source, "nested array local");
      Multi_Mod         : constant Ast.Module :=
        Support.Must_Parse (Multi_Source, "indexed multi-assign");
      Sized_Param       :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module M is procedure Bad(V : array<integer>[4]) is begin"
             & " end; end.",
             "sized array param");
      Empty_Brackets    :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A : array<integer>[]; begin end.",
             "empty array brackets");
      Missing_Close     :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A : array<integer>[4; begin end.",
             "missing array size bracket");
      Missing_Index     :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A : array<integer>[2]; begin A[0 := 1;"
             & " end.",
             "missing index bracket");
      Nested_Index      :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A : array<integer>[2]; begin A[0][1] :="
             & " 1; end.",
             "nested index");
      Nested_Type       :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A : array<array<integer>>[2]; begin end.",
             "nested array type");
      Nested_Expr       :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A : array<integer>[2]; X : integer; begin"
             & " X := A[0][1]; end.",
             "nested index expression");
      Sized_Scalar      :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A : integer[2]; begin end.",
             "sized scalar local");
      Cast_Array_Size   :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare X : integer; begin"
             & " X := cast<array<integer>[2]>(1); end.",
             "cast array size suffix");
      Return_Array_Size :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module M is function F() returns array<integer>[2] is 1; end.",
             "return array size suffix");
      Returns_Eof       :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module M is function F(X : integer) returns integer",
             "returns at end of input");
      Missing_Less      :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A : array integer>[2]; begin end.",
             "array type missing <");
      Missing_Greater   :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A : array<integer[2]; begin end.",
             "array type missing >");
      Bad_Element       :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A : array<+]>[2]; begin end.",
             "array type bad element");
   begin
      declare
         Locals : constant Ast.Local_Sequence :=
           Ast.Locals (Ast.Get_Body (Ast.Get_Subroutine (Local_Mod, 1)));
         Stmts  : constant Ast.Statement_Sequence :=
           Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (Local_Mod, 1)));
         First  : constant Ast.Local_Variable := Ast.Element (Locals, 1);
         Second : constant Ast.Local_Variable := Ast.Element (Locals, 2);
         Third  : constant Ast.Local_Variable := Ast.Element (Locals, 3);
         Store  : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of (Ast.Element (Stmts, 1));
         Load   : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of (Ast.Element (Stmts, 2));
         Lhs    : constant Ast.Assignment_Target :=
           Ast.Element (Store.Targets, 1);
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Locals) = 3, "array local count");
         AUnit.Assertions.Assert
           (First.Parameter_Type.Kind = Types.Array_Kind, "A array kind");
         AUnit.Assertions.Assert
           (Types.Array_Element (First.Parameter_Type).Kind
            = Types.Integer_Kind,
            "A element integer");
         AUnit.Assertions.Assert (First.Size.Present, "A sized");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String (First.Size.Value.Lexeme) = "4",
            "A size 4");
         AUnit.Assertions.Assert (Second.Size.Present, "B shares size");
         AUnit.Assertions.Assert
           (Third.Parameter_Type.Kind = Types.Array_Kind, "U unsized array");
         AUnit.Assertions.Assert (not Third.Size.Present, "U has no size");
         AUnit.Assertions.Assert (Lhs.Index.Present, "indexed lhs");
         AUnit.Assertions.Assert
           (Ast.Element (Store.Values, 1).Kind = Ast.Integer_Literal,
            "store rhs literal");
         AUnit.Assertions.Assert
           (Ast.Element (Load.Values, 1).Kind = Ast.Index_Expression,
            "load rhs index");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Load.Values, 1).Lexeme)
            = "A",
            "load rhs name");
      end;

      declare
         Formals : constant Ast.Parameter_Sequence :=
           Ast.Parameters (Ast.Get_Subroutine (Param_Mod, 1));
         Formal  : constant Ast.Parameter := Ast.Element (Formals, 1);
      begin
         AUnit.Assertions.Assert
           (Formal.Parameter_Type.Kind = Types.Array_Kind, "param array");
         AUnit.Assertions.Assert
           (Types.Array_Element (Formal.Parameter_Type).Kind
            = Types.Integer_Kind,
            "param element integer");
         AUnit.Assertions.Assert
           (Types.Array_Element (Formal.Parameter_Type).The_Signedness
            = Types.Unsigned,
            "param unsigned element");
      end;

      declare
         Outer : constant Ast.Statement_Sequence :=
           Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (Nested_Mod, 1)));
         Inner : constant Ast.Local_Sequence :=
           Ast.Locals (Ast.Block_Of (Ast.Element (Outer, 1)));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Inner) = 1, "nested array local");
         AUnit.Assertions.Assert
           (Ast.Element (Inner, 1).Size.Present, "nested sized");
      end;

      declare
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of
             (Ast.Element
                (Ast.Statements
                   (Ast.Get_Body (Ast.Get_Subroutine (Multi_Mod, 1))),
                 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Assign.Targets) = 2, "multi lhs count");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Targets, 1).Index.Present,
            "multi indexed lhs");
         AUnit.Assertions.Assert
           (not Ast.Element (Assign.Targets, 2).Index.Present,
            "multi scalar lhs");
      end;

      Support.Assert_Parser_Error_Count (Sized_Param, 1, "sized param");
      Support.Assert_Parser_Error_Code
        (Sized_Param,
         1,
         Lovelace.Compiler.Parser.Illegal_Array_Declaration,
         "sized param code");
      Support.Assert_Parser_Error_Count (Empty_Brackets, 1, "empty brackets");
      Support.Assert_Parser_Error_Code
        (Empty_Brackets,
         1,
         Lovelace.Compiler.Parser.Illegal_Array_Declaration,
         "empty brackets code");
      Support.Assert_Parser_Error_Count (Missing_Close, 1, "missing size ]");
      Support.Assert_Parser_Error_Code
        (Missing_Close,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "missing size ] code");
      Support.Assert_Parser_Error_Count (Missing_Index, 1, "missing index ]");
      Support.Assert_Parser_Error_Count (Nested_Index, 1, "nested index");
      Support.Assert_Parser_Error_Count (Nested_Type, 1, "nested array type");
      Support.Assert_Parser_Error_Code
        (Nested_Type,
         1,
         Lovelace.Compiler.Parser.Illegal_Array_Declaration,
         "nested array type code");
      Support.Assert_Parser_Error_Count
        (Nested_Expr, 1, "nested index expression");
      Support.Assert_Parser_Error_Count (Sized_Scalar, 1, "sized scalar");
      Support.Assert_Parser_Error_Count
        (Cast_Array_Size, 1, "cast array size");
      Support.Assert_Parser_Error_Count
        (Return_Array_Size, 1, "return array size");
      Support.Assert_Parser_Error_Count (Returns_Eof, 1, "returns eof");
      Support.Assert_Parser_Error_Count (Missing_Less, 1, "array missing <");
      Support.Assert_Parser_Error_Count
        (Missing_Greater, 1, "array missing >");
      Support.Assert_Parser_Error_Count (Bad_Element, 1, "array bad element");
   end Test_Array_Syntax;

   procedure Test_Assignment_Statements (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text  : constant String :=
        "program P is declare X, Y : integer; F : boolean; begin X := 42; F :="
        & " true; Y := X; Lib.Put(X, 7, false); end.";
      The_Module   : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "assignments");
      Missing_Rhs  : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is declare X : integer; begin X := ; end.",
           "assignment missing rhs");
      Missing_Semi : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is declare X : integer; begin X := 1 end.",
           "assignment missing semicolon");
   begin
      declare
         Statements : constant Ast.Statement_Sequence :=
           Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (The_Module, 1)));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Statements) = 4, "assignments: statement count");
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Element (Statements, 1)) = Ast.Assignment,
            "assignments: first kind");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element
                 (Ast.Assignment_Of (Ast.Element (Statements, 1)).Targets, 1)
                 .Name)
            = "X",
            "assignments: first target");
         AUnit.Assertions.Assert
           (Ast.Length
              (Ast.Assignment_Of (Ast.Element (Statements, 1)).Targets)
            = 1,
            "assignments: single lhs");
         AUnit.Assertions.Assert
           (Ast.Element
              (Ast.Assignment_Of (Ast.Element (Statements, 1)).Values, 1)
              .Kind
            = Ast.Integer_Literal,
            "assignments: integer rhs");
         AUnit.Assertions.Assert
           (Ast.Element
              (Ast.Assignment_Of (Ast.Element (Statements, 2)).Values, 1)
              .Kind
            = Ast.Boolean_Literal,
            "assignments: boolean rhs");
         AUnit.Assertions.Assert
           (Ast.Element
              (Ast.Assignment_Of (Ast.Element (Statements, 3)).Values, 1)
              .Kind
            = Ast.Name_Reference,
            "assignments: name rhs");
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Element (Statements, 4)) = Ast.Call,
            "assignments: call kind");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Call_Of (Ast.Element (Statements, 4)).Arguments)
            = 3,
            "assignments: call args");
         AUnit.Assertions.Assert
           (Ast.Element
              (Ast.Call_Of (Ast.Element (Statements, 4)).Arguments, 1)
              .Kind
            = Ast.Name_Reference,
            "assignments: name argument");
      end;

      Support.Assert_Parser_Error_Count
        (Missing_Rhs, 1, "assignment missing rhs");
      Support.Assert_Parser_Error_Code
        (Missing_Rhs,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "assignment missing rhs code");
      Support.Assert_Parser_Error_Count
        (Missing_Semi, 1, "assignment missing semicolon");
      Support.Assert_Parser_Error_Code
        (Missing_Semi,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "assignment missing semicolon code");

      declare
         Multi_Source : constant String :=
           "program P is declare A, B, C : integer; begin A, B := 1, 2; C, C := 3, 4; end.";
         Multi_Module : constant Ast.Module :=
           Support.Must_Parse (Multi_Source, "multi-assign");
         Statements   : constant Ast.Statement_Sequence :=
           Ast.Statements
             (Ast.Get_Body (Ast.Get_Subroutine (Multi_Module, 1)));
         First        : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of (Ast.Element (Statements, 1));
         Second       : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of (Ast.Element (Statements, 2));
         Mismatch     :
           constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
             Support.Must_Fail_Parse
               ("program P is declare A, B, C : integer; begin A, B, C := 1, 2; end.",
                "multi-assign arity");
         Too_Many_Rhs :
           constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
             Support.Must_Fail_Parse
               ("program P is declare A : integer; begin A := 1, 2; end.",
                "multi-assign extra rhs");
      begin
         AUnit.Assertions.Assert
           (Ast.Length (First.Targets) = 2, "multi-assign: lhs count");
         AUnit.Assertions.Assert
           (Ast.Length (First.Values) = 2, "multi-assign: rhs count");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (First.Targets, 1).Name)
            = "A",
            "multi-assign: A");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (First.Targets, 2).Name)
            = "B",
            "multi-assign: B");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (First.Values, 1).Lexeme)
            = "1",
            "multi-assign: 1");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (First.Values, 2).Lexeme)
            = "2",
            "multi-assign: 2");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Second.Targets, 1).Name)
            = "C",
            "multi-assign: dup C1");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Second.Targets, 2).Name)
            = "C",
            "multi-assign: dup C2");

         Support.Assert_Parser_Error_Count (Mismatch, 1, "multi-assign arity");
         Support.Assert_Parser_Error_Code
           (Mismatch,
            1,
            Lovelace.Compiler.Parser.Assignment_Arity_Mismatch,
            "multi-assign arity code");
         Support.Assert_Parser_Error_Count
           (Too_Many_Rhs, 1, "multi-assign extra rhs");
         Support.Assert_Parser_Error_Code
           (Too_Many_Rhs,
            1,
            Lovelace.Compiler.Parser.Assignment_Arity_Mismatch,
            "multi-assign extra rhs code");
      end;
   end Test_Assignment_Statements;

   procedure Test_Bad_Type_Size (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Float_16 : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure P(x : float<16>) is begin end; end.",
           "float 16");
      Int_128  : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure P(x : integer<128>) is begin end; end.",
           "integer 128");
   begin
      Support.Assert_Parser_Error_Count (Float_16, 1, "float 16");
      Support.Assert_Parser_Error_Code
        (Float_16,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "float 16 code");
      Support.Assert_Parser_Error_Count (Int_128, 1, "integer 128");
      Support.Assert_Parser_Error_Code
        (Int_128,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "integer 128 code");
   end Test_Bad_Type_Size;

   procedure Test_Block_Usings (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Nested_Source   : constant String :=
        "using A;"
        & ASCII.LF
        & "program P is"
        & ASCII.LF
        & "using B;"
        & ASCII.LF
        & "declare X : integer; begin"
        & ASCII.LF
        & "   using C; declare Y : integer; begin"
        & ASCII.LF
        & "      Y := 1;"
        & ASCII.LF
        & "   end;"
        & ASCII.LF
        & "end.";
      Sibling_Source  : constant String :=
        "program P is begin using Lib; begin end; using Lib; begin end; end.";
      Proc_Source     : constant String :=
        "using A; module M is procedure Run() is using B; begin using C; begin end; end; end.";
      Nested_Module   : constant Ast.Module :=
        Support.Must_Parse (Nested_Source, "nested using + declare");
      Sibling_Module  : constant Ast.Module :=
        Support.Must_Parse (Sibling_Source, "sibling blocks");
      Proc_Module     : constant Ast.Module :=
        Support.Must_Parse (Proc_Source, "procedure block usings");
      Nested_Visible  :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is using Lib; begin using Lib; begin end; end.",
             "nested using of visible module");
      Unit_Visible    :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("using Lib; program P is using Lib; begin end.",
             "block using of unit using");
      Proc_Visible    :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("using Lib; module M is procedure Run() is using Lib;"
             & " begin end; end.",
             "procedure block using of unit using");
      Duplicate_Block :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is using Lib; using Lib; begin end.",
             "duplicate block using");
      Self_Block      :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is using P; begin end.", "self block using");
      Local_Clash     :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is using Lib; declare Lib : integer; begin end.",
             "local named like using");
   begin
      declare
         Prog_Block : constant Ast.Block :=
           Ast.Get_Body (Ast.Get_Subroutine (Nested_Module, 1));
         Inner      : constant Ast.Block :=
           Ast.Block_Of (Ast.Element (Ast.Statements (Prog_Block), 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Using_Count (Nested_Module) = 1, "nested: unit using count");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Usings (Prog_Block)) = 1,
            "nested: outer block using count");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Ast.Usings (Prog_Block), 1).Module_Name)
            = "B",
            "nested: outer block using name");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Locals (Prog_Block)) = 1, "nested: outer local");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Usings (Inner)) = 1, "nested: inner using count");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Ast.Usings (Inner), 1).Module_Name)
            = "C",
            "nested: inner using name");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Locals (Inner)) = 1, "nested: inner local");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Statements (Inner)) = 1,
            "nested: inner statement");
      end;

      declare
         Statements : constant Ast.Statement_Sequence :=
           Ast.Statements
             (Ast.Get_Body (Ast.Get_Subroutine (Sibling_Module, 1)));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Statements) = 2, "sibling: two nested blocks");
         AUnit.Assertions.Assert
           (Ast.Length
              (Ast.Usings (Ast.Block_Of (Ast.Element (Statements, 1))))
            = 1,
            "sibling: first using");
         AUnit.Assertions.Assert
           (Ast.Length
              (Ast.Usings (Ast.Block_Of (Ast.Element (Statements, 2))))
            = 1,
            "sibling: second using");
      end;

      AUnit.Assertions.Assert
        (Ast.Length
           (Ast.Usings (Ast.Get_Body (Ast.Get_Subroutine (Proc_Module, 1))))
         = 1,
         "procedure block using");

      Support.Assert_Parser_Error_Count
        (Nested_Visible, 1, "nested using of visible module");
      Support.Assert_Parser_Error_Code
        (Nested_Visible,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "nested using of visible module code");
      Support.Assert_Parser_Error_Count
        (Unit_Visible, 1, "block using of unit using");
      Support.Assert_Parser_Error_Code
        (Unit_Visible,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "block using of unit using code");
      Support.Assert_Parser_Error_Count
        (Proc_Visible, 1, "procedure block using of unit using");
      Support.Assert_Parser_Error_Code
        (Proc_Visible,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "procedure block using of unit using code");
      Support.Assert_Parser_Error_Count
        (Duplicate_Block, 1, "duplicate block using");
      Support.Assert_Parser_Error_Code
        (Duplicate_Block,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "duplicate block using code");
      Support.Assert_Parser_Error_Count (Self_Block, 1, "self block using");
      Support.Assert_Parser_Error_Code
        (Self_Block,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "self block using code");
      Support.Assert_Parser_Error_Count
        (Local_Clash, 1, "local named like using");
      Support.Assert_Parser_Error_Code
        (Local_Clash,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "local named like using code");
   end Test_Block_Usings;

   procedure Test_Boolean_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      function Assignment_Rhs
        (Source_Text : String; Message : String) return Ast.Expression;
      --  Parse Source_Text and return the sole assignment RHS.

      function Assignment_Rhs
        (Source_Text : String; Message : String) return Ast.Expression
      is
         The_Module : constant Ast.Module :=
           Support.Must_Parse (Source_Text, Message);
         Statements : constant Ast.Statement_Sequence :=
           Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (The_Module, 1)));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Statements) = 1, Message & ": one statement");
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Element (Statements, 1)) = Ast.Assignment,
            Message & ": assignment");
         return
           Ast.Element
             (Ast.Assignment_Of (Ast.Element (Statements, 1)).Values, 1);
      end Assignment_Rhs;

      And_Expr   : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare F : boolean; begin F := true and false; end.",
           "and");
      Or_Expr    : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare F : boolean; begin F := true or false; end.",
           "or");
      And_Then   : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare F : boolean; begin F := true and then false; end.",
           "and then");
      Or_Else    : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare F : boolean; begin F := false or else true; end.",
           "or else");
      Not_Expr   : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare F : boolean; begin F := not true; end.",
           "not");
      Precedence : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare F : boolean; begin F := true or false and not true; end.",
           "boolean precedence");
   begin
      AUnit.Assertions.Assert
        (And_Expr.Kind = Ast.Binary_Expression, "and: binary");
      AUnit.Assertions.Assert
        (And_Expr.Binary_Op = Ast.Logical_And, "and: op");
      AUnit.Assertions.Assert (Or_Expr.Binary_Op = Ast.Logical_Or, "or: op");
      AUnit.Assertions.Assert
        (And_Then.Binary_Op = Ast.Logical_And_Then, "and then: op");
      AUnit.Assertions.Assert
        (Or_Else.Binary_Op = Ast.Logical_Or_Else, "or else: op");
      AUnit.Assertions.Assert
        (Not_Expr.Kind = Ast.Unary_Expression, "not: unary");
      AUnit.Assertions.Assert (Not_Expr.Unary_Op = Ast.Unary_Not, "not: op");

      AUnit.Assertions.Assert
        (Precedence.Kind = Ast.Binary_Expression, "prec: binary root");
      AUnit.Assertions.Assert
        (Precedence.Binary_Op = Ast.Logical_Or, "prec: or at root");
      AUnit.Assertions.Assert
        (Precedence.Right.all.Kind = Ast.Binary_Expression, "prec: right and");
      AUnit.Assertions.Assert
        (Precedence.Right.all.Binary_Op = Ast.Logical_And,
         "prec: and under or");
      AUnit.Assertions.Assert
        (Precedence.Right.all.Right.all.Kind = Ast.Unary_Expression,
         "prec: not under and");
      AUnit.Assertions.Assert
        (Precedence.Right.all.Right.all.Unary_Op = Ast.Unary_Not,
         "prec: not op");
   end Test_Boolean_Expressions;

   procedure Test_Boolean_Type (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module Bools is"
        & ASCII.LF
        & "procedure Sink(Flag : boolean) is begin end;"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   Bools.Sink(true);"
        & ASCII.LF
        & "   Bools.Sink(false);"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      The_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "boolean type");
      Signed_Bool : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure P(x : signed boolean) is begin end; end.",
           "signed boolean");
      Sized_Bool  : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure P(x : boolean<32>) is begin end; end.",
           "boolean size");
   begin
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (The_Module) = 2, "two procedures");
      declare
         Sink_Params : constant Ast.Parameter_Sequence :=
           Ast.Parameters (Ast.Get_Subroutine (The_Module, 1));
         Run_Body    : constant Ast.Statement_Sequence :=
           Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (The_Module, 2)));
      begin
         AUnit.Assertions.Assert (Ast.Length (Sink_Params) = 1, "one param");
         AUnit.Assertions.Assert
           (Ast.Element (Sink_Params, 1).Parameter_Type.Kind
            = Types.Boolean_Kind,
            "boolean param");
         AUnit.Assertions.Assert (Ast.Length (Run_Body) = 2, "two calls");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element
                 (Ast.Call_Of (Ast.Element (Run_Body, 1)).Arguments, 1)
                 .Lexeme)
            = "true",
            "true lexeme");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element
                 (Ast.Call_Of (Ast.Element (Run_Body, 2)).Arguments, 1)
                 .Lexeme)
            = "false",
            "false lexeme");
      end;

      Support.Assert_Parser_Error_Count (Signed_Bool, 1, "signed boolean");
      Support.Assert_Parser_Error_Code
        (Signed_Bool,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "signed boolean code");
      Support.Assert_Parser_Error_Count (Sized_Bool, 1, "boolean size");
      Support.Assert_Parser_Error_Code
        (Sized_Bool,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "boolean size code");
   end Test_Boolean_Type;

   procedure Test_Call_Expression_Actuals (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module Calls is"
        & ASCII.LF
        & "procedure Sink(V : integer) is begin end;"
        & ASCII.LF
        & "procedure FlagSink(F : boolean) is begin end;"
        & ASCII.LF
        & "procedure Run() is begin"
        & ASCII.LF
        & "   Calls.Sink(1 + 2);"
        & ASCII.LF
        & "   Calls.FlagSink(1 < 2);"
        & ASCII.LF
        & "   Calls.FlagSink(true and false);"
        & ASCII.LF
        & "end; end.";
      The_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "call expr actuals");
      Run_Body    : constant Ast.Statement_Sequence :=
        Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (The_Module, 3)));
      Arg1        : constant Ast.Expression :=
        Ast.Element (Ast.Call_Of (Ast.Element (Run_Body, 1)).Arguments, 1);
      Arg2        : constant Ast.Expression :=
        Ast.Element (Ast.Call_Of (Ast.Element (Run_Body, 2)).Arguments, 1);
      Arg3        : constant Ast.Expression :=
        Ast.Element (Ast.Call_Of (Ast.Element (Run_Body, 3)).Arguments, 1);
   begin
      AUnit.Assertions.Assert (Ast.Length (Run_Body) = 3, "three calls");
      AUnit.Assertions.Assert
        (Arg1.Kind = Ast.Binary_Expression, "arith actual: binary");
      AUnit.Assertions.Assert (Arg1.Binary_Op = Ast.Add, "arith actual: add");
      AUnit.Assertions.Assert
        (Arg2.Kind = Ast.Binary_Expression, "compare actual: binary");
      AUnit.Assertions.Assert
        (Arg2.Binary_Op = Ast.Less, "compare actual: less");
      AUnit.Assertions.Assert
        (Arg3.Kind = Ast.Binary_Expression, "boolean actual: binary");
      AUnit.Assertions.Assert
        (Arg3.Binary_Op = Ast.Logical_And, "boolean actual: and");
   end Test_Call_Expression_Actuals;

   procedure Test_Call_Syntax_Errors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Empty_Call : constant Ast.Module :=
        Support.Must_Parse
          ("program P is begin Lib.Put(); end.", "empty argument list");
   begin
      declare
         Statements : constant Ast.Statement_Sequence :=
           Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (Empty_Call, 1)));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Statements) = 1, "empty argument list: one call");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Call_Of (Ast.Element (Statements, 1)).Arguments)
            = 0,
            "empty argument list: no args");
      end;

      Assert_Parse_Error
        ("program P is begin Lib.Put 5; end.",
         Compiler_Parser.Unexpected_Token,
         "call missing open parenthesis");
      Assert_Parse_Error
        ("program P is begin Lib.Put(1 2); end.",
         Compiler_Parser.Unexpected_Token,
         "call missing close parenthesis");
      Assert_Parse_Error
        ("program P is begin Lib.Put(;); end.",
         Compiler_Parser.Unexpected_Token,
         "call bad first argument");
      Assert_Parse_Error
        ("program P is begin Lib.Put(1, ;); end.",
         Compiler_Parser.Unexpected_Token,
         "call bad later argument");
      Assert_Parse_Error
        ("program P is begin Lib.Put(1.5); end.",
         Compiler_Parser.Unexpected_Token,
         "call float argument in program");
      Assert_Parse_Error
        ("program P is begin Sink(1); end.",
         Compiler_Parser.Unexpected_Token,
         "call target without module");
      Assert_Parse_Error
        ("program P is begin Lib.Put(1); Sink(); end.",
         Compiler_Parser.Unexpected_Token,
         "second call without module");
      Assert_Parse_Error
        ("program P is begin Lib.Put(1) end.",
         Compiler_Parser.Unexpected_Token,
         "call missing semicolon in program");
      Assert_Parse_Error
        ("program P is begin Lib.",
         Compiler_Parser.Unexpected_End_Of_Input,
         "call segment missing at end");
      Assert_Parse_Error
        ("program P is begin Lib.Put",
         Compiler_Parser.Unexpected_End_Of_Input,
         "call open parenthesis at end");
      Assert_Parse_Error
        ("program P is begin Lib.Put(",
         Compiler_Parser.Unexpected_End_Of_Input,
         "call argument list at end");
      Assert_Parse_Error
        ("program P is begin Lib.Put(1",
         Compiler_Parser.Unexpected_End_Of_Input,
         "call close parenthesis at end");
      Assert_Parse_Error
        ("program P is begin Lib.Put(1,",
         Compiler_Parser.Unexpected_End_Of_Input,
         "call argument after comma at end");
      Assert_Parse_Error
        ("program P is begin Lib.Put(1)",
         Compiler_Parser.Unexpected_End_Of_Input,
         "call semicolon at end");
   end Test_Call_Syntax_Errors;

   procedure Test_Canonical_Module (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String := "module Empty is" & ASCII.LF & "end.";
      The_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "canonical module");
   begin
      Assert_Empty_Module (The_Module, "Empty", "canonical module");
   end Test_Canonical_Module;

   procedure Test_Canonical_Multiline (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "program Hello is" & ASCII.LF & "begin" & ASCII.LF & "end.";
      The_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "canonical");
   begin
      Assert_Entrypoint_Module (The_Module, "Hello", "canonical");
   end Test_Canonical_Multiline;

   procedure Test_Cast_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Mul_Source    : constant String :=
        "program P is declare X : integer; begin X := cast<unsigned integer<8>>(10) * 2; end.";
      Neg_Source    : constant String :=
        "program P is declare X : integer; begin X := -cast<integer>(10); end.";
      Inner_Source  : constant String :=
        "program P is declare X, Y : integer; begin Y := cast<integer>(-X); end.";
      Nested_Source : constant String :=
        "program P is declare X : integer; begin X := cast<integer>(cast<unsigned integer<8>>(1)); end.";
      Mul_Module    : constant Ast.Module :=
        Support.Must_Parse (Mul_Source, "cast *");
      Neg_Module    : constant Ast.Module :=
        Support.Must_Parse (Neg_Source, "unary - cast");
      Inner_Module  : constant Ast.Module :=
        Support.Must_Parse (Inner_Source, "cast unary -");
      Nested_Module : constant Ast.Module :=
        Support.Must_Parse (Nested_Source, "nested cast");
   begin
      declare
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of
             (Ast.Element
                (Ast.Statements
                   (Ast.Get_Body (Ast.Get_Subroutine (Mul_Module, 1))),
                 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Kind = Ast.Binary_Expression,
            "cast*: binary");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Binary_Op = Ast.Multiply,
            "cast*: *");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Left.all.Kind = Ast.Cast_Expression,
            "cast*: left cast");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Left.all.Target_Type.The_Signedness
            = Lovelace.Compiler.Types.Unsigned,
            "cast*: unsigned");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Left.all
              .Target_Type
              .Integer_Bit_Size
            = Lovelace.Compiler.Types.Bits_8,
            "cast*: u8");
      end;

      declare
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of
             (Ast.Element
                (Ast.Statements
                   (Ast.Get_Body (Ast.Get_Subroutine (Neg_Module, 1))),
                 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Kind = Ast.Unary_Expression,
            "-cast: unary");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Unary_Op = Ast.Unary_Minus,
            "-cast: minus");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Operand.all.Kind
            = Ast.Cast_Expression,
            "-cast: cast");
      end;

      declare
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of
             (Ast.Element
                (Ast.Statements
                   (Ast.Get_Body (Ast.Get_Subroutine (Inner_Module, 1))),
                 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Kind = Ast.Cast_Expression,
            "cast-: cast");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Operand.all.Kind
            = Ast.Unary_Expression,
            "cast-: unary operand");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Operand.all.Unary_Op
            = Ast.Unary_Minus,
            "cast-: minus");
      end;

      declare
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of
             (Ast.Element
                (Ast.Statements
                   (Ast.Get_Body (Ast.Get_Subroutine (Nested_Module, 1))),
                 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Kind = Ast.Cast_Expression,
            "nested: outer");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Operand.all.Kind
            = Ast.Cast_Expression,
            "nested: inner");
      end;

      Assert_Parse_Error
        ("program P is declare X : integer; begin X := cast; end.",
         Compiler_Parser.Unexpected_Token,
         "cast missing <");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := cast<integer; end.",
         Compiler_Parser.Unexpected_Token,
         "cast missing >");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := cast<integer>; end.",
         Compiler_Parser.Unexpected_Token,
         "cast missing (");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := cast<integer>(; end.",
         Compiler_Parser.Unexpected_Token,
         "cast missing operand");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := cast<integer>(1; end.",
         Compiler_Parser.Unexpected_Token,
         "cast missing )");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := cast<(1); end.",
         Compiler_Parser.Unexpected_Token,
         "cast missing type");
   end Test_Cast_Expressions;

   procedure Test_Comments (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Program_Source : constant String :=
        "{ leading }"
        & ASCII.LF
        & "program Comments is"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "{ empty body }"
        & ASCII.LF
        & "end.";
      Module_Source  : constant String :=
        "module Lib is"
        & ASCII.LF
        & "{ TEMPORARY note }"
        & ASCII.LF
        & "export @native(""wasi"", ""native-print-integer"") procedure print(value : integer);"
        & ASCII.LF
        & "end.";
      Glued_Source   : constant String := "program{c}Hello is begin{}end.";
      The_Program    : constant Ast.Module :=
        Support.Must_Parse (Program_Source, "program comments");
      The_Module     : constant Ast.Module :=
        Support.Must_Parse (Module_Source, "module comments");
      Glued_Program  : constant Ast.Module :=
        Support.Must_Parse (Glued_Source, "glued comments");
      Native_Sub     : constant Ast.Subroutine :=
        Ast.Get_Subroutine (The_Module, 1);
   begin
      Assert_Entrypoint_Module (The_Program, "Comments", "program comments");
      Assert_Entrypoint_Module (Glued_Program, "Hello", "glued comments");
      AUnit.Assertions.Assert
        (Ast.Kind (The_Module) = Ast.Module_Unit, "module comments: unit");
      AUnit.Assertions.Assert
        (Ast.Name (The_Module) = "Lib", "module comments: name");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (The_Module) = 1, "module comments: one sub");
      AUnit.Assertions.Assert
        (Ast.Name (Native_Sub) = "print", "module comments: print");
      AUnit.Assertions.Assert
        (Ast.Has_Native (Ast.Get_Flags (Native_Sub)),
         "module comments: native");
   end Test_Comments;

   procedure Test_Comparison_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      procedure Assert_Relational
        (Operator_Text : String;
         Expected      : Ast.Binary_Operator;
         Target        : String := "F : boolean");
      --  Parse `1 <op> 2` and assert a Binary_Expression with Expected and integer-literal operands.

      function Assignment_Rhs
        (Source_Text : String; Message : String) return Ast.Expression;
      --  Parse Source_Text and return the sole assignment RHS.

      procedure Assert_Relational
        (Operator_Text : String;
         Expected      : Ast.Binary_Operator;
         Target        : String := "F : boolean")
      is
         Name : constant String := "comparison " & Operator_Text;
         Expr : constant Ast.Expression :=
           Assignment_Rhs
             ("program P is declare "
              & Target
              & "; begin "
              & Target (Target'First)
              & " := 1 "
              & Operator_Text
              & " 2; end.",
              Name);
      begin
         AUnit.Assertions.Assert
           (Expr.Kind = Ast.Binary_Expression, Name & ": binary root");
         AUnit.Assertions.Assert
           (Expr.Binary_Op = Expected, Name & ": operator");
         AUnit.Assertions.Assert
           (Expr.Left.all.Kind = Ast.Integer_Literal, Name & ": left literal");
         AUnit.Assertions.Assert
           (Expr.Right.all.Kind = Ast.Integer_Literal,
            Name & ": right literal");
      end Assert_Relational;

      function Assignment_Rhs
        (Source_Text : String; Message : String) return Ast.Expression
      is
         The_Module : constant Ast.Module :=
           Support.Must_Parse (Source_Text, Message);
         Statements : constant Ast.Statement_Sequence :=
           Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (The_Module, 1)));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Statements) = 1, Message & ": one statement");
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Element (Statements, 1)) = Ast.Assignment,
            Message & ": assignment");
         return
           Ast.Element
             (Ast.Assignment_Of (Ast.Element (Statements, 1)).Values, 1);
      end Assignment_Rhs;

      Between    : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare F : boolean; X : integer; begin F := X"
           & " between 1 and 10; end.",
           "between");
      Precedence : constant Ast.Expression :=
        Assignment_Rhs
          ("program P is declare F : boolean; begin F := 1 + 2 < 3 * 4; end.",
           "precedence");
      Chained    : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is declare F : boolean; begin F := 1 < 2 < 3; end.",
           "chained");
      Chained_Eq : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is declare F : boolean; begin F := 1 = 2 <> 3; end.",
           "chained equality");
   begin
      Assert_Relational ("<", Ast.Less);
      Assert_Relational ("<=", Ast.Less_Equal);
      Assert_Relational (">", Ast.Greater);
      Assert_Relational (">=", Ast.Greater_Equal);
      Assert_Relational ("=", Ast.Equal);
      Assert_Relational ("<>", Ast.Not_Equal);
      Assert_Relational ("<=>", Ast.Spaceship, "S : integer");

      AUnit.Assertions.Assert
        (Between.Kind = Ast.Between_Expression, "between: kind");
      AUnit.Assertions.Assert
        (Between.Left.all.Kind = Ast.Name_Reference, "between: subject name");
      AUnit.Assertions.Assert
        (Between.Operand.all.Kind = Ast.Integer_Literal,
         "between: low literal");
      AUnit.Assertions.Assert
        (Between.Right.all.Kind = Ast.Integer_Literal,
         "between: high literal");

      Assert_Parse_Error
        ("program P is declare F : boolean; X : integer; begin F := X between; end.",
         Compiler_Parser.Unexpected_Token,
         "between missing low");
      Assert_Parse_Error
        ("program P is declare F : boolean; X : integer; begin F := X between 1; end.",
         Compiler_Parser.Unexpected_Token,
         "between missing and");
      Assert_Parse_Error
        ("program P is declare F : boolean; X : integer; begin F := X between 1 and; end.",
         Compiler_Parser.Unexpected_Token,
         "between missing high");

      AUnit.Assertions.Assert
        (Precedence.Kind = Ast.Binary_Expression, "precedence: binary root");
      AUnit.Assertions.Assert
        (Precedence.Binary_Op = Ast.Less, "precedence: < at root");
      AUnit.Assertions.Assert
        (Precedence.Left.all.Kind = Ast.Binary_Expression,
         "precedence: left binary");
      AUnit.Assertions.Assert
        (Precedence.Left.all.Binary_Op = Ast.Add, "precedence: left add");
      AUnit.Assertions.Assert
        (Precedence.Right.all.Kind = Ast.Binary_Expression,
         "precedence: right binary");
      AUnit.Assertions.Assert
        (Precedence.Right.all.Binary_Op = Ast.Multiply,
         "precedence: right multiply");

      Support.Assert_Parser_Error_Count (Chained, 1, "chained");
      Support.Assert_Parser_Error_Code
        (Chained,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "chained code");
      Support.Assert_Parser_Error_Count (Chained_Eq, 1, "chained equality");
      Support.Assert_Parser_Error_Code
        (Chained_Eq,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "chained equality code");
   end Test_Comparison_Expressions;

   procedure Test_Declare_Locals (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Rocket         : constant String :=
        Support.To_Utf_8 (Wide_Wide_Character'Val (16#1F680#));
      Program_Source : constant String :=
        "program Demo is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   X, Y : integer;"
        & ASCII.LF
        & "   Flag : boolean;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   declare"
        & ASCII.LF
        & "      Inner : float<32>;"
        & ASCII.LF
        & "   begin"
        & ASCII.LF
        & "   end;"
        & ASCII.LF
        & "   begin"
        & ASCII.LF
        & "   end;"
        & ASCII.LF
        & "end.";
      Module_Source  : constant String :=
        "module Lib is"
        & ASCII.LF
        & "procedure Run(Value : integer) is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   Tmp : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Emoji_Program  : constant String :=
        "program "
        & Rocket
        & " is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   "
        & Rocket
        & "Var : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "end.";
      Emoji_Module   : constant String :=
        "module "
        & Rocket
        & " is"
        & ASCII.LF
        & "procedure "
        & Rocket
        & "Go() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   "
        & Rocket
        & "X : boolean;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      The_Program    : constant Ast.Module :=
        Support.Must_Parse (Program_Source, "declare program");
      The_Module     : constant Ast.Module :=
        Support.Must_Parse (Module_Source, "declare module");
      Emoji_Prog     : constant Ast.Module :=
        Support.Must_Parse (Emoji_Program, "emoji program");
      Emoji_Mod      : constant Ast.Module :=
        Support.Must_Parse (Emoji_Module, "emoji module");
      Empty_Decl     :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare begin end.", "empty declare");
      Shadow         :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare X : integer; begin declare X : boolean; begin end; end.",
             "shadow");
      Unit_Clash     :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program Demo is declare Demo : integer; begin end.",
             "unit clash");
      Proc_Clash     :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module M is procedure Run() is declare Run : integer; begin end; end.",
             "proc clash");
      Sibling_Ok     : constant Ast.Module :=
        Support.Must_Parse
          ("program P is begin declare X : integer; begin end; declare X : boolean; begin "
           & "end; end.",
           "sibling locals");
   begin
      declare
         Prog_Block : constant Ast.Block :=
           Ast.Get_Body (Ast.Get_Subroutine (The_Program, 1));
         Locals     : constant Ast.Local_Sequence := Ast.Locals (Prog_Block);
         Stmts      : constant Ast.Statement_Sequence :=
           Ast.Statements (Prog_Block);
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Locals) = 3, "program three locals");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Locals, 1).Parameter_Name)
            = "X",
            "X");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Locals, 2).Parameter_Name)
            = "Y",
            "Y");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Locals, 3).Parameter_Name)
            = "Flag",
            "Flag");
         AUnit.Assertions.Assert
           (Ast.Length (Stmts) = 2, "two nested statements");
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Element (Stmts, 1)) = Ast.Nested_Block,
            "nested declare");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Locals (Ast.Block_Of (Ast.Element (Stmts, 1))))
            = 1,
            "inner local");
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Element (Stmts, 2)) = Ast.Nested_Block,
            "bare nested");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Locals (Ast.Block_Of (Ast.Element (Stmts, 2))))
            = 0,
            "bare no locals");
      end;

      declare
         Mod_Block : constant Ast.Block :=
           Ast.Get_Body (Ast.Get_Subroutine (The_Module, 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Locals (Mod_Block)) = 1, "module tmp local");
      end;

      AUnit.Assertions.Assert
        (Ast.Name (Emoji_Prog) = Rocket, "emoji program name");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Element
              (Ast.Locals (Ast.Get_Body (Ast.Get_Subroutine (Emoji_Prog, 1))),
               1)
              .Parameter_Name)
         = Rocket & "Var",
         "emoji local");
      AUnit.Assertions.Assert
        (Ast.Name (Emoji_Mod) = Rocket, "emoji module name");
      AUnit.Assertions.Assert
        (Ast.Name (Ast.Get_Subroutine (Emoji_Mod, 1)) = Rocket & "Go",
         "emoji procedure");

      Support.Assert_Parser_Error_Count (Empty_Decl, 1, "empty declare");
      Support.Assert_Parser_Error_Code
        (Empty_Decl,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "empty declare code");
      Support.Assert_Parser_Error_Count (Shadow, 1, "shadow");
      Support.Assert_Parser_Error_Code
        (Shadow, 1, Lovelace.Compiler.Parser.Name_Clash, "shadow code");
      Support.Assert_Parser_Error_Count (Unit_Clash, 1, "unit clash");
      Support.Assert_Parser_Error_Code
        (Unit_Clash,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "unit clash code");
      Support.Assert_Parser_Error_Count (Proc_Clash, 1, "proc clash");
      Support.Assert_Parser_Error_Code
        (Proc_Clash,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "proc clash code");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Sibling_Ok) = 1, "sibling ok");
   end Test_Declare_Locals;

   procedure Test_Declare_Syntax_Errors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
   begin
      Assert_Parse_Error
        ("program P is declare",
         Compiler_Parser.Unexpected_End_Of_Input,
         "declare without declarations at end");
      Assert_Parse_Error
        ("program P is declare 5 : integer; begin end.",
         Compiler_Parser.Unexpected_Token,
         "declare bad first name");
      Assert_Parse_Error
        ("program P is declare X, 5 : integer; begin end.",
         Compiler_Parser.Unexpected_Token,
         "declare bad later name");
      Assert_Parse_Error
        ("program P is declare X",
         Compiler_Parser.Unexpected_End_Of_Input,
         "declare name then end of input");
      Assert_Parse_Error
        ("program P is declare X,",
         Compiler_Parser.Unexpected_End_Of_Input,
         "declare comma then end of input");
      Assert_Parse_Error
        ("program P is declare X integer is begin end.",
         Compiler_Parser.Unexpected_Token,
         "declare missing colon");
      Assert_Parse_Error
        ("program P is declare X :",
         Compiler_Parser.Unexpected_End_Of_Input,
         "declare colon then end of input");
      Assert_Parse_Error
        ("program P is declare X :  is begin end.",
         Compiler_Parser.Unexpected_Token,
         "declare missing type");
      Assert_Parse_Error
        ("program P is declare X : integer begin end.",
         Compiler_Parser.Unexpected_Token,
         "declare missing semicolon");
      Assert_Parse_Error
        ("program P is declare X : integer",
         Compiler_Parser.Unexpected_End_Of_Input,
         "declare semicolon at end");
      Assert_Parse_Error
        ("program P is declare X : integer; Y integer is begin end.",
         Compiler_Parser.Unexpected_Token,
         "declare second declaration missing colon");
      Assert_Parse_Error
        ("program P is begin begin end end.",
         Compiler_Parser.Unexpected_Token,
         "nested block missing semicolon");
      Assert_Parse_Error
        ("program P is begin begin end",
         Compiler_Parser.Unexpected_End_Of_Input,
         "nested block semicolon at end");
      Assert_Parse_Error
        ("program P is begin using",
         Compiler_Parser.Unexpected_End_Of_Input,
         "block using name at end");
      Assert_Parse_Error
        ("program P is begin using Lib begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "block using missing semicolon");
   end Test_Declare_Syntax_Errors;

   procedure Test_Describe_Literal_Tokens (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Expected : constant String := "expected identifier, found ";
   begin
      Assert_Parse_Detail
        ("program 5 is begin end.",
         Compiler_Parser.Unexpected_Token,
         Expected & "integer literal ""5""",
         "describe integer literal");
      Assert_Parse_Detail
        ("program 1.5 is begin end.",
         Compiler_Parser.Unexpected_Token,
         Expected & "float literal ""1.5""",
         "describe float literal");
      Assert_Parse_Detail
        ("program ""x""; begin end.",
         Compiler_Parser.Unexpected_Token,
         Expected & "string literal """"x""""",
         "describe string literal");
   end Test_Describe_Literal_Tokens;

   procedure Test_Dotted_Module_Name (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String := "module Foo.Bar is end.";
      The_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "dotted module");
   begin
      Assert_Empty_Module (The_Module, "Foo.Bar", "dotted module");
      AUnit.Assertions.Assert
        (Ast.Name_Span (The_Module).First.Byte_Index = 8,
         "dotted module: name span first");
      AUnit.Assertions.Assert
        (Ast.Name_Span (The_Module).Last.Byte_Index = 14,
         "dotted module: name span last");
   end Test_Dotted_Module_Name;

   procedure Test_Duplicate_Parameter (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Errors : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure P(x : integer; x : float) is begin end; end.",
           "dup param");
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, "dup param");
      Support.Assert_Parser_Error_Code
        (Errors, 1, Lovelace.Compiler.Parser.Name_Clash, "dup param code");
   end Test_Duplicate_Parameter;

   procedure Test_Empty_Tokens (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Token_List : constant Tokens.Token_Sequence := Tokens.Empty_Sequence;
      Result     : constant Lovelace.Compiler.Parser.Parse_Result :=
        Lovelace.Compiler.Parser.Parse
          ("", Token_List, Lovelace.Compiler.Flavor.Default);
   begin
      case Result.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "empty tokens: expected failure");

         when False =>
            Support.Assert_Parser_Error_Count
              (Result.Errors, 1, "empty tokens");
            Support.Assert_Parser_Error_Code
              (Result.Errors,
               1,
               Lovelace.Compiler.Parser.Unexpected_End_Of_Input,
               "empty tokens code");
      end case;
   end Test_Empty_Tokens;

   procedure Test_End_Semicolon (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Errors : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program Hello is begin end;", "end semicolon");
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, "end semicolon");
      Support.Assert_Parser_Error_Code
        (Errors,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "end semicolon code");
   end Test_End_Semicolon;

   procedure Test_Export_Procedure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Nullary_Source : constant String :=
        "module Lib is export procedure Helper() is begin end; end.";
      Params_Source  : constant String :=
        "module Lib is export procedure Print(Value : integer) is begin end; end.";
      Flavor_Source  : constant String :=
        "module Lib is"
        & ASCII.LF
        & "#if $flavor = ""wasi"""
        & ASCII.LF
        & "export procedure WasiPrint(Value : integer) is begin end;"
        & ASCII.LF
        & "#elsif $flavor = ""native"""
        & ASCII.LF
        & "procedure NativeOnly() is begin end;"
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "end.";
      Lone_Export    :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module Lib is export begin end; end.", "lone export");
      Nullary_Module : constant Ast.Module :=
        Support.Must_Parse (Nullary_Source, "export nullary");
      Params_Module  : constant Ast.Module :=
        Support.Must_Parse (Params_Source, "export params");
      Wasi_Module    : constant Ast.Module :=
        Support.Must_Parse (Flavor_Source, "export flavor", Flavor.Wasi);
      Native_Module  : constant Ast.Module :=
        Support.Must_Parse
          (Flavor_Source, "export flavor native", Flavor.Native);
      Nullary_Sub    : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Nullary_Module, 1);
      Params_Sub     : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Params_Module, 1);
      Wasi_Sub       : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Wasi_Module, 1);
      Native_Sub     : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Native_Module, 1);
   begin
      AUnit.Assertions.Assert
        (Ast.Has_Export (Ast.Get_Flags (Nullary_Sub)), "nullary export");
      AUnit.Assertions.Assert
        (not Ast.Has_Entrypoint (Ast.Get_Flags (Nullary_Sub)),
         "nullary not entry");
      AUnit.Assertions.Assert
        (Ast.Has_Export (Ast.Get_Flags (Params_Sub)), "params export");
      AUnit.Assertions.Assert
        (not Ast.Has_Entrypoint (Ast.Get_Flags (Params_Sub)),
         "params not entry");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Parameters (Params_Sub)) = 1, "one param");
      AUnit.Assertions.Assert
        (Ast.Has_Export (Ast.Get_Flags (Wasi_Sub)), "wasi export survives");
      AUnit.Assertions.Assert (Ast.Name (Wasi_Sub) = "WasiPrint", "wasi name");
      AUnit.Assertions.Assert
        (not Ast.Has_Export (Ast.Get_Flags (Native_Sub)), "native not export");
      AUnit.Assertions.Assert
        (Ast.Name (Native_Sub) = "NativeOnly", "native name");
      Support.Assert_Parser_Error_Count (Lone_Export, 1, "lone export");
      Support.Assert_Parser_Error_Code
        (Lone_Export,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "lone export code");
   end Test_Export_Procedure;

   procedure Test_Flavor_Active_Clash (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module M is"
        & ASCII.LF
        & "#if $flavor = ""wasi"""
        & ASCII.LF
        & "procedure Dup() is begin end;"
        & ASCII.LF
        & "procedure Dup() is begin end;"
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "end.";
      Errors      : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse (Source_Text, "active clash", Flavor.Wasi);
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, "active clash");
      Support.Assert_Parser_Error_Code
        (Errors, 1, Lovelace.Compiler.Parser.Name_Clash, "active clash code");
   end Test_Flavor_Active_Clash;

   procedure Test_Flavor_Exclusive_Names (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module M is"
        & ASCII.LF
        & "#if $flavor = ""wasi"""
        & ASCII.LF
        & "procedure Same() is begin end;"
        & ASCII.LF
        & "#else"
        & ASCII.LF
        & "procedure Same() is begin end;"
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "end.";
      The_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "exclusive names", Flavor.Wasi);
   begin
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (The_Module) = 1, "exclusive names: one");
      AUnit.Assertions.Assert
        (Ast.Name (Ast.Get_Subroutine (The_Module, 1)) = "Same",
         "exclusive names: Same");
   end Test_Flavor_Exclusive_Names;

   procedure Test_Flavor_Inactive_Syntax_Error (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module M is"
        & ASCII.LF
        & "#if $flavor = ""wasi"""
        & ASCII.LF
        & "procedure Ok() is begin end;"
        & ASCII.LF
        & "#else"
        & ASCII.LF
        & "procedure Bad(;"
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "end.";
      Errors      : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse (Source_Text, "inactive syntax", Flavor.Wasi);
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, "inactive syntax");
      Support.Assert_Parser_Error_Code
        (Errors,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "inactive syntax code");
   end Test_Flavor_Inactive_Syntax_Error;

   procedure Test_Flavor_Invalid_Condition (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module M is"
        & ASCII.LF
        & "#if $flavor = ""nope"""
        & ASCII.LF
        & "procedure P() is begin end;"
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "end.";
      Errors      : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse (Source_Text, "invalid flavor", Flavor.Wasi);
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, "invalid flavor");
      Support.Assert_Parser_Error_Code
        (Errors,
         1,
         Lovelace.Compiler.Parser.Invalid_Flavor_Condition,
         "invalid flavor code");
   end Test_Flavor_Invalid_Condition;

   procedure Test_Flavor_Names (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
   begin
      AUnit.Assertions.Assert
        (Flavor.Name (Flavor.Wasi) = "wasi", "Name wasi");
      AUnit.Assertions.Assert
        (Flavor.Name (Flavor.Native) = "native", "Name native");
      AUnit.Assertions.Assert (Flavor.Name (Flavor.Web) = "web", "Name web");
   end Test_Flavor_Names;

   procedure Test_Flavor_Nested (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module M is"
        & ASCII.LF
        & "#if $flavor = ""wasi"""
        & ASCII.LF
        & "#if $flavor = ""wasi"""
        & ASCII.LF
        & "procedure Inner() is begin end;"
        & ASCII.LF
        & "#else"
        & ASCII.LF
        & "procedure Other() is begin end;"
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "end.";
      The_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "nested", Flavor.Wasi);
   begin
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (The_Module) = 1, "nested: one");
      AUnit.Assertions.Assert
        (Ast.Name (Ast.Get_Subroutine (The_Module, 1)) = "Inner",
         "nested: Inner");
   end Test_Flavor_Nested;

   procedure Test_Flavor_Placement_In_Procedure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module M is"
        & ASCII.LF
        & "procedure P() is"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "#if $flavor = ""wasi"""
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Errors      : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse (Source_Text, "if in procedure", Flavor.Wasi);
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, "if in procedure");
      Support.Assert_Parser_Error_Code
        (Errors,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "if in procedure code");
   end Test_Flavor_Placement_In_Procedure;

   procedure Test_Flavor_Placement_In_Program (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "program Hello is"
        & ASCII.LF
        & "#if $flavor = ""wasi"""
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "begin end.";
      Errors      : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse (Source_Text, "if in program", Flavor.Wasi);
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, "if in program");
      Support.Assert_Parser_Error_Code
        (Errors,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "if in program code");
   end Test_Flavor_Placement_In_Program;

   procedure Test_Flavor_Selection (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text   : constant String :=
        "module FlavorSelect is"
        & ASCII.LF
        & "#if $flavor = ""wasi"""
        & ASCII.LF
        & "procedure WasiOnly() is begin end;"
        & ASCII.LF
        & "#elsif $flavor = ""native"""
        & ASCII.LF
        & "procedure NativeOnly() is begin end;"
        & ASCII.LF
        & "#else"
        & ASCII.LF
        & "procedure WebOnly() is begin end;"
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "end.";
      Wasi_Module   : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "wasi", Flavor.Wasi);
      Native_Module : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "native", Flavor.Native);
      Web_Module    : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "web", Flavor.Web);
   begin
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Wasi_Module) = 1, "wasi count");
      AUnit.Assertions.Assert
        (Ast.Name (Ast.Get_Subroutine (Wasi_Module, 1)) = "WasiOnly",
         "wasi name");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Native_Module) = 1, "native count");
      AUnit.Assertions.Assert
        (Ast.Name (Ast.Get_Subroutine (Native_Module, 1)) = "NativeOnly",
         "native name");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Web_Module) = 1, "web count");
      AUnit.Assertions.Assert
        (Ast.Name (Ast.Get_Subroutine (Web_Module, 1)) = "WebOnly",
         "web name");
   end Test_Flavor_Selection;

   procedure Test_Flavor_Syntax_Errors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Inactive_Source : constant String :=
        "module M is"
        & ASCII.LF
        & "#if $flavor = ""native"""
        & ASCII.LF
        & "@intrinsic procedure A();"
        & ASCII.LF
        & "@native(""lib"", ""fn"") procedure B(x : integer);"
        & ASCII.LF
        & "procedure C(y : float<64>) is begin end;"
        & ASCII.LF
        & "#end"
        & ASCII.LF
        & "end.";
      Inactive_Wasi   : constant Ast.Module :=
        Support.Must_Parse (Inactive_Source, "inactive arm", Flavor.Wasi);
   begin
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Inactive_Wasi) = 0,
         "inactive arm: nothing kept");
      Assert_Parse_Error
        ("module M is #if $flavor = ""wasi"" procedure P() is begin end;",
         Compiler_Parser.Unexpected_End_Of_Input,
         "conditional missing #end at end",
         Flavor.Wasi);
      Assert_Parse_Error
        ("module M is #if $flavor = ""wasi"" #else #else #end end.",
         Compiler_Parser.Unexpected_Token,
         "conditional second else",
         Flavor.Wasi);
      Assert_Parse_Error
        ("module M is #if $flavor = ""wasi"" #else #elsif $flavor = ""native"" #end end.",
         Compiler_Parser.Unexpected_Token,
         "conditional elsif after else",
         Flavor.Wasi);
      Assert_Parse_Error
        ("module M is #if $flavor = ""wasi"" #elsif $flavor = ""nope"" #end end.",
         Compiler_Parser.Invalid_Flavor_Condition,
         "conditional invalid elsif",
         Flavor.Wasi);
      Assert_Parse_Error
        ("module M is #if $flavor = ""wasi"" end.",
         Compiler_Parser.Unexpected_Token,
         "conditional arm stops at end keyword",
         Flavor.Wasi);
      Assert_Parse_Error
        ("module M is #if",
         Compiler_Parser.Unexpected_End_Of_Input,
         "conditional name at end");
      Assert_Parse_Error
        ("module M is #if ""wasi"" #end end.",
         Compiler_Parser.Unexpected_Token,
         "conditional missing flavor name");
      Assert_Parse_Error
        ("module M is #if mode = ""wasi"" #end end.",
         Compiler_Parser.Unexpected_Token,
         "conditional wrong name");
      Assert_Parse_Error
        ("module M is #if flavor = ""wasi"" #end end.",
         Compiler_Parser.Unexpected_Token,
         "conditional bare flavor identifier");
      Assert_Parse_Error
        ("module M is #if $other = ""wasi"" #end end.",
         Compiler_Parser.Unexpected_Token,
         "conditional unknown system var");
      Assert_Parse_Error
        ("module M is #if $flavor ""wasi"" #end end.",
         Compiler_Parser.Unexpected_Token,
         "conditional missing equals");
      Assert_Parse_Error
        ("module M is #if $flavor",
         Compiler_Parser.Unexpected_End_Of_Input,
         "conditional equals at end");
      Assert_Parse_Error
        ("module M is #if $flavor =",
         Compiler_Parser.Unexpected_End_Of_Input,
         "conditional string at end");
      Assert_Parse_Error
        ("module M is #if $flavor = wasi #end end.",
         Compiler_Parser.Unexpected_Token,
         "conditional unquoted flavor");
      Assert_Parse_Error
        ("module M is #end end.",
         Compiler_Parser.Unexpected_Token,
         "stray #end");
      Assert_Parse_Error
        ("module M is #else end.",
         Compiler_Parser.Unexpected_Token,
         "stray #else");

      declare
         Inactive_Native : constant Ast.Module :=
           Support.Must_Parse (Inactive_Source, "native arm", Flavor.Native);
      begin
         AUnit.Assertions.Assert
           (Ast.Subroutine_Count (Inactive_Native) = 3,
            "native arm: all kept");
         AUnit.Assertions.Assert
           (Ast.Has_Intrinsic
              (Ast.Get_Flags (Ast.Get_Subroutine (Inactive_Native, 1))),
            "native arm: intrinsic stub");
         AUnit.Assertions.Assert
           (Ast.Has_Native
              (Ast.Get_Flags (Ast.Get_Subroutine (Inactive_Native, 2))),
            "native arm: native stub");
         AUnit.Assertions.Assert
           (Ast.Length
              (Ast.Parameters (Ast.Get_Subroutine (Inactive_Native, 3)))
            = 1,
            "native arm: body procedure");
      end;
   end Test_Flavor_Syntax_Errors;

   procedure Test_Identifier_Names (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Cafe_Name   : constant String :=
        "caf" & Support.To_Utf_8 (Wide_Wide_Character'Val (16#00E9#));
      Cafe_Source : constant String :=
        "program " & Cafe_Name & " is begin end.";
      At_Foo      : constant String := "program @foo is begin end.";
      Cafe_Module : constant Ast.Module :=
        Support.Must_Parse (Cafe_Source, "unicode name");
      At_Module   : constant Ast.Module :=
        Support.Must_Parse (At_Foo, "@foo name");
   begin
      Assert_Entrypoint_Module (Cafe_Module, Cafe_Name, "unicode name");
      Assert_Entrypoint_Module (At_Module, "@foo", "@foo name");
   end Test_Identifier_Names;

   procedure Test_If_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Simple_Source : constant String :=
        "program P is declare Flag : boolean; X : integer; begin "
        & "X := if Flag then 1 else 2; end.";
      Elsif_Source  : constant String :=
        "program P is declare A, B : boolean; X : integer; begin "
        & "X := if A then 1 elsif B then 2 else 3; end.";
      Nested_Source : constant String :=
        "program P is declare A, B : boolean; X : integer; begin "
        & "X := if A then 1 else if B then 2 else 3; end.";
      Paren_Source  : constant String :=
        "program P is declare Flag, Ready : boolean; begin "
        & "Flag := Flag or (if Ready then"
        & " true else false); end.";
      Missing_Else  :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare Flag : boolean; X : integer; begin "
             & "X := if Flag then 1; end.",
             "if-expr missing else");
      Simple_Module : constant Ast.Module :=
        Support.Must_Parse (Simple_Source, "if-expr simple");
      Elsif_Module  : constant Ast.Module :=
        Support.Must_Parse (Elsif_Source, "if-expr elsif");
      Nested_Module : constant Ast.Module :=
        Support.Must_Parse (Nested_Source, "if-expr nested");
      Paren_Module  : constant Ast.Module :=
        Support.Must_Parse (Paren_Source, "if-expr paren or");
   begin
      declare
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of
             (Ast.Element
                (Ast.Statements
                   (Ast.Get_Body (Ast.Get_Subroutine (Simple_Module, 1))),
                 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Kind = Ast.If_Expression,
            "if-expr simple: kind");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Element (Assign.Values, 1).Elsifs) = 0,
            "if-expr simple: no elsif");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Assign.Values, 1).Operand.all.Lexeme)
            = "1",
            "if-expr simple: then");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Assign.Values, 1).Right.all.Lexeme)
            = "2",
            "if-expr simple: else");
      end;

      declare
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of
             (Ast.Element
                (Ast.Statements
                   (Ast.Get_Body (Ast.Get_Subroutine (Elsif_Module, 1))),
                 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Kind = Ast.If_Expression,
            "if-expr elsif: kind");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Element (Assign.Values, 1).Elsifs) = 1,
            "if-expr elsif: count");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Elsif_Expression_Then
                 (Ast.Element (Assign.Values, 1).Elsifs, 1)
                 .Lexeme)
            = "2",
            "if-expr elsif: arm");
      end;

      declare
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of
             (Ast.Element
                (Ast.Statements
                   (Ast.Get_Body (Ast.Get_Subroutine (Nested_Module, 1))),
                 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Kind = Ast.If_Expression,
            "if-expr nested: outer");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Right.all.Kind = Ast.If_Expression,
            "if-expr nested: else is if");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Element (Assign.Values, 1).Elsifs) = 0,
            "if-expr nested: no elsif");
      end;

      declare
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of
             (Ast.Element
                (Ast.Statements
                   (Ast.Get_Body (Ast.Get_Subroutine (Paren_Module, 1))),
                 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Kind = Ast.Binary_Expression,
            "if-expr or: binary");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Binary_Op = Ast.Logical_Or,
            "if-expr or: or");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Right.all.Kind
            = Ast.Group_Expression,
            "if-expr or: grouped");
         AUnit.Assertions.Assert
           (Ast.Element (Assign.Values, 1).Right.all.Operand.all.Kind
            = Ast.If_Expression,
            "if-expr or: inner if");
      end;

      Support.Assert_Parser_Error_Count
        (Missing_Else, 1, "if-expr missing else");
      Support.Assert_Parser_Error_Code
        (Missing_Else,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "if-expr missing else code");

      Assert_Parse_Error
        ("program P is declare X : integer; begin X := if ; end.",
         Compiler_Parser.Unexpected_Token,
         "if-expr missing condition");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := if true; end.",
         Compiler_Parser.Unexpected_Token,
         "if-expr missing then");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := if true then; end.",
         Compiler_Parser.Unexpected_Token,
         "if-expr missing then arm");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := if true then 1 else; end.",
         Compiler_Parser.Unexpected_Token,
         "if-expr missing else arm");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := if true then 1 elsif; end.",
         Compiler_Parser.Unexpected_Token,
         "if-expr missing elsif condition");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := if true then 1 elsif false; end.",
         Compiler_Parser.Unexpected_Token,
         "if-expr missing elsif then");
      Assert_Parse_Error
        ("program P is declare X : integer; begin X := if true then 1 elsif false then; end.",
         Compiler_Parser.Unexpected_Token,
         "if-expr missing elsif then arm");
   end Test_If_Expressions;

   procedure Test_If_Statements (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Full_Source   : constant String :=
        "program P is declare A, B, X, Y, Z : boolean; begin "
        & "if A then X := true; elsif B then begin Y := true; end; else Z := true; end.";
      Nested_Source : constant String :=
        "program P is declare A, B, X : boolean; begin if A then if B then X := true; else X := false; end.";
      Then_Only     : constant String :=
        "program P is declare A, X : boolean; begin if A then X := true; end.";
      Missing_Then  :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A, X : boolean; begin if A X := true; end.",
             "if missing then");
      Missing_Semi  :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A, X : boolean; begin if A then X := true elsif A then X := false; end.",
             "if missing semi before elsif");
      Elsif_No_Cond :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A, X : boolean; begin if A then X := true; elsif then X := false; end.",
             "if missing elsif condition");
      Elsif_No_Then :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A, B, X : boolean; begin if A then X := true; elsif B X := false; end.",
             "if missing elsif then");
      Elsif_No_Body :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is declare A, B, X : boolean; begin if A then X := true; elsif B then end.",
             "if missing elsif body");
      Full_Module   : constant Ast.Module :=
        Support.Must_Parse (Full_Source, "if full");
      Nested_Module : constant Ast.Module :=
        Support.Must_Parse (Nested_Source, "if nested");
      Then_Module   : constant Ast.Module :=
        Support.Must_Parse (Then_Only, "if then only");
   begin
      declare
         Outer  : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements
                (Ast.Get_Body (Ast.Get_Subroutine (Full_Module, 1))),
              1);
         Elsifs : constant Ast.Elsif_Sequence := Ast.Elsifs (Outer);
      begin
         AUnit.Assertions.Assert
           (Ast.Kind (Outer) = Ast.If_Statement, "if full: kind");
         AUnit.Assertions.Assert
           (Ast.If_Condition (Outer).Kind = Ast.Name_Reference,
            "if full: condition");
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Then_Body (Outer)) = Ast.Assignment,
            "if full: then assign");
         AUnit.Assertions.Assert
           (Ast.Length (Elsifs) = 1, "if full: one elsif");
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Elsif_Body (Elsifs, 1)) = Ast.Nested_Block,
            "if full: elsif block");
         AUnit.Assertions.Assert (Ast.Has_Else (Outer), "if full: has else");
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Else_Body (Outer)) = Ast.Assignment,
            "if full: else assign");
      end;

      declare
         Outer : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements
                (Ast.Get_Body (Ast.Get_Subroutine (Nested_Module, 1))),
              1);
         Inner : constant Ast.Statement := Ast.Then_Body (Outer);
      begin
         AUnit.Assertions.Assert
           (Ast.Kind (Outer) = Ast.If_Statement, "if nested: outer kind");
         AUnit.Assertions.Assert
           (not Ast.Has_Else (Outer), "if nested: outer no else");
         AUnit.Assertions.Assert
           (Ast.Kind (Inner) = Ast.If_Statement, "if nested: inner kind");
         AUnit.Assertions.Assert
           (Ast.Has_Else (Inner), "if nested: else on inner");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element
                 (Ast.Assignment_Of (Ast.Else_Body (Inner)).Targets, 1)
                 .Name)
            = "X",
            "if nested: else assigns X");
      end;

      declare
         Only : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements
                (Ast.Get_Body (Ast.Get_Subroutine (Then_Module, 1))),
              1);
      begin
         AUnit.Assertions.Assert
           (Ast.Kind (Only) = Ast.If_Statement, "if then-only: kind");
         AUnit.Assertions.Assert
           (not Ast.Has_Else (Only), "if then-only: no else");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Elsifs (Only)) = 0, "if then-only: no elsif");
      end;

      Support.Assert_Parser_Error_Count (Missing_Then, 1, "if missing then");
      Support.Assert_Parser_Error_Code
        (Missing_Then,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "if missing then code");
      Support.Assert_Parser_Error_Count
        (Missing_Semi, 1, "if missing semi before elsif");
      Support.Assert_Parser_Error_Code
        (Missing_Semi,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "if missing semi before elsif code");
      Support.Assert_Parser_Error_Count
        (Elsif_No_Cond, 1, "if missing elsif condition");
      Support.Assert_Parser_Error_Count
        (Elsif_No_Then, 1, "if missing elsif then");
      Support.Assert_Parser_Error_Count
        (Elsif_No_Body, 1, "if missing elsif body");
   end Test_If_Statements;

   procedure Test_Immutable_Parameters (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Scalar_Mod    : constant Ast.Module :=
        Support.Must_Parse
          ("module M is procedure Take(P : immutable integer; Q : integer) is begin end; end.",
           "immutable scalar");
      Group_Mod     : constant Ast.Module :=
        Support.Must_Parse
          ("module M is procedure Take(A, B : immutable array<integer>) is begin end; end.",
           "immutable array group");
      Overload_Mod  : constant Ast.Module :=
        Support.Must_Parse
          ("module M is procedure Sink(V : array<integer>) is begin end; "
           & "procedure Sink(V : immutable array<integer>) is begin end; end.",
           "immutable overload");
      Scalar_Params : constant Ast.Parameter_Sequence :=
        Ast.Parameters (Ast.Get_Subroutine (Scalar_Mod, 1));
      Group_Params  : constant Ast.Parameter_Sequence :=
        Ast.Parameters (Ast.Get_Subroutine (Group_Mod, 1));
      Mutable_Sink  : constant Ast.Parameter_Sequence :=
        Ast.Parameters (Ast.Get_Subroutine (Overload_Mod, 1));
      Frozen_Sink   : constant Ast.Parameter_Sequence :=
        Ast.Parameters (Ast.Get_Subroutine (Overload_Mod, 2));
   begin
      AUnit.Assertions.Assert
        (Ast.Length (Scalar_Params) = 2, "two scalar params");
      AUnit.Assertions.Assert
        (Ast.Element (Scalar_Params, 1).Immutable, "P immutable");
      AUnit.Assertions.Assert
        (not Ast.Element (Scalar_Params, 2).Immutable, "Q mutable");
      AUnit.Assertions.Assert
        (Ast.Length (Group_Params) = 2, "two array params");
      AUnit.Assertions.Assert
        (Ast.Element (Group_Params, 1).Immutable, "A immutable");
      AUnit.Assertions.Assert
        (Ast.Element (Group_Params, 2).Immutable, "B immutable");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Overload_Mod) = 2, "immutable overload count");
      AUnit.Assertions.Assert
        (not Ast.Element (Mutable_Sink, 1).Immutable, "mutable sink");
      AUnit.Assertions.Assert
        (Ast.Element (Frozen_Sink, 1).Immutable, "immutable sink");

      Assert_Parse_Error
        ("module M is immutable procedure Take(P : integer) is begin end; end.",
         Compiler_Parser.Immutable_On_Non_Method,
         "immutable procedure");
      Assert_Parse_Error
        ("module M is export immutable function Give() returns integer is 1; end.",
         Compiler_Parser.Immutable_On_Non_Method,
         "export immutable function");
      Assert_Parse_Error
        ("module M is @intrinsic immutable procedure Take(P : integer); end.",
         Compiler_Parser.Immutable_On_Non_Method,
         "intrinsic immutable");
      Assert_Parse_Error
        ("module M is @native (""lib"", ""take"") immutable procedure Take(P : integer); end.",
         Compiler_Parser.Immutable_On_Non_Method,
         "native immutable");
      Assert_Parse_Error
        ("program P is immutable procedure Local is begin end; begin end.",
         Compiler_Parser.Immutable_On_Non_Method,
         "program-local immutable");
      Assert_Parse_Error
        ("module M is procedure Sink(V : immutable integer) is begin end; "
         & "procedure Sink(X : immutable integer) is begin end; end.",
         Compiler_Parser.Name_Clash,
         "identical immutable flags");
      Assert_Parse_Error
        ("module M is procedure Take(P : immutable) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "immutable without type");
   end Test_Immutable_Parameters;

   procedure Test_Incomplete_Input (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
   begin
      Assert_Parse_Error
        ("program",
         Compiler_Parser.Unexpected_End_Of_Input,
         "program name at end");
      Assert_Parse_Error
        ("program P",
         Compiler_Parser.Unexpected_End_Of_Input,
         "program semicolon at end");
      Assert_Parse_Error
        ("program P is",
         Compiler_Parser.Unexpected_End_Of_Input,
         "program block at end");
      Assert_Parse_Error
        ("program P is begin",
         Compiler_Parser.Unexpected_End_Of_Input,
         "program end at end");
      Assert_Parse_Error
        ("program P is begin end",
         Compiler_Parser.Unexpected_End_Of_Input,
         "program full stop at end");
      Assert_Parse_Error
        ("module",
         Compiler_Parser.Unexpected_End_Of_Input,
         "module name at end");
      Assert_Parse_Error
        ("module Foo",
         Compiler_Parser.Unexpected_End_Of_Input,
         "module semicolon at end");
      Assert_Parse_Error
        ("module Foo.",
         Compiler_Parser.Unexpected_End_Of_Input,
         "module name segment at end");
      Assert_Parse_Error
        ("module M is",
         Compiler_Parser.Unexpected_End_Of_Input,
         "module end at end");
      Assert_Parse_Error
        ("module M is end",
         Compiler_Parser.Unexpected_End_Of_Input,
         "module full stop at end");
      Assert_Parse_Error
        ("using",
         Compiler_Parser.Unexpected_End_Of_Input,
         "using name at end");
      Assert_Parse_Error
        ("using Foo",
         Compiler_Parser.Unexpected_End_Of_Input,
         "using semicolon at end");
      Assert_Parse_Error
        ("using Foo;",
         Compiler_Parser.Unexpected_End_Of_Input,
         "unit keyword at end");
      Assert_Parse_Error
        ("using Foo; 5",
         Compiler_Parser.Unexpected_Token,
         "unit keyword missing");
      Assert_Parse_Error
        ("module M is procedure",
         Compiler_Parser.Unexpected_End_Of_Input,
         "procedure name at end");
      Assert_Parse_Error
        ("module M is procedure P",
         Compiler_Parser.Unexpected_End_Of_Input,
         "parameters at end");
      Assert_Parse_Error
        ("module M is procedure P(",
         Compiler_Parser.Unexpected_End_Of_Input,
         "parameter list at end");
      Assert_Parse_Error
        ("module M is procedure P(x",
         Compiler_Parser.Unexpected_End_Of_Input,
         "parameter colon at end");
      Assert_Parse_Error
        ("module M is procedure P(x,",
         Compiler_Parser.Unexpected_End_Of_Input,
         "parameter name at end");
      Assert_Parse_Error
        ("module M is procedure P(x :",
         Compiler_Parser.Unexpected_End_Of_Input,
         "parameter type at end");
      Assert_Parse_Error
        ("module M is procedure P(x : integer",
         Compiler_Parser.Unexpected_End_Of_Input,
         "parameter close at end");
      Assert_Parse_Error
        ("module M is procedure P(x : integer;",
         Compiler_Parser.Unexpected_End_Of_Input,
         "next parameter at end");
      Assert_Parse_Error
        ("module M is procedure P()",
         Compiler_Parser.Unexpected_End_Of_Input,
         "procedure semicolon at end");
      Assert_Parse_Error
        ("module M is procedure P()",
         Compiler_Parser.Unexpected_End_Of_Input,
         "procedure is at end");
      Assert_Parse_Error
        ("module M is procedure P() is begin",
         Compiler_Parser.Unexpected_End_Of_Input,
         "procedure end at end");
      Assert_Parse_Error
        ("module M is procedure P() is begin end",
         Compiler_Parser.Unexpected_End_Of_Input,
         "procedure semicolon at end");
      Assert_Parse_Error
        ("module M is export",
         Compiler_Parser.Unexpected_End_Of_Input,
         "export procedure at end");
      Assert_Parse_Error
        ("module M is @intrinsic",
         Compiler_Parser.Unexpected_End_Of_Input,
         "intrinsic procedure at end");
      Assert_Parse_Error
        ("module M is @native",
         Compiler_Parser.Unexpected_End_Of_Input,
         "native binding at end");
      Assert_Parse_Error
        ("@version",
         Compiler_Parser.Unexpected_End_Of_Input,
         "version open parenthesis at end");
      Assert_Parse_Error
        ("@version(",
         Compiler_Parser.Unexpected_End_Of_Input,
         "version string at end");
      Assert_Parse_Error
        ("@version(""1.0.0""",
         Compiler_Parser.Unexpected_End_Of_Input,
         "version close parenthesis at end");
      Assert_Parse_Error
        ("@version(""1.0.0"")",
         Compiler_Parser.Unexpected_End_Of_Input,
         "version unit at end");
   end Test_Incomplete_Input;

   procedure Test_Is_Structure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Local_Ok      : constant Ast.Module :=
        Support.Must_Parse
          ("program Host is procedure Helper() is begin end; begin Host.Helper(); end.",
           "program-local procedure");
      Fun_Ok        : constant Ast.Module :=
        Support.Must_Parse
          ("module M is function Double(X : integer) returns integer is X * 2; end.",
           "ordinary function");
      Intr_Fun      : constant Ast.Module :=
        Support.Must_Parse
          ("module M is export @intrinsic function Id(X : integer) returns integer; end.",
           "intrinsic function");
      Old_Program   :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P; begin end.", "old program semicolon");
      Old_Module    :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse ("module M; end.", "old module semicolon");
      Old_Proc      :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module M is procedure P(); begin end; end.",
             "old procedure without is");
      Export_Local  :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program Host is export procedure Helper() is begin end; begin end.",
             "export on program-local");
      Intr_Is       :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module M is @intrinsic procedure P() is begin end; end.",
             "intrinsic with is body");
      Nested_Shadow :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is procedure Helper() is declare X : integer; begin "
             & "declare X : boolean; begin end; end; begin end.",
             "program-local nested shadow");
      Fun_Sub       : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Fun_Ok, 1);
   begin
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Local_Ok) = 2, "program-local: helper + entry");
      AUnit.Assertions.Assert
        (Ast.Has_Entrypoint (Ast.Get_Flags (Ast.Get_Subroutine (Local_Ok, 1))),
         "program-local: entrypoint");
      AUnit.Assertions.Assert
        (Ast.Name (Ast.Get_Subroutine (Local_Ok, 2)) = "Helper",
         "program-local: helper");
      AUnit.Assertions.Assert
        (Ast.Has_Expression_Body (Fun_Sub), "function: has expression body");
      AUnit.Assertions.Assert
        (Ast.Return_Type (Fun_Sub).Kind = Types.Integer_Kind,
         "function: return type");
      AUnit.Assertions.Assert
        (Ast.Has_Intrinsic (Ast.Get_Flags (Ast.Get_Subroutine (Intr_Fun, 1))),
         "intrinsic function flag");
      Support.Assert_Parser_Error_Count
        (Old_Program, 1, "old program semicolon");
      Support.Assert_Parser_Error_Code
        (Old_Program,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "old program semicolon code");
      Support.Assert_Parser_Error_Count
        (Old_Module, 1, "old module semicolon");
      Support.Assert_Parser_Error_Code
        (Old_Module,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "old module semicolon code");
      Support.Assert_Parser_Error_Count
        (Old_Proc, 1, "old procedure without is");
      Support.Assert_Parser_Error_Code
        (Old_Proc,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "old procedure without is code");
      Support.Assert_Parser_Error_Count
        (Export_Local, 1, "export on program-local");
      Support.Assert_Parser_Error_Code
        (Export_Local,
         1,
         Lovelace.Compiler.Parser.Export_On_Program_Local,
         "export on program-local code");
      Support.Assert_Parser_Error_Count (Intr_Is, 1, "intrinsic with is body");
      Support.Assert_Parser_Error_Code
        (Intr_Is,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "intrinsic with is body code");
      Support.Assert_Parser_Error_Count
        (Nested_Shadow, 1, "program-local nested shadow");
      Support.Assert_Parser_Error_Code
        (Nested_Shadow,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "program-local nested shadow code");
   end Test_Is_Structure;

   procedure Test_Loop_Statements (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      While_Src   : constant String :=
        "program P is declare F : boolean; X : integer; begin F := true; while F do X := 1; end.";
      For_Src     : constant String :=
        "program P is declare I, A, B : integer; begin A := 1; B := 3; for I between A and B do I := I; end.";
      For_Step    : constant String :=
        "program P is declare I, A, B, S : integer; begin A := 1; B := 3; S := 1; "
        & "for I between A and B with step S do I := I; end.";
      Do_Src      : constant String :=
        "program P is declare F : boolean; X : integer; begin F := true; do X := 1; while F; end.";
      Repeat_Src  : constant String :=
        "program P is declare F : boolean; X : integer; begin F := false; repeat X := 1; until F; end.";
      Forever_Src : constant String :=
        "program P is declare X : integer; begin forever X := 1; end.";
      Block_Body  : constant String :=
        "program P is declare F : boolean; X : integer; begin F := true; "
        & "while F do begin X := 1; end; end.";
      Missing_Do  : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is declare F : boolean; X : integer; begin F := true; while F X := 1; end.",
           "while missing do");
      While_Mod   : constant Ast.Module :=
        Support.Must_Parse (While_Src, "while");
      For_Mod     : constant Ast.Module := Support.Must_Parse (For_Src, "for");
      Step_Mod    : constant Ast.Module :=
        Support.Must_Parse (For_Step, "for step");
      Do_Mod      : constant Ast.Module :=
        Support.Must_Parse (Do_Src, "do while");
      Repeat_Mod  : constant Ast.Module :=
        Support.Must_Parse (Repeat_Src, "repeat");
      Forever_Mod : constant Ast.Module :=
        Support.Must_Parse (Forever_Src, "forever");
      Block_Mod   : constant Ast.Module :=
        Support.Must_Parse (Block_Body, "while block body");
   begin
      declare
         S : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements
                (Ast.Get_Body (Ast.Get_Subroutine (While_Mod, 1))),
              2);
      begin
         AUnit.Assertions.Assert
           (Ast.Kind (S) = Ast.Loop_Statement, "while: kind");
         AUnit.Assertions.Assert
           (Ast.Loop_Kind_Of (S) = Ast.While_Loop, "while: loop kind");
      end;
      declare
         S : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (For_Mod, 1))),
              3);
      begin
         AUnit.Assertions.Assert
           (Ast.Loop_Kind_Of (S) = Ast.For_Loop, "for: loop kind");
         AUnit.Assertions.Assert
           (not Ast.For_Step (S).Present, "for: no step");
      end;
      declare
         S : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (Step_Mod, 1))),
              4);
      begin
         AUnit.Assertions.Assert (Ast.For_Step (S).Present, "for: has step");
      end;
      declare
         S : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (Do_Mod, 1))),
              2);
      begin
         AUnit.Assertions.Assert
           (Ast.Loop_Kind_Of (S) = Ast.Do_While_Loop, "do/while: kind");
      end;
      declare
         S : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements
                (Ast.Get_Body (Ast.Get_Subroutine (Repeat_Mod, 1))),
              2);
      begin
         AUnit.Assertions.Assert
           (Ast.Loop_Kind_Of (S) = Ast.Repeat_Until_Loop, "repeat: kind");
      end;
      declare
         S : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements
                (Ast.Get_Body (Ast.Get_Subroutine (Forever_Mod, 1))),
              1);
      begin
         AUnit.Assertions.Assert
           (Ast.Loop_Kind_Of (S) = Ast.Forever_Loop, "forever: kind");
      end;
      declare
         S : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements
                (Ast.Get_Body (Ast.Get_Subroutine (Block_Mod, 1))),
              2);
      begin
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Loop_Body (S)) = Ast.Nested_Block,
            "while: block body");
      end;
      Support.Assert_Parser_Error_Count (Missing_Do, 1, "while missing do");
      Support.Assert_Parser_Error_Code
        (Missing_Do,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "while missing do code");
   end Test_Loop_Statements;

   procedure Test_Module_Begin_Rejected (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Errors : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse ("module Foo is begin end.", "module begin");
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, "module begin");
      Support.Assert_Parser_Error_Code
        (Errors,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "module begin code");
   end Test_Module_Begin_Rejected;

   procedure Test_Module_Keyword_Case (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Errors : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse ("Module Empty; end.", "Module keyword case");
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, "Module keyword case");
      Support.Assert_Parser_Error_Code
        (Errors,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "Module keyword case code");
   end Test_Module_Keyword_Case;

   procedure Test_Module_Procedure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module MyModule is procedure Whatever(x : integer; y, z : float<32>) is begin end; end.";
      The_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "module procedure");
      The_Sub     : Ast.Subroutine;
      Params      : Ast.Parameter_Sequence;
   begin
      AUnit.Assertions.Assert
        (Ast.Kind (The_Module) = Ast.Module_Unit, "module unit");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (The_Module) = 1, "one procedure");
      The_Sub := Ast.Get_Subroutine (The_Module, 1);
      AUnit.Assertions.Assert (Ast.Name (The_Sub) = "Whatever", "name");
      AUnit.Assertions.Assert
        (Ast.Full_Name (The_Sub) = "MyModule.Whatever", "full name");
      AUnit.Assertions.Assert
        (not Ast.Has_Export (Ast.Get_Flags (The_Sub)), "not export");
      Params := Ast.Parameters (The_Sub);
      AUnit.Assertions.Assert (Ast.Length (Params) = 3, "three params");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Element (Params, 1).Parameter_Name)
         = "x",
         "param x");
      AUnit.Assertions.Assert
        (Ast.Element (Params, 1).Parameter_Type.Kind = Types.Integer_Kind,
         "x integer");
      AUnit.Assertions.Assert
        (Ast.Element (Params, 1).Parameter_Type.Integer_Bit_Size
         = Types.Bits_32,
         "x size 32");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Element (Params, 2).Parameter_Name)
         = "y",
         "param y");
      AUnit.Assertions.Assert
        (Ast.Element (Params, 2).Parameter_Type.Kind = Types.Float_Kind,
         "y float");
      AUnit.Assertions.Assert
        (Ast.Element (Params, 3).Parameter_Type.Float_Bit_Size = Types.Bits_32,
         "z float 32");
   end Test_Module_Procedure;

   procedure Test_Module_Trailing_Dot (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Errors : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse ("module Foo. is end.", "trailing dot");
   begin
      Support.Assert_Parser_Error_Count (Errors, 1, "trailing dot");
      Support.Assert_Parser_Error_Code
        (Errors,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "trailing dot code");
   end Test_Module_Trailing_Dot;

   procedure Test_Module_Whitespace (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Glued         : constant String := "module Empty is end.";
      Spaced        : constant String :=
        "    module Foo.Bar is    end      .    ";
      Glued_Module  : constant Ast.Module :=
        Support.Must_Parse (Glued, "glued module");
      Spaced_Module : constant Ast.Module :=
        Support.Must_Parse (Spaced, "spaced module");
   begin
      Assert_Empty_Module (Glued_Module, "Empty", "glued module");
      Assert_Empty_Module (Spaced_Module, "Foo.Bar", "spaced module");
   end Test_Module_Whitespace;

   procedure Test_Multi_Returns_And_Call_Expressions
     (The_Test : in out Fixture)
   is
      pragma Unreferenced (The_Test);
      Multi_Ret  : constant Ast.Module :=
        Support.Must_Parse
          ("module M is function Pair(X : integer) returns integer, boolean "
           & "is X, true; end.",
           "multi returns + multi-expr body");
      Call_Expr  : constant Ast.Module :=
        Support.Must_Parse
          ("module M is function Double(X : integer) returns integer is X * 2; "
           & "procedure Run() is declare Y : integer; begin "
           & "Y := M.Double(21); end; end.",
           "call expression on assignment RHS");
      Single_Ret : constant Ast.Module :=
        Support.Must_Parse
          ("module M is function Id(X : integer) returns integer is X; end.",
           "single return still parses");
      Eof_Name   : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is function F() returns integer is X",
           "eof after name primary (Starts_Call look-ahead)");
      Trunc_Dot  : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is function F() returns integer is Foo.",
           "truncated dotted callee after '.'");
      Dot_Not_Id : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is function F() returns integer is Foo.1()",
           "dotted callee after '.' is not an identifier");
      Cmp_Eof    : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is function F() returns boolean is 1 < 2",
           "comparison look-ahead at EOF");
      Eof_Assign : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure Run() is declare X, Y : integer; begin X, Y",
           "eof after multi assignment targets");
      Eof_Comma  : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure Run() is declare X : integer; begin X,",
           "eof after assignment comma");
      Bad_Assign : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure Run() is declare X, Y : integer; begin "
           & "X, Y end; end.",
           "assignment targets then end");
      Eof_Stmt   : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure Run() is begin while true do",
           "eof expecting loop body statement");
      Pair_Sub   : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Multi_Ret, 1);
      Call_Sub   : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Call_Expr, 2);
      Assign     : Ast.Statement;
   begin
      Support.Assert_Parser_Error_Count (Eof_Name, 1, "eof name primary");
      Support.Assert_Parser_Error_Count
        (Trunc_Dot, 1, "truncated dotted callee");
      Support.Assert_Parser_Error_Count
        (Dot_Not_Id, 1, "dotted callee not identifier");
      Support.Assert_Parser_Error_Count
        (Cmp_Eof, 1, "comparison look-ahead eof");
      Support.Assert_Parser_Error_Count (Eof_Assign, 1, "eof assign targets");
      Support.Assert_Parser_Error_Count (Eof_Comma, 1, "eof assign comma");
      Support.Assert_Parser_Error_Count (Bad_Assign, 1, "assign then end");
      Support.Assert_Parser_Error_Count (Eof_Stmt, 1, "eof loop body");
      AUnit.Assertions.Assert
        (Ast.Return_Arity (Pair_Sub) = 2, "multi returns arity");
      AUnit.Assertions.Assert
        (Ast.Element (Ast.Return_Types (Pair_Sub), 2).Kind
         = Types.Boolean_Kind,
         "multi returns second type");
      AUnit.Assertions.Assert
        (Ast.Body_Arity (Pair_Sub) = 2, "multi-expr body arity");
      AUnit.Assertions.Assert
        (Ast.Return_Arity (Ast.Get_Subroutine (Single_Ret, 1)) = 1,
         "single return arity");

      Assign := Ast.Element (Ast.Statements (Ast.Get_Body (Call_Sub)), 1);
      AUnit.Assertions.Assert
        (Ast.Kind (Assign) = Ast.Assignment, "call-expr assign kind");
      AUnit.Assertions.Assert
        (Ast.Element (Ast.Assignment_Of (Assign).Values, 1).Kind
         = Ast.Call_Expression,
         "call expression kind");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Call_Of (Ast.Element (Ast.Assignment_Of (Assign).Values, 1))
              .Callee_Name)
         = "M.Double",
         "call expression callee");
   end Test_Multi_Returns_And_Call_Expressions;

   procedure Test_Name_Clashes (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Arity_Overload : constant Ast.Module :=
        Support.Must_Parse
          ("module M is procedure Sink() is begin end; procedure Sink(V :"
           & " integer) is begin end; end.",
           "arity overload");
      Inactive_Name  : constant Ast.Module :=
        Support.Must_Parse
          ("module M is #if $flavor = ""native"" procedure M() is begin end; #end end.",
           "inactive module-named procedure",
           Flavor.Wasi);
   begin
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Arity_Overload) = 2,
         "arity overload: both kept");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Inactive_Name) = 0,
         "inactive module-named procedure: dropped");

      Assert_Parse_Error
        ("module M is procedure P(M : integer) is begin end; end.",
         Compiler_Parser.Name_Clash,
         "parameter named like module");
      Assert_Parse_Error
        ("module M is procedure P(P : integer) is begin end; end.",
         Compiler_Parser.Name_Clash,
         "parameter named like procedure");
      Assert_Parse_Error
        ("module M is procedure A() is begin end; procedure B(A : integer) is begin end; end.",
         Compiler_Parser.Name_Clash,
         "parameter named like subroutine");
      Assert_Parse_Error
        ("module M is procedure M() is begin end; end.",
         Compiler_Parser.Name_Clash,
         "procedure named like module");
      Assert_Parse_Error
        ("module M is function M(X : integer) returns integer is X; end.",
         Compiler_Parser.Name_Clash,
         "function named like module");
      Assert_Parse_Error
        ("module M is procedure A() is begin end; procedure B() is declare A : integer; begin end; end.",
         Compiler_Parser.Name_Clash,
         "local named like subroutine");
      Assert_Parse_Error
        ("module M is procedure P(X : integer) is declare X : integer; begin end; end.",
         Compiler_Parser.Name_Clash,
         "local named like parameter");
      Assert_Parse_Error
        ("program Demo is declare Demo : integer; begin end.",
         Compiler_Parser.Name_Clash,
         "local named like program");
      Assert_Parse_Error
        ("module M is procedure Run() is declare Run : integer; begin end; end.",
         Compiler_Parser.Name_Clash,
         "local named like procedure");
      Assert_Parse_Error
        ("program P is declare X : integer; begin declare X : boolean; begin end; end.",
         Compiler_Parser.Name_Clash,
         "local shadows enclosing local");
      Assert_Parse_Error
        ("program P is declare X, X : integer; begin end.",
         Compiler_Parser.Name_Clash,
         "local duplicated in group");
      Assert_Parse_Error
        ("program P is begin using P; begin end; end.",
         Compiler_Parser.Name_Clash,
         "nested block using of program");
      Assert_Parse_Error
        ("program P is begin using Lib; using Lib; begin end; end.",
         Compiler_Parser.Name_Clash,
         "nested block duplicate using");
      Assert_Parse_Error
        ("program P is declare X : integer; begin using X; begin end; end.",
         Compiler_Parser.Name_Clash,
         "nested block using named like local");
      Assert_Parse_Error
        ("using P; program P is begin end.",
         Compiler_Parser.Name_Clash,
         "unit using named like program");
   end Test_Name_Clashes;

   procedure Test_Native_Procedure (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      package U renames Ada.Strings.Unbounded;
      Exported_Source  : constant String :=
        "module Lib is export @native(""libx"", ""print_fn"") procedure print(value : integer); end.";
      Plain_Source     : constant String :=
        "module Lib is @native(""libx"", ""print_fn"") procedure print(value : integer); end.";
      Intrinsic_Source : constant String :=
        "module Lib is export @intrinsic procedure print(value : integer); end.";
      Obsolete         :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module Lib is native(""wasi"", ""native-print-integer"") procedure print(value : integer); end.",
             "obsolete native");
      With_Body        :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module Lib is @native(""libx"", ""print_fn"") procedure print(value : integer);"
             & " begin end; end.",
             "native with begin");
      Intrinsic_Body   :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module Lib is @intrinsic procedure print(value : integer) is begin end; end.",
             "intrinsic with begin");
      Missing_Comma    :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module Lib is @native(""libx"" ""print_fn"") procedure"
             & " print(value : integer); end.",
             "native missing comma");
      Missing_Paren    :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module Lib is @native ""libx"", ""print_fn"" procedure"
             & " print(value : integer); end.",
             "native missing paren");
      Exported_Module  : constant Ast.Module :=
        Support.Must_Parse (Exported_Source, "native export");
      Plain_Module     : constant Ast.Module :=
        Support.Must_Parse (Plain_Source, "native plain");
      Intrinsic_Mod    : constant Ast.Module :=
        Support.Must_Parse (Intrinsic_Source, "intrinsic");
      Exported_Sub     : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Exported_Module, 1);
      Plain_Sub        : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Plain_Module, 1);
      Intrinsic_Sub    : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Intrinsic_Mod, 1);
      Exported_Native  : constant Ast.Native_Binding_Option :=
        Ast.Native (Exported_Sub);
      Plain_Native     : constant Ast.Native_Binding_Option :=
        Ast.Native (Plain_Sub);
   begin
      AUnit.Assertions.Assert
        (Ast.Has_Export (Ast.Get_Flags (Exported_Sub)), "exported has export");
      AUnit.Assertions.Assert
        (Ast.Has_Native (Ast.Get_Flags (Exported_Sub)), "exported has native");
      AUnit.Assertions.Assert
        (Ast.Name (Exported_Sub) = "print", "exported name");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Statements (Ast.Get_Body (Exported_Sub))) = 0,
         "exported empty body");
      AUnit.Assertions.Assert
        (Exported_Native.Present, "exported binding present");
      AUnit.Assertions.Assert
        (U.To_String (Exported_Native.Value.Library) = "libx",
         "exported library");
      AUnit.Assertions.Assert
        (U.To_String (Exported_Native.Value.Function_Name) = "print_fn",
         "exported function");
      AUnit.Assertions.Assert
        (not Ast.Has_Export (Ast.Get_Flags (Plain_Sub)), "plain no export");
      AUnit.Assertions.Assert
        (Ast.Has_Native (Ast.Get_Flags (Plain_Sub)), "plain has native");
      AUnit.Assertions.Assert (Plain_Native.Present, "plain binding present");
      AUnit.Assertions.Assert
        (U.To_String (Plain_Native.Value.Library) = "libx", "plain library");
      AUnit.Assertions.Assert
        (U.To_String (Plain_Native.Value.Function_Name) = "print_fn",
         "plain function");
      AUnit.Assertions.Assert
        (Ast.Has_Export (Ast.Get_Flags (Intrinsic_Sub)), "intrinsic export");
      AUnit.Assertions.Assert
        (Ast.Has_Intrinsic (Ast.Get_Flags (Intrinsic_Sub)), "intrinsic flag");
      AUnit.Assertions.Assert
        (not Ast.Has_Native (Ast.Get_Flags (Intrinsic_Sub)),
         "intrinsic not native");
      AUnit.Assertions.Assert
        (not Ast.Native (Intrinsic_Sub).Present, "intrinsic no binding");
      Support.Assert_Parser_Error_Count (Obsolete, 1, "obsolete native");
      Support.Assert_Parser_Error_Code
        (Obsolete,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "obsolete native code");
      Support.Assert_Parser_Error_Count (With_Body, 1, "native with begin");
      Support.Assert_Parser_Error_Code
        (With_Body,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "native with begin code");
      Support.Assert_Parser_Error_Count
        (Intrinsic_Body, 1, "intrinsic with begin");
      Support.Assert_Parser_Error_Code
        (Intrinsic_Body,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "intrinsic with begin code");
      Support.Assert_Parser_Error_Count
        (Missing_Comma, 1, "native missing comma");
      Support.Assert_Parser_Error_Code
        (Missing_Comma,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "native missing comma code");
      Support.Assert_Parser_Error_Count
        (Missing_Paren, 1, "native missing paren");
      Support.Assert_Parser_Error_Code
        (Missing_Paren,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "native missing paren code");
   end Test_Native_Procedure;

   procedure Test_Native_Syntax_Errors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
   begin
      Assert_Parse_Error
        ("module M is @native procedure P(); end.",
         Compiler_Parser.Unexpected_Token,
         "native missing binding");
      Assert_Parse_Error
        ("module M is @native(1, ""f"") procedure P(); end.",
         Compiler_Parser.Unexpected_Token,
         "native library not a string");
      Assert_Parse_Error
        ("module M is @native(""l"", 1) procedure P(); end.",
         Compiler_Parser.Unexpected_Token,
         "native function not a string");
      Assert_Parse_Error
        ("module M is @native(""l"", ""f"" procedure P(); end.",
         Compiler_Parser.Unexpected_Token,
         "native missing close parenthesis");
      Assert_Parse_Error
        ("module M is @native(",
         Compiler_Parser.Unexpected_End_Of_Input,
         "native library at end of input");
      Assert_Parse_Error
        ("module M is @native(""l""",
         Compiler_Parser.Unexpected_End_Of_Input,
         "native comma at end of input");
      Assert_Parse_Error
        ("module M is @native(""l"",",
         Compiler_Parser.Unexpected_End_Of_Input,
         "native function at end of input");
      Assert_Parse_Error
        ("module M is @native(""l"", ""f"" ",
         Compiler_Parser.Unexpected_End_Of_Input,
         "native close at end of input");
      Assert_Parse_Error
        ("module M is @native(""l"", ""f"") begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "native without procedure keyword");
      Assert_Parse_Error
        ("module M is @intrinsic end.",
         Compiler_Parser.Unexpected_Token,
         "intrinsic without procedure keyword");
      Assert_Parse_Error
        ("module M is @intrinsic @native(""l"", ""f"") procedure P(); end.",
         Compiler_Parser.Unexpected_Token,
         "intrinsic followed by native");
      Assert_Parse_Error
        ("module M is export @intrinsic procedure P(x : integer; x : integer); end.",
         Compiler_Parser.Name_Clash,
         "intrinsic duplicate parameter");
      Assert_Parse_Error
        ("module M is @intrinsic procedure P(); @intrinsic procedure P(); end.",
         Compiler_Parser.Name_Clash,
         "intrinsic duplicate signature");
   end Test_Native_Syntax_Errors;

   procedure Test_Obsolete_Import (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Unit_Leading    :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("import Foo; program P is begin end.",
             "obsolete import unit-leading");
      Block_Preamble  :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is import Foo is begin end.",
             "obsolete import block preamble");
      Statement_Start :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is begin import Foo; end.",
             "obsolete import statement start");
      Nested_Preamble :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("program P is begin begin import Foo is begin end; end; end.",
             "obsolete nested");
   begin
      Support.Assert_Parser_Error_Count
        (Unit_Leading, 1, "obsolete import unit-leading");
      Support.Assert_Parser_Error_Code
        (Unit_Leading,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "obsolete import unit-leading code");
      Support.Assert_Parser_Error_Count
        (Block_Preamble, 1, "obsolete import block preamble");
      Support.Assert_Parser_Error_Code
        (Block_Preamble,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "obsolete import block preamble code");
      Support.Assert_Parser_Error_Count
        (Statement_Start, 1, "obsolete import statement start");
      Support.Assert_Parser_Error_Code
        (Statement_Start,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "obsolete import statement start code");
      Support.Assert_Parser_Error_Count
        (Nested_Preamble, 1, "obsolete import nested");
      Support.Assert_Parser_Error_Code
        (Nested_Preamble,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "obsolete import nested code");
   end Test_Obsolete_Import;

   procedure Test_Overload_Signatures (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Different : constant Ast.Module :=
        Support.Must_Parse
          ("module M is procedure Sink(V : integer) is begin end; "
           & "procedure Sink(V : boolean) is begin end; end.",
           "different param types");
      Identical : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure Sink(V : integer) is begin end; "
           & "procedure Sink(X : integer) is begin end; end.",
           "identical param types");
      Zero_Dup  : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is procedure Sink() is begin end; procedure Sink() is begin end; end.",
           "duplicate nullary");
   begin
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Different) = 2, "two overloads parsed");
      AUnit.Assertions.Assert
        (Ast.Name (Ast.Get_Subroutine (Different, 1)) = "Sink", "first Sink");
      AUnit.Assertions.Assert
        (Ast.Name (Ast.Get_Subroutine (Different, 2)) = "Sink", "second Sink");
      Support.Assert_Parser_Error_Code
        (Identical, 1, Lovelace.Compiler.Parser.Name_Clash, "identical types");
      Support.Assert_Parser_Error_Code
        (Zero_Dup,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "duplicate nullary");
   end Test_Overload_Signatures;

   procedure Test_Procedure_Syntax_Errors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
   begin
      Assert_Parse_Error
        ("module M is 5 end.",
         Compiler_Parser.Unexpected_Token,
         "declaration expected but literal found");
      Assert_Parse_Error
        ("module M is procedure begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "procedure name missing");
      Assert_Parse_Error
        ("module M is procedure P begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "procedure missing open parenthesis");
      Assert_Parse_Error
        ("module M is procedure P(x : integer begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "procedure missing close parenthesis");
      Assert_Parse_Error
        ("module M is procedure P() begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "procedure missing semicolon");
      Assert_Parse_Error
        ("module M is procedure P(x integer) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "parameter missing colon");
      Assert_Parse_Error
        ("module M is procedure P(5 : integer) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "parameter name is a literal");
      Assert_Parse_Error
        ("module M is procedure P(x : integer; ) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "parameter group after separator missing");
      Assert_Parse_Error
        ("module M is procedure P(x : integer; y : ) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "second parameter type missing");
      Assert_Parse_Error
        ("module M is procedure P(x, y : ) is begin" & " end; end.",
         Compiler_Parser.Unexpected_Token,
         "grouped type missing");
      Assert_Parse_Error
        ("module M is procedure P(); end; end.",
         Compiler_Parser.Unexpected_Token,
         "procedure body begin missing");
      Assert_Parse_Error
        ("module M is procedure P() is begin end end.",
         Compiler_Parser.Unexpected_Token,
         "procedure end semicolon missing");
      Assert_Parse_Error
        ("module M is procedure P() is begin Lib.Put(1); end; end",
         Compiler_Parser.Unexpected_End_Of_Input,
         "module full stop at end");
      Assert_Parse_Error
        ("module M is procedure P() is begin 5; end; end.",
         Compiler_Parser.Unexpected_Token,
         "statement is a literal");
      Assert_Parse_Error
        ("module M is procedure P() is declare begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "procedure declare without declarations");
   end Test_Procedure_Syntax_Errors;

   procedure Test_Qualified_Calls (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Module_Source  : constant String :=
        "module Calls is"
        & ASCII.LF
        & "procedure Sink(Value : integer) is begin end;"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   Calls.Sink(42);"
        & ASCII.LF
        & "   Calls.Sink();"
        & ASCII.LF
        & "   Calls.Sink(1, 2);"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Program_Source : constant String :=
        "program Hello is"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   std.io.print(42);"
        & ASCII.LF
        & "end.";
      The_Module     : constant Ast.Module :=
        Support.Must_Parse (Module_Source, "module calls");
      The_Program    : constant Ast.Module :=
        Support.Must_Parse (Program_Source, "program call");
      Unqualified    :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module Calls is procedure Run() is begin Sink(42); end; end.",
             "unqualified call");
      Float_Arg      :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module Calls is procedure Run() is begin Calls.Sink(1.5); end; end.",
             "float arg");
      Missing_Semi   :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module Calls is procedure Run() is begin"
             & " Calls.Sink(42) end; end.",
             "missing semicolon");
   begin
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (The_Module) = 2, "two procedures");
      declare
         Run_Body : constant Ast.Statement_Sequence :=
           Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (The_Module, 2)));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Run_Body) = 3, "three statements");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Call_Of (Ast.Element (Run_Body, 1)).Callee_Name)
            = "Calls.Sink",
            "callee name");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Call_Of (Ast.Element (Run_Body, 1)).Arguments) = 1,
            "one arg");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element
                 (Ast.Call_Of (Ast.Element (Run_Body, 1)).Arguments, 1)
                 .Lexeme)
            = "42",
            "arg lexeme");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Call_Of (Ast.Element (Run_Body, 2)).Arguments) = 0,
            "nullary");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Call_Of (Ast.Element (Run_Body, 3)).Arguments) = 2,
            "two args");
      end;

      declare
         Program_Body : constant Ast.Statement_Sequence :=
           Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (The_Program, 1)));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Program_Body) = 1, "program one statement");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Call_Of (Ast.Element (Program_Body, 1)).Callee_Name)
            = "std.io.print",
            "program callee");
      end;

      Support.Assert_Parser_Error_Count (Unqualified, 1, "unqualified");
      Support.Assert_Parser_Error_Code
        (Unqualified,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "unqualified code");
      Support.Assert_Parser_Error_Count (Float_Arg, 1, "float arg");
      Support.Assert_Parser_Error_Code
        (Float_Arg,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "float arg code");
      Support.Assert_Parser_Error_Count (Missing_Semi, 1, "missing semicolon");
      Support.Assert_Parser_Error_Code
        (Missing_Semi,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "missing semicolon code");
   end Test_Qualified_Calls;

   procedure Test_Result_Assignments (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Nested_Mod   : constant Ast.Module :=
        Support.Must_Parse
          ("program P is begin begin := 42; end; end.", "nested result");
      Multi_Mod    : constant Ast.Module :=
        Support.Must_Parse
          ("program P is begin begin := 1, 2; end; end.", "multi result");
      Top_Mod      : constant Ast.Module :=
        Support.Must_Parse
          ("program P is begin := 1; end.", "top-level result parses");
      Loop_Mod     : constant Ast.Module :=
        Support.Must_Parse
          ("program P is declare F : boolean; begin F := true; "
           & "while F do := 1; end.",
           "loop body result");
      Unpack_Mod   : constant Ast.Module :=
        Support.Must_Parse
          ("program P is declare A, B, T : integer; begin A, B := T; end.",
           "single rhs unpack parses");
      Missing_Expr : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is begin begin := ; end; end.", "result missing rhs");
      Missing_Semi : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is begin begin := 1 end; end.", "result missing ;");

      function First_Statement (The_Module : Ast.Module) return Ast.Statement;
      --  First statement of the program body.

      function First_Statement (The_Module : Ast.Module) return Ast.Statement
      is
      begin
         return
           Ast.Element
             (Ast.Statements
                (Ast.Get_Body (Ast.Get_Subroutine (The_Module, 1))),
              1);
      end First_Statement;
   begin
      declare
         Outer : constant Ast.Statement := First_Statement (Nested_Mod);
         Inner : constant Ast.Statement :=
           Ast.Element (Ast.Statements (Ast.Block_Of (Outer)), 1);
      begin
         AUnit.Assertions.Assert
           (Ast.Kind (Outer) = Ast.Nested_Block, "nested result: outer");
         AUnit.Assertions.Assert
           (Ast.Kind (Inner) = Ast.Result_Assignment, "nested result: kind");
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Result_Values (Inner)) = 1,
            "nested result: one value");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Ast.Result_Values (Inner), 1).Lexeme)
            = "42",
            "nested result: 42");
      end;
      declare
         Inner : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements (Ast.Block_Of (First_Statement (Multi_Mod))), 1);
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Ast.Result_Values (Inner)) = 2,
            "multi result: two values");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Ast.Element (Ast.Result_Values (Inner), 2).Lexeme)
            = "2",
            "multi result: second value");
      end;
      AUnit.Assertions.Assert
        (Ast.Kind (First_Statement (Top_Mod)) = Ast.Result_Assignment,
         "top-level result parses");
      declare
         Loop_Stmt : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements (Ast.Get_Body (Ast.Get_Subroutine (Loop_Mod, 1))),
              2);
      begin
         AUnit.Assertions.Assert
           (Ast.Kind (Ast.Loop_Body (Loop_Stmt)) = Ast.Result_Assignment,
            "loop body result");
      end;
      declare
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of (First_Statement (Unpack_Mod));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Assign.Targets) = 2, "unpack: two targets");
         AUnit.Assertions.Assert
           (Ast.Length (Assign.Values) = 1, "unpack: one value");
      end;
      Support.Assert_Parser_Error_Count
        (Missing_Expr, 1, "result missing rhs");
      Support.Assert_Parser_Error_Code
        (Missing_Expr,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "result missing rhs code");
      Support.Assert_Parser_Error_Count (Missing_Semi, 1, "result missing ;");
      Support.Assert_Parser_Error_Code
        (Missing_Semi,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "result missing ; code");
   end Test_Result_Assignments;

   procedure Test_Trailing_And_Keyword_Case (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Trailing   : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program Hello is begin end. begin", "trailing");
      Program_Id : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("Program Hello; begin end.", "Program keyword case");
   begin
      Support.Assert_Parser_Error_Count (Trailing, 1, "trailing");
      Support.Assert_Parser_Error_Code
        (Trailing,
         1,
         Lovelace.Compiler.Parser.Unexpected_Trailing,
         "trailing code");
      Support.Assert_Parser_Error_Count
        (Program_Id, 1, "Program keyword case");
      Support.Assert_Parser_Error_Code
        (Program_Id,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "Program keyword case code");
   end Test_Trailing_And_Keyword_Case;

   procedure Test_Type_Syntax_Errors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Sizes : constant Ast.Module :=
        Support.Must_Parse
          ("module M is procedure P(a : integer<8>; b : unsigned integer<16>; c : signed integer<64>; "
           & "d : float<64>; e : float; f : unsigned integer; g : integer<32>; h : float<32>) is "
           & "begin end; end.",
           "integer and float sizes");
   begin
      declare
         Params : constant Ast.Parameter_Sequence :=
           Ast.Parameters (Ast.Get_Subroutine (Sizes, 1));
      begin
         AUnit.Assertions.Assert
           (Ast.Length (Params) = 8, "sizes: eight parameters");
         AUnit.Assertions.Assert
           (Ast.Element (Params, 1).Parameter_Type.Integer_Bit_Size
            = Types.Bits_8,
            "sizes: a");
         AUnit.Assertions.Assert
           (Ast.Element (Params, 2).Parameter_Type.Integer_Bit_Size
            = Types.Bits_16,
            "sizes: b");
         AUnit.Assertions.Assert
           (Ast.Element (Params, 2).Parameter_Type.The_Signedness
            = Types.Unsigned,
            "sizes: b unsigned");
         AUnit.Assertions.Assert
           (Ast.Element (Params, 3).Parameter_Type.Integer_Bit_Size
            = Types.Bits_64,
            "sizes: c");
         AUnit.Assertions.Assert
           (Ast.Element (Params, 3).Parameter_Type.The_Signedness
            = Types.Signed,
            "sizes: c signed");
         AUnit.Assertions.Assert
           (Ast.Element (Params, 4).Parameter_Type.Float_Bit_Size
            = Types.Bits_64,
            "sizes: d");
         AUnit.Assertions.Assert
           (Ast.Element (Params, 5).Parameter_Type.Float_Bit_Size
            = Types.Bits_32,
            "sizes: e");
         AUnit.Assertions.Assert
           (Ast.Element (Params, 6).Parameter_Type.Integer_Bit_Size
            = Types.Bits_32,
            "sizes: f");
         AUnit.Assertions.Assert
           (Ast.Element (Params, 7).Parameter_Type.Integer_Bit_Size
            = Types.Bits_32,
            "sizes: g integer<32>");
         AUnit.Assertions.Assert
           (Ast.Element (Params, 8).Parameter_Type.Float_Bit_Size
            = Types.Bits_32,
            "sizes: h float<32>");
      end;

      Assert_Parse_Detail
        ("module M is procedure P(x : float<x>) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "expected float size 32 or 64, found identifier ""x""",
         "float size not a literal");
      Assert_Parse_Detail
        ("module M is procedure P(x : float<16>) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "invalid float size ""16""; expected 32 or 64",
         "float size invalid");
      Assert_Parse_Detail
        ("module M is procedure P(x : integer<x>) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "expected integer size 8, 16, 32, or 64, found identifier ""x""",
         "integer size not a literal");
      Assert_Parse_Detail
        ("module M is procedure P(x : integer<7>) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "invalid integer size ""7""; expected 8, 16, 32, or 64",
         "integer size invalid");
      Assert_Parse_Error
        ("module M is procedure P(x : float<32; y : integer) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "float size missing close angle");
      Assert_Parse_Error
        ("module M is procedure P(x : integer<16; y : integer) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "integer size missing close angle");
      Assert_Parse_Error
        ("module M is procedure P(x : float<",
         Compiler_Parser.Unexpected_End_Of_Input,
         "float size at end of input");
      Assert_Parse_Error
        ("module M is procedure P(x : float<32",
         Compiler_Parser.Unexpected_End_Of_Input,
         "float close angle at end");
      Assert_Parse_Error
        ("module M is procedure P(x : integer<",
         Compiler_Parser.Unexpected_End_Of_Input,
         "integer size at end of input");
      Assert_Parse_Error
        ("module M is procedure P(x : integer<64",
         Compiler_Parser.Unexpected_End_Of_Input,
         "integer close angle at end");
      Assert_Parse_Error
        ("module M is procedure P(x : 5) is begin" & " end; end.",
         Compiler_Parser.Unexpected_Token,
         "type name is a literal");
      Assert_Parse_Error
        ("module M is procedure P(x : unsigned float) is begin end; end.",
         Compiler_Parser.Unexpected_Token,
         "unsigned without integer");
      Assert_Parse_Error
        ("module M is procedure P(x : signed) is begin" & " end; end.",
         Compiler_Parser.Unexpected_Token,
         "signed without type");
      Assert_Parse_Error
        ("module M is procedure P(x : unsigned",
         Compiler_Parser.Unexpected_End_Of_Input,
         "unsigned at end of input");
   end Test_Type_Syntax_Errors;

   procedure Test_Using_Declarations (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Program_Source : constant String :=
        "using std.io;"
        & ASCII.LF
        & "using Other;"
        & ASCII.LF
        & "program Hello is"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "end.";
      Module_Source  : constant String :=
        "using Lib.A;"
        & ASCII.LF
        & "module Host is"
        & ASCII.LF
        & "procedure P() is begin end;"
        & ASCII.LF
        & "end.";
      Program_Module : constant Ast.Module :=
        Support.Must_Parse (Program_Source, "program usings");
      Module_Module  : constant Ast.Module :=
        Support.Must_Parse (Module_Source, "module usings");
      Block_Using    : constant Ast.Module :=
        Support.Must_Parse
          ("program P is using X; begin end.", "using in program block");
      After_Module   :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module M is procedure P() is begin end; using X; end.",
             "using after procedure");
      In_Body        :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module M is procedure P() is begin using X; end; end.",
             "using without begin");
      In_Flavor      :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("module M is #if $flavor = ""wasi"" using X;" & " #end end.",
             "using in flavor",
             Flavor.Wasi);
      Duplicate      :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("using A; using A; program P is begin end.", "duplicate using");
      Self_Using     :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("using Hello; program Hello is begin end.", "self using");
      Only_Using     :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse ("using Foo;", "using only");
      Missing_Semi   :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("using Foo.Bar program P is begin end.",
             "using missing semicolon");
      Trailing_Dot   :
        constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
          Support.Must_Fail_Parse
            ("using Foo.; program P is begin end.", "using trailing dot");
   begin
      AUnit.Assertions.Assert
        (Ast.Kind (Program_Module) = Ast.Program_Unit, "program usings: kind");
      AUnit.Assertions.Assert
        (Ast.Name (Program_Module) = "Hello", "program usings: name");
      AUnit.Assertions.Assert
        (Ast.Using_Count (Program_Module) = 2, "program usings: count");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Get_Using (Program_Module, 1).Module_Name)
         = "std.io",
         "program usings: first");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Get_Using (Program_Module, 2).Module_Name)
         = "Other",
         "program usings: second");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Program_Module) = 1,
         "program usings: entrypoint");

      AUnit.Assertions.Assert
        (Ast.Kind (Module_Module) = Ast.Module_Unit, "module usings: kind");
      AUnit.Assertions.Assert
        (Ast.Name (Module_Module) = "Host", "module usings: name");
      AUnit.Assertions.Assert
        (Ast.Using_Count (Module_Module) = 1, "module usings: count");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Get_Using (Module_Module, 1).Module_Name)
         = "Lib.A",
         "module usings: first");
      AUnit.Assertions.Assert
        (Ast.Subroutine_Count (Module_Module) = 1, "module usings: procedure");

      AUnit.Assertions.Assert
        (Ast.Using_Count (Block_Using) = 0, "block using is not unit-leading");
      AUnit.Assertions.Assert
        (Ast.Length
           (Ast.Usings (Ast.Get_Body (Ast.Get_Subroutine (Block_Using, 1))))
         = 1,
         "block using: one using");
      Support.Assert_Parser_Error_Count
        (After_Module, 1, "using after procedure");
      Support.Assert_Parser_Error_Code
        (After_Module,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "using after procedure code");
      Support.Assert_Parser_Error_Count (In_Body, 1, "using without begin");
      Support.Assert_Parser_Error_Code
        (In_Body,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "using without begin code");
      Support.Assert_Parser_Error_Count (In_Flavor, 1, "using in flavor");
      Support.Assert_Parser_Error_Code
        (In_Flavor,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "using in flavor code");
      Support.Assert_Parser_Error_Count (Duplicate, 1, "duplicate using");
      Support.Assert_Parser_Error_Code
        (Duplicate,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "duplicate using code");
      Support.Assert_Parser_Error_Count (Self_Using, 1, "self using");
      Support.Assert_Parser_Error_Code
        (Self_Using,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "self using code");
      Support.Assert_Parser_Error_Count (Only_Using, 1, "using only");
      Support.Assert_Parser_Error_Code
        (Only_Using,
         1,
         Lovelace.Compiler.Parser.Unexpected_End_Of_Input,
         "using only code");
      Support.Assert_Parser_Error_Count
        (Missing_Semi, 1, "using missing semicolon");
      Support.Assert_Parser_Error_Code
        (Missing_Semi,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "using missing semicolon code");
      Support.Assert_Parser_Error_Count
        (Trailing_Dot, 1, "using trailing dot");
      Support.Assert_Parser_Error_Code
        (Trailing_Dot,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "using trailing dot code");
   end Test_Using_Declarations;

   procedure Test_Value_Yielding_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Block_Src    : constant String :=
        "program P is declare X : integer; begin X := begin := 1; end; end.";
      Declare_Src  : constant String :=
        "program P is declare X : integer; begin "
        & "X := declare T : integer; begin T := 1; := T + 1; end; end.";
      Pair_Src     : constant String :=
        "program P is declare A, B : integer; begin A, B := begin := 1, 2; end; end.";
      While_Src    : constant String :=
        "program P is declare F : boolean; Y : integer; begin F := true; "
        & "Y := while F do begin := 1; F := false; end; end.";
      For_Src      : constant String :=
        "program P is declare I, Y : integer; begin Y := for I between 1 and 3 do := I; end.";
      Do_Src       : constant String :=
        "program P is declare F : boolean; Y : integer; begin F := false; "
        & "Y := do := 1; while F; end.";
      Repeat_Src   : constant String :=
        "program P is declare F : boolean; Y : integer; begin F := true; "
        & "Y := repeat := 1; until F; end.";
      Forever_Src  : constant String :=
        "program P is declare Y : integer; begin Y := forever := 1; end.";
      Nested_Src   : constant String :=
        "program P is declare F : boolean; begin F := true; "
        & "begin := while F do := 1; end; end.";
      Function_Src : constant String :=
        "module M is function F() returns integer is begin := 1; end; end.";
      Block_Mod    : constant Ast.Module :=
        Support.Must_Parse (Block_Src, "block expr");
      Declare_Mod  : constant Ast.Module :=
        Support.Must_Parse (Declare_Src, "block expr declare");
      Pair_Mod     : constant Ast.Module :=
        Support.Must_Parse (Pair_Src, "block expr pair");
      While_Mod    : constant Ast.Module :=
        Support.Must_Parse (While_Src, "while expr");
      For_Mod      : constant Ast.Module :=
        Support.Must_Parse (For_Src, "for expr");
      Do_Mod       : constant Ast.Module :=
        Support.Must_Parse (Do_Src, "do expr");
      Repeat_Mod   : constant Ast.Module :=
        Support.Must_Parse (Repeat_Src, "repeat expr");
      Forever_Mod  : constant Ast.Module :=
        Support.Must_Parse (Forever_Src, "forever expr");
      Nested_Mod   : constant Ast.Module :=
        Support.Must_Parse (Nested_Src, "loop expr in result");
      Function_Mod : constant Ast.Module :=
        Support.Must_Parse (Function_Src, "function block body");
      Missing_Semi : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is declare X : integer; begin X := begin := 1; end end.",
           "block expr missing ;");
      Local_Clash  : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("program P is declare X : integer; begin "
           & "X := declare X : integer; begin := 1; end; end.",
           "block expr local clash");
      Formal_Clash : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse
          ("module M is function F(X : integer) returns integer is "
           & "declare X : integer; begin := 1; end; end.",
           "function block formal clash");

      function Value_At
        (The_Module : Ast.Module; Index : Positive) return Ast.Expression;
      --  First RHS of the assignment at statement Index of the program body.

      procedure Assert_Loop
        (The_Module : Ast.Module;
         Index      : Positive;
         Expected   : Ast.Loop_Kind;
         Message    : String);
      --  RHS at statement Index is a Loop_Expression of kind Expected.

      procedure Assert_Loop
        (The_Module : Ast.Module;
         Index      : Positive;
         Expected   : Ast.Loop_Kind;
         Message    : String)
      is
         Value : constant Ast.Expression := Value_At (The_Module, Index);
      begin
         AUnit.Assertions.Assert
           (Value.Kind = Ast.Loop_Expression, Message & ": kind");
         AUnit.Assertions.Assert
           (Ast.Loop_Kind_Of (Ast.Loop_Of (Value)) = Expected,
            Message & ": loop kind");
      end Assert_Loop;

      function Value_At
        (The_Module : Ast.Module; Index : Positive) return Ast.Expression
      is
         Assign : constant Ast.Assignment_Statement :=
           Ast.Assignment_Of
             (Ast.Element
                (Ast.Statements
                   (Ast.Get_Body (Ast.Get_Subroutine (The_Module, 1))),
                 Index));
      begin
         return Ast.Element (Assign.Values, 1);
      end Value_At;
   begin
      declare
         Value : constant Ast.Expression := Value_At (Block_Mod, 1);
         Inner : constant Ast.Statement :=
           Ast.Element (Ast.Statements (Ast.Block_Of (Value)), 1);
      begin
         AUnit.Assertions.Assert
           (Value.Kind = Ast.Block_Expression, "block expr: kind");
         AUnit.Assertions.Assert
           (Ast.Kind (Inner) = Ast.Result_Assignment,
            "block expr: result inside");
         AUnit.Assertions.Assert
           (Value.Span.First.Column = 46, "block expr: span starts at begin");
      end;
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Locals (Ast.Block_Of (Value_At (Declare_Mod, 1))))
         = 1,
         "block expr declare: one local");
      AUnit.Assertions.Assert
        (Value_At (Pair_Mod, 1).Kind = Ast.Block_Expression,
         "block expr pair: kind");
      Assert_Loop (While_Mod, 2, Ast.While_Loop, "while expr");
      Assert_Loop (For_Mod, 1, Ast.For_Loop, "for expr");
      Assert_Loop (Do_Mod, 2, Ast.Do_While_Loop, "do expr");
      Assert_Loop (Repeat_Mod, 2, Ast.Repeat_Until_Loop, "repeat expr");
      Assert_Loop (Forever_Mod, 1, Ast.Forever_Loop, "forever expr");
      declare
         Outer  : constant Ast.Statement :=
           Ast.Element
             (Ast.Statements
                (Ast.Get_Body (Ast.Get_Subroutine (Nested_Mod, 1))),
              2);
         Result : constant Ast.Statement :=
           Ast.Element (Ast.Statements (Ast.Block_Of (Outer)), 1);
      begin
         AUnit.Assertions.Assert
           (Ast.Element (Ast.Result_Values (Result), 1).Kind
            = Ast.Loop_Expression,
            "loop expr in result: kind");
      end;
      declare
         The_Function : constant Ast.Subroutine :=
           Ast.Get_Subroutine (Function_Mod, 1);
      begin
         AUnit.Assertions.Assert
           (Ast.Has_Expression_Body (The_Function),
            "function block body: expression body");
         AUnit.Assertions.Assert
           (Ast.Expression_Body (The_Function).Kind = Ast.Block_Expression,
            "function block body: kind");
      end;
      Support.Assert_Parser_Error_Count
        (Missing_Semi, 1, "block expr missing ;");
      Support.Assert_Parser_Error_Code
        (Missing_Semi,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "block expr missing ; code");
      Support.Assert_Parser_Error_Count
        (Local_Clash, 1, "block expr local clash");
      Support.Assert_Parser_Error_Code
        (Local_Clash,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "block expr local clash code");
      Support.Assert_Parser_Error_Count
        (Formal_Clash, 1, "function block formal clash");
      Support.Assert_Parser_Error_Code
        (Formal_Clash,
         1,
         Lovelace.Compiler.Parser.Name_Clash,
         "function block formal clash code");
   end Test_Value_Yielding_Expressions;

   procedure Test_Version_Attribute (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Program_Module : constant Ast.Module :=
        Support.Must_Parse
          ("@version(""1.2.3"") program P is begin end.", "version program");
      Module_Module  : constant Ast.Module :=
        Support.Must_Parse
          ("using Lib; @version(""2.0.1-preview.4"") module M is end.",
           "version module with using");
   begin
      AUnit.Assertions.Assert
        (Ast.Version_Attribute (Program_Module) = "1.2.3",
         "version program: text");
      AUnit.Assertions.Assert
        (Ast.Version_Attribute (Module_Module) = "2.0.1-preview.4",
         "version module: text");
      AUnit.Assertions.Assert
        (Ast.Using_Count (Module_Module) = 1, "version module: using kept");

      Assert_Parse_Error
        ("@version program P is begin end.",
         Compiler_Parser.Unexpected_Token,
         "version missing open parenthesis");
      Assert_Parse_Error
        ("@version(1) program P is begin end.",
         Compiler_Parser.Unexpected_Token,
         "version not a string");
      Assert_Parse_Error
        ("@version(""bogus"") program P is begin end.",
         Compiler_Parser.Invalid_Module_Version,
         "version invalid text");
      Assert_Parse_Error
        ("@version("""") program P is begin end.",
         Compiler_Parser.Invalid_Module_Version,
         "version empty text");
      Assert_Parse_Error
        ("@version(""1.0.0"" program P is begin end.",
         Compiler_Parser.Unexpected_Token,
         "version missing close parenthesis");
      Assert_Parse_Error
        ("@version(""1.0.0"") @version(""1.0.0"") program P is begin end.",
         Compiler_Parser.Unexpected_Token,
         "version repeated");

      --  Tokenize `@version` then parse against same-length `@versiom` (span-aligned typo).
      declare
         Tok_Source : constant String :=
           "@version(""1.0.0"") program P is begin end.";
         Par_Source : constant String :=
           "@versiom(""1.0.0"") program P is begin end.";
         Original   : constant Tokens.Token_Sequence :=
           Support.Must_Succeed (Tok_Source, "version tokens");
         Result     : constant Compiler_Parser.Parse_Result :=
           Compiler_Parser.Parse (Par_Source, Original, Flavor.Default);
      begin
         AUnit.Assertions.Assert
           (Tok_Source'Length = Par_Source'Length,
            "version rewrite: same length");
         case Result.Ok is
            when True  =>
               AUnit.Assertions.Assert
                 (False, "version wrong lexeme: expected failure");

            when False =>
               Support.Assert_Parser_Error_Count
                 (Result.Errors, 1, "version wrong lexeme");
               Support.Assert_Parser_Error_Code
                 (Result.Errors,
                  1,
                  Compiler_Parser.Unexpected_Token,
                  "version wrong lexeme code");
         end case;
      end;
   end Test_Version_Attribute;

   procedure Test_Version_Unquoted_String (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "@version(""1.0.0"") program P is begin end.";
      Original    : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Source_Text, "version tokens");
      Rewritten   : Tokens.Token_Sequence := Tokens.Empty_Sequence;
   begin
      --  Strip the quotes from the string token span so String_Literal_Content keeps the lexeme as is.
      for Index in 1 .. Tokens.Length (Original) loop
         declare
            Item : Tokens.Token := Tokens.Element (Original, Index);
         begin
            case Item.Kind is
               when Tokens.String_Literal =>
                  Item.Span.First.Byte_Index := Item.Span.First.Byte_Index + 1;
                  Item.Span.Last.Byte_Index := Item.Span.Last.Byte_Index - 1;

               when others                =>
                  null;
            end case;
            Tokens.Append (Rewritten, Item);
         end;
      end loop;

      declare
         Result : constant Compiler_Parser.Parse_Result :=
           Compiler_Parser.Parse (Source_Text, Rewritten, Flavor.Default);
      begin
         case Result.Ok is
            when True  =>
               AUnit.Assertions.Assert
                 (Ast.Version_Attribute (Result.The_Module) = "1.0.0",
                  "unquoted version: text kept");

            when False =>
               AUnit.Assertions.Assert
                 (False, "unquoted version: expected success");
         end case;
      end;
   end Test_Version_Unquoted_String;

   procedure Test_Whitespace_Variants (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Glued         : constant String := "program IDENTIFIER is begin end.";
      Spaced        : constant String :=
        "    program IDENTIFIER is    begin    end      .    ";
      Tabbed        : constant String :=
        "program" & ASCII.HT & "IDENTIFIER is" & ASCII.LF & "begin end.";
      Glued_Module  : constant Ast.Module :=
        Support.Must_Parse (Glued, "glued");
      Spaced_Module : constant Ast.Module :=
        Support.Must_Parse (Spaced, "spaced");
      Tabbed_Module : constant Ast.Module :=
        Support.Must_Parse (Tabbed, "tabbed");
   begin
      Assert_Entrypoint_Module (Glued_Module, "IDENTIFIER", "glued");
      Assert_Entrypoint_Module (Spaced_Module, "IDENTIFIER", "spaced");
      Assert_Entrypoint_Module (Tabbed_Module, "IDENTIFIER", "tabbed");
   end Test_Whitespace_Variants;

   procedure Test_Wrong_Order_And_Incomplete (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Wrong_Order : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse ("begin program Hello is end.", "wrong order");
      Incomplete  : constant Lovelace.Compiler.Parser.Parser_Error_Sequence :=
        Support.Must_Fail_Parse ("program Hello is begin end", "incomplete");
   begin
      Support.Assert_Parser_Error_Count (Wrong_Order, 1, "wrong order");
      Support.Assert_Parser_Error_Code
        (Wrong_Order,
         1,
         Lovelace.Compiler.Parser.Unexpected_Token,
         "wrong order code");
      Support.Assert_Parser_Error_Count (Incomplete, 1, "incomplete");
      Support.Assert_Parser_Error_Code
        (Incomplete,
         1,
         Lovelace.Compiler.Parser.Unexpected_End_Of_Input,
         "incomplete code");
   end Test_Wrong_Order_And_Incomplete;

end Lovelace.Compiler.Tests.Parser;
