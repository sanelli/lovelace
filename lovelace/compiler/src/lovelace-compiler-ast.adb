package body Lovelace.Compiler.Ast is

   --  Simple-name renames so gnatcov can instrument call coverage (no dotted callees).
   function Elsif_Expression_Vector_Element
     (Container : Elsif_Expression_Vectors.Vector; Index : Positive)
      return Elsif_Expression_Clause
   renames Elsif_Expression_Vectors.Element;
   function Elsif_Vector_Element
     (Container : Elsif_Vectors.Vector; Index : Positive) return Elsif_Clause
   renames Elsif_Vectors.Element;

   procedure Append
     (Sequence : in out Parameter_Sequence; The_Parameter : Parameter) is
   begin
      Sequence.Items.Append (The_Parameter);
   end Append;

   procedure Append
     (Sequence : in out Local_Sequence; The_Local : Local_Variable) is
   begin
      Sequence.Items.Append (The_Local);
   end Append;

   procedure Append
     (Sequence : in out Expression_Sequence; The_Expression : Expression) is
   begin
      Sequence.Items.Append (The_Expression);
   end Append;

   procedure Append
     (Sequence : in out Type_Expression_Sequence;
      The_Type : Types.Type_Expression) is
   begin
      Sequence.Items.Append (The_Type);
   end Append;

   procedure Append
     (Sequence   : in out Assignment_Target_Sequence;
      The_Target : Assignment_Target) is
   begin
      Sequence.Items.Append (The_Target);
   end Append;

   procedure Append
     (Sequence : in out Statement_Sequence; The_Statement : Statement) is
   begin
      Sequence.Items.Append (The_Statement);
   end Append;

   procedure Append
     (Sequence  : in out Elsif_Sequence;
      Condition : Expression;
      Arm_Body  : Statement) is
   begin
      Sequence.Items.Append
        (Elsif_Clause'
           (Condition => Condition,
            Arm_Body  => new Statement_Node'(Arm_Body.Data.all)));
   end Append;

   procedure Append
     (Sequence  : in out Elsif_Expression_Sequence;
      Condition : Expression;
      Then_Arm  : Expression) is
   begin
      Sequence.Items.Append
        (Elsif_Expression_Clause'
           (Condition => new Expression'(Condition),
            Then_Arm  => new Expression'(Then_Arm)));
   end Append;

   procedure Append
     (Sequence : in out Subroutine_Sequence; The_Subroutine : Subroutine) is
   begin
      Sequence.Items.Append (The_Subroutine);
   end Append;

   procedure Append
     (Sequence : in out Using_Sequence; The_Using : Using_Declaration) is
   begin
      Sequence.Items.Append (The_Using);
   end Append;

   function Assignment_Of
     (The_Statement : Statement) return Assignment_Statement is
   begin
      return The_Statement.Data.The_Assignment;
   end Assignment_Of;

   function Block_Of (The_Statement : Statement) return Block is
   begin
      return The_Statement.Data.The_Block;
   end Block_Of;

   function Block_Of (The_Expression : Expression) return Block is
   begin
      return Block_Expression_Data (The_Expression.Yielding.all).The_Block;
   end Block_Of;

   function Body_Arity (The_Subroutine : Subroutine) return Natural is
   begin
      return Length (The_Subroutine.Body_Expressions_Value);
   end Body_Arity;

   function Body_Expressions
     (The_Subroutine : Subroutine) return Expression_Sequence is
   begin
      return The_Subroutine.Body_Expressions_Value;
   end Body_Expressions;

   function Call_Of (The_Expression : Expression) return Call_Statement is
   begin
      return Call_Expression_Data (The_Expression.Yielding.all).The_Call;
   end Call_Of;

   function Call_Of (The_Statement : Statement) return Call_Statement is
   begin
      return The_Statement.Data.The_Call;
   end Call_Of;

   function Create_Block
     (Usings     : Using_Sequence;
      Locals     : Local_Sequence;
      Statements : Statement_Sequence) return Block is
   begin
      return
        new Block_Data'
          (Usings_Value     => Usings,
           Locals_Value     => Locals,
           Statements_Value => Statements);
   end Create_Block;

   function Create_Module
     (Name        : String;
      Name_Span   : Source.Source_Span;
      Filename    : Source.Filename_Option;
      Span        : Source.Source_Span;
      Kind        : Unit_Kind;
      Usings      : Using_Sequence;
      Subroutines : Subroutine_Sequence;
      Version     : String := "") return Module is
   begin
      return
        (Module_Name             =>
           Ada.Strings.Unbounded.To_Unbounded_String (Name),
         Name_Span_Value         => Name_Span,
         Filename_Value          => Filename,
         Span_Value              => Span,
         Kind_Value              => Kind,
         Usings                  => Usings,
         Subroutines             => Subroutines,
         Version_Attribute_Value =>
           Ada.Strings.Unbounded.To_Unbounded_String (Version));
   end Create_Module;

   function Create_Subroutine
     (Name             : String;
      Module_Name      : String;
      Name_Span        : Source.Source_Span;
      Filename         : Source.Filename_Option;
      Span             : Source.Source_Span;
      Flags            : Subroutine_Flags;
      Return_Types     : Type_Expression_Sequence;
      Parameters       : Parameter_Sequence;
      The_Body         : Statement;
      Native           : Native_Binding_Option;
      Body_Expressions : Expression_Sequence := Empty_Expression_Sequence)
      return Subroutine is
   begin
      return
        (Subroutine_Name        =>
           Ada.Strings.Unbounded.To_Unbounded_String (Name),
         Full_Name_Value        =>
           Ada.Strings.Unbounded.To_Unbounded_String
             (Module_Name & "." & Name),
         Name_Span_Value        => Name_Span,
         Filename_Value         => Filename,
         Span_Value             => Span,
         Flags_Value            => Flags,
         Return_Types_Value     => Return_Types,
         Parameters_Value       => Parameters,
         Body_Value             => The_Body,
         Native_Value           => Native,
         Body_Expressions_Value => Body_Expressions);
   end Create_Subroutine;

   function Element
     (Sequence : Parameter_Sequence; Index : Positive) return Parameter is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Element
     (Sequence : Local_Sequence; Index : Positive) return Local_Variable is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Element
     (Sequence : Expression_Sequence; Index : Positive) return Expression is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Element
     (Sequence : Type_Expression_Sequence; Index : Positive)
      return Types.Type_Expression is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Element
     (Sequence : Assignment_Target_Sequence; Index : Positive)
      return Assignment_Target is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Element
     (The_Body : Statement_Sequence; Index : Positive) return Statement is
   begin
      return The_Body.Items.Element (Index);
   end Element;

   function Element
     (Sequence : Subroutine_Sequence; Index : Positive) return Subroutine is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Element
     (Sequence : Using_Sequence; Index : Positive) return Using_Declaration is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Else_Body (The_Statement : Statement) return Statement is
   begin
      return (Data => The_Statement.Data.The_Else_Body);
   end Else_Body;

   function Elsif_Body
     (Sequence : Elsif_Sequence; Index : Positive) return Statement
   is
      Clause : constant Elsif_Clause :=
        Elsif_Vector_Element (Sequence.Items, Index);
   begin
      return (Data => Clause.Arm_Body);
   end Elsif_Body;

   function Elsif_Condition
     (Sequence : Elsif_Sequence; Index : Positive) return Expression
   is
      Clause : constant Elsif_Clause :=
        Elsif_Vector_Element (Sequence.Items, Index);
   begin
      return Clause.Condition;
   end Elsif_Condition;

   function Elsif_Expression_Condition
     (Sequence : Elsif_Expression_Sequence; Index : Positive) return Expression
   is
      Clause : constant Elsif_Expression_Clause :=
        Elsif_Expression_Vector_Element (Sequence.Items, Index);
   begin
      return Clause.Condition.all;
   end Elsif_Expression_Condition;

   function Elsif_Expression_Then
     (Sequence : Elsif_Expression_Sequence; Index : Positive) return Expression
   is
      Clause : constant Elsif_Expression_Clause :=
        Elsif_Expression_Vector_Element (Sequence.Items, Index);
   begin
      return Clause.Then_Arm.all;
   end Elsif_Expression_Then;

   function Elsifs (The_Statement : Statement) return Elsif_Sequence is
   begin
      return The_Statement.Data.The_Elsifs;
   end Elsifs;

   function Empty_Assignment_Target_Sequence return Assignment_Target_Sequence
   is
   begin
      return (Items => Assignment_Target_Vectors.Empty_Vector);
   end Empty_Assignment_Target_Sequence;

   function Empty_Block return Block is
   begin
      return
        Create_Block (Empty_Using_Sequence, Empty_Local_Sequence, Empty_Body);
   end Empty_Block;

   function Empty_Body return Statement_Sequence is
   begin
      return (Items => Statement_Vectors.Empty_Vector);
   end Empty_Body;

   function Empty_Body_Statement return Statement is
   begin
      return Make_Nested_Block_Statement (Empty_Block);
   end Empty_Body_Statement;

   function Empty_Elsif_Expression_Sequence return Elsif_Expression_Sequence is
   begin
      return (Items => Elsif_Expression_Vectors.Empty_Vector);
   end Empty_Elsif_Expression_Sequence;

   function Empty_Elsif_Sequence return Elsif_Sequence is
   begin
      return (Items => Elsif_Vectors.Empty_Vector);
   end Empty_Elsif_Sequence;

   function Empty_Expression_Sequence return Expression_Sequence is
   begin
      return (Items => Expression_Vectors.Empty_Vector);
   end Empty_Expression_Sequence;

   function Empty_Local_Sequence return Local_Sequence is
   begin
      return (Items => Local_Vectors.Empty_Vector);
   end Empty_Local_Sequence;

   function Empty_Parameter_Sequence return Parameter_Sequence is
   begin
      return (Items => Parameter_Vectors.Empty_Vector);
   end Empty_Parameter_Sequence;

   function Empty_Subroutine_Sequence return Subroutine_Sequence is
   begin
      return (Items => Subroutine_Vectors.Empty_Vector);
   end Empty_Subroutine_Sequence;

   function Empty_Type_Expression_Sequence return Type_Expression_Sequence is
   begin
      return (Items => Type_Expression_Vectors.Empty_Vector);
   end Empty_Type_Expression_Sequence;

   function Empty_Using_Sequence return Using_Sequence is
   begin
      return (Items => Using_Vectors.Empty_Vector);
   end Empty_Using_Sequence;

   function Expression_Body (The_Subroutine : Subroutine) return Expression is
   begin
      return Element (The_Subroutine.Body_Expressions_Value, 1);
   end Expression_Body;

   function Filename (The_Module : Module) return Source.Filename_Option is
   begin
      return The_Module.Filename_Value;
   end Filename;

   function Filename
     (The_Subroutine : Subroutine) return Source.Filename_Option is
   begin
      return The_Subroutine.Filename_Value;
   end Filename;

   function For_From (The_Statement : Statement) return Expression is
   begin
      return The_Statement.Data.The_Loop.The_From;
   end For_From;

   function For_Index (The_Statement : Statement) return Assignment_Target is
   begin
      return The_Statement.Data.The_Loop.The_Index;
   end For_Index;

   function For_Step (The_Statement : Statement) return Expression_Option is
   begin
      return The_Statement.Data.The_Loop.The_Step;
   end For_Step;

   function For_To (The_Statement : Statement) return Expression is
   begin
      return The_Statement.Data.The_Loop.The_To;
   end For_To;

   function From_Single_Return
     (The_Type : Types.Type_Expression) return Type_Expression_Sequence
   is
      Result : Type_Expression_Sequence := Empty_Type_Expression_Sequence;
   begin
      case The_Type.Kind is
         when Types.Unit =>
            null;

         when others     =>
            Append (Result, The_Type);
      end case;
      return Result;
   end From_Single_Return;

   function Full_Name (The_Subroutine : Subroutine) return String is
   begin
      return Ada.Strings.Unbounded.To_String (The_Subroutine.Full_Name_Value);
   end Full_Name;

   function Get_Body (The_Subroutine : Subroutine) return Block is
   begin
      return Block_Of (Get_Body_Statement (The_Subroutine));
   end Get_Body;

   function Get_Body_Statement (The_Subroutine : Subroutine) return Statement
   is
   begin
      return The_Subroutine.Body_Value;
   end Get_Body_Statement;

   function Get_Flags (The_Subroutine : Subroutine) return Subroutine_Flags is
   begin
      return The_Subroutine.Flags_Value;
   end Get_Flags;

   function Get_Subroutine
     (The_Module : Module; Index : Positive) return Subroutine is
   begin
      return Element (The_Module.Subroutines, Index);
   end Get_Subroutine;

   function Get_Using
     (The_Module : Module; Index : Positive) return Using_Declaration is
   begin
      return Element (The_Module.Usings, Index);
   end Get_Using;

   function Has_Else (The_Statement : Statement) return Boolean is
   begin
      return The_Statement.Data.The_Else_Body /= null;
   end Has_Else;

   function Has_Entrypoint (Flags : Subroutine_Flags) return Boolean is
   begin
      return (Flags and Entrypoint_Flag) /= 0;
   end Has_Entrypoint;

   function Has_Export (Flags : Subroutine_Flags) return Boolean is
   begin
      return (Flags and Export_Flag) /= 0;
   end Has_Export;

   function Has_Expression_Body (The_Subroutine : Subroutine) return Boolean is
   begin
      return Length (The_Subroutine.Body_Expressions_Value) > 0;
   end Has_Expression_Body;

   function Has_Intrinsic (Flags : Subroutine_Flags) return Boolean is
   begin
      return (Flags and Intrinsic_Flag) /= 0;
   end Has_Intrinsic;

   function Has_Native (Flags : Subroutine_Flags) return Boolean is
   begin
      return (Flags and Native_Flag) /= 0;
   end Has_Native;

   function Has_Version_Attribute (The_Module : Module) return Boolean is
   begin
      return
        Ada.Strings.Unbounded.Length (The_Module.Version_Attribute_Value) > 0;
   end Has_Version_Attribute;

   function If_Condition (The_Statement : Statement) return Expression is
   begin
      return The_Statement.Data.The_Condition;
   end If_Condition;

   function Kind (The_Module : Module) return Unit_Kind is
   begin
      return The_Module.Kind_Value;
   end Kind;

   function Kind (The_Statement : Statement) return Statement_Kind is
   begin
      return The_Statement.Data.Kind_Value;
   end Kind;

   function Length (Sequence : Parameter_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Length (Sequence : Local_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Length (Sequence : Elsif_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Length (Sequence : Elsif_Expression_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Length (Sequence : Expression_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Length (Sequence : Type_Expression_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Length (Sequence : Assignment_Target_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Length (The_Body : Statement_Sequence) return Natural is
   begin
      return Natural (The_Body.Items.Length);
   end Length;

   function Length (Sequence : Subroutine_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Length (Sequence : Using_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Locals (The_Block : Block) return Local_Sequence is
   begin
      if The_Block = null then
         return Empty_Local_Sequence;
      end if;
      return The_Block.Locals_Value;
   end Locals;

   function Loop_Body (The_Statement : Statement) return Statement is
   begin
      return (Data => The_Statement.Data.The_Loop.The_Body);
   end Loop_Body;

   function Loop_Condition (The_Statement : Statement) return Expression is
   begin
      return The_Statement.Data.The_Loop.The_Condition;
   end Loop_Condition;

   function Loop_Kind_Of (The_Statement : Statement) return Loop_Kind is
   begin
      return The_Statement.Data.The_Loop.Kind;
   end Loop_Kind_Of;

   function Loop_Of (The_Expression : Expression) return Statement is
   begin
      return Loop_Expression_Data (The_Expression.Yielding.all).The_Loop;
   end Loop_Of;

   function Make_Assignment_Statement
     (The_Assignment : Assignment_Statement) return Statement is
   begin
      return
        (Data =>
           new Statement_Node'
             (Kind_Value => Assignment, The_Assignment => The_Assignment));
   end Make_Assignment_Statement;

   function Make_Between_Expression
     (Value : Expression; Low : Expression; High : Expression)
      return Expression is
   begin
      return
        (Kind     => Between_Expression,
         Left     => new Expression'(Value),
         Operand  => new Expression'(Low),
         Right    => new Expression'(High),
         Span     => (First => Value.Span.First, Last => High.Span.Last),
         Filename => Value.Filename,
         others   => <>);
   end Make_Between_Expression;

   function Make_Binary_Expression
     (Operator : Binary_Operator; Left : Expression; Right : Expression)
      return Expression is
   begin
      return
        (Kind      => Binary_Expression,
         Binary_Op => Operator,
         Left      => new Expression'(Left),
         Right     => new Expression'(Right),
         Span      => (First => Left.Span.First, Last => Right.Span.Last),
         Filename  => Left.Filename,
         others    => <>);
   end Make_Binary_Expression;

   function Make_Block_Expression (The_Block : Block) return Expression is
   begin
      return
        (Kind     => Block_Expression,
         Yielding => new Block_Expression_Data'(The_Block => The_Block),
         others   => <>);
   end Make_Block_Expression;

   function Make_Boolean_Literal
     (Lexeme   : String;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression is
   begin
      return
        (Kind     => Boolean_Literal,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String (Lexeme),
         Span     => Span,
         Filename => Filename,
         others   => <>);
   end Make_Boolean_Literal;

   function Make_Call_Expression
     (The_Call : Call_Statement; Span : Source.Source_Span) return Expression
   is
   begin
      return
        (Kind     => Call_Expression,
         Lexeme   => The_Call.Callee_Name,
         Span     => Span,
         Filename => The_Call.Filename,
         Yielding => new Call_Expression_Data'(The_Call => The_Call),
         others   => <>);
   end Make_Call_Expression;

   function Make_Call_Statement (The_Call : Call_Statement) return Statement is
   begin
      return
        (Data =>
           new Statement_Node'(Kind_Value => Call, The_Call => The_Call));
   end Make_Call_Statement;

   function Make_Cast_Expression
     (Target_Type : Types.Type_Expression;
      Operand     : Expression;
      Span        : Source.Source_Span;
      Filename    : Source.Filename_Option) return Expression is
   begin
      return
        (Kind        => Cast_Expression,
         Operand     => new Expression'(Operand),
         Target_Type => Target_Type,
         Span        => Span,
         Filename    => Filename,
         others      => <>);
   end Make_Cast_Expression;

   function Make_Do_While_Statement
     (The_Body : Statement; Condition : Expression) return Statement is
   begin
      return
        (Data =>
           new Statement_Node'
             (Kind_Value => Loop_Statement,
              The_Loop   =>
                new Loop_Data'
                  (Kind          => Do_While_Loop,
                   The_Body      => new Statement_Node'(The_Body.Data.all),
                   The_Condition => Condition)));
   end Make_Do_While_Statement;

   function Make_For_Statement
     (Index    : Assignment_Target;
      From     : Expression;
      To       : Expression;
      Step     : Expression_Option;
      The_Body : Statement) return Statement is
   begin
      return
        (Data =>
           new Statement_Node'
             (Kind_Value => Loop_Statement,
              The_Loop   =>
                new Loop_Data'
                  (Kind      => For_Loop,
                   The_Body  => new Statement_Node'(The_Body.Data.all),
                   The_Index => Index,
                   The_From  => From,
                   The_To    => To,
                   The_Step  => Step)));
   end Make_For_Statement;

   function Make_Forever_Statement (The_Body : Statement) return Statement is
   begin
      return
        (Data =>
           new Statement_Node'
             (Kind_Value => Loop_Statement,
              The_Loop   =>
                new Loop_Data'
                  (Kind     => Forever_Loop,
                   The_Body => new Statement_Node'(The_Body.Data.all))));
   end Make_Forever_Statement;

   function Make_Group_Expression
     (Inner    : Expression;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression is
   begin
      return
        (Kind     => Group_Expression,
         Operand  => new Expression'(Inner),
         Span     => Span,
         Filename => Filename,
         others   => <>);
   end Make_Group_Expression;

   function Make_If_Expression
     (Condition : Expression;
      Then_Arm  : Expression;
      Elsifs    : Elsif_Expression_Sequence;
      Else_Arm  : Expression) return Expression is
   begin
      return
        (Kind     => If_Expression,
         Left     => new Expression'(Condition),
         Operand  => new Expression'(Then_Arm),
         Right    => new Expression'(Else_Arm),
         Elsifs   => Elsifs,
         Span     =>
           (First => Condition.Span.First, Last => Else_Arm.Span.Last),
         Filename => Condition.Filename,
         others   => <>);
   end Make_If_Expression;

   function Make_If_Statement
     (Condition : Expression; Then_Body : Statement; Elsifs : Elsif_Sequence)
      return Statement is
   begin
      return
        (Data =>
           new Statement_Node'
             (Kind_Value    => If_Statement,
              The_Condition => Condition,
              The_Then_Body => new Statement_Node'(Then_Body.Data.all),
              The_Elsifs    => Elsifs,
              The_Else_Body => null));
   end Make_If_Statement;

   function Make_If_Statement
     (Condition : Expression;
      Then_Body : Statement;
      Elsifs    : Elsif_Sequence;
      Else_Body : Statement) return Statement is
   begin
      return
        (Data =>
           new Statement_Node'
             (Kind_Value    => If_Statement,
              The_Condition => Condition,
              The_Then_Body => new Statement_Node'(Then_Body.Data.all),
              The_Elsifs    => Elsifs,
              The_Else_Body => new Statement_Node'(Else_Body.Data.all)));
   end Make_If_Statement;

   function Make_Index_Expression
     (Name     : String;
      Index    : Expression;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression is
   begin
      return
        (Kind     => Index_Expression,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String (Name),
         Operand  => new Expression'(Index),
         Span     => Span,
         Filename => Filename,
         others   => <>);
   end Make_Index_Expression;

   function Make_Integer_Literal
     (Lexeme   : String;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression is
   begin
      return
        (Kind     => Integer_Literal,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String (Lexeme),
         Span     => Span,
         Filename => Filename,
         others   => <>);
   end Make_Integer_Literal;

   function Make_Loop_Expression (The_Loop : Statement) return Expression is
   begin
      return
        (Kind     => Loop_Expression,
         Yielding => new Loop_Expression_Data'(The_Loop => The_Loop),
         others   => <>);
   end Make_Loop_Expression;

   function Make_Name_Reference
     (Lexeme   : String;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression is
   begin
      return
        (Kind     => Name_Reference,
         Lexeme   => Ada.Strings.Unbounded.To_Unbounded_String (Lexeme),
         Span     => Span,
         Filename => Filename,
         others   => <>);
   end Make_Name_Reference;

   function Make_Nested_Block_Statement (The_Block : Block) return Statement is
   begin
      return
        (Data =>
           new Statement_Node'
             (Kind_Value => Nested_Block, The_Block => The_Block));
   end Make_Nested_Block_Statement;

   function Make_Repeat_Until_Statement
     (The_Body : Statement; Condition : Expression) return Statement is
   begin
      return
        (Data =>
           new Statement_Node'
             (Kind_Value => Loop_Statement,
              The_Loop   =>
                new Loop_Data'
                  (Kind          => Repeat_Until_Loop,
                   The_Body      => new Statement_Node'(The_Body.Data.all),
                   The_Condition => Condition)));
   end Make_Repeat_Until_Statement;

   function Make_Result_Assignment_Statement
     (Values : Expression_Sequence) return Statement is
   begin
      return
        (Data =>
           new Statement_Node'
             (Kind_Value => Result_Assignment, The_Result_Values => Values));
   end Make_Result_Assignment_Statement;

   function Make_Unary_Expression
     (Operator : Unary_Operator;
      Operand  : Expression;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression is
   begin
      return
        (Kind     => Unary_Expression,
         Unary_Op => Operator,
         Operand  => new Expression'(Operand),
         Span     => Span,
         Filename => Filename,
         others   => <>);
   end Make_Unary_Expression;

   function Make_While_Statement
     (Condition : Expression; The_Body : Statement) return Statement is
   begin
      return
        (Data =>
           new Statement_Node'
             (Kind_Value => Loop_Statement,
              The_Loop   =>
                new Loop_Data'
                  (Kind          => While_Loop,
                   The_Body      => new Statement_Node'(The_Body.Data.all),
                   The_Condition => Condition)));
   end Make_While_Statement;

   function Name (The_Module : Module) return String is
   begin
      return Ada.Strings.Unbounded.To_String (The_Module.Module_Name);
   end Name;

   function Name (The_Subroutine : Subroutine) return String is
   begin
      return Ada.Strings.Unbounded.To_String (The_Subroutine.Subroutine_Name);
   end Name;

   function Name_Span (The_Module : Module) return Source.Source_Span is
   begin
      return The_Module.Name_Span_Value;
   end Name_Span;

   function Name_Span (The_Subroutine : Subroutine) return Source.Source_Span
   is
   begin
      return The_Subroutine.Name_Span_Value;
   end Name_Span;

   function Native (The_Subroutine : Subroutine) return Native_Binding_Option
   is
   begin
      return The_Subroutine.Native_Value;
   end Native;

   function Parameters (The_Subroutine : Subroutine) return Parameter_Sequence
   is
   begin
      return The_Subroutine.Parameters_Value;
   end Parameters;

   function Result_Values
     (The_Statement : Statement) return Expression_Sequence is
   begin
      return The_Statement.Data.The_Result_Values;
   end Result_Values;

   function Return_Arity (The_Subroutine : Subroutine) return Natural is
   begin
      return Length (The_Subroutine.Return_Types_Value);
   end Return_Arity;

   function Return_Type
     (The_Subroutine : Subroutine) return Types.Type_Expression is
   begin
      if Length (The_Subroutine.Return_Types_Value) = 0 then
         return Types.Unit_Type;
      end if;
      return Element (The_Subroutine.Return_Types_Value, 1);
   end Return_Type;

   function Return_Types
     (The_Subroutine : Subroutine) return Type_Expression_Sequence is
   begin
      return The_Subroutine.Return_Types_Value;
   end Return_Types;

   function Singleton_Expression
     (The_Expression : Expression) return Expression_Sequence
   is
      Result : Expression_Sequence := Empty_Expression_Sequence;
   begin
      Append (Result, The_Expression);
      return Result;
   end Singleton_Expression;

   function Span (The_Module : Module) return Source.Source_Span is
   begin
      return The_Module.Span_Value;
   end Span;

   function Span (The_Subroutine : Subroutine) return Source.Source_Span is
   begin
      return The_Subroutine.Span_Value;
   end Span;

   function Statements (The_Block : Block) return Statement_Sequence is
   begin
      if The_Block = null then
         return Empty_Body;
      end if;
      return The_Block.Statements_Value;
   end Statements;

   function Subroutine_Count (The_Module : Module) return Natural is
   begin
      return Length (The_Module.Subroutines);
   end Subroutine_Count;

   function Then_Body (The_Statement : Statement) return Statement is
   begin
      return (Data => The_Statement.Data.The_Then_Body);
   end Then_Body;

   function Using_Count (The_Module : Module) return Natural is
   begin
      return Length (The_Module.Usings);
   end Using_Count;

   function Usings (The_Block : Block) return Using_Sequence is
   begin
      if The_Block = null then
         return Empty_Using_Sequence;
      end if;
      return The_Block.Usings_Value;
   end Usings;

   function Version_Attribute (The_Module : Module) return String is
   begin
      return
        Ada.Strings.Unbounded.To_String (The_Module.Version_Attribute_Value);
   end Version_Attribute;

end Lovelace.Compiler.Ast;
