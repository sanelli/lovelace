with Ada.Strings.Unbounded;

with AUnit.Assertions;

with Lovelace.Common.Source;
with Lovelace.Compiler.Ast;
with Lovelace.Compiler.Types;

package body Lovelace.Compiler.Tests.Ast is

   package Ast renames Lovelace.Compiler.Ast;
   package Source renames Lovelace.Common.Source;
   package Types renames Lovelace.Compiler.Types;

   use type Ast.Expression_Kind;
   use type Ast.Statement_Kind;
   use type Ast.Loop_Kind;
   use type Types.Type_Kind;
   use type Types.Type_Expression;
   use type Types.Integer_Size;
   use type Types.Signedness;

   function Dummy_Span return Source.Source_Span
   is ((First => (Byte_Index => 1, Line => 1, Column => 1),
        Last  => (Byte_Index => 1, Line => 1, Column => 1)));

   function Name_Expr (Lexeme : String) return Ast.Expression
   is (Ast.Make_Name_Reference (Lexeme, Dummy_Span, Source.Absent_Filename));

   function Int_Expr (Lexeme : String) return Ast.Expression
   is (Ast.Make_Integer_Literal (Lexeme, Dummy_Span, Source.Absent_Filename));

   function Assign_Stmt (Target : String) return Ast.Statement;
   --  Single-target assignment of literal 1 used by if-statement AST tests.

   function Assign_Stmt (Target : String) return Ast.Statement is
      Targets : Ast.Assignment_Target_Sequence :=
        Ast.Empty_Assignment_Target_Sequence;
      Values  : Ast.Expression_Sequence := Ast.Empty_Expression_Sequence;
   begin
      Ast.Append
        (Targets,
         (Name      => Ada.Strings.Unbounded.To_Unbounded_String (Target),
          Name_Span => Dummy_Span,
          Filename  => Source.Absent_Filename,
          Index     => (Present => False)));
      Ast.Append (Values, Int_Expr ("1"));
      return
        Ast.Make_Assignment_Statement ((Targets => Targets, Values => Values));
   end Assign_Stmt;

   procedure Test_Array_Accessors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Integer_Type : constant Types.Type_Expression :=
        Types.Integer_Type (Types.Signed, Types.Bits_32);
      Array_Int    : constant Types.Type_Expression :=
        Types.Array_Type (Integer_Type);
      Array_Copy   : constant Types.Type_Expression :=
        Types.Array_Type (Integer_Type);
      Array_Bare   : constant Types.Type_Expression :=
        (Kind             => Types.Array_Kind,
         The_Signedness   => Types.Signed,
         Integer_Bit_Size => Types.Bits_32,
         Float_Bit_Size   => Types.Bits_32,
         Element          => null);
      Locals       : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
      Targets      : Ast.Assignment_Target_Sequence :=
        Ast.Empty_Assignment_Target_Sequence;
      Size_Expr    : constant Ast.Expression := Int_Expr ("4");
      Index_Expr   : constant Ast.Expression :=
        Ast.Make_Index_Expression
          ("A", Int_Expr ("0"), Dummy_Span, Source.Absent_Filename);
      Sized_Local  : constant Ast.Local_Variable :=
        (Parameter_Name => Ada.Strings.Unbounded.To_Unbounded_String ("A"),
         Name_Span      => Dummy_Span,
         Filename       => Source.Absent_Filename,
         Parameter_Type => Array_Int,
         Size           => (Present => True, Value => Size_Expr),
         Size_Group     => 1);
      Indexed_Lhs  : constant Ast.Assignment_Target :=
        (Name      => Ada.Strings.Unbounded.To_Unbounded_String ("A"),
         Name_Span => Dummy_Span,
         Filename  => Source.Absent_Filename,
         Index     => (Present => True, Value => Int_Expr ("0")));
      Block        : Ast.Block;
   begin
      AUnit.Assertions.Assert
        (Array_Int.Kind = Types.Array_Kind, "array kind");
      AUnit.Assertions.Assert
        (Types.Array_Element (Array_Int).Kind = Types.Integer_Kind,
         "array element kind");
      AUnit.Assertions.Assert (Array_Int = Array_Copy, "array deep equality");
      AUnit.Assertions.Assert
        (Array_Bare = Array_Bare, "array without element equals itself");
      AUnit.Assertions.Assert
        (not (Array_Bare = Array_Int),
         "bare array differs from complete array");
      AUnit.Assertions.Assert
        (not (Array_Int = Integer_Type), "array differs from scalar");
      AUnit.Assertions.Assert
        (Types.Array_Element (Integer_Type).Kind = Types.Unit,
         "non-array element is unit");

      AUnit.Assertions.Assert
        (Index_Expr.Kind = Ast.Index_Expression, "index kind");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Index_Expr.Lexeme) = "A",
         "index name");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Index_Expr.Operand.all.Lexeme) = "0",
         "index operand");

      AUnit.Assertions.Assert (Sized_Local.Size.Present, "sized local");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Sized_Local.Size.Value.Lexeme) = "4",
         "sized local size");
      Ast.Append (Locals, Sized_Local);
      AUnit.Assertions.Assert
        (Ast.Element (Locals, 1).Parameter_Type.Kind = Types.Array_Kind,
         "local array type");

      AUnit.Assertions.Assert (Indexed_Lhs.Index.Present, "indexed target");
      Ast.Append (Targets, Indexed_Lhs);
      AUnit.Assertions.Assert
        (Ast.Element (Targets, 1).Index.Present, "target sequence index");

      Block :=
        Ast.Create_Block (Ast.Empty_Using_Sequence, Locals, Ast.Empty_Body);
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Locals (Block)) = 1, "block sized local");
   end Test_Array_Accessors;

   procedure Test_Call_Expression_Accessors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Args : Ast.Expression_Sequence := Ast.Empty_Expression_Sequence;
      Call : Ast.Call_Statement;
      Expr : Ast.Expression;
   begin
      Ast.Append (Args, Int_Expr ("21"));
      Call :=
        (Callee_Name =>
           Ada.Strings.Unbounded.To_Unbounded_String ("Mod.Double"),
         Name_Span   => Dummy_Span,
         Filename    => Source.Absent_Filename,
         Arguments   => Args);
      Expr := Ast.Make_Call_Expression (Call, Dummy_Span);
      AUnit.Assertions.Assert
        (Expr.Kind = Ast.Call_Expression, "call-expr kind");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Expr.Lexeme) = "Mod.Double",
         "call-expr lexeme");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Ast.Call_Of (Expr).Callee_Name)
         = "Mod.Double",
         "call-expr callee");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Call_Of (Expr).Arguments) = 1, "call-expr arity");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Element (Ast.Call_Of (Expr).Arguments, 1).Lexeme)
         = "21",
         "call-expr arg");
   end Test_Call_Expression_Accessors;

   procedure Test_Cast_Expression_Accessors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Target : constant Types.Type_Expression :=
        Types.Integer_Type (Types.Unsigned, Types.Bits_8);
      Expr   : constant Ast.Expression :=
        Ast.Make_Cast_Expression
          (Target, Int_Expr ("10"), Dummy_Span, Source.Absent_Filename);
   begin
      AUnit.Assertions.Assert
        (Expr.Kind = Ast.Cast_Expression, "cast-expr kind");
      AUnit.Assertions.Assert
        (Expr.Target_Type.Kind = Types.Integer_Kind, "cast-expr target kind");
      AUnit.Assertions.Assert
        (Expr.Target_Type.The_Signedness = Types.Unsigned,
         "cast-expr unsigned");
      AUnit.Assertions.Assert
        (Expr.Target_Type.Integer_Bit_Size = Types.Bits_8, "cast-expr bits 8");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Expr.Operand.all.Lexeme) = "10",
         "cast-expr operand");
   end Test_Cast_Expression_Accessors;

   procedure Test_If_Expression_Accessors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Elsifs : Ast.Elsif_Expression_Sequence :=
        Ast.Empty_Elsif_Expression_Sequence;
      Expr   : Ast.Expression;
   begin
      Ast.Append (Elsifs, Name_Expr ("E"), Int_Expr ("2"));
      Expr :=
        Ast.Make_If_Expression
          (Name_Expr ("C"), Int_Expr ("1"), Elsifs, Int_Expr ("3"));
      AUnit.Assertions.Assert (Expr.Kind = Ast.If_Expression, "if-expr kind");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Expr.Left.all.Lexeme) = "C",
         "if-expr condition");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Expr.Operand.all.Lexeme) = "1",
         "if-expr then");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Expr.Right.all.Lexeme) = "3",
         "if-expr else");
      AUnit.Assertions.Assert
        (Ast.Length (Expr.Elsifs) = 1, "if-expr elsif count");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Elsif_Expression_Condition (Expr.Elsifs, 1).Lexeme)
         = "E",
         "if-expr elsif cond");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Elsif_Expression_Then (Expr.Elsifs, 1).Lexeme)
         = "2",
         "if-expr elsif then");
   end Test_If_Expression_Accessors;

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
           (Ast.Element
              (Ast.Assignment_Of (Ast.Then_Body (No_Else)).Targets, 1)
              .Name)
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
           (Ast.Element
              (Ast.Assignment_Of (Ast.Elsif_Body (Ast.Elsifs (No_Else), 1))
                 .Targets,
               1)
              .Name)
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
           (Ast.Element
              (Ast.Assignment_Of (Ast.Else_Body (With_Else)).Targets, 1)
              .Name)
         = "Z",
         "with-else body");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Elsifs (With_Else)) = 0, "with-else no elsifs");
   end Test_If_Statement_Accessors;

   procedure Test_Immutable_Parameter (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Integer_Type : constant Types.Type_Expression :=
        Types.Integer_Type (Types.Signed, Types.Bits_32);
      Mutable      : constant Ast.Parameter :=
        (Parameter_Name => Ada.Strings.Unbounded.To_Unbounded_String ("P"),
         Name_Span      => Dummy_Span,
         Filename       => Source.Absent_Filename,
         Parameter_Type => Integer_Type,
         Immutable      => False);
      Frozen       : constant Ast.Parameter :=
        (Parameter_Name => Ada.Strings.Unbounded.To_Unbounded_String ("Q"),
         Name_Span      => Dummy_Span,
         Filename       => Source.Absent_Filename,
         Parameter_Type => Integer_Type,
         Immutable      => True);
      Formals      : Ast.Parameter_Sequence := Ast.Empty_Parameter_Sequence;
   begin
      AUnit.Assertions.Assert (not Mutable.Immutable, "mutable default");
      AUnit.Assertions.Assert (Frozen.Immutable, "immutable flag");
      Ast.Append (Formals, Mutable);
      Ast.Append (Formals, Frozen);
      AUnit.Assertions.Assert
        (not Ast.Element (Formals, 1).Immutable, "sequence mutable");
      AUnit.Assertions.Assert
        (Ast.Element (Formals, 2).Immutable, "sequence immutable");
   end Test_Immutable_Parameter;

   procedure Test_Loop_Statement_Accessors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      While_S : constant Ast.Statement :=
        Ast.Make_While_Statement (Name_Expr ("C"), Assign_Stmt ("X"));
      For_S   : constant Ast.Statement :=
        Ast.Make_For_Statement
          (Index    =>
             (Name      => Ada.Strings.Unbounded.To_Unbounded_String ("I"),
              Name_Span => Dummy_Span,
              Filename  => Source.Absent_Filename,
              Index     => (Present => False)),
           From     => Name_Expr ("A"),
           To       => Name_Expr ("B"),
           Step     => (Present => False),
           The_Body => Assign_Stmt ("X"));
      Do_S    : constant Ast.Statement :=
        Ast.Make_Do_While_Statement (Assign_Stmt ("X"), Name_Expr ("C"));
      Rep_S   : constant Ast.Statement :=
        Ast.Make_Repeat_Until_Statement (Assign_Stmt ("X"), Name_Expr ("C"));
      Forever : constant Ast.Statement :=
        Ast.Make_Forever_Statement (Assign_Stmt ("X"));
   begin
      AUnit.Assertions.Assert
        (Ast.Kind (While_S) = Ast.Loop_Statement, "while kind");
      AUnit.Assertions.Assert
        (Ast.Loop_Kind_Of (While_S) = Ast.While_Loop, "while loop kind");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Ast.Loop_Condition (While_S).Lexeme)
         = "C",
         "while cond");
      AUnit.Assertions.Assert
        (Ast.Kind (Ast.Loop_Body (While_S)) = Ast.Assignment, "while body");

      AUnit.Assertions.Assert
        (Ast.Loop_Kind_Of (For_S) = Ast.For_Loop, "for loop kind");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Ast.For_Index (For_S).Name) = "I",
         "for index");
      AUnit.Assertions.Assert
        (not Ast.For_Step (For_S).Present, "for no step");

      AUnit.Assertions.Assert
        (Ast.Loop_Kind_Of (Do_S) = Ast.Do_While_Loop, "do/while kind");
      AUnit.Assertions.Assert
        (Ast.Loop_Kind_Of (Rep_S) = Ast.Repeat_Until_Loop, "repeat kind");
      AUnit.Assertions.Assert
        (Ast.Loop_Kind_Of (Forever) = Ast.Forever_Loop, "forever kind");
   end Test_Loop_Statement_Accessors;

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

   procedure Test_Result_And_Yielding_Accessors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Values     : Ast.Expression_Sequence := Ast.Empty_Expression_Sequence;
      Result     : Ast.Statement;
      Block      : constant Ast.Block :=
        Ast.Create_Block
          (Ast.Empty_Using_Sequence, Ast.Empty_Local_Sequence, Ast.Empty_Body);
      Block_Expr : Ast.Expression;
      Loop_Stmt  : constant Ast.Statement :=
        Ast.Make_Forever_Statement (Assign_Stmt ("X"));
      Loop_Expr  : Ast.Expression;
   begin
      Ast.Append (Values, Int_Expr ("1"));
      Ast.Append (Values, Int_Expr ("2"));
      Result := Ast.Make_Result_Assignment_Statement (Values);
      AUnit.Assertions.Assert
        (Ast.Kind (Result) = Ast.Result_Assignment, "result kind");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Result_Values (Result)) = 2, "result arity");

      Block_Expr := Ast.Make_Block_Expression (Block);
      AUnit.Assertions.Assert
        (Block_Expr.Kind = Ast.Block_Expression, "block expr kind");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Statements (Ast.Block_Of (Block_Expr))) = 0,
         "block expr empty");

      Loop_Expr := Ast.Make_Loop_Expression (Loop_Stmt);
      AUnit.Assertions.Assert
        (Loop_Expr.Kind = Ast.Loop_Expression, "loop expr kind");
      AUnit.Assertions.Assert
        (Ast.Loop_Kind_Of (Ast.Loop_Of (Loop_Expr)) = Ast.Forever_Loop,
         "loop expr forever");
   end Test_Result_And_Yielding_Accessors;

   procedure Test_Subroutine_Return_And_Body_Sequences
     (The_Test : in out Fixture)
   is
      pragma Unreferenced (The_Test);
      Returns_Empty : constant Ast.Type_Expression_Sequence :=
        Ast.From_Single_Return (Types.Unit_Type);
      Returns_One   : constant Ast.Type_Expression_Sequence :=
        Ast.From_Single_Return
          (Types.Integer_Type (Types.Signed, Types.Bits_32));
      Returns_Two   : Ast.Type_Expression_Sequence :=
        Ast.Empty_Type_Expression_Sequence;
      Bodies        : Ast.Expression_Sequence := Ast.Empty_Expression_Sequence;
      Proc          : Ast.Subroutine;
      Fun_One       : Ast.Subroutine;
      Fun_Two       : Ast.Subroutine;
   begin
      Ast.Append
        (Returns_Two, Types.Integer_Type (Types.Signed, Types.Bits_32));
      Ast.Append (Returns_Two, Types.Boolean_Type);
      Ast.Append (Bodies, Int_Expr ("1"));
      Ast.Append (Bodies, Name_Expr ("B"));

      Proc :=
        Ast.Create_Subroutine
          (Name         => "P",
           Module_Name  => "M",
           Name_Span    => Dummy_Span,
           Filename     => Source.Absent_Filename,
           Span         => Dummy_Span,
           Flags        => 0,
           Return_Types => Returns_Empty,
           Parameters   => Ast.Empty_Parameter_Sequence,
           The_Body     => Ast.Empty_Body_Statement,
           Native       => (Present => False));
      AUnit.Assertions.Assert (Ast.Return_Arity (Proc) = 0, "proc arity");
      AUnit.Assertions.Assert
        (Ast.Return_Type (Proc).Kind = Types.Unit, "proc unit compat");
      AUnit.Assertions.Assert
        (not Ast.Has_Expression_Body (Proc), "proc no body exprs");
      AUnit.Assertions.Assert (Ast.Body_Arity (Proc) = 0, "proc body arity");

      Fun_One :=
        Ast.Create_Subroutine
          (Name             => "F1",
           Module_Name      => "M",
           Name_Span        => Dummy_Span,
           Filename         => Source.Absent_Filename,
           Span             => Dummy_Span,
           Flags            => 0,
           Return_Types     => Returns_One,
           Parameters       => Ast.Empty_Parameter_Sequence,
           The_Body         => Ast.Empty_Body_Statement,
           Native           => (Present => False),
           Body_Expressions => Ast.Singleton_Expression (Int_Expr ("7")));
      AUnit.Assertions.Assert
        (Ast.Return_Arity (Fun_One) = 1, "fun-one return arity");
      AUnit.Assertions.Assert
        (Ast.Return_Type (Fun_One).Kind = Types.Integer_Kind,
         "fun-one return compat");
      AUnit.Assertions.Assert
        (Ast.Has_Expression_Body (Fun_One), "fun-one has body");
      AUnit.Assertions.Assert
        (Ast.Body_Arity (Fun_One) = 1, "fun-one body arity");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Ast.Expression_Body (Fun_One).Lexeme)
         = "7",
         "fun-one body compat");

      Fun_Two :=
        Ast.Create_Subroutine
          (Name             => "F2",
           Module_Name      => "M",
           Name_Span        => Dummy_Span,
           Filename         => Source.Absent_Filename,
           Span             => Dummy_Span,
           Flags            => 0,
           Return_Types     => Returns_Two,
           Parameters       => Ast.Empty_Parameter_Sequence,
           The_Body         => Ast.Empty_Body_Statement,
           Native           => (Present => False),
           Body_Expressions => Bodies);
      AUnit.Assertions.Assert
        (Ast.Return_Arity (Fun_Two) = 2, "fun-two return arity");
      AUnit.Assertions.Assert
        (Ast.Length (Ast.Return_Types (Fun_Two)) = 2, "fun-two returns len");
      AUnit.Assertions.Assert
        (Ast.Element (Ast.Return_Types (Fun_Two), 2).Kind = Types.Boolean_Kind,
         "fun-two second return");
      AUnit.Assertions.Assert
        (Ast.Body_Arity (Fun_Two) = 2, "fun-two body arity");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Ast.Element (Ast.Body_Expressions (Fun_Two), 2).Lexeme)
         = "B",
         "fun-two second body");
   end Test_Subroutine_Return_And_Body_Sequences;

end Lovelace.Compiler.Tests.Ast;
