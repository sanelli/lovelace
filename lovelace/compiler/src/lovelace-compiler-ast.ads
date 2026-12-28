with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;

with Lovelace.Common.Source;
with Lovelace.Compiler.Types;

--  Frontend abstract syntax tree for one Lovelace compilation unit.
--  Distinct from Lovelace.Lir modules and subroutines.

package Lovelace.Compiler.Ast is

   package Source renames Lovelace.Common.Source;

   --  Flag bitset for a frontend subroutine (not string tags; not LIR flags).
   type Subroutine_Flags is mod 2**32;

   --  Bit 0: subroutine is exported from the module.
   Export_Flag : constant Subroutine_Flags := 2**0;

   --  Bit 1: subroutine is the module entrypoint.
   Entrypoint_Flag : constant Subroutine_Flags := 2**1;

   --  Bit 2: subroutine is an `@native("lib", "fn")` FFI binding (no Lovelace body).
   Native_Flag : constant Subroutine_Flags := 2**2;

   --  Bit 3: subroutine is an `@intrinsic` (compiler-synthesized body; no Lovelace body).
   Intrinsic_Flag : constant Subroutine_Flags := 2**3;

   --  Shared-library FFI binding from `@native("library", "function")`.
   --  @field Library UTF-8 shared-library name.
   --  @field Function_Name UTF-8 native function name.
   type Native_Binding is record
      Library       : Ada.Strings.Unbounded.Unbounded_String;
      Function_Name : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   --  Optional native binding on a subroutine.
   --  @disc Present True when Value is stored; False when absent.
   --  @field Value Binding when Present is True.
   type Native_Binding_Option (Present : Boolean := False) is record
      case Present is
         when True =>
            Value : Native_Binding;

         when False =>
            null;
      end case;
   end record;

   --  One procedure parameter in the AST.
   --  @field Parameter_Name UTF-8 parameter name.
   --  @field Name_Span Source span of the parameter name.
   --  @field Filename Optional shared filename from the name token.
   --  @field Parameter_Type Frontend type expression.
   --  @field Immutable True when the formal was written `NAME : immutable TYPE`.
   type Parameter is record
      Parameter_Name : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span      : Source.Source_Span;
      Filename       : Source.Filename_Option;
      Parameter_Type : Types.Type_Expression;
      Immutable      : Boolean := False;
   end record;

   --  Ordered list of parameters on a subroutine.
   type Parameter_Sequence is private;

   --  Expression kind (leaves, unary/binary operators, parenthesized group).
   --  @enum Integer_Literal Integer literal token.
   --  @enum Boolean_Literal `true` / `false`.
   --  @enum Name_Reference Identifier (local / parameter).
   --  @enum Unary_Expression Unary `+` / `-`.
   --  @enum Binary_Expression Binary arithmetic or comparison.
   --  @enum Group_Expression Parenthesized `( expression )`.
   --  @enum Between_Expression `X between Low and High`.
   --  @enum If_Expression `if Cond then Then { elsif Cond then Arm } else Else`.
   --  @enum Cast_Expression `cast<TYPE>(Operand)`.
   --  @enum Block_Expression Value-yielding `using`/`declare`/`begin`/`end` block.
   --  @enum Loop_Expression Value-yielding while/for/do-while/repeat/forever.
   --  @enum Call_Expression Qualified `MODULE.SUBROUTINE(...)` as a value.
   --  @enum Index_Expression `VARIABLE[INDEX]`.
   type Expression_Kind is
     (Integer_Literal,
      Boolean_Literal,
      Name_Reference,
      Unary_Expression,
      Binary_Expression,
      Group_Expression,
      Between_Expression,
      If_Expression,
      Cast_Expression,
      Block_Expression,
      Loop_Expression,
      Call_Expression,
      Index_Expression);

   --  Unary operator for Unary_Expression nodes.
   --  @enum Unary_Plus `+`
   --  @enum Unary_Minus `-`
   --  @enum Unary_Not `not`
   type Unary_Operator is (Unary_Plus, Unary_Minus, Unary_Not);

   --  Binary operator for Binary_Expression nodes.
   --  @enum Add `+`
   --  @enum Subtract `-`
   --  @enum Multiply `*`
   --  @enum Divide `/`
   --  @enum Modulo `mod`
   --  @enum Remainder `rem`
   --  @enum Equal `=`
   --  @enum Not_Equal `<>`
   --  @enum Less `<`
   --  @enum Less_Equal `<=`
   --  @enum Greater `>`
   --  @enum Greater_Equal `>=`
   --  @enum Spaceship `<=>`
   --  @enum Logical_And Eager `and`
   --  @enum Logical_Or Eager `or`
   --  @enum Logical_And_Then Short-circuit `and then`
   --  @enum Logical_Or_Else Short-circuit `or else`
   type Binary_Operator is
     (Add,
      Subtract,
      Multiply,
      Divide,
      Modulo,
      Remainder,
      Equal,
      Not_Equal,
      Less,
      Less_Equal,
      Greater,
      Greater_Equal,
      Spaceship,
      Logical_And,
      Logical_Or,
      Logical_And_Then,
      Logical_Or_Else);

   --  Heap child of an expression tree node (unary/binary/group).
   type Expression;
   type Expression_Access is access Expression;

   --  One `begin`...`end` block with optional usings/locals (may nest via Nested_Block).
   type Block is private;

   --  One statement in a block body (call, assignment, nested block, if, or loop).
   type Statement is private;

   --  Tagged root for value-yielding expression payloads (private extensions hold Block/Statement).
   type Yielding_Payload is abstract tagged null record;
   type Yielding_Payload_Access is access all Yielding_Payload'Class;
   type Block_Expression_Data is new Yielding_Payload with private;
   type Loop_Expression_Data is new Yielding_Payload with private;
   type Call_Expression_Data is new Yielding_Payload with private;

   --  Ordered `elsif Condition then Then_Arm` arms on an if expression.
   type Elsif_Expression_Sequence is private;

   --  One expression node (shared by assignment RHS and call actuals).
   --  @field Kind Which expression form.
   --  @field Lexeme UTF-8 spelling for leaves (`42`, `true`, or the identifier).
   --  @field Span Source span of the whole expression.
   --  @field Filename Optional shared filename from the token.
   --  @field Unary_Op Operator when Kind is Unary_Expression.
   --  @field Binary_Op Operator when Kind is Binary_Expression.
   --  @field Operand Unary/Group child; Between Low; If_Expression then-arm; Cast_Expression operand;
   --  Index_Expression index.
   --  @field Left Binary left; Between subject; If_Expression condition.
   --  @field Right Binary right; Between High; If_Expression else-arm.
   --  @field Elsifs Elsif expression arms when Kind is If_Expression (empty otherwise).
   --  @field Target_Type Cast target type when Kind is Cast_Expression (unused otherwise).
   --  @field Yielding Block/loop payload when Kind is Block_Expression or Loop_Expression;
   --  also holds Call_Expression payload (`Call_Expression_Data`).
   type Expression is record
      Kind        : Expression_Kind := Integer_Literal;
      Lexeme      : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
      Span        : Source.Source_Span :=
        (First => (Byte_Index => 1, Line => 1, Column => 1),
         Last  => (Byte_Index => 1, Line => 1, Column => 1));
      Filename    : Source.Filename_Option := Source.Absent_Filename;
      Unary_Op    : Unary_Operator := Unary_Plus;
      Binary_Op   : Binary_Operator := Add;
      Operand     : Expression_Access := null;
      Left        : Expression_Access := null;
      Right       : Expression_Access := null;
      Elsifs      : Elsif_Expression_Sequence;
      Target_Type : Types.Type_Expression := Types.Unit_Type;
      Yielding    : Yielding_Payload_Access := null;
   end record;

   --  Build a leaf integer-literal expression.
   --  @param Lexeme UTF-8 integer lexeme.
   --  @param Span Source span.
   --  @param Filename Optional filename.
   --  @return Expression with Kind Integer_Literal.
   function Make_Integer_Literal
     (Lexeme   : String;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression;

   --  Build a leaf boolean-literal expression.
   --  @param Lexeme `true` or `false`.
   --  @param Span Source span.
   --  @param Filename Optional filename.
   --  @return Expression with Kind Boolean_Literal.
   function Make_Boolean_Literal
     (Lexeme   : String;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression;

   --  Build `VARIABLE[INDEX]` (heaps a copy of Index).
   --  @param Name Array identifier spelling.
   --  @param Index Index expression.
   --  @param Span Span covering the name through `]`.
   --  @param Filename Optional filename.
   --  @return Expression with Kind Index_Expression.
   function Make_Index_Expression
     (Name     : String;
      Index    : Expression;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression;

   --  Build a leaf name-reference expression.
   --  @param Lexeme Identifier spelling.
   --  @param Span Source span.
   --  @param Filename Optional filename.
   --  @return Expression with Kind Name_Reference.
   function Make_Name_Reference
     (Lexeme   : String;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression;

   --  Build a unary expression node (heaps a copy of Operand).
   --  @param Operator Unary operator.
   --  @param Operand Operand expression.
   --  @param Span Span covering the operator and operand.
   --  @param Filename Optional filename.
   --  @return Expression with Kind Unary_Expression.
   function Make_Unary_Expression
     (Operator : Unary_Operator;
      Operand  : Expression;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression;

   --  Build a binary expression node (heaps copies of Left and Right).
   --  @param Operator Binary operator.
   --  @param Left Left operand.
   --  @param Right Right operand.
   --  @return Expression with Kind Binary_Expression (span from Left through Right).
   function Make_Binary_Expression
     (Operator : Binary_Operator; Left : Expression; Right : Expression)
      return Expression;

   --  Build a parenthesized group (heaps a copy of Inner).
   --  @param Inner Inner expression.
   --  @param Span Span covering the parentheses.
   --  @param Filename Optional filename.
   --  @return Expression with Kind Group_Expression.
   function Make_Group_Expression
     (Inner    : Expression;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option) return Expression;

   --  Build `Value between Low and High` (heaps copies of all three children).
   --  @param Value Subject expression (`X`).
   --  @param Low Lower bound (`Y`).
   --  @param High Upper bound (`Z`).
   --  @return Expression with Kind Between_Expression (span from Value through High).
   function Make_Between_Expression
     (Value : Expression; Low : Expression; High : Expression)
      return Expression;

   --  Empty elsif expression arm list.
   --  @return Sequence with no elements.
   function Empty_Elsif_Expression_Sequence return Elsif_Expression_Sequence;

   --  Append one `elsif Condition then Then_Arm` expression arm (heaps copies).
   --  @param Sequence Sequence to extend.
   --  @param Condition Elsif condition expression.
   --  @param Then_Arm Value expression for this arm.
   procedure Append
     (Sequence  : in out Elsif_Expression_Sequence;
      Condition : Expression;
      Then_Arm  : Expression);

   --  Number of elsif expression arms in Sequence.
   --  @param Sequence Elsif expression list.
   --  @return Element count.
   function Length (Sequence : Elsif_Expression_Sequence) return Natural;

   --  Condition of the elsif expression arm at Index (1 .. Length (Sequence)).
   --  @param Sequence Elsif expression list.
   --  @param Index 1-based index.
   --  @return Condition expression.
   function Elsif_Expression_Condition
     (Sequence : Elsif_Expression_Sequence; Index : Positive)
      return Expression;

   --  Then-arm value of the elsif expression arm at Index (1 .. Length (Sequence)).
   --  @param Sequence Elsif expression list.
   --  @param Index 1-based index.
   --  @return Then-arm expression.
   function Elsif_Expression_Then
     (Sequence : Elsif_Expression_Sequence; Index : Positive)
      return Expression;

   --  Build `if Condition then Then_Arm { elsif ... } else Else_Arm` (heaps children).
   --  @param Condition Boolean condition.
   --  @param Then_Arm Then-arm value expression.
   --  @param Elsifs Ordered elsif expression arms (may be empty).
   --  @param Else_Arm Else-arm value expression (required).
   --  @return Expression with Kind If_Expression (span from Condition through Else_Arm).
   --  Slots: Left=Condition, Operand=Then_Arm, Right=Else_Arm, Elsifs=Elsifs.
   --  Build `cast<Target_Type>(Operand)` (heaps a copy of Operand).
   --  @param Target_Type Cast destination type.
   --  @param Operand Expression being cast.
   --  @param Span Span covering `cast` through the closing `)`.
   --  @param Filename Optional filename.
   --  @return Expression with Kind Cast_Expression.
   function Make_Cast_Expression
     (Target_Type : Types.Type_Expression;
      Operand     : Expression;
      Span        : Source.Source_Span;
      Filename    : Source.Filename_Option) return Expression;

   function Make_If_Expression
     (Condition : Expression;
      Then_Arm  : Expression;
      Elsifs    : Elsif_Expression_Sequence;
      Else_Arm  : Expression) return Expression;

   --  Optional expression (ordinary function body).
   --  @disc Present True when Value is stored; False when absent.
   --  @field Value Expression when Present is True.
   type Expression_Option (Present : Boolean := False) is record
      case Present is
         when True =>
            Value : Expression;

         when False =>
            null;
      end case;
   end record;

   --  Ordered list of expressions (call actuals / function body expressions).
   type Expression_Sequence is private;

   --  Ordered list of frontend type expressions (function `returns` list).
   type Type_Expression_Sequence is private;

   --  Empty type-expression sequence (procedure / unit return).
   --  @return Sequence with no elements.
   function Empty_Type_Expression_Sequence return Type_Expression_Sequence;

   --  Append The_Type to the end of Sequence.
   --  @param Sequence Sequence to extend.
   --  @param The_Type Type expression to append.
   procedure Append
     (Sequence : in out Type_Expression_Sequence;
      The_Type : Types.Type_Expression);

   --  Number of types in Sequence.
   --  @param Sequence Type list.
   --  @return Element count.
   function Length (Sequence : Type_Expression_Sequence) return Natural;

   --  Type at Index (1 .. Length (Sequence)).
   --  @param Sequence Type list.
   --  @param Index 1-based index.
   --  @return Type_Expression at Index.
   function Element
     (Sequence : Type_Expression_Sequence; Index : Positive)
      return Types.Type_Expression;

   --  Build a returns list from a single type (Unit -> empty).
   --  @param The_Type Frontend type; Unit yields an empty sequence.
   --  @return Type_Expression_Sequence.
   function From_Single_Return
     (The_Type : Types.Type_Expression) return Type_Expression_Sequence;

   --  Build a one-element expression sequence.
   --  @param The_Expression Sole element.
   --  @return Expression_Sequence of length 1.
   function Singleton_Expression
     (The_Expression : Expression) return Expression_Sequence;

   --  One qualified call statement (MODULE.SUBROUTINE with expression args).
   --  @field Callee_Name UTF-8 dotted callee (at least one '.').
   --  @field Name_Span Source span of the whole callee name.
   --  @field Filename Optional shared filename from the callee name.
   --  @field Arguments Ordered expression arguments.
   type Call_Statement is record
      Callee_Name : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span   : Source.Source_Span;
      Filename    : Source.Filename_Option;
      Arguments   : Expression_Sequence;
   end record;

   --  Build a call expression from a Call_Statement payload (same shape as call statements).
   --  @param The_Call Callee name, name span, filename, and argument expressions.
   --  @param Span Source span of the whole call expression (callee through closing `)`).
   --  @return Expression with Kind Call_Expression.
   function Make_Call_Expression
     (The_Call : Call_Statement; Span : Source.Source_Span) return Expression;

   --  Call payload of a Call_Expression (precondition: Kind = Call_Expression).
   --  @param The_Expression Call expression.
   --  @return Embedded Call_Statement.
   function Call_Of (The_Expression : Expression) return Call_Statement;

   --  One LHS target in an assignment (`Name` or one of several in a multi-assign).
   --  @field Name UTF-8 LHS identifier.
   --  @field Name_Span Source span of the LHS name.
   --  @field Filename Optional shared filename from the name token.
   --  @field Index Optional index expression when the target is `Name[Index]`.
   type Assignment_Target is record
      Name      : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span : Source.Source_Span;
      Filename  : Source.Filename_Option;
      Index     : Expression_Option := (Present => False);
   end record;

   --  Ordered LHS targets of an assignment (length >= 1 after a successful parse).
   type Assignment_Target_Sequence is private;

   --  One assignment statement `LHS1, ... := RHS1, ...;` (n >= 1; parallel Targets / Values).
   --  @field Targets Ordered LHS identifiers (name + span + filename).
   --  @field Values Ordered RHS expressions (`Expression_Sequence`); same length as Targets.
   type Assignment_Statement is record
      Targets : Assignment_Target_Sequence;
      Values  : Expression_Sequence;
   end record;

   --  One local variable declaration (name + type, optional array SIZE).
   --  @field Parameter_Name UTF-8 local name.
   --  @field Name_Span Source span of the local name.
   --  @field Filename Optional shared filename from the name token.
   --  @field Parameter_Type Frontend type expression.
   --  @field Size Optional SIZE expression for `array<T>[SIZE]` (absent otherwise).
   --  @field Size_Group Shared declaration-group id for `A, B : array<T>[SIZE]`; 0 when ungrouped.
   type Local_Variable is record
      Parameter_Name : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span      : Source.Source_Span;
      Filename       : Source.Filename_Option;
      Parameter_Type : Types.Type_Expression;
      Size           : Expression_Option := (Present => False);
      Size_Group     : Natural := 0;
   end record;

   --  Ordered list of locals on a block.
   type Local_Sequence is private;

   --  Statement kind in a block body.
   --  @enum Call Qualified call with optional expression arguments.
   --  @enum Assignment `LHS1, ... := RHS1, ...;` (n >= 1).
   --  @enum Result_Assignment Bare `:= E1, ...;` writing hidden result temporary/ies (n >= 1).
   --  @enum Nested_Block Nested `{ using } [declare...] begin ... end;` block statement.
   --  @enum If_Statement `if` / `then` / `elsif` / `else` statement (no `end if`).
   --  @enum Loop_Statement `while` / `for` / `do`/`while` / `repeat`/`until` / `forever`.
   type Statement_Kind is
     (Call,
      Assignment,
      Result_Assignment,
      Nested_Block,
      If_Statement,
      Loop_Statement);

   --  Which loop form a Loop_Statement carries.
   --  @enum While_Loop `while CONDITION do BODY`
   --  @enum For_Loop `for INDEX between FROM and TO [with step STEP] do BODY`
   --  @enum Do_While_Loop `do BODY while CONDITION;`
   --  @enum Repeat_Until_Loop `repeat BODY until CONDITION;`
   --  @enum Forever_Loop `forever BODY`
   type Loop_Kind is
     (While_Loop, For_Loop, Do_While_Loop, Repeat_Until_Loop, Forever_Loop);

   --  Ordered list of statements in a block body.
   type Statement_Sequence is private;

   --  Ordered `elsif Condition then Body` arms on an if statement.
   type Elsif_Sequence is private;

   --  One subroutine declaration in the AST.
   type Subroutine is private;

   --  Ordered list of subroutines in a module.
   type Subroutine_Sequence is private;

   --  One `using` declaration (module name only; no alias yet).
   --  @field Module_Name UTF-8 dotted module name.
   --  @field Name_Span Source span of the whole qualified name.
   --  @field Filename Optional shared filename from the name token.
   type Using_Declaration is record
      Module_Name : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span   : Source.Source_Span;
      Filename    : Source.Filename_Option;
   end record;

   --  Ordered list of using declarations (unit-level or block preamble).
   type Using_Sequence is private;

   --  One compilation-unit module in the AST.
   type Module is private;

   --  Which surface form produced this compilation-unit AST.
   --  @enum Program_Unit Source used program IDENTIFIER is ... begin ... end.
   --  @enum Module_Unit Source used module qualified_identifier is ... end.
   type Unit_Kind is (Program_Unit, Module_Unit);

   --  True when Flags includes Export_Flag.
   --  @param Flags Flag bitset.
   --  @return True iff export bit is set.
   function Has_Export (Flags : Subroutine_Flags) return Boolean;

   --  True when Flags includes Entrypoint_Flag.
   --  @param Flags Flag bitset.
   --  @return True iff entrypoint bit is set.
   function Has_Entrypoint (Flags : Subroutine_Flags) return Boolean;

   --  True when Flags includes Intrinsic_Flag.
   --  @param Flags Flag bitset.
   --  @return True iff intrinsic bit is set.
   function Has_Intrinsic (Flags : Subroutine_Flags) return Boolean;

   --  True when Flags includes Native_Flag.
   --  @param Flags Flag bitset.
   --  @return True iff native bit is set.
   function Has_Native (Flags : Subroutine_Flags) return Boolean;

   --  Empty parameter sequence.
   --  @return Sequence with no elements.
   function Empty_Parameter_Sequence return Parameter_Sequence;

   --  Empty local sequence.
   --  @return Sequence with no elements.
   function Empty_Local_Sequence return Local_Sequence;

   --  Append The_Parameter to the end of Sequence.
   --  @param Sequence Sequence to extend.
   --  @param The_Parameter Parameter to append.
   procedure Append
     (Sequence : in out Parameter_Sequence; The_Parameter : Parameter);

   --  Append The_Local to the end of Sequence.
   --  @param Sequence Sequence to extend.
   --  @param The_Local Local to append.
   procedure Append
     (Sequence : in out Local_Sequence; The_Local : Local_Variable);

   --  Number of parameters in Sequence.
   --  @param Sequence Parameter list.
   --  @return Element count.
   function Length (Sequence : Parameter_Sequence) return Natural;

   --  Number of locals in Sequence.
   --  @param Sequence Local list.
   --  @return Element count.
   function Length (Sequence : Local_Sequence) return Natural;

   --  Parameter at Index (1 .. Length (Sequence)).
   --  @param Sequence Parameter list.
   --  @param Index 1-based index.
   --  @return Parameter at Index.
   function Element
     (Sequence : Parameter_Sequence; Index : Positive) return Parameter;

   --  Local at Index (1 .. Length (Sequence)).
   --  @param Sequence Local list.
   --  @param Index 1-based index.
   --  @return Local at Index.
   function Element
     (Sequence : Local_Sequence; Index : Positive) return Local_Variable;

   --  Empty block (no locals, no statements).
   --  @return Block with empty locals and statements.
   function Empty_Block return Block;

   --  Build a block from Usings, Locals, and Statements.
   --  @param Usings Ordered block-level using declarations (may be empty).
   --  @param Locals Ordered local declarations (may be empty).
   --  @param Statements Ordered statement list (may be empty).
   --  @return Block value.
   function Create_Block
     (Usings     : Using_Sequence;
      Locals     : Local_Sequence;
      Statements : Statement_Sequence) return Block;

   --  Usings declared on The_Block (block preamble only; not unit-leading).
   --  @param The_Block Block to query.
   --  @return Using sequence.
   function Usings (The_Block : Block) return Using_Sequence;

   --  Locals declared on The_Block.
   --  @param The_Block Block to query.
   --  @return Local sequence.
   function Locals (The_Block : Block) return Local_Sequence;

   --  Statements in The_Block.
   --  @param The_Block Block to query.
   --  @return Statement sequence.
   function Statements (The_Block : Block) return Statement_Sequence;

   --  Build a call statement.
   --  @param The_Call Call payload.
   --  @return Statement with Kind Call.
   function Make_Call_Statement (The_Call : Call_Statement) return Statement;

   --  Build an assignment statement.
   --  @param The_Assignment Assignment payload.
   --  @return Statement with Kind Assignment.
   function Make_Assignment_Statement
     (The_Assignment : Assignment_Statement) return Statement;

   --  Build a bare result-assignment statement (`:= E1, ...;`).
   --  @param Values RHS expressions (n >= 1).
   --  @return Statement with Kind Result_Assignment.
   function Make_Result_Assignment_Statement
     (Values : Expression_Sequence) return Statement;

   --  Build a nested-block statement.
   --  @param The_Block Nested block.
   --  @return Statement with Kind Nested_Block.
   function Make_Nested_Block_Statement (The_Block : Block) return Statement;

   --  Build a value-yielding block expression.
   --  @param The_Block Block payload (same shape as nested block statements).
   --  @return Expression with Kind Block_Expression.
   function Make_Block_Expression (The_Block : Block) return Expression;

   --  Build a value-yielding loop expression wrapping an existing Loop_Statement.
   --  @param The_Loop Statement with Kind Loop_Statement (payload is shared).
   --  @return Expression with Kind Loop_Expression.
   function Make_Loop_Expression (The_Loop : Statement) return Expression;

   --  Empty body statement for intrinsic / native / function subroutines.
   --  @return Nested_Block statement wrapping Empty_Block.
   function Empty_Body_Statement return Statement;

   --  Empty elsif arm list.
   --  @return Sequence with no elements.
   function Empty_Elsif_Sequence return Elsif_Sequence;

   --  Append one `elsif Condition then Arm_Body` arm (heaps a copy of Arm_Body).
   --  @param Sequence Sequence to extend.
   --  @param Condition Elsif condition expression.
   --  @param Arm_Body Arm body statement.
   procedure Append
     (Sequence  : in out Elsif_Sequence;
      Condition : Expression;
      Arm_Body  : Statement);

   --  Number of elsif arms in Sequence.
   --  @param Sequence Elsif list.
   --  @return Element count.
   function Length (Sequence : Elsif_Sequence) return Natural;

   --  Condition of the elsif arm at Index (1 .. Length (Sequence)).
   --  @param Sequence Elsif list.
   --  @param Index 1-based index.
   --  @return Condition expression.
   function Elsif_Condition
     (Sequence : Elsif_Sequence; Index : Positive) return Expression;

   --  Body of the elsif arm at Index (1 .. Length (Sequence)).
   --  @param Sequence Elsif list.
   --  @param Index 1-based index.
   --  @return Body statement.
   function Elsif_Body
     (Sequence : Elsif_Sequence; Index : Positive) return Statement;

   --  Build `if Condition then Then_Body` with optional elsif arms and no else (heaps Then_Body).
   --  @param Condition Boolean condition.
   --  @param Then_Body Then-arm statement.
   --  @param Elsifs Ordered elsif arms (may be empty).
   --  @return Statement with Kind If_Statement and no else arm.
   function Make_If_Statement
     (Condition : Expression; Then_Body : Statement; Elsifs : Elsif_Sequence)
      return Statement;

   --  Build `if Condition then Then_Body ... else Else_Body` (heaps Then_Body and Else_Body).
   --  @param Condition Boolean condition.
   --  @param Then_Body Then-arm statement.
   --  @param Elsifs Ordered elsif arms (may be empty).
   --  @param Else_Body Else-arm statement.
   --  @return Statement with Kind If_Statement and an else arm.
   function Make_If_Statement
     (Condition : Expression;
      Then_Body : Statement;
      Elsifs    : Elsif_Sequence;
      Else_Body : Statement) return Statement;

   --  Kind of The_Statement.
   --  @param The_Statement Statement to query.
   --  @return Discriminant Statement_Kind.
   function Kind (The_Statement : Statement) return Statement_Kind;

   --  Call payload; requires Kind (The_Statement) = Call.
   --  @param The_Statement Call statement.
   --  @return Call_Statement.
   function Call_Of (The_Statement : Statement) return Call_Statement;

   --  Assignment payload; requires Kind (The_Statement) = Assignment.
   --  @param The_Statement Assignment statement.
   --  @return Assignment_Statement.
   function Assignment_Of
     (The_Statement : Statement) return Assignment_Statement;

   --  Result-assignment RHS list; requires Kind = Result_Assignment.
   --  @param The_Statement Result-assignment statement.
   --  @return Expression sequence (n >= 1).
   function Result_Values
     (The_Statement : Statement) return Expression_Sequence;

   --  Nested block; requires Kind (The_Statement) = Nested_Block.
   --  @param The_Statement Nested-block statement.
   --  @return Block.
   function Block_Of (The_Statement : Statement) return Block;

   --  Block payload; requires Kind (The_Expression) = Block_Expression.
   --  @param The_Expression Block expression.
   --  @return Block.
   function Block_Of (The_Expression : Expression) return Block;

   --  Wrapped loop statement; requires Kind = Loop_Expression.
   --  @param The_Expression Loop expression.
   --  @return Statement with Kind Loop_Statement.
   function Loop_Of (The_Expression : Expression) return Statement;

   --  If condition; requires Kind (The_Statement) = If_Statement.
   --  @param The_Statement If statement.
   --  @return Condition expression.
   function If_Condition (The_Statement : Statement) return Expression;

   --  Then-arm body; requires Kind (The_Statement) = If_Statement.
   --  @param The_Statement If statement.
   --  @return Then-arm statement.
   function Then_Body (The_Statement : Statement) return Statement;

   --  Elsif arms; requires Kind (The_Statement) = If_Statement.
   --  @param The_Statement If statement.
   --  @return Elsif sequence (may be empty).
   function Elsifs (The_Statement : Statement) return Elsif_Sequence;

   --  True when The_Statement has an else arm; requires Kind = If_Statement.
   --  @param The_Statement If statement.
   --  @return True iff an else arm is present.
   function Has_Else (The_Statement : Statement) return Boolean;

   --  Else-arm body; requires Kind = If_Statement and Has_Else.
   --  @param The_Statement If statement with else.
   --  @return Else-arm statement.
   function Else_Body (The_Statement : Statement) return Statement;

   --  Build `while Condition do Body` (heaps Body).
   --  @param Condition Boolean condition.
   --  @param The_Body Loop body statement.
   --  @return Statement with Kind Loop_Statement / While_Loop.
   function Make_While_Statement
     (Condition : Expression; The_Body : Statement) return Statement;

   --  Build `do Body while Condition;` (heaps Body).
   --  @param The_Body Loop body statement.
   --  @param Condition Boolean condition.
   --  @return Statement with Kind Loop_Statement / Do_While_Loop.
   function Make_Do_While_Statement
     (The_Body : Statement; Condition : Expression) return Statement;

   --  Build `repeat Body until Condition;` (heaps Body).
   --  @param The_Body Loop body statement.
   --  @param Condition Boolean condition.
   --  @return Statement with Kind Loop_Statement / Repeat_Until_Loop.
   function Make_Repeat_Until_Statement
     (The_Body : Statement; Condition : Expression) return Statement;

   --  Build `forever Body` (heaps Body).
   --  @param The_Body Loop body statement.
   --  @return Statement with Kind Loop_Statement / Forever_Loop.
   function Make_Forever_Statement (The_Body : Statement) return Statement;

   --  Build `for Index between From and To [with step Step] do Body` (heaps Body).
   --  @param Index Existing integral variable (name + span + filename).
   --  @param From Inclusive start expression.
   --  @param To Inclusive end expression.
   --  @param Step Optional step (`Present` False => default +1 at later phases).
   --  @param The_Body Loop body statement.
   --  @return Statement with Kind Loop_Statement / For_Loop.
   function Make_For_Statement
     (Index    : Assignment_Target;
      From     : Expression;
      To       : Expression;
      Step     : Expression_Option;
      The_Body : Statement) return Statement;

   --  Loop form; requires Kind (The_Statement) = Loop_Statement.
   --  @param The_Statement Loop statement.
   --  @return Loop_Kind discriminant.
   function Loop_Kind_Of (The_Statement : Statement) return Loop_Kind;

   --  Loop body; requires Kind = Loop_Statement.
   --  @param The_Statement Loop statement.
   --  @return Body statement.
   function Loop_Body (The_Statement : Statement) return Statement;

   --  Loop condition; requires While_Loop, Do_While_Loop, or Repeat_Until_Loop.
   --  @param The_Statement Condition-bearing loop.
   --  @return Condition expression.
   function Loop_Condition (The_Statement : Statement) return Expression;

   --  `for` index target; requires For_Loop.
   --  @param The_Statement For loop.
   --  @return Index name + span + filename.
   function For_Index (The_Statement : Statement) return Assignment_Target;

   --  `for` FROM expression; requires For_Loop.
   --  @param The_Statement For loop.
   --  @return From expression.
   function For_From (The_Statement : Statement) return Expression;

   --  `for` TO expression; requires For_Loop.
   --  @param The_Statement For loop.
   --  @return To expression.
   function For_To (The_Statement : Statement) return Expression;

   --  Optional `for` STEP; requires For_Loop.
   --  @param The_Statement For loop.
   --  @return Step option (absent => default +1 later).
   function For_Step (The_Statement : Statement) return Expression_Option;

   --  Empty expression sequence.
   --  @return Sequence with no elements.
   function Empty_Expression_Sequence return Expression_Sequence;

   --  Append The_Expression to the end of Sequence.
   --  @param Sequence Sequence to extend.
   --  @param The_Expression Expression to append.
   procedure Append
     (Sequence : in out Expression_Sequence; The_Expression : Expression);

   --  Number of expressions in Sequence.
   --  @param Sequence Expression list.
   --  @return Element count.
   function Length (Sequence : Expression_Sequence) return Natural;

   --  Expression at Index (1 .. Length (Sequence)).
   --  @param Sequence Expression list.
   --  @param Index 1-based index.
   --  @return Expression at Index.
   function Element
     (Sequence : Expression_Sequence; Index : Positive) return Expression;

   --  Empty assignment-target sequence.
   --  @return Sequence with no elements.
   function Empty_Assignment_Target_Sequence return Assignment_Target_Sequence;

   --  Append The_Target to the end of Sequence.
   --  @param Sequence Sequence to extend.
   --  @param The_Target Assignment target to append.
   procedure Append
     (Sequence   : in out Assignment_Target_Sequence;
      The_Target : Assignment_Target);

   --  Number of targets in Sequence.
   --  @param Sequence Assignment-target list.
   --  @return Element count.
   function Length (Sequence : Assignment_Target_Sequence) return Natural;

   --  Target at Index (1 .. Length (Sequence)).
   --  @param Sequence Assignment-target list.
   --  @param Index 1-based index.
   --  @return Target at Index.
   function Element
     (Sequence : Assignment_Target_Sequence; Index : Positive)
      return Assignment_Target;

   --  Empty statement sequence (no statements).
   --  @return Sequence with length 0.
   function Empty_Body return Statement_Sequence;

   --  Append The_Statement to the end of Sequence.
   --  @param Sequence Sequence to extend.
   --  @param The_Statement Statement to append.
   procedure Append
     (Sequence : in out Statement_Sequence; The_Statement : Statement);

   --  Number of statements in The_Body.
   --  @param The_Body Statement list.
   --  @return Element count.
   function Length (The_Body : Statement_Sequence) return Natural;

   --  Statement at Index (1 .. Length (The_Body)).
   --  @param The_Body Statement list.
   --  @param Index 1-based index.
   --  @return Statement at Index.
   function Element
     (The_Body : Statement_Sequence; Index : Positive) return Statement;

   --  Build a subroutine with the given metadata, parameters, and body.
   --  Full_Name is Module_Name & "." & Name.
   --  @param Name UTF-8 unqualified subroutine name.
   --  @param Module_Name UTF-8 enclosing module name (may be dotted).
   --  @param Name_Span Source span of the name identifier.
   --  @param Filename Optional shared filename from the name token.
   --  @param Span Source span covering the whole procedure declaration.
   --  @param Flags Flag bits (export, entrypoint, and others).
   --  @param Return_Types Ordered return types (empty = Unit / procedure; length >= 1 for functions).
   --  @param Parameters Ordered parameter list.
   --  @param The_Body Statement body (Empty_Body_Statement when intrinsic/native/function).
   --  @param Native Optional `@native("library", "function")` binding.
   --  @param Body_Expressions Expression body list of an ordinary function (empty otherwise;
   --  length 1 = single-expr body; length >= 2 = multi-expr sugar).
   --  @return Subroutine value.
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
      return Subroutine;

   --  UTF-8 unqualified name of The_Subroutine.
   --  @param The_Subroutine Subroutine to query.
   --  @return Name bytes.
   function Name (The_Subroutine : Subroutine) return String;

   --  UTF-8 full name ModuleName.ProcedureName.
   --  @param The_Subroutine Subroutine to query.
   --  @return Full name bytes.
   function Full_Name (The_Subroutine : Subroutine) return String;

   --  Source span of the subroutine name.
   --  @param The_Subroutine Subroutine to query.
   --  @return Name span.
   function Name_Span (The_Subroutine : Subroutine) return Source.Source_Span;

   --  Optional filename associated with the subroutine name.
   --  @param The_Subroutine Subroutine to query.
   --  @return Filename option from construction.
   function Filename
     (The_Subroutine : Subroutine) return Source.Filename_Option;

   --  Source span of the whole procedure declaration (header through final `;`).
   --  @param The_Subroutine Subroutine to query.
   --  @return Declaration span.
   function Span (The_Subroutine : Subroutine) return Source.Source_Span;

   --  Flag bits of The_Subroutine.
   --  @param The_Subroutine Subroutine to query.
   --  @return Flag bitset.
   function Get_Flags (The_Subroutine : Subroutine) return Subroutine_Flags;

   --  Return type list of The_Subroutine (empty = Unit / procedure).
   --  @param The_Subroutine Subroutine to query.
   --  @return Ordered return types.
   function Return_Types
     (The_Subroutine : Subroutine) return Type_Expression_Sequence;

   --  Compat: first return type, or Unit when Return_Types is empty.
   --  @param The_Subroutine Subroutine to query.
   --  @return Frontend type expression.
   function Return_Type
     (The_Subroutine : Subroutine) return Types.Type_Expression;

   --  Number of declared return types (0 for procedures).
   --  @param The_Subroutine Subroutine to query.
   --  @return Return arity.
   function Return_Arity (The_Subroutine : Subroutine) return Natural;

   --  Parameters of The_Subroutine.
   --  @param The_Subroutine Subroutine to query.
   --  @return Parameter sequence.
   function Parameters (The_Subroutine : Subroutine) return Parameter_Sequence;

   --  Statement body of The_Subroutine (a Nested_Block for block bodies and the program entrypoint).
   --  @param The_Subroutine Subroutine to query.
   --  @return Body statement.
   function Get_Body_Statement (The_Subroutine : Subroutine) return Statement;

   --  Block of a Nested_Block body (precondition: Kind (Get_Body_Statement (...)) = Nested_Block).
   --  Convenience for tests and callers that only handle begin/end bodies.
   --  @param The_Subroutine Subroutine whose body is a nested block.
   --  @return Inner block.
   function Get_Body (The_Subroutine : Subroutine) return Block;

   --  True when The_Subroutine is an ordinary function with an expression body.
   --  @param The_Subroutine Subroutine to query.
   --  @return True iff Body_Expressions is non-empty.
   function Has_Expression_Body (The_Subroutine : Subroutine) return Boolean;

   --  Number of body expressions (0 for procedures / stubs).
   --  @param The_Subroutine Subroutine to query.
   --  @return Body arity.
   function Body_Arity (The_Subroutine : Subroutine) return Natural;

   --  Expression body list of an ordinary function (empty for procedures / stubs).
   --  @param The_Subroutine Subroutine to query.
   --  @return Body expression sequence.
   function Body_Expressions
     (The_Subroutine : Subroutine) return Expression_Sequence;

   --  Compat: first body expression; requires Has_Expression_Body.
   --  @param The_Subroutine Subroutine to query.
   --  @return Body expression.
   function Expression_Body (The_Subroutine : Subroutine) return Expression;

   --  Optional native binding of The_Subroutine.
   --  @param The_Subroutine Subroutine to query.
   --  @return Present binding, or absent when not native.
   function Native (The_Subroutine : Subroutine) return Native_Binding_Option;

   --  Empty subroutine sequence.
   --  @return Sequence with no elements.
   function Empty_Subroutine_Sequence return Subroutine_Sequence;

   --  Append The_Subroutine to the end of Sequence.
   --  @param Sequence Sequence to extend.
   --  @param The_Subroutine Subroutine to append.
   procedure Append
     (Sequence : in out Subroutine_Sequence; The_Subroutine : Subroutine);

   --  Number of subroutines in Sequence.
   --  @param Sequence Subroutine list.
   --  @return Element count.
   function Length (Sequence : Subroutine_Sequence) return Natural;

   --  Subroutine at Index (1 .. Length (Sequence)).
   --  @param Sequence Subroutine list.
   --  @param Index 1-based index.
   --  @return Subroutine at Index.
   function Element
     (Sequence : Subroutine_Sequence; Index : Positive) return Subroutine;

   --  Empty using sequence.
   --  @return Sequence with no elements.
   function Empty_Using_Sequence return Using_Sequence;

   --  Append The_Using to the end of Sequence.
   --  @param Sequence Sequence to extend.
   --  @param The_Using Using declaration to append.
   procedure Append
     (Sequence : in out Using_Sequence; The_Using : Using_Declaration);

   --  Number of usings in Sequence.
   --  @param Sequence Using list.
   --  @return Element count.
   function Length (Sequence : Using_Sequence) return Natural;

   --  Using at Index (1 .. Length (Sequence)).
   --  @param Sequence Using list.
   --  @param Index 1-based index.
   --  @return Using at Index.
   function Element
     (Sequence : Using_Sequence; Index : Positive) return Using_Declaration;

   --  Build a module with Name, Kind, Usings, and Subroutines (may be empty).
   --  @param Name UTF-8 module name (may be dotted for Module_Unit).
   --  @param Name_Span Source span of the name (whole qualified name).
   --  @param Filename Optional shared filename from the name token.
   --  @param Span Source span covering the whole compilation unit.
   --  @param Kind Program_Unit or Module_Unit.
   --  @param Usings Ordered unit-level using list (may be empty).
   --  @param Subroutines Ordered subroutine list (empty for empty modules).
   --  @param Version Optional `@version("...")` attribute text (empty when absent).
   --  @return Module value.
   function Create_Module
     (Name        : String;
      Name_Span   : Source.Source_Span;
      Filename    : Source.Filename_Option;
      Span        : Source.Source_Span;
      Kind        : Unit_Kind;
      Usings      : Using_Sequence;
      Subroutines : Subroutine_Sequence;
      Version     : String := "") return Module;

   --  UTF-8 name of The_Module.
   --  @param The_Module Module to query.
   --  @return Name bytes.
   function Name (The_Module : Module) return String;

   --  Compilation-unit kind of The_Module.
   --  @param The_Module Module to query.
   --  @return Program_Unit or Module_Unit.
   function Kind (The_Module : Module) return Unit_Kind;

   --  Source span of the module name.
   --  @param The_Module Module to query.
   --  @return Name span.
   function Name_Span (The_Module : Module) return Source.Source_Span;

   --  Optional filename associated with the module name.
   --  @param The_Module Module to query.
   --  @return Filename option from construction.
   function Filename (The_Module : Module) return Source.Filename_Option;

   --  Source span covering the whole compilation unit.
   --  @param The_Module Module to query.
   --  @return Unit span.
   function Span (The_Module : Module) return Source.Source_Span;

   --  True when The_Module carries a source `@version("...")` attribute.
   --  @param The_Module Module to query.
   --  @return True iff Version is non-empty.
   function Has_Version_Attribute (The_Module : Module) return Boolean;

   --  UTF-8 `@version` attribute text (empty when absent).
   --  @param The_Module Module to query.
   --  @return Version attribute bytes.
   function Version_Attribute (The_Module : Module) return String;

   --  Number of unit-level usings in The_Module.
   --  @param The_Module Module to query.
   --  @return Using count.
   function Using_Count (The_Module : Module) return Natural;

   --  Using at Index (1 .. Using_Count (The_Module)).
   --  @param The_Module Module to query.
   --  @param Index 1-based index.
   --  @return Using at Index.
   function Get_Using
     (The_Module : Module; Index : Positive) return Using_Declaration;

   --  Number of subroutines in The_Module.
   --  @param The_Module Module to query.
   --  @return Subroutine count.
   function Subroutine_Count (The_Module : Module) return Natural;

   --  Subroutine at Index (1 .. Subroutine_Count (The_Module)).
   --  @param The_Module Module to query.
   --  @param Index 1-based index.
   --  @return Subroutine at Index.
   function Get_Subroutine
     (The_Module : Module; Index : Positive) return Subroutine;

private

   package Parameter_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Parameter);

   type Parameter_Sequence is record
      Items : Parameter_Vectors.Vector;
   end record;

   --  "=" for Types.Type_Expression is defined in Lovelace.Compiler.Types.
   use type Types.Type_Expression;

   package Type_Expression_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Types.Type_Expression);

   type Type_Expression_Sequence is record
      Items : Type_Expression_Vectors.Vector;
   end record;

   --  Complete Elsif_Expression_Sequence before Expression_Vectors: Expression
   --  embeds that private type, so its full view must be visible first.
   type Elsif_Expression_Clause is record
      Condition : Expression_Access;
      Then_Arm  : Expression_Access;
   end record;

   package Elsif_Expression_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Elsif_Expression_Clause);

   type Elsif_Expression_Sequence is record
      Items : Elsif_Expression_Vectors.Vector;
   end record;

   package Expression_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Expression);

   type Expression_Sequence is record
      Items : Expression_Vectors.Vector;
   end record;

   package Assignment_Target_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Assignment_Target);

   type Assignment_Target_Sequence is record
      Items : Assignment_Target_Vectors.Vector;
   end record;

   --  Local_Variable embeds Expression_Option / Expression, so complete this
   --  after Elsif_Expression_Sequence and Expression.
   package Local_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Local_Variable);

   type Local_Sequence is record
      Items : Local_Vectors.Vector;
   end record;

   type Block_Data;
   type Block is access Block_Data;

   type Statement_Node (Kind_Value : Statement_Kind := Call);
   type Statement_Node_Access is access Statement_Node;

   type Elsif_Clause is record
      Condition : Expression;
      Arm_Body  : Statement_Node_Access;
   end record;

   package Elsif_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Elsif_Clause);

   type Elsif_Sequence is record
      Items : Elsif_Vectors.Vector;
   end record;

   type Loop_Data (Kind : Loop_Kind := While_Loop);
   type Loop_Data_Access is access Loop_Data;

   type Loop_Data (Kind : Loop_Kind := While_Loop) is record
      The_Body : Statement_Node_Access;
      case Kind is
         when While_Loop | Do_While_Loop | Repeat_Until_Loop =>
            The_Condition : Expression;

         when For_Loop =>
            The_Index : Assignment_Target;
            The_From  : Expression;
            The_To    : Expression;
            The_Step  : Expression_Option;

         when Forever_Loop =>
            null;
      end case;
   end record;

   type Statement_Node (Kind_Value : Statement_Kind := Call) is record
      case Kind_Value is
         when Call =>
            The_Call : Call_Statement;

         when Assignment =>
            The_Assignment : Assignment_Statement;

         when Result_Assignment =>
            The_Result_Values : Expression_Sequence;

         when Nested_Block =>
            The_Block : Block;

         when If_Statement =>
            The_Condition : Expression;
            The_Then_Body : Statement_Node_Access;
            The_Elsifs    : Elsif_Sequence;
            The_Else_Body : Statement_Node_Access;

         when Loop_Statement =>
            The_Loop : Loop_Data_Access;
      end case;
   end record;

   --  Thin handle; payload lives on the heap so if-arms can nest.
   type Statement is record
      Data : Statement_Node_Access := null;
   end record;

   package Statement_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Statement);

   type Statement_Sequence is record
      Items : Statement_Vectors.Vector;
   end record;

   type Block_Data is record
      Usings_Value     : Using_Sequence;
      Locals_Value     : Local_Sequence;
      Statements_Value : Statement_Sequence;
   end record;

   type Block_Expression_Data is new Yielding_Payload with record
      The_Block : Block;
   end record;

   type Loop_Expression_Data is new Yielding_Payload with record
      The_Loop : Statement;
   end record;

   type Call_Expression_Data is new Yielding_Payload with record
      The_Call : Call_Statement;
   end record;

   type Subroutine is record
      Subroutine_Name        : Ada.Strings.Unbounded.Unbounded_String;
      Full_Name_Value        : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span_Value        : Source.Source_Span;
      Filename_Value         : Source.Filename_Option;
      Span_Value             : Source.Source_Span;
      Flags_Value            : Subroutine_Flags := 0;
      Return_Types_Value     : Type_Expression_Sequence;
      Parameters_Value       : Parameter_Sequence;
      Body_Value             : Statement;
      Native_Value           : Native_Binding_Option := (Present => False);
      Body_Expressions_Value : Expression_Sequence;
   end record;

   package Subroutine_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Subroutine);

   type Subroutine_Sequence is record
      Items : Subroutine_Vectors.Vector;
   end record;

   package Using_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Using_Declaration);

   type Using_Sequence is record
      Items : Using_Vectors.Vector;
   end record;

   type Module is record
      Module_Name             : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span_Value         : Source.Source_Span;
      Filename_Value          : Source.Filename_Option;
      Span_Value              : Source.Source_Span;
      Kind_Value              : Unit_Kind := Program_Unit;
      Usings                  : Using_Sequence;
      Subroutines             : Subroutine_Sequence;
      Version_Attribute_Value : Ada.Strings.Unbounded.Unbounded_String;
   end record;

end Lovelace.Compiler.Ast;
