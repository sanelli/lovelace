with Ada.Containers.Indefinite_Vectors;
with Ada.Strings;
with Ada.Strings.Fixed;

with Lovelace.Compiler.Types;
with Lovelace.Compiler.Versioning;

package body Lovelace.Compiler.Parser is

   use type Ast.Subroutine_Flags;
   use type Flavor.Flavor;
   use type Tokens.Directive_Subtype;
   use type Tokens.Keyword_Subtype;
   use type Tokens.Punctuation_Subtype;
   use type Tokens.Token_Kind;
   use type Types.Type_Kind;

   --  Simple-name renames so gnatcov can instrument call coverage (no dotted callees).
   function Unbounded_Text
     (Source : Ada.Strings.Unbounded.Unbounded_String) return String
   renames Ada.Strings.Unbounded.To_String;
   function Ast_Parameter_Element
     (Sequence : Ast.Parameter_Sequence; Index : Positive) return Ast.Parameter
   renames Ast.Element;
   function Ast_Using_Element
     (Sequence : Ast.Using_Sequence; Index : Positive)
      return Ast.Using_Declaration
   renames Ast.Element;

   Origin_Span : constant Source.Source_Span :=
     (First => (Byte_Index => 1, Line => 1, Column => 1),
      Last  => (Byte_Index => 1, Line => 1, Column => 1));

   Dummy_Identifier : constant Tokens.Token :=
     (Kind     => Tokens.Identifier,
      Span     => Origin_Span,
      Filename => Source.Absent_Filename);

   package Bound_Name_Vectors is new
     Ada.Containers.Indefinite_Vectors
       (Index_Type   => Positive,
        Element_Type => String);

   package Frame_Size_Vectors is new
     Ada.Containers.Vectors (Index_Type => Positive, Element_Type => Natural);

   type Scope_Stack is record
      Names       : Bound_Name_Vectors.Vector;
      Frame_Sizes : Frame_Size_Vectors.Vector;
   end record;

   --  Cursor over Token_List; Next_Index is the next token to read (1-based).
   --  Scope / Unit_Name / Procedure_Name / Subroutines are the name-clash context for
   --  blocks, set at each procedure / function / program body entry.
   type Cursor is record
      Token_List             : Tokens.Token_Sequence;
      Next_Index             : Natural := 1;
      Has_Consumed           : Boolean := False;
      First_Span             : Source.Source_Span := Origin_Span;
      Last_Consumed_Span     : Source.Source_Span := Origin_Span;
      Last_Consumed_Filename : Source.Filename_Option :=
        Source.Absent_Filename;
      Active_Flavor          : Flavor.Flavor := Flavor.Wasi;
      Scope                  : Scope_Stack;
      Unit_Name              : Ada.Strings.Unbounded.Unbounded_String;
      Procedure_Name         : Ada.Strings.Unbounded.Unbounded_String;
      Subroutines            : Ast.Subroutine_Sequence :=
        Ast.Empty_Subroutine_Sequence;
   end record;

   --  Step result without carrying an Ast.Module on success.
   type Step_Result (Ok : Boolean := True) is record
      case Ok is
         when True =>
            null;

         when False =>
            Code     : Parser_Error_Code;
            Span     : Source.Source_Span;
            Filename : Source.Filename_Option;
            Detail   : Ada.Strings.Unbounded.Unbounded_String;
      end case;
   end record;

   --  Parsed compilation-unit name and kind before AST construction.
   type Unit_Parse is record
      Module_Name  : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span    : Source.Source_Span := Origin_Span;
      Filename     : Source.Filename_Option := Source.Absent_Filename;
      Kind         : Ast.Unit_Kind := Ast.Program_Unit;
      Stop_Span    : Source.Source_Span := Origin_Span;
      Usings       : Ast.Using_Sequence := Ast.Empty_Using_Sequence;
      Subroutines  : Ast.Subroutine_Sequence := Ast.Empty_Subroutine_Sequence;
      Program_Body : Ast.Block := Ast.Empty_Block;
      Version      : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
   end record;

   --  Parsed pieces of a procedure / function declaration before the AST node is built.
   type Procedure_Header is record
      Decl_First   : Source.Source_Position := Origin_Span.First;
      Flags        : Ast.Subroutine_Flags := 0;
      Native       : Ast.Native_Binding_Option := (Present => False);
      Is_Function  : Boolean := False;
      Name         : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span    : Source.Source_Span := Origin_Span;
      Filename     : Source.Filename_Option := Source.Absent_Filename;
      Parameters   : Ast.Parameter_Sequence := Ast.Empty_Parameter_Sequence;
      Return_Types : Ast.Type_Expression_Sequence :=
        Ast.Empty_Type_Expression_Sequence;
   end record;

   --  Identifier collected in a parameter group before its type is known.
   type Pending_Name is record
      Name      : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span : Source.Source_Span := Origin_Span;
      Filename  : Source.Filename_Option := Source.Absent_Filename;
   end record;

   package Pending_Name_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Pending_Name);

   procedure Advance (The_Cursor : in out Cursor);
   function At_End (The_Cursor : Cursor) return Boolean;
   function Describe_Token
     (Source_Text : String; The_Token : Tokens.Token) return String;
   function Expect_Directive
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Expected    : Tokens.Directive_Subtype;
      Label       : String) return Step_Result;
   function Expect_Identifier
     (The_Cursor : in out Cursor; Source_Text : String) return Step_Result;
   function Expect_Keyword
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Expected    : Tokens.Keyword_Subtype;
      Label       : String) return Step_Result;
   function Expect_Punctuation
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Expected    : Tokens.Punctuation_Subtype;
      Label       : String) return Step_Result;
   function Expect_System_Variable
     (The_Cursor : in out Cursor; Source_Text : String) return Step_Result;
   --  Consume one System_Variable token or fail.
   function Failure_From_Step (Step : Step_Result) return Parse_Result;
   procedure Bind_Unit_Usings
     (Stack : in out Scope_Stack; Usings : Ast.Using_Sequence);
   procedure Enter_Subroutine_Body
     (The_Cursor : in out Cursor;
      The_Unit   : Unit_Parse;
      Header     : Procedure_Header);
   --  Fresh cursor scope (pushed) with unit usings and formals bound; caller pops it.
   function Is_Directive
     (The_Token : Tokens.Token; Expected : Tokens.Directive_Subtype)
      return Boolean;
   function Is_Identifier_Lexeme
     (Source_Text : String; The_Token : Tokens.Token; Lexeme : String)
      return Boolean;
   function Is_Keyword
     (The_Token : Tokens.Token; Expected : Tokens.Keyword_Subtype)
      return Boolean;
   function Is_Punctuation
     (The_Token : Tokens.Token; Expected : Tokens.Punctuation_Subtype)
      return Boolean;
   function Make_Failure
     (Code     : Parser_Error_Code;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option;
      Detail   : String) return Step_Result;
   function Parameter_Name_Exists
     (Parameters : Ast.Parameter_Sequence; Name : String) return Boolean;
   function Peek_At
     (The_Cursor : Cursor; Offset : Natural) return Tokens.Token;
   procedure Scope_Push (Stack : in out Scope_Stack);
   procedure Scope_Pop (Stack : in out Scope_Stack);
   procedure Scope_Bind (Stack : in out Scope_Stack; Name : String);
   function Scope_Is_Bound (Stack : Scope_Stack; Name : String) return Boolean;
   function Unit_Entity_Exists
     (Unit_Name : String; Subroutines : Ast.Subroutine_Sequence; Name : String)
      return Boolean;
   function Using_Name_Exists
     (Usings : Ast.Using_Sequence; Name : String) return Boolean;
   function Parse_Argument_List
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Arguments   : out Ast.Expression_Sequence) return Step_Result;
   function Parse_Array_Type
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Type    : out Types.Type_Expression) return Step_Result;
   --  "array" "<" scalar_type ">" (SIZE brackets are a declaration suffix).
   function Parse_Assignment_Statement
     (The_Cursor    : in out Cursor;
      Source_Text   : String;
      The_Statement : out Ast.Statement) return Step_Result;
   function Parse_Block
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Body    : out Ast.Block) return Step_Result;
   function Parse_Block_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   --  Block (no trailing ";") as a value-yielding expression.
   function Parse_Bracketed_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   --  "[" expression "]" for array SIZE or VARIABLE[INDEX].
   function Parse_Expression_List
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Values      : out Ast.Expression_Sequence) return Step_Result;
   --  expression { "," expression } ";" (a final loop expression's own ";" ends the list).
   function Parse_Loop_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   --  Loop production (same as the statement form) as a value-yielding expression.
   function Parse_Loop_Statement
     (The_Cursor    : in out Cursor;
      Source_Text   : String;
      The_Statement : out Ast.Statement) return Step_Result;
   function Parse_Result_Assignment_Statement
     (The_Cursor    : in out Cursor;
      Source_Text   : String;
      The_Statement : out Ast.Statement) return Step_Result;
   --  ":=" expression { "," expression } ";" (no left-hand side).
   function Parse_Statement
     (The_Cursor    : in out Cursor;
      Source_Text   : String;
      The_Statement : out Ast.Statement) return Step_Result;
   function Starts_Block_Lead_In (The_Cursor : Cursor) return Boolean;
   --  True when the next token is using / declare / begin.
   function Starts_Call_Expression (The_Cursor : Cursor) return Boolean;
   --  True when the next tokens are a dotted callee name followed by "(".
   function Starts_Loop_Lead_In (The_Cursor : Cursor) return Boolean;
   --  True when the next token is while / for / do / repeat / forever.
   function Parse_Call_Invocation
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Call    : out Ast.Call_Statement) return Step_Result;
   --  Qualified MODULE.SUBROUTINE ( [argument_list] ) without a trailing ";".
   function Parse_Call_Statement
     (The_Cursor    : in out Cursor;
      Source_Text   : String;
      The_Statement : out Ast.Statement) return Step_Result;
   function Parse_Compilation_Unit
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Unit    : out Unit_Parse) return Step_Result;
   function Parse_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   function Parse_Comparison_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   function Parse_Additive_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   function Comparison_Operator
     (The_Token : Tokens.Token; Op : out Ast.Binary_Operator) return Boolean;
   --  True when The_Token is a relational / spaceship punctuation; sets Op.
   function Comparison_Not_Chained
     (The_Cursor : Cursor; Source_Text : String) return Step_Result;
   --  Fail when another comparison / between follows; otherwise Ok.
   function Parse_Between_Tail
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Subject        : Ast.Expression;
      The_Expression : out Ast.Expression) return Step_Result;
   --  After `between`, parse `additive and additive` into a Between_Expression.
   function Parse_Conjunction_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   --  Comparison { (and | and then) comparison }.
   function Parse_Disjunction_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   --  Conjunction { (or | or else) conjunction }.
   function Parse_If_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   --  `if` expression `then` expression { elsif ... } else expression.
   function Match_Conjunction_Operator
     (The_Cursor : in out Cursor; Op : out Ast.Binary_Operator) return Boolean;
   --  Consume `and` or `and then` when present.
   function Match_Disjunction_Operator
     (The_Cursor : in out Cursor; Op : out Ast.Binary_Operator) return Boolean;
   --  Consume `or` or `or else` when present.
   function Parse_Multiplicative_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   function Parse_Unary_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   function Parse_Cast_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   function Parse_Primary_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result;
   function Parse_Flavor_Condition
     (The_Cursor       : in out Cursor;
      Source_Text      : String;
      Condition_Flavor : out Flavor.Flavor) return Step_Result;
   function Parse_Flavor_Conditional
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean) return Step_Result;
   function Parse_Float_Type
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Type    : out Types.Type_Expression) return Step_Result;
   function Parse_Integer_Type
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Type    : out Types.Type_Expression) return Step_Result;
   function Parse_Module_Declaration
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean) return Step_Result;
   function Parse_Module_Declaration_List
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Stop_At_Arm_End   : Boolean) return Step_Result;
   function Parse_Module_Unit
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Unit_Usings : Ast.Using_Sequence;
      The_Unit    : out Unit_Parse) return Step_Result;
   function Parse_Parameter_Group
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Module_Name    : String;
      Procedure_Name : String;
      Subroutines    : Ast.Subroutine_Sequence;
      Parameters     : in out Ast.Parameter_Sequence) return Step_Result;
   function Parse_Parameter_List
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Module_Name    : String;
      Procedure_Name : String;
      Subroutines    : Ast.Subroutine_Sequence;
      Parameters     : out Ast.Parameter_Sequence) return Step_Result;
   function Parse_Procedure_Declaration
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean) return Step_Result;
   function Parse_Program_Unit
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Unit_Usings : Ast.Using_Sequence;
      The_Unit    : out Unit_Parse) return Step_Result;
   function Parse_Qualified_Identifier
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Module_Name : out Ada.Strings.Unbounded.Unbounded_String;
      Name_Span   : out Source.Source_Span;
      Filename    : out Source.Filename_Option) return Step_Result;
   function Parse_Type_Name
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Type    : out Types.Type_Expression) return Step_Result;
   procedure Append_Procedure
     (The_Cursor       : Cursor;
      The_Unit         : in out Unit_Parse;
      Header           : Procedure_Header;
      The_Body         : Ast.Statement;
      Body_Expressions : Ast.Expression_Sequence :=
        Ast.Empty_Expression_Sequence);
   function Check_Signature_Unique
     (The_Unit : Unit_Parse; Header : Procedure_Header) return Step_Result;
   procedure Parse_Export_Prefix
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Flags       : in out Ast.Subroutine_Flags);
   --  Optional "export" prefix; sets Export_Flag when present.
   procedure Parse_Intrinsic_Marker
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Flags       : in out Ast.Subroutine_Flags);
   function Parse_Native_Binding
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Binding     : out Ast.Native_Binding) return Step_Result;
   function Parse_Parameter_Clause
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : in out Procedure_Header) return Step_Result;
   function Parse_Procedure_Body
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : Procedure_Header) return Step_Result;
   function Parse_Function_Body
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : Procedure_Header) return Step_Result;
   function Parse_Program_Local_Section
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Unit    : in out Unit_Parse) return Step_Result;
   function Parse_Return_Clause
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Header      : in out Procedure_Header) return Step_Result;
   function Parse_Procedure_Markers
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Header      : in out Procedure_Header) return Step_Result;
   function Parse_Procedure_Name
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      Module_Name       : String;
      Keep_Declarations : Boolean;
      Header            : in out Procedure_Header) return Step_Result;
   function Parse_Procedure_Remainder
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : Procedure_Header) return Step_Result;
   function Parse_Procedure_Signature
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : in out Procedure_Header) return Step_Result;
   function Parse_Procedure_Stub
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : Procedure_Header) return Step_Result;
   function Parse_String_Argument
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Value       : out Ada.Strings.Unbounded.Unbounded_String)
      return Step_Result;
   function Parse_Flavor_Arm
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Is_Else           : Boolean;
      Matched           : in out Boolean) return Step_Result;
   function Try_Integer_Size
     (Lexeme : String; Size : out Types.Integer_Size) return Boolean;
   function Parse_Integer_Size_Clause
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Size    : out Types.Integer_Size) return Step_Result;
   function Parse_Integer_Size_Value
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Size    : out Types.Integer_Size) return Step_Result;
   procedure Parse_Signedness_Prefix
     (The_Cursor : in out Cursor; The_Signedness : out Types.Signedness);
   function Check_Parameter_Name
     (Pending        : Pending_Name;
      Parameters     : Ast.Parameter_Sequence;
      Module_Name    : String;
      Procedure_Name : String;
      Subroutines    : Ast.Subroutine_Sequence) return Step_Result;
   function Add_Parameters
     (Names          : Pending_Name_Vectors.Vector;
      The_Type       : Types.Type_Expression;
      Immutable      : Boolean;
      Module_Name    : String;
      Procedure_Name : String;
      Subroutines    : Ast.Subroutine_Sequence;
      Parameters     : in out Ast.Parameter_Sequence) return Step_Result;
   function Parse_Pending_Name
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Names       : in out Pending_Name_Vectors.Vector) return Step_Result;
   function Parse_Pending_Names
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Names       : in out Pending_Name_Vectors.Vector) return Step_Result;
   function Parse_Optional_Index
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Current        : Tokens.Token;
      The_Expression : in out Ast.Expression) return Step_Result;
   --  If Peek is `[`, parse VARIABLE[INDEX] and reject a second `[`.
   function Parse_Optional_Version
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Version     : out Ada.Strings.Unbounded.Unbounded_String)
      return Step_Result;
   function Parse_Unit_Content
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Usings      : Ast.Using_Sequence;
      Version     : Ada.Strings.Unbounded.Unbounded_String;
      The_Unit    : in out Unit_Parse) return Step_Result;
   function Parse_Using_Declaration
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Usings      : in out Ast.Using_Sequence) return Step_Result;
   function Parse_Using_List
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Usings      : out Ast.Using_Sequence) return Step_Result;
   function Parse_Version_Attribute
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Version     : out Ada.Strings.Unbounded.Unbounded_String)
      return Step_Result;
   function Last_Consumed_Is_Semicolon (The_Cursor : Cursor) return Boolean;
   --  True when the most recently consumed token is ";".
   function Peek (The_Cursor : Cursor) return Tokens.Token;
   function Reject_Array_Size_Suffix
     (The_Cursor  : Cursor;
      Source_Text : String;
      The_Type    : Types.Type_Expression) return Step_Result;
   --  Sized `array<T>[...]` is illegal outside a local declare.
   function Reject_Immutable_On_Header
     (The_Cursor : in out Cursor) return Step_Result;
   --  Consume a leading `immutable` after export/markers; reject non-method headers (LV00047).
   function Reject_Self_Usings (The_Unit : Unit_Parse) return Step_Result;
   function Starts_Subroutine
     (Source_Text : String; The_Token : Tokens.Token) return Boolean;
   --  True when The_Token begins a subroutine declaration after an optional "export".
   function Step_End_Of_Input
     (The_Cursor : Cursor; Detail : String) return Step_Result;
   function String_Literal_Content
     (Source_Text : String; The_Token : Tokens.Token) return String;
   function Subroutine_Name_Exists
     (Subroutines : Ast.Subroutine_Sequence; Name : String) return Boolean;
   function Subroutine_Signature_Exists
     (Subroutines : Ast.Subroutine_Sequence;
      Name        : String;
      Parameters  : Ast.Parameter_Sequence) return Boolean;
   function To_Parse_Result
     (First_Span : Source.Source_Span; The_Unit : Unit_Parse)
      return Parse_Result;

   --  Appends each pending name as a parameter of The_Type, checking for clashes first.
   function Add_Parameters
     (Names          : Pending_Name_Vectors.Vector;
      The_Type       : Types.Type_Expression;
      Immutable      : Boolean;
      Module_Name    : String;
      Procedure_Name : String;
      Subroutines    : Ast.Subroutine_Sequence;
      Parameters     : in out Ast.Parameter_Sequence) return Step_Result
   is
      Step : Step_Result := (Ok => True);
   begin
      for Pending of Names loop
         Step :=
           Check_Parameter_Name
             (Pending, Parameters, Module_Name, Procedure_Name, Subroutines);
         exit when not Step.Ok;

         Ast.Append
           (Sequence      => Parameters,
            The_Parameter =>
              (Parameter_Name => Pending.Name,
               Name_Span      => Pending.Name_Span,
               Filename       => Pending.Filename,
               Parameter_Type => The_Type,
               Immutable      => Immutable));
      end loop;

      return Step;
   end Add_Parameters;

   procedure Advance (The_Cursor : in out Cursor) is
      The_Token : constant Tokens.Token :=
        Tokens.Element (The_Cursor.Token_List, The_Cursor.Next_Index);
   begin
      if not The_Cursor.Has_Consumed then
         The_Cursor.First_Span := The_Token.Span;
         The_Cursor.Has_Consumed := True;
      end if;
      The_Cursor.Last_Consumed_Span := The_Token.Span;
      The_Cursor.Last_Consumed_Filename := The_Token.Filename;
      The_Cursor.Next_Index := The_Cursor.Next_Index + 1;
   end Advance;

   --  Records the finished procedure in The_Unit.Subroutines.
   procedure Append_Procedure
     (The_Cursor       : Cursor;
      The_Unit         : in out Unit_Parse;
      Header           : Procedure_Header;
      The_Body         : Ast.Statement;
      Body_Expressions : Ast.Expression_Sequence :=
        Ast.Empty_Expression_Sequence)
   is
      Decl_Span : constant Source.Source_Span :=
        (First => Header.Decl_First,
         Last  => The_Cursor.Last_Consumed_Span.Last);
   begin
      Ast.Append
        (Sequence       => The_Unit.Subroutines,
         The_Subroutine =>
           Ast.Create_Subroutine
             (Name             =>
                Ada.Strings.Unbounded.To_String (Header.Name),
              Module_Name      =>
                Ada.Strings.Unbounded.To_String (The_Unit.Module_Name),
              Name_Span        => Header.Name_Span,
              Filename         => Header.Filename,
              Span             => Decl_Span,
              Flags            => Header.Flags,
              Return_Types     => Header.Return_Types,
              Parameters       => Header.Parameters,
              The_Body         => The_Body,
              Native           => Header.Native,
              Body_Expressions => Body_Expressions));
   end Append_Procedure;

   function At_End (The_Cursor : Cursor) return Boolean is
   begin
      return The_Cursor.Next_Index > Tokens.Length (The_Cursor.Token_List);
   end At_End;

   --  Rejects a parameter name that clashes with an existing parameter, module, procedure or subroutine.
   function Check_Parameter_Name
     (Pending        : Pending_Name;
      Parameters     : Ast.Parameter_Sequence;
      Module_Name    : String;
      Procedure_Name : String;
      Subroutines    : Ast.Subroutine_Sequence) return Step_Result
   is
      Name : constant String := Ada.Strings.Unbounded.To_String (Pending.Name);
      Step : Step_Result := (Ok => True);
   begin
      if Parameter_Name_Exists (Parameters, Name) then
         Step :=
           Make_Failure
             (Code     => Name_Clash,
              Span     => Pending.Name_Span,
              Filename => Pending.Filename,
              Detail   =>
                "parameter name """
                & Name
                & """ is duplicated in this procedure");
      elsif Name = Module_Name then
         Step :=
           Make_Failure
             (Code     => Name_Clash,
              Span     => Pending.Name_Span,
              Filename => Pending.Filename,
              Detail   =>
                "parameter name """
                & Name
                & """ conflicts with the module name");
      elsif Name = Procedure_Name then
         Step :=
           Make_Failure
             (Code     => Name_Clash,
              Span     => Pending.Name_Span,
              Filename => Pending.Filename,
              Detail   =>
                "parameter name """
                & Name
                & """ conflicts with procedure name """
                & Procedure_Name
                & '"');
      elsif Subroutine_Name_Exists (Subroutines, Name) then
         Step :=
           Make_Failure
             (Code     => Name_Clash,
              Span     => Pending.Name_Span,
              Filename => Pending.Filename,
              Detail   =>
                "parameter name """
                & Name
                & """ conflicts with subroutine name """
                & Name
                & '"');
      end if;

      return Step;
   end Check_Parameter_Name;

   --  Rejects a second declaration with the same name and parameter types.
   function Check_Signature_Unique
     (The_Unit : Unit_Parse; Header : Procedure_Header) return Step_Result
   is
      Name : constant String := Ada.Strings.Unbounded.To_String (Header.Name);
   begin
      if Subroutine_Signature_Exists
           (The_Unit.Subroutines, Name, Header.Parameters)
      then
         return
           Make_Failure
             (Code     => Name_Clash,
              Span     => Header.Name_Span,
              Filename => Header.Filename,
              Detail   =>
                "procedure """
                & Name
                & """ with this parameter type sequence is duplicated in this module");
      end if;

      return (Ok => True);
   end Check_Signature_Unique;

   --  Padded description tables; Trim Right before return (uniform enum maps).
   Keyword_Descriptions :
     constant array (Tokens.Keyword_Subtype) of String (1 .. 19) :=
       [Tokens.Program_Keyword   => "keyword ""program""  ",
        Tokens.Module_Keyword    => "keyword ""module""   ",
        Tokens.Begin_Keyword     => "keyword ""begin""    ",
        Tokens.End_Keyword       => "keyword ""end""      ",
        Tokens.Export_Keyword    => "keyword ""export""   ",
        Tokens.Procedure_Keyword => "keyword ""procedure""",
        Tokens.Integer_Keyword   => "keyword ""integer""  ",
        Tokens.Float_Keyword     => "keyword ""float""    ",
        Tokens.Signed_Keyword    => "keyword ""signed""   ",
        Tokens.Unsigned_Keyword  => "keyword ""unsigned"" ",
        Tokens.Boolean_Keyword   => "keyword ""boolean""  ",
        Tokens.True_Keyword      => "keyword ""true""     ",
        Tokens.False_Keyword     => "keyword ""false""    ",
        Tokens.Declare_Keyword   => "keyword ""declare""  ",
        Tokens.Using_Keyword     => "keyword ""using""    ",
        Tokens.Mod_Keyword       => "keyword ""mod""      ",
        Tokens.Rem_Keyword       => "keyword ""rem""      ",
        Tokens.And_Keyword       => "keyword ""and""      ",
        Tokens.Between_Keyword   => "keyword ""between""  ",
        Tokens.Or_Keyword        => "keyword ""or""       ",
        Tokens.Not_Keyword       => "keyword ""not""      ",
        Tokens.If_Keyword        => "keyword ""if""       ",
        Tokens.Elsif_Keyword     => "keyword ""elsif""    ",
        Tokens.Then_Keyword      => "keyword ""then""     ",
        Tokens.Else_Keyword      => "keyword ""else""     ",
        Tokens.Cast_Keyword      => "keyword ""cast""     ",
        Tokens.Is_Keyword        => "keyword ""is""       ",
        Tokens.Function_Keyword  => "keyword ""function"" ",
        Tokens.Returns_Keyword   => "keyword ""returns""  ",
        Tokens.While_Keyword     => "keyword ""while""    ",
        Tokens.For_Keyword       => "keyword ""for""      ",
        Tokens.Do_Keyword        => "keyword ""do""       ",
        Tokens.Repeat_Keyword    => "keyword ""repeat""   ",
        Tokens.Until_Keyword     => "keyword ""until""    ",
        Tokens.Forever_Keyword   => "keyword ""forever""  ",
        Tokens.With_Keyword      => "keyword ""with""     ",
        Tokens.Step_Keyword      => "keyword ""step""     ",
        Tokens.Array_Keyword     => "keyword ""array""    ",
        Tokens.Immutable_Keyword => "keyword ""immutable"""];

   Punctuation_Descriptions :
     constant array (Tokens.Punctuation_Subtype) of String (1 .. 17) :=
       [Tokens.Semicolon         => "punctuation "";""  ",
        Tokens.Full_Stop         => "punctuation "".""  ",
        Tokens.Left_Parenthesis  => "punctuation ""(""  ",
        Tokens.Right_Parenthesis => "punctuation "")""  ",
        Tokens.Comma             => "punctuation "",""  ",
        Tokens.Colon_Equals      => "punctuation "":="" ",
        Tokens.Colon             => "punctuation "":""  ",
        Tokens.Spaceship         => "punctuation ""<=>""",
        Tokens.Less_Equal        => "punctuation ""<="" ",
        Tokens.Not_Equals        => "punctuation ""<>"" ",
        Tokens.Less_Than         => "punctuation ""<""  ",
        Tokens.Greater_Equal     => "punctuation "">="" ",
        Tokens.Greater_Than      => "punctuation "">""  ",
        Tokens.Equals            => "punctuation ""=""  ",
        Tokens.Plus              => "punctuation ""+""  ",
        Tokens.Minus             => "punctuation ""-""  ",
        Tokens.Star              => "punctuation ""*""  ",
        Tokens.Slash             => "punctuation ""/""  ",
        Tokens.Left_Bracket      => "punctuation ""[""  ",
        Tokens.Right_Bracket     => "punctuation ""]""  "];

   Directive_Descriptions :
     constant array (Tokens.Directive_Subtype) of String (1 .. 18) :=
       [Tokens.If_Directive    => "directive ""#if""   ",
        Tokens.Elsif_Directive => "directive ""#elsif""",
        Tokens.Else_Directive  => "directive ""#else"" ",
        Tokens.End_Directive   => "directive ""#end""  "];

   function Describe_Token
     (Source_Text : String; The_Token : Tokens.Token) return String is
   begin
      case The_Token.Kind is
         when Tokens.Keyword         =>
            return
              Ada.Strings.Fixed.Trim
                (Keyword_Descriptions (The_Token.Keyword_Value),
                 Ada.Strings.Right);

         when Tokens.Identifier      =>
            return
              "identifier """ & Tokens.Lexeme (Source_Text, The_Token) & '"';

         when Tokens.Punctuation     =>
            return
              Ada.Strings.Fixed.Trim
                (Punctuation_Descriptions (The_Token.Punctuation_Value),
                 Ada.Strings.Right);

         when Tokens.Integer_Literal =>
            return
              "integer literal """
              & Tokens.Lexeme (Source_Text, The_Token)
              & '"';

         when Tokens.Float_Literal   =>
            return
              "float literal """
              & Tokens.Lexeme (Source_Text, The_Token)
              & '"';

         when Tokens.Directive       =>
            return
              Ada.Strings.Fixed.Trim
                (Directive_Descriptions (The_Token.Directive_Value),
                 Ada.Strings.Right);

         when Tokens.String_Literal  =>
            return
              "string literal """
              & Tokens.Lexeme (Source_Text, The_Token)
              & '"';

         when Tokens.System_Variable =>
            return
              "system variable """
              & Tokens.Lexeme (Source_Text, The_Token)
              & '"';
      end case;
   end Describe_Token;

   function Element
     (Errors : Parser_Error_Sequence; Index : Positive) return Parser_Error is
   begin
      return Errors.Items.Element (Index);
   end Element;

   function Empty_Error_Sequence return Parser_Error_Sequence is
   begin
      return (Items => Error_Vectors.Empty_Vector);
   end Empty_Error_Sequence;

   function Expect_Directive
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Expected    : Tokens.Directive_Subtype;
      Label       : String) return Step_Result is
   begin
      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor,
              "expected directive """ & Label & """, found end of input");
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if not Is_Directive (Current, Expected) then
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   "expected directive """
                   & Label
                   & """, found "
                   & Describe_Token (Source_Text, Current));
         end if;

         Advance (The_Cursor);
         return (Ok => True);
      end;
   end Expect_Directive;

   function Expect_Identifier
     (The_Cursor : in out Cursor; Source_Text : String) return Step_Result is
   begin
      --  No Token out/return: gnatcov + Token (Unbounded Filename) finalize breaks.
      --  Callers Peek the identifier before calling, then Advance happens here.
      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor, "expected identifier, found end of input");
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if Current.Kind /= Tokens.Identifier then
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   "expected identifier, found "
                   & Describe_Token (Source_Text, Current));
         end if;

         Advance (The_Cursor);
         return (Ok => True);
      end;
   end Expect_Identifier;

   function Expect_Keyword
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Expected    : Tokens.Keyword_Subtype;
      Label       : String) return Step_Result is
   begin
      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor,
              "expected keyword """ & Label & """, found end of input");
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if not Is_Keyword (Current, Expected) then
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   "expected keyword """
                   & Label
                   & """, found "
                   & Describe_Token (Source_Text, Current));
         end if;

         Advance (The_Cursor);
         return (Ok => True);
      end;
   end Expect_Keyword;

   function Expect_Punctuation
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Expected    : Tokens.Punctuation_Subtype;
      Label       : String) return Step_Result is
   begin
      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor,
              "expected punctuation """ & Label & """, found end of input");
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if not Is_Punctuation (Current, Expected) then
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   "expected punctuation """
                   & Label
                   & """, found "
                   & Describe_Token (Source_Text, Current));
         end if;

         Advance (The_Cursor);
         return (Ok => True);
      end;
   end Expect_Punctuation;

   function Expect_System_Variable
     (The_Cursor : in out Cursor; Source_Text : String) return Step_Result is
   begin
      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor, "expected system variable, found end of input");
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if Current.Kind /= Tokens.System_Variable then
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   "expected system variable, found "
                   & Describe_Token (Source_Text, Current));
         end if;

         Advance (The_Cursor);
         return (Ok => True);
      end;
   end Expect_System_Variable;

   function Failure_From_Step (Step : Step_Result) return Parse_Result is
      Errors : Parser_Error_Sequence := Empty_Error_Sequence;
      Item   : Parser_Error;
   begin
      case Step.Ok is
         when True  =>
            Item :=
              (Code     => Internal_Error,
               Span     => Origin_Span,
               Filename => Source.Absent_Filename,
               Detail   =>
                 Ada.Strings.Unbounded.To_Unbounded_String
                   ("Failure_From_Step called on a successful step"));
            Errors.Items.Append (Item);
            return (Ok => False, Errors => Errors);

         when False =>
            Item :=
              (Code     => Step.Code,
               Span     => Step.Span,
               Filename => Step.Filename,
               Detail   => Step.Detail);
            Errors.Items.Append (Item);
            return (Ok => False, Errors => Errors);
      end case;
   end Failure_From_Step;

   function Is_Directive
     (The_Token : Tokens.Token; Expected : Tokens.Directive_Subtype)
      return Boolean is
   begin
      return
        The_Token.Kind = Tokens.Directive
        and then The_Token.Directive_Value = Expected;
   end Is_Directive;

   function Is_Identifier_Lexeme
     (Source_Text : String; The_Token : Tokens.Token; Lexeme : String)
      return Boolean is
   begin
      return
        The_Token.Kind = Tokens.Identifier
        and then Tokens.Lexeme (Source_Text, The_Token) = Lexeme;
   end Is_Identifier_Lexeme;

   function Is_Keyword
     (The_Token : Tokens.Token; Expected : Tokens.Keyword_Subtype)
      return Boolean is
   begin
      return
        The_Token.Kind = Tokens.Keyword
        and then The_Token.Keyword_Value = Expected;
   end Is_Keyword;

   function Is_Punctuation
     (The_Token : Tokens.Token; Expected : Tokens.Punctuation_Subtype)
      return Boolean is
   begin
      return
        The_Token.Kind = Tokens.Punctuation
        and then The_Token.Punctuation_Value = Expected;
   end Is_Punctuation;

   function Length (Errors : Parser_Error_Sequence) return Natural is
   begin
      return Natural (Errors.Items.Length);
   end Length;

   function Make_Failure
     (Code     : Parser_Error_Code;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option;
      Detail   : String) return Step_Result is
   begin
      return
        (Ok       => False,
         Code     => Code,
         Span     => Span,
         Filename => Filename,
         Detail   => Ada.Strings.Unbounded.To_Unbounded_String (Detail));
   end Make_Failure;

   function Parameter_Name_Exists
     (Parameters : Ast.Parameter_Sequence; Name : String) return Boolean is
   begin
      for Index in 1 .. Ast.Length (Parameters) loop
         declare
            The_Parameter : constant Ast.Parameter :=
              Ast_Parameter_Element (Parameters, Index);
         begin
            if Unbounded_Text (The_Parameter.Parameter_Name) = Name then
               return True;
            end if;
         end;
      end loop;

      return False;
   end Parameter_Name_Exists;

   function Parse
     (Source_Text   : String;
      Token_List    : Tokens.Token_Sequence;
      Active_Flavor : Flavor.Flavor) return Parse_Result
   is
      The_Cursor : Cursor :=
        (Token_List             => Token_List,
         Next_Index             => 1,
         Has_Consumed           => False,
         First_Span             => Origin_Span,
         Last_Consumed_Span     => Origin_Span,
         Last_Consumed_Filename => Source.Absent_Filename,
         Active_Flavor          => Active_Flavor,
         Scope                  => <>,
         Unit_Name              => <>,
         Procedure_Name         => <>,
         Subroutines            => Ast.Empty_Subroutine_Sequence);
      The_Unit   : Unit_Parse;
      Step       : Step_Result;
   begin
      Step :=
        Parse_Compilation_Unit
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           The_Unit    => The_Unit);

      case Step.Ok is
         when False =>
            return Failure_From_Step (Step);

         when True  =>
            if not At_End (The_Cursor) then
               declare
                  Extra : constant Tokens.Token := Peek (The_Cursor);
               begin
                  return
                    Failure_From_Step
                      (Make_Failure
                         (Code     => Unexpected_Trailing,
                          Span     => Extra.Span,
                          Filename => Extra.Filename,
                          Detail   =>
                            "unexpected trailing token "
                            & Describe_Token (Source_Text, Extra)
                            & " after compilation unit"));
               end;
            end if;

            return
              To_Parse_Result
                (First_Span => The_Cursor.First_Span, The_Unit => The_Unit);
      end case;
   end Parse;

   function Parse_Argument_List
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Arguments   : out Ast.Expression_Sequence) return Step_Result
   is
      Step : Step_Result;
   begin
      Arguments := Ast.Empty_Expression_Sequence;

      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor,
              "expected argument list or "")"", found end of input");
      end if;

      if Is_Punctuation (Peek (The_Cursor), Tokens.Right_Parenthesis) then
         return (Ok => True);
      end if;

      loop
         declare
            The_Expression : Ast.Expression;
         begin
            Step := Parse_Expression (The_Cursor, Source_Text, The_Expression);
            case Step.Ok is
               when False =>
                  return Step;

               when True  =>
                  Ast.Append
                    (Sequence => Arguments, The_Expression => The_Expression);
            end case;
         end;

         if At_End (The_Cursor)
           or else not Is_Punctuation (Peek (The_Cursor), Tokens.Comma)
         then
            return (Ok => True);
         end if;

         Step :=
           Expect_Punctuation
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Comma,
              Label       => ",");
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               null;
         end case;
      end loop;
   end Parse_Argument_List;

   function Parse_Array_Type
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Type    : out Types.Type_Expression) return Step_Result
   is
      Element : Types.Type_Expression;
      Step    : Step_Result;
   begin
      The_Type := Types.Unit_Type;

      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Array_Keyword,
           Label       => "array");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Less_Than,
           Label       => "<");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      if not At_End (The_Cursor)
        and then Is_Keyword (Peek (The_Cursor), Tokens.Array_Keyword)
      then
         declare
            Current : constant Tokens.Token := Peek (The_Cursor);
         begin
            return
              Make_Failure
                (Code     => Illegal_Array_Declaration,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   "nested array element types are not supported, found "
                   & Describe_Token (Source_Text, Current));
         end;
      end if;

      Step :=
        Parse_Type_Name
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           The_Type    => Element);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Greater_Than,
           Label       => ">");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            The_Type := Types.Array_Type (Element);
            return (Ok => True);
      end case;
   end Parse_Array_Type;

   pragma Style_Checks (Off);

   procedure Bind_Unit_Usings
     (Stack : in out Scope_Stack; Usings : Ast.Using_Sequence) is
   begin
      for Index in 1 .. Ast.Length (Usings) loop
         declare
            The_Using : constant Ast.Using_Declaration :=
              Ast_Using_Element (Usings, Index);
         begin
            Scope_Bind (Stack, Unbounded_Text (The_Using.Module_Name));
         end;
      end loop;
   end Bind_Unit_Usings;

   procedure Enter_Subroutine_Body
     (The_Cursor : in out Cursor;
      The_Unit   : Unit_Parse;
      Header     : Procedure_Header)
   is
      Empty_Scope : Scope_Stack;
   begin
      The_Cursor.Scope := Empty_Scope;
      The_Cursor.Unit_Name := The_Unit.Module_Name;
      The_Cursor.Procedure_Name := Header.Name;
      The_Cursor.Subroutines := The_Unit.Subroutines;
      Scope_Push (The_Cursor.Scope);
      Bind_Unit_Usings (The_Cursor.Scope, The_Unit.Usings);
      for Param_Index in 1 .. Ast.Length (Header.Parameters) loop
         declare
            The_Parameter : constant Ast.Parameter :=
              Ast_Parameter_Element (Header.Parameters, Param_Index);
         begin
            Scope_Bind
              (The_Cursor.Scope,
               Unbounded_Text (The_Parameter.Parameter_Name));
         end;
      end loop;
   end Enter_Subroutine_Body;

   function Has_Token_At (The_Cursor : Cursor; Offset : Natural) return Boolean
   is
   begin
      return
        The_Cursor.Next_Index + Offset
        <= Tokens.Length (The_Cursor.Token_List);
   end Has_Token_At;

   function Last_Consumed_Is_Semicolon (The_Cursor : Cursor) return Boolean is
   begin
      if The_Cursor.Next_Index <= 1 then
         return False;
      end if;
      declare
         Last : constant Tokens.Token :=
           Tokens.Element (The_Cursor.Token_List, The_Cursor.Next_Index - 1);
      begin
         return Is_Punctuation (Last, Tokens.Semicolon);
      end;
   end Last_Consumed_Is_Semicolon;

   function Using_Name_Exists
     (Usings : Ast.Using_Sequence; Name : String) return Boolean is
   begin
      for Index in 1 .. Ast.Length (Usings) loop
         declare
            The_Using : constant Ast.Using_Declaration :=
              Ast_Using_Element (Usings, Index);
         begin
            if Unbounded_Text (The_Using.Module_Name) = Name then
               return True;
            end if;
         end;
      end loop;
      return False;
   end Using_Name_Exists;

   function Comparison_Not_Chained
     (The_Cursor : Cursor; Source_Text : String) return Step_Result
   is
      Unused_Op : Ast.Binary_Operator;
   begin
      if At_End (The_Cursor) then
         return (Ok => True);
      end if;

      declare
         Next : constant Tokens.Token := Peek (The_Cursor);
      begin
         if Is_Keyword (Next, Tokens.Between_Keyword)
           or else Comparison_Operator (Next, Unused_Op)
         then
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Next.Span,
                 Filename => Next.Filename,
                 Detail   =>
                   "chained comparison is not allowed, found "
                   & Describe_Token (Source_Text, Next));
         end if;
      end;

      return (Ok => True);
   end Comparison_Not_Chained;

   function Comparison_Operator
     (The_Token : Tokens.Token; Op : out Ast.Binary_Operator) return Boolean is
   begin
      if The_Token.Kind /= Tokens.Punctuation then
         return False;
      end if;

      case The_Token.Punctuation_Value is
         when Tokens.Equals        =>
            Op := Ast.Equal;
            return True;

         when Tokens.Not_Equals    =>
            Op := Ast.Not_Equal;
            return True;

         when Tokens.Less_Than     =>
            Op := Ast.Less;
            return True;

         when Tokens.Less_Equal    =>
            Op := Ast.Less_Equal;
            return True;

         when Tokens.Greater_Than  =>
            Op := Ast.Greater;
            return True;

         when Tokens.Greater_Equal =>
            Op := Ast.Greater_Equal;
            return True;

         when Tokens.Spaceship     =>
            Op := Ast.Spaceship;
            return True;

         when others               =>
            return False;
      end case;
   end Comparison_Operator;

   function Parse_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result is
   begin
      if not At_End (The_Cursor)
        and then Is_Keyword (Peek (The_Cursor), Tokens.If_Keyword)
      then
         return Parse_If_Expression (The_Cursor, Source_Text, The_Expression);
      end if;

      if not At_End (The_Cursor) and then Starts_Block_Lead_In (The_Cursor)
      then
         return
           Parse_Block_Expression (The_Cursor, Source_Text, The_Expression);
      end if;

      if not At_End (The_Cursor) and then Starts_Loop_Lead_In (The_Cursor) then
         return
           Parse_Loop_Expression (The_Cursor, Source_Text, The_Expression);
      end if;

      return
        Parse_Disjunction_Expression (The_Cursor, Source_Text, The_Expression);
   end Parse_Expression;

   function Parse_Block_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Lead      : constant Tokens.Token := Peek (The_Cursor);
      The_Block : Ast.Block;
      Step      : Step_Result;
   begin
      The_Expression := (others => <>);
      Step := Parse_Block (The_Cursor, Source_Text, The_Block);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            The_Expression := Ast.Make_Block_Expression (The_Block);
            The_Expression.Span :=
              (First => Lead.Span.First,
               Last  => The_Cursor.Last_Consumed_Span.Last);
            The_Expression.Filename := Lead.Filename;
            return (Ok => True);
      end case;
   end Parse_Block_Expression;

   function Parse_Bracketed_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Step : Step_Result;
   begin
      The_Expression := (others => <>);

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Left_Bracket,
           Label       => "[");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step := Parse_Expression (The_Cursor, Source_Text, The_Expression);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      return
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Right_Bracket,
           Label       => "]");
   end Parse_Bracketed_Expression;

   function Parse_Loop_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Lead     : constant Tokens.Token := Peek (The_Cursor);
      The_Loop : Ast.Statement;
      Step     : Step_Result;
   begin
      The_Expression := (others => <>);
      Step := Parse_Loop_Statement (The_Cursor, Source_Text, The_Loop);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            The_Expression := Ast.Make_Loop_Expression (The_Loop);
            The_Expression.Span :=
              (First => Lead.Span.First,
               Last  => The_Cursor.Last_Consumed_Span.Last);
            The_Expression.Filename := Lead.Filename;
            return (Ok => True);
      end case;
   end Parse_Loop_Expression;

   function Starts_Block_Lead_In (The_Cursor : Cursor) return Boolean is
      Current : constant Tokens.Token := Peek (The_Cursor);
   begin
      return
        Is_Keyword (Current, Tokens.Using_Keyword)
        or else Is_Keyword (Current, Tokens.Declare_Keyword)
        or else Is_Keyword (Current, Tokens.Begin_Keyword);
   end Starts_Block_Lead_In;

   function Starts_Call_Expression (The_Cursor : Cursor) return Boolean is
      Offset  : Natural := 1;
      Saw_Dot : Boolean := False;
   begin
      --  Precondition: Peek is Identifier (Parse_Primary only calls then).
      while Has_Token_At (The_Cursor, Offset) loop
         declare
            Current : constant Tokens.Token := Peek_At (The_Cursor, Offset);
         begin
            if Is_Punctuation (Current, Tokens.Full_Stop) then
               Offset := Offset + 1;
               if not Has_Token_At (The_Cursor, Offset) then
                  return False;
               end if;

               declare
                  After_Dot : constant Tokens.Token :=
                    Peek_At (The_Cursor, Offset);
               begin
                  if After_Dot.Kind /= Tokens.Identifier then
                     return False;
                  end if;
               end;
               Saw_Dot := True;
               Offset := Offset + 1;
            elsif Is_Punctuation (Current, Tokens.Left_Parenthesis) then
               return Saw_Dot;
            else
               return False;
            end if;
         end;
      end loop;
      return False;
   end Starts_Call_Expression;

   function Starts_Loop_Lead_In (The_Cursor : Cursor) return Boolean is
      Current : constant Tokens.Token := Peek (The_Cursor);
   begin
      return
        Is_Keyword (Current, Tokens.While_Keyword)
        or else Is_Keyword (Current, Tokens.For_Keyword)
        or else Is_Keyword (Current, Tokens.Do_Keyword)
        or else Is_Keyword (Current, Tokens.Repeat_Keyword)
        or else Is_Keyword (Current, Tokens.Forever_Keyword);
   end Starts_Loop_Lead_In;

   function Parse_If_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Condition : Ast.Expression;
      Then_Arm  : Ast.Expression;
      Else_Arm  : Ast.Expression;
      Elsifs    : Ast.Elsif_Expression_Sequence :=
        Ast.Empty_Elsif_Expression_Sequence;
      Step      : Step_Result;

      function Parse_Elsif_Expression_Arms return Step_Result is
         Elsif_Condition : Ast.Expression;
         Elsif_Then      : Ast.Expression;
         Arm_Step        : Step_Result;
      begin
         while not At_End (The_Cursor)
           and then Is_Keyword (Peek (The_Cursor), Tokens.Elsif_Keyword)
         loop
            Arm_Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Elsif_Keyword,
                 Label       => "elsif");
            if not Arm_Step.Ok then
               return Arm_Step;
            end if;

            Arm_Step :=
              Parse_Expression (The_Cursor, Source_Text, Elsif_Condition);
            if not Arm_Step.Ok then
               return Arm_Step;
            end if;

            Arm_Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Then_Keyword,
                 Label       => "then");
            if not Arm_Step.Ok then
               return Arm_Step;
            end if;

            Arm_Step := Parse_Expression (The_Cursor, Source_Text, Elsif_Then);
            if not Arm_Step.Ok then
               return Arm_Step;
            end if;

            Ast.Append (Elsifs, Elsif_Condition, Elsif_Then);
         end loop;

         return (Ok => True);
      end Parse_Elsif_Expression_Arms;

   begin
      The_Expression := (others => <>);

      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.If_Keyword,
           Label       => "if");
      if not Step.Ok then
         return Step;
      end if;

      Step := Parse_Expression (The_Cursor, Source_Text, Condition);
      if not Step.Ok then
         return Step;
      end if;

      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Then_Keyword,
           Label       => "then");
      if not Step.Ok then
         return Step;
      end if;

      Step := Parse_Expression (The_Cursor, Source_Text, Then_Arm);
      if not Step.Ok then
         return Step;
      end if;

      Step := Parse_Elsif_Expression_Arms;
      if not Step.Ok then
         return Step;
      end if;

      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Else_Keyword,
           Label       => "else");
      if not Step.Ok then
         return Step;
      end if;

      Step := Parse_Expression (The_Cursor, Source_Text, Else_Arm);
      if not Step.Ok then
         return Step;
      end if;

      The_Expression :=
        Ast.Make_If_Expression (Condition, Then_Arm, Elsifs, Else_Arm);
      return (Ok => True);
   end Parse_If_Expression;

   function Parse_Between_Tail
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Subject        : Ast.Expression;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Step : Step_Result;
      Low  : Ast.Expression;
      High : Ast.Expression;
   begin
      The_Expression := (others => <>);
      Step := Parse_Additive_Expression (The_Cursor, Source_Text, Low);
      if not Step.Ok then
         return Step;
      end if;
      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.And_Keyword,
           Label       => "and");
      if not Step.Ok then
         return Step;
      end if;
      Step := Parse_Additive_Expression (The_Cursor, Source_Text, High);
      if not Step.Ok then
         return Step;
      end if;
      The_Expression := Ast.Make_Between_Expression (Subject, Low, High);
      return (Ok => True);
   end Parse_Between_Tail;

   --  Comparison: additive [ (relop | <=>) additive | between additive and additive ]
   --  Relational ops are non-associative (no chaining).
   function Parse_Comparison_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Step : Step_Result;
      Left : Ast.Expression;
   begin
      The_Expression := (others => <>);
      Step := Parse_Additive_Expression (The_Cursor, Source_Text, Left);
      if not Step.Ok then
         return Step;
      end if;

      if At_End (The_Cursor) then
         The_Expression := Left;
         return (Ok => True);
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
         Op      : Ast.Binary_Operator;
      begin
         if Is_Keyword (Current, Tokens.Between_Keyword) then
            Advance (The_Cursor);
            declare
               Between_Expr : Ast.Expression;
            begin
               Step :=
                 Parse_Between_Tail
                   (The_Cursor, Source_Text, Left, Between_Expr);
               if not Step.Ok then
                  return Step;
               end if;
               Left := Between_Expr;
            end;
         elsif Comparison_Operator (Current, Op) then
            Advance (The_Cursor);
            declare
               Right : Ast.Expression;
            begin
               Step :=
                 Parse_Additive_Expression (The_Cursor, Source_Text, Right);
               if not Step.Ok then
                  return Step;
               end if;
               Left := Ast.Make_Binary_Expression (Op, Left, Right);
            end;
         else
            The_Expression := Left;
            return (Ok => True);
         end if;
      end;

      Step := Comparison_Not_Chained (The_Cursor, Source_Text);
      if not Step.Ok then
         return Step;
      end if;

      The_Expression := Left;
      return (Ok => True);
   end Parse_Comparison_Expression;

   function Match_Conjunction_Operator
     (The_Cursor : in out Cursor; Op : out Ast.Binary_Operator) return Boolean
   is
   begin
      Op := Ast.Logical_And;
      if At_End (The_Cursor) then
         return False;
      end if;
      if not Is_Keyword (Peek (The_Cursor), Tokens.And_Keyword) then
         return False;
      end if;
      Advance (The_Cursor);
      if not At_End (The_Cursor)
        and then Is_Keyword (Peek (The_Cursor), Tokens.Then_Keyword)
      then
         Advance (The_Cursor);
         Op := Ast.Logical_And_Then;
      else
         Op := Ast.Logical_And;
      end if;
      return True;
   end Match_Conjunction_Operator;

   function Match_Disjunction_Operator
     (The_Cursor : in out Cursor; Op : out Ast.Binary_Operator) return Boolean
   is
   begin
      Op := Ast.Logical_Or;
      if At_End (The_Cursor) then
         return False;
      end if;
      if not Is_Keyword (Peek (The_Cursor), Tokens.Or_Keyword) then
         return False;
      end if;
      Advance (The_Cursor);
      if not At_End (The_Cursor)
        and then Is_Keyword (Peek (The_Cursor), Tokens.Else_Keyword)
      then
         Advance (The_Cursor);
         Op := Ast.Logical_Or_Else;
      else
         Op := Ast.Logical_Or;
      end if;
      return True;
   end Match_Disjunction_Operator;

   function Parse_Conjunction_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Step : Step_Result;
      Left : Ast.Expression;
   begin
      The_Expression := (others => <>);
      Step := Parse_Comparison_Expression (The_Cursor, Source_Text, Left);
      if not Step.Ok then
         return Step;
      end if;

      loop
         declare
            Op : Ast.Binary_Operator;
         begin
            exit when not Match_Conjunction_Operator (The_Cursor, Op);
            declare
               Right : Ast.Expression;
            begin
               Step :=
                 Parse_Comparison_Expression (The_Cursor, Source_Text, Right);
               if not Step.Ok then
                  return Step;
               end if;
               Left := Ast.Make_Binary_Expression (Op, Left, Right);
            end;
         end;
      end loop;

      The_Expression := Left;
      return (Ok => True);
   end Parse_Conjunction_Expression;

   function Parse_Disjunction_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Step : Step_Result;
      Left : Ast.Expression;
   begin
      The_Expression := (others => <>);
      Step := Parse_Conjunction_Expression (The_Cursor, Source_Text, Left);
      if not Step.Ok then
         return Step;
      end if;

      loop
         declare
            Op : Ast.Binary_Operator;
         begin
            exit when not Match_Disjunction_Operator (The_Cursor, Op);
            declare
               Right : Ast.Expression;
            begin
               Step :=
                 Parse_Conjunction_Expression (The_Cursor, Source_Text, Right);
               if not Step.Ok then
                  return Step;
               end if;
               Left := Ast.Make_Binary_Expression (Op, Left, Right);
            end;
         end;
      end loop;

      The_Expression := Left;
      return (Ok => True);
   end Parse_Disjunction_Expression;

   --  Additive: multiplicative { (+ | -) multiplicative }
   function Parse_Additive_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Step : Step_Result;
      Left : Ast.Expression;
   begin
      The_Expression := (others => <>);
      Step := Parse_Multiplicative_Expression (The_Cursor, Source_Text, Left);
      if not Step.Ok then
         return Step;
      end if;

      loop
         if At_End (The_Cursor) then
            The_Expression := Left;
            return (Ok => True);
         end if;

         declare
            Current : constant Tokens.Token := Peek (The_Cursor);
            Op      : Ast.Binary_Operator;
         begin
            if Is_Punctuation (Current, Tokens.Plus) then
               Op := Ast.Add;
            elsif Is_Punctuation (Current, Tokens.Minus) then
               Op := Ast.Subtract;
            else
               The_Expression := Left;
               return (Ok => True);
            end if;

            Advance (The_Cursor);
            declare
               Right : Ast.Expression;
            begin
               Step :=
                 Parse_Multiplicative_Expression
                   (The_Cursor, Source_Text, Right);
               if not Step.Ok then
                  return Step;
               end if;
               Left := Ast.Make_Binary_Expression (Op, Left, Right);
            end;
         end;
      end loop;
   end Parse_Additive_Expression;

   --  Multiplicative: unary { (* | / | mod | rem) unary }
   function Parse_Multiplicative_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Step : Step_Result;
      Left : Ast.Expression;
   begin
      The_Expression := (others => <>);
      Step := Parse_Unary_Expression (The_Cursor, Source_Text, Left);
      if not Step.Ok then
         return Step;
      end if;

      loop
         if At_End (The_Cursor) then
            The_Expression := Left;
            return (Ok => True);
         end if;

         declare
            Current : constant Tokens.Token := Peek (The_Cursor);
            Op      : Ast.Binary_Operator;
         begin
            if Is_Punctuation (Current, Tokens.Star) then
               Op := Ast.Multiply;
            elsif Is_Punctuation (Current, Tokens.Slash) then
               Op := Ast.Divide;
            elsif Is_Keyword (Current, Tokens.Mod_Keyword) then
               Op := Ast.Modulo;
            elsif Is_Keyword (Current, Tokens.Rem_Keyword) then
               Op := Ast.Remainder;
            else
               The_Expression := Left;
               return (Ok => True);
            end if;

            Advance (The_Cursor);
            declare
               Right : Ast.Expression;
            begin
               Step := Parse_Unary_Expression (The_Cursor, Source_Text, Right);
               if not Step.Ok then
                  return Step;
               end if;
               Left := Ast.Make_Binary_Expression (Op, Left, Right);
            end;
         end;
      end loop;
   end Parse_Multiplicative_Expression;

   --  Unary: (+ | - | not) unary | cast<TYPE>(expr) | primary
   function Parse_Unary_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Step : Step_Result;
   begin
      The_Expression := (others => <>);

      if At_End (The_Cursor) then
         return
           Parse_Primary_Expression (The_Cursor, Source_Text, The_Expression);
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
         Op      : Ast.Unary_Operator;
      begin
         if Is_Keyword (Current, Tokens.Cast_Keyword) then
            return
              Parse_Cast_Expression (The_Cursor, Source_Text, The_Expression);
         elsif Is_Punctuation (Current, Tokens.Plus) then
            Op := Ast.Unary_Plus;
         elsif Is_Punctuation (Current, Tokens.Minus) then
            Op := Ast.Unary_Minus;
         elsif Is_Keyword (Current, Tokens.Not_Keyword) then
            Op := Ast.Unary_Not;
         else
            return
              Parse_Primary_Expression
                (The_Cursor, Source_Text, The_Expression);
         end if;

         Advance (The_Cursor);
         declare
            Operand : Ast.Expression;
         begin
            Step := Parse_Unary_Expression (The_Cursor, Source_Text, Operand);
            if not Step.Ok then
               return Step;
            end if;
            The_Expression :=
              Ast.Make_Unary_Expression
                (Operator => Op,
                 Operand  => Operand,
                 Span     =>
                   (First => Current.Span.First, Last => Operand.Span.Last),
                 Filename => Current.Filename);
            return (Ok => True);
         end;
      end;
   end Parse_Unary_Expression;

   --  cast < type_name > ( expression )
   function Parse_Cast_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Cast_Token  : constant Tokens.Token := Peek (The_Cursor);
      Target_Type : Types.Type_Expression;
      Operand     : Ast.Expression;
      Step        : Step_Result;
   begin
      The_Expression := (others => <>);
      Advance (The_Cursor);

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Less_Than,
           Label       => "<");
      if not Step.Ok then
         return Step;
      end if;

      Step :=
        Parse_Type_Name
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           The_Type    => Target_Type);
      if not Step.Ok then
         return Step;
      end if;

      Step :=
        Reject_Array_Size_Suffix
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           The_Type    => Target_Type);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Greater_Than,
           Label       => ">");
      if not Step.Ok then
         return Step;
      end if;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Left_Parenthesis,
           Label       => "(");
      if not Step.Ok then
         return Step;
      end if;

      Step := Parse_Expression (The_Cursor, Source_Text, Operand);
      if not Step.Ok then
         return Step;
      end if;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Right_Parenthesis,
           Label       => ")");
      if not Step.Ok then
         return Step;
      end if;

      The_Expression :=
        Ast.Make_Cast_Expression
          (Target_Type => Target_Type,
           Operand     => Operand,
           Span        =>
             (First => Cast_Token.Span.First,
              Last  => The_Cursor.Last_Consumed_Span.Last),
           Filename    => Cast_Token.Filename);
      return (Ok => True);
   end Parse_Cast_Expression;

   function Parse_Identifier_Or_Call_Primary
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Current        : Tokens.Token;
      The_Expression : out Ast.Expression) return Step_Result;
   --  Name reference or dotted call expression (Peek is Identifier).

   function Parse_Group_Primary
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Current        : Tokens.Token;
      The_Expression : out Ast.Expression) return Step_Result;
   --  Parenthesized expression (Peek is '(').

   function Parse_Identifier_Or_Call_Primary
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Current        : Tokens.Token;
      The_Expression : out Ast.Expression) return Step_Result is
   begin
      if Starts_Call_Expression (The_Cursor) then
         declare
            The_Call : Ast.Call_Statement;
            Step     : Step_Result;
         begin
            Step := Parse_Call_Invocation (The_Cursor, Source_Text, The_Call);
            case Step.Ok is
               when False =>
                  return Step;

               when True  =>
                  The_Expression :=
                    Ast.Make_Call_Expression
                      (The_Call,
                       (First => The_Call.Name_Span.First,
                        Last  => The_Cursor.Last_Consumed_Span.Last));
                  return (Ok => True);
            end case;
         end;
      end if;
      Advance (The_Cursor);
      The_Expression :=
        Ast.Make_Name_Reference
          (Tokens.Lexeme (Source_Text, Current),
           Current.Span,
           Current.Filename);

      return
        Parse_Optional_Index
          (The_Cursor, Source_Text, Current, The_Expression);
   end Parse_Identifier_Or_Call_Primary;

   function Parse_Group_Primary
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Current        : Tokens.Token;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Open_Span : constant Source.Source_Span := Current.Span;
      Filename  : constant Source.Filename_Option := Current.Filename;
      Inner     : Ast.Expression;
      Step      : Step_Result;
   begin
      Advance (The_Cursor);
      Step := Parse_Expression (The_Cursor, Source_Text, Inner);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;
      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Right_Parenthesis,
           Label       => ")");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            The_Expression :=
              Ast.Make_Group_Expression
                (Inner    => Inner,
                 Span     =>
                   (First => Open_Span.First,
                    Last  => The_Cursor.Last_Consumed_Span.Last),
                 Filename => Filename);
            return (Ok => True);
      end case;
   end Parse_Group_Primary;

   --  Primary: integer | true | false | call_expression | identifier | ( expression )
   function Parse_Primary_Expression
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      The_Expression : out Ast.Expression) return Step_Result
   is
      Expected : constant String :=
        "expected integer literal, true/false, identifier, call, or '('";
   begin
      The_Expression := (others => <>);

      if At_End (The_Cursor) then
         return
           Step_End_Of_Input (The_Cursor, Expected & ", found end of input");
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if Current.Kind = Tokens.Integer_Literal then
            Advance (The_Cursor);
            The_Expression :=
              Ast.Make_Integer_Literal
                (Tokens.Lexeme (Source_Text, Current),
                 Current.Span,
                 Current.Filename);
            return (Ok => True);
         elsif Is_Keyword (Current, Tokens.True_Keyword)
           or else Is_Keyword (Current, Tokens.False_Keyword)
         then
            Advance (The_Cursor);
            The_Expression :=
              Ast.Make_Boolean_Literal
                (Tokens.Lexeme (Source_Text, Current),
                 Current.Span,
                 Current.Filename);
            return (Ok => True);
         elsif Current.Kind = Tokens.Identifier then
            return
              Parse_Identifier_Or_Call_Primary
                (The_Cursor, Source_Text, Current, The_Expression);
         elsif Is_Punctuation (Current, Tokens.Left_Parenthesis) then
            return
              Parse_Group_Primary
                (The_Cursor, Source_Text, Current, The_Expression);
         else
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   Expected
                   & ", found "
                   & Describe_Token (Source_Text, Current));
         end if;
      end;
   end Parse_Primary_Expression;

   function Parse_Assignment_Statement
     (The_Cursor    : in out Cursor;
      Source_Text   : String;
      The_Statement : out Ast.Statement) return Step_Result
   is
      Targets         : Ast.Assignment_Target_Sequence :=
        Ast.Empty_Assignment_Target_Sequence;
      Values          : Ast.Expression_Sequence :=
        Ast.Empty_Expression_Sequence;
      Assign_Span     : Source.Source_Span := Origin_Span;
      Assign_Filename : Source.Filename_Option := Source.Absent_Filename;
      Step            : Step_Result;

      function Parse_Lhs_List return Step_Result;
      --  identifier { "," identifier } until ":=".

      function Parse_Lhs_List return Step_Result is
         Name_Token : Tokens.Token := Dummy_Identifier;
         Lhs_Step   : Step_Result;
         Index_Opt  : Ast.Expression_Option := (Present => False);
         Index_Expr : Ast.Expression;
      begin
         loop
            Index_Opt := (Present => False);
            Lhs_Step :=
              Expect_Identifier
                (The_Cursor => The_Cursor, Source_Text => Source_Text);
            case Lhs_Step.Ok is
               when False =>
                  return Lhs_Step;

               when True  =>
                  null;
            end case;

            Name_Token :=
              (Kind     => Tokens.Identifier,
               Span     => The_Cursor.Last_Consumed_Span,
               Filename => The_Cursor.Last_Consumed_Filename);

            if not At_End (The_Cursor)
              and then Is_Punctuation (Peek (The_Cursor), Tokens.Left_Bracket)
            then
               Lhs_Step :=
                 Parse_Bracketed_Expression
                   (The_Cursor, Source_Text, Index_Expr);
               case Lhs_Step.Ok is
                  when False =>
                     return Lhs_Step;

                  when True  =>
                     Index_Opt := (Present => True, Value => Index_Expr);
               end case;
            end if;

            Ast.Append
              (Targets,
               (Name      =>
                  Ada.Strings.Unbounded.To_Unbounded_String
                    (Tokens.Lexeme (Source_Text, Name_Token)),
                Name_Span => Name_Token.Span,
                Filename  => Name_Token.Filename,
                Index     => Index_Opt));

            if At_End (The_Cursor) then
               return
                 Step_End_Of_Input
                   (The_Cursor,
                    "expected "","" or "":="", found end of input");
            elsif Is_Punctuation (Peek (The_Cursor), Tokens.Comma) then
               Advance (The_Cursor);
            elsif Is_Punctuation (Peek (The_Cursor), Tokens.Colon_Equals) then
               return (Ok => True);
            else
               declare
                  Found : constant Tokens.Token := Peek (The_Cursor);
               begin
                  return
                    Make_Failure
                      (Code     => Unexpected_Token,
                       Span     => Found.Span,
                       Filename => Found.Filename,
                       Detail   =>
                         "expected "","" or "":="", found "
                         & Describe_Token (Source_Text, Found));
               end;
            end if;
         end loop;
      end Parse_Lhs_List;
   begin
      The_Statement :=
        Ast.Make_Call_Statement
          ((Callee_Name => Ada.Strings.Unbounded.Null_Unbounded_String,
            Name_Span   => Origin_Span,
            Filename    => Source.Absent_Filename,
            Arguments   => Ast.Empty_Expression_Sequence));

      --  assignment_statement = lhs { "," lhs } ":=" expression { "," expression } ";"
      --  lhs = identifier [ "[" expression "]" ]
      Step := Parse_Lhs_List;
      if not Step.Ok then
         return Step;
      end if;

      declare
         Assign_Token : constant Tokens.Token := Peek (The_Cursor);
      begin
         Assign_Span := Assign_Token.Span;
         Assign_Filename := Assign_Token.Filename;
      end;
      --  Parse_Lhs_List only returns Ok when Peek is ":="; Expect cannot fail then.
      pragma
        Annotate
          (Xcov,
           Exempt_On,
           ":= after successful LHS look-ahead is infallible");
      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Colon_Equals,
           Label       => ":=");
      if not Step.Ok then
         return Step;
      end if;
      pragma Annotate (Xcov, Exempt_Off);

      Step := Parse_Expression_List (The_Cursor, Source_Text, Values);
      if not Step.Ok then
         return Step;
      end if;

      --  A single RHS may be a tuple unpacked across the targets; semantics checks its arity.
      if Ast.Length (Targets) /= Ast.Length (Values)
        and then Ast.Length (Values) /= 1
      then
         return
           Make_Failure
             (Code     => Assignment_Arity_Mismatch,
              Span     => Assign_Span,
              Filename => Assign_Filename,
              Detail   =>
                "assignment arity mismatch: "
                & Natural'Image (Ast.Length (Targets))
                & " left-hand side(s) and"
                & Natural'Image (Ast.Length (Values))
                & " right-hand side(s)");
      end if;

      The_Statement :=
        Ast.Make_Assignment_Statement ((Targets => Targets, Values => Values));
      return (Ok => True);
   end Parse_Assignment_Statement;

   function Parse_Expression_List
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Values      : out Ast.Expression_Sequence) return Step_Result
   is
      The_Expression : Ast.Expression;
      Step           : Step_Result;
   begin
      Values := Ast.Empty_Expression_Sequence;
      loop
         Step := Parse_Expression (The_Cursor, Source_Text, The_Expression);
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               Ast.Append (Values, The_Expression);
         end case;

         --  Every loop production ends in ";" (body statement or do/repeat tail);
         --  when such an expression closes the list, that ";" also ends the statement.
         if Last_Consumed_Is_Semicolon (The_Cursor) then
            return (Ok => True);
         end if;

         if At_End (The_Cursor) then
            return
              Step_End_Of_Input
                (The_Cursor, "expected "","" or "";"", found end of input");
         end if;

         declare
            Found : constant Tokens.Token := Peek (The_Cursor);
         begin
            if Is_Punctuation (Found, Tokens.Semicolon) then
               Advance (The_Cursor);
               return (Ok => True);
            elsif Is_Punctuation (Found, Tokens.Comma) then
               Advance (The_Cursor);
            else
               return
                 Make_Failure
                   (Code     => Unexpected_Token,
                    Span     => Found.Span,
                    Filename => Found.Filename,
                    Detail   =>
                      "expected "","" or "";"", found "
                      & Describe_Token (Source_Text, Found));
            end if;
         end;
      end loop;
   end Parse_Expression_List;

   function Parse_Result_Assignment_Statement
     (The_Cursor    : in out Cursor;
      Source_Text   : String;
      The_Statement : out Ast.Statement) return Step_Result
   is
      Values : Ast.Expression_Sequence;
      Step   : Step_Result;
   begin
      The_Statement := Ast.Empty_Body_Statement;

      --  result_assignment_statement = ":=" , expression { "," expression } ";"
      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Colon_Equals,
           Label       => ":=");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step := Parse_Expression_List (The_Cursor, Source_Text, Values);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            The_Statement := Ast.Make_Result_Assignment_Statement (Values);
            return (Ok => True);
      end case;
   end Parse_Result_Assignment_Statement;

   function Parse_Using_Declaration
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Usings      : in out Ast.Using_Sequence) return Step_Result
   is
      Step        : Step_Result;
      Module_Name : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span   : Source.Source_Span := Origin_Span;
      Filename    : Source.Filename_Option := Source.Absent_Filename;
   begin
      --  using_declaration = "using" , qualified_identifier , ";"
      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Using_Keyword,
           Label       => "using");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Parse_Qualified_Identifier
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Module_Name => Module_Name,
           Name_Span   => Name_Span,
           Filename    => Filename);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      declare
         Name_Text : constant String :=
           Ada.Strings.Unbounded.To_String (Module_Name);
      begin
         if Using_Name_Exists (Usings, Name_Text) then
            return
              Make_Failure
                (Code     => Name_Clash,
                 Span     => Name_Span,
                 Filename => Filename,
                 Detail   => "duplicate using """ & Name_Text & '"');
         end if;
      end;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Semicolon,
           Label       => ";");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            Ast.Append
              (Sequence  => Usings,
               The_Using =>
                 (Module_Name => Module_Name,
                  Name_Span   => Name_Span,
                  Filename    => Filename));
            return (Ok => True);
      end case;
   end Parse_Using_Declaration;

   function Parse_Using_List
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Usings      : out Ast.Using_Sequence) return Step_Result
   is
      Step : Step_Result;
   begin
      Usings := Ast.Empty_Using_Sequence;

      while not At_End (The_Cursor)
        and then Is_Keyword (Peek (The_Cursor), Tokens.Using_Keyword)
      loop
         Step :=
           Parse_Using_Declaration
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Usings      => Usings);
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               null;
         end case;
      end loop;

      return (Ok => True);
   end Parse_Using_List;

   function Parse_Version_Attribute
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Version     : out Ada.Strings.Unbounded.Unbounded_String)
      return Step_Result
   is
      String_Token : Tokens.Token :=
        (Kind     => Tokens.String_Literal,
         Span     => Origin_Span,
         Filename => Source.Absent_Filename);
      Step         : Step_Result;
      Content      : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Version := Ada.Strings.Unbounded.Null_Unbounded_String;

      --  Parse_Optional_Version only enters when Peek is already @version; consume it.
      Advance (The_Cursor);

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Left_Parenthesis,
           Label       => "(");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor, "expected string literal, found end of input");
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if Current.Kind /= Tokens.String_Literal then
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   "expected string literal, found "
                   & Describe_Token (Source_Text, Current));
         end if;
         String_Token := Current;
         Advance (The_Cursor);
      end;

      Content :=
        Ada.Strings.Unbounded.To_Unbounded_String
          (String_Literal_Content (Source_Text, String_Token));

      if not Versioning.Is_Valid_Version
               (Ada.Strings.Unbounded.To_String (Content))
      then
         return
           Make_Failure
             (Code     => Invalid_Module_Version,
              Span     => String_Token.Span,
              Filename => String_Token.Filename,
              Detail   =>
                "invalid module version '"
                & Ada.Strings.Unbounded.To_String (Content)
                & "'; expected MAJOR.MINOR.BUILD[-preview[.N]]");
      end if;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Right_Parenthesis,
           Label       => ")");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Version := Content;
      return (Ok => True);
   end Parse_Version_Attribute;

   procedure Scope_Push (Stack : in out Scope_Stack) is
   begin
      Stack.Frame_Sizes.Append (Natural (Stack.Names.Length));
   end Scope_Push;

   procedure Scope_Pop (Stack : in out Scope_Stack) is
      Mark : constant Natural := Stack.Frame_Sizes.Last_Element;
   begin
      Stack.Frame_Sizes.Delete_Last;
      while Natural (Stack.Names.Length) > Mark loop
         Stack.Names.Delete_Last;
      end loop;
   end Scope_Pop;

   procedure Scope_Bind (Stack : in out Scope_Stack; Name : String) is
   begin
      Stack.Names.Append (Name);
   end Scope_Bind;

   function Scope_Is_Bound (Stack : Scope_Stack; Name : String) return Boolean
   is
   begin
      for Index in 1 .. Natural (Stack.Names.Length) loop
         if Stack.Names.Element (Index) = Name then
            return True;
         end if;
      end loop;
      return False;
   end Scope_Is_Bound;

   function Unit_Entity_Exists
     (Unit_Name : String; Subroutines : Ast.Subroutine_Sequence; Name : String)
      return Boolean is
   begin
      if Name = Unit_Name then
         return True;
      end if;
      return Subroutine_Name_Exists (Subroutines, Name);
   end Unit_Entity_Exists;

   function Parse_Block
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Body    : out Ast.Block) return Step_Result
   is
      Unit_Name       : constant String :=
        Unbounded_Text (The_Cursor.Unit_Name);
      Procedure_Name  : constant String :=
        Unbounded_Text (The_Cursor.Procedure_Name);
      Locals          : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
      Usings          : Ast.Using_Sequence := Ast.Empty_Using_Sequence;
      Statements      : Ast.Statement_Sequence := Ast.Empty_Body;
      Next_Size_Group : Natural := 0;
      Step            : Step_Result;

      function Bind_Local_Name
        (Name      : String;
         Name_Span : Source.Source_Span;
         Filename  : Source.Filename_Option) return Step_Result is
      begin
         if Unit_Entity_Exists (Unit_Name, The_Cursor.Subroutines, Name) then
            return
              Make_Failure
                (Code     => Name_Clash,
                 Span     => Name_Span,
                 Filename => Filename,
                 Detail   =>
                   "local name """
                   & Name
                   & """ conflicts with a unit-level entity");
         end if;
         if Procedure_Name'Length > 0 and then Name = Procedure_Name then
            return
              Make_Failure
                (Code     => Name_Clash,
                 Span     => Name_Span,
                 Filename => Filename,
                 Detail   =>
                   "local name """
                   & Name
                   & """ conflicts with procedure name """
                   & Procedure_Name
                   & '"');
         end if;
         if Scope_Is_Bound (The_Cursor.Scope, Name) then
            return
              Make_Failure
                (Code     => Name_Clash,
                 Span     => Name_Span,
                 Filename => Filename,
                 Detail   =>
                   "local name """
                   & Name
                   & """ conflicts with an enclosing binding");
         end if;
         Scope_Bind (The_Cursor.Scope, Name);
         return (Ok => True);
      end Bind_Local_Name;

      function Parse_Optional_Array_Size
        (The_Type : Types.Type_Expression;
         Size_Opt : out Ast.Expression_Option) return Step_Result;
      --  Optional `[SIZE]` after `array<T>`; reject brackets on a scalar type.

      function Parse_Optional_Array_Size
        (The_Type : Types.Type_Expression;
         Size_Opt : out Ast.Expression_Option) return Step_Result
      is
         Size_Expr : Ast.Expression;
      begin
         Size_Opt := (Present => False);
         if At_End (The_Cursor)
           or else not Is_Punctuation (Peek (The_Cursor), Tokens.Left_Bracket)
         then
            return (Ok => True);
         end if;

         if The_Type.Kind /= Types.Array_Kind then
            declare
               Found : constant Tokens.Token := Peek (The_Cursor);
            begin
               return
                 Make_Failure
                   (Code     => Unexpected_Token,
                    Span     => Found.Span,
                    Filename => Found.Filename,
                    Detail   =>
                      "expected "";"", found "
                      & Describe_Token (Source_Text, Found));
            end;
         end if;

         if Has_Token_At (The_Cursor, 1)
           and then Is_Punctuation
                      (Peek_At (The_Cursor, 1), Tokens.Right_Bracket)
         then
            declare
               Open_Bracket : constant Tokens.Token := Peek (The_Cursor);
            begin
               Advance (The_Cursor);
               declare
                  Close_Bracket : constant Tokens.Token := Peek (The_Cursor);
               begin
                  Advance (The_Cursor);
                  return
                    Make_Failure
                      (Code     => Illegal_Array_Declaration,
                       Span     =>
                         (First => Open_Bracket.Span.First,
                          Last  => Close_Bracket.Span.Last),
                       Filename => Open_Bracket.Filename,
                       Detail   =>
                         "empty array size brackets are not supported");
               end;
            end;
         end if;

         Step :=
           Parse_Bracketed_Expression (The_Cursor, Source_Text, Size_Expr);
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               Size_Opt := (Present => True, Value => Size_Expr);
               return (Ok => True);
         end case;
      end Parse_Optional_Array_Size;

      function Parse_Local_Name_List
        (Names : out Pending_Name_Vectors.Vector) return Step_Result;
      --  Parse `NAME { "," NAME }` before the `:` of a local declaration.

      function Bind_Declared_Locals
        (Names    : Pending_Name_Vectors.Vector;
         The_Type : Types.Type_Expression;
         Size_Opt : Ast.Expression_Option) return Step_Result;
      --  Bind each parsed local and append it to the block local sequence.

      function Parse_Local_Name_List
        (Names : out Pending_Name_Vectors.Vector) return Step_Result
      is
         Name_Tok : Tokens.Token := Dummy_Identifier;
      begin
         loop
            Step :=
              Expect_Identifier
                (The_Cursor => The_Cursor, Source_Text => Source_Text);
            case Step.Ok is
               when False =>
                  return Step;

               when True  =>
                  Name_Tok :=
                    (Kind     => Tokens.Identifier,
                     Span     => The_Cursor.Last_Consumed_Span,
                     Filename => The_Cursor.Last_Consumed_Filename);
                  Pending_Name_Vectors.Append
                    (Names,
                     Pending_Name'
                       (Name      =>
                          Ada.Strings.Unbounded.To_Unbounded_String
                            (Tokens.Lexeme (Source_Text, Name_Tok)),
                        Name_Span => Name_Tok.Span,
                        Filename  => Name_Tok.Filename));
            end case;
            if At_End (The_Cursor) then
               return
                 Step_End_Of_Input
                   (The_Cursor,
                    "expected "","" or "":"" in variable declaration, found end of input");
            end if;
            if Is_Punctuation (Peek (The_Cursor), Tokens.Comma) then
               Advance (The_Cursor);
            else
               exit;
            end if;
         end loop;
         return (Ok => True);
      end Parse_Local_Name_List;

      function Bind_Declared_Locals
        (Names    : Pending_Name_Vectors.Vector;
         The_Type : Types.Type_Expression;
         Size_Opt : Ast.Expression_Option) return Step_Result
      is
         Size_Group : Natural := 0;
      begin
         case Size_Opt.Present is
            when True  =>
               Next_Size_Group := Next_Size_Group + 1;
               Size_Group := Next_Size_Group;

            when False =>
               null;
         end case;

         for Index in Names.First_Index .. Names.Last_Index loop
            declare
               Pending : constant Pending_Name := Names.Element (Index);
               Name    : constant String :=
                 Ada.Strings.Unbounded.To_String (Pending.Name);
            begin
               Step :=
                 Bind_Local_Name (Name, Pending.Name_Span, Pending.Filename);
               case Step.Ok is
                  when False =>
                     return Step;

                  when True  =>
                     Ast.Append
                       (Sequence  => Locals,
                        The_Local =>
                          (Parameter_Name => Pending.Name,
                           Name_Span      => Pending.Name_Span,
                           Filename       => Pending.Filename,
                           Parameter_Type => The_Type,
                           Size           => Size_Opt,
                           Size_Group     => Size_Group));
               end case;
            end;
         end loop;
         return (Ok => True);
      end Bind_Declared_Locals;

      function Parse_Variable_Declaration return Step_Result is
         Names    : Pending_Name_Vectors.Vector;
         The_Type : Types.Type_Expression;
         Size_Opt : Ast.Expression_Option := (Present => False);
      begin
         Step := Parse_Local_Name_List (Names);
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               null;
         end case;

         Step :=
           Expect_Punctuation
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Colon,
              Label       => ":");
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               null;
         end case;

         Step :=
           Parse_Type_Name
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              The_Type    => The_Type);
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               Size_Opt := (Present => False);
         end case;

         Step := Parse_Optional_Array_Size (The_Type, Size_Opt);
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               null;
         end case;

         Step :=
           Expect_Punctuation
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Semicolon,
              Label       => ";");
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               null;
         end case;

         return Bind_Declared_Locals (Names, The_Type, Size_Opt);
      end Parse_Variable_Declaration;

      function Parse_Block_Using return Step_Result is
         Module_Name : Ada.Strings.Unbounded.Unbounded_String;
         Name_Span   : Source.Source_Span := Origin_Span;
         Filename    : Source.Filename_Option := Source.Absent_Filename;
         Inner       : Step_Result;
      begin
         Inner :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Using_Keyword,
              Label       => "using");
         case Inner.Ok is
            when False =>
               return Inner;

            when True  =>
               null;
         end case;

         Inner :=
           Parse_Qualified_Identifier
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Module_Name => Module_Name,
              Name_Span   => Name_Span,
              Filename    => Filename);
         case Inner.Ok is
            when False =>
               return Inner;

            when True  =>
               null;
         end case;

         declare
            Name_Text : constant String :=
              Ada.Strings.Unbounded.To_String (Module_Name);
         begin
            if Name_Text = Unit_Name then
               return
                 Make_Failure
                   (Code     => Name_Clash,
                    Span     => Name_Span,
                    Filename => Filename,
                    Detail   =>
                      "module cannot use itself """ & Name_Text & '"');
            end if;

            if Using_Name_Exists (Usings, Name_Text) then
               return
                 Make_Failure
                   (Code     => Name_Clash,
                    Span     => Name_Span,
                    Filename => Filename,
                    Detail   => "duplicate using """ & Name_Text & '"');
            end if;

            if Scope_Is_Bound (The_Cursor.Scope, Name_Text) then
               return
                 Make_Failure
                   (Code     => Name_Clash,
                    Span     => Name_Span,
                    Filename => Filename,
                    Detail   =>
                      "using """
                      & Name_Text
                      & """ conflicts with an enclosing binding or using");
            end if;

            Inner :=
              Expect_Punctuation
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Semicolon,
                 Label       => ";");
            case Inner.Ok is
               when False =>
                  return Inner;

               when True  =>
                  null;
            end case;

            Scope_Bind (The_Cursor.Scope, Name_Text);
            Ast.Append
              (Sequence  => Usings,
               The_Using =>
                 (Module_Name => Module_Name,
                  Name_Span   => Name_Span,
                  Filename    => Filename));
            return (Ok => True);
         end;
      end Parse_Block_Using;

      --  { using }
      function Parse_Using_Part return Step_Result is
         Result : Step_Result := (Ok => True);
      begin
         while Result.Ok
           and then not At_End (The_Cursor)
           and then Is_Keyword (Peek (The_Cursor), Tokens.Using_Keyword)
         loop
            Result := Parse_Block_Using;
         end loop;

         return Result;
      end Parse_Using_Part;

      --  variable_declaration , { variable_declaration } after "declare".
      function Parse_Declare_Body return Step_Result is
         Result : Step_Result := (Ok => True);
      begin
         if At_End (The_Cursor) then
            return
              Step_End_Of_Input
                (The_Cursor,
                 "expected variable declaration after ""declare"", found end of input");
         end if;

         if Is_Keyword (Peek (The_Cursor), Tokens.Begin_Keyword) then
            declare
               Current : constant Tokens.Token := Peek (The_Cursor);
            begin
               return
                 Make_Failure
                   (Code     => Unexpected_Token,
                    Span     => Current.Span,
                    Filename => Current.Filename,
                    Detail   =>
                      "declare requires at least one variable declaration");
            end;
         end if;

         loop
            Result := Parse_Variable_Declaration;
            exit when
              not Result.Ok
              or else At_End (The_Cursor)
              or else Is_Keyword (Peek (The_Cursor), Tokens.Begin_Keyword);
         end loop;

         return Result;
      end Parse_Declare_Body;

      --  [ "declare" , variable_declaration , { variable_declaration } ]
      function Parse_Declare_Part return Step_Result is
      begin
         if not At_End (The_Cursor)
           and then Is_Keyword (Peek (The_Cursor), Tokens.Declare_Keyword)
         then
            Advance (The_Cursor);
            return Parse_Declare_Body;
         end if;

         return (Ok => True);
      end Parse_Declare_Part;

      --  { statement } up to (not including) "end".
      function Parse_Statement_Part return Step_Result is
         Result : Step_Result := (Ok => True);
      begin
         while Result.Ok
           and then not At_End (The_Cursor)
           and then not Is_Keyword (Peek (The_Cursor), Tokens.End_Keyword)
         loop
            declare
               The_Statement : Ast.Statement;
            begin
               Result :=
                 Parse_Statement
                   (The_Cursor    => The_Cursor,
                    Source_Text   => Source_Text,
                    The_Statement => The_Statement);

               if Result.Ok then
                  Ast.Append
                    (Sequence => Statements, The_Statement => The_Statement);
               end if;
            end;
         end loop;

         return Result;
      end Parse_Statement_Part;

   begin
      The_Body := Ast.Empty_Block;
      Scope_Push (The_Cursor.Scope);

      --  block = { using } , [ "declare" , variable_declaration , { variable_declaration } ] , "begin" , ...
      Step := Parse_Using_Part;

      if Step.Ok then
         Step := Parse_Declare_Part;
      end if;

      if Step.Ok then
         Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Begin_Keyword,
              Label       => "begin");
      end if;

      if Step.Ok then
         Step := Parse_Statement_Part;
      end if;

      if Step.Ok then
         Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.End_Keyword,
              Label       => "end");
      end if;

      Scope_Pop (The_Cursor.Scope);

      if Step.Ok then
         The_Body :=
           Ast.Create_Block
             (Usings => Usings, Locals => Locals, Statements => Statements);
      end if;

      return Step;
   end Parse_Block;

   --  One statement (call, assignment, result assignment, nested block, if, or loop) in the cursor scope.
   function Parse_Statement
     (The_Cursor    : in out Cursor;
      Source_Text   : String;
      The_Statement : out Ast.Statement) return Step_Result
   is
      Step : Step_Result;

      function Parse_If_Arm_Body
        (The_Body : out Ast.Statement) return Step_Result is
      begin
         return Parse_Statement (The_Cursor, Source_Text, The_Body);
      end Parse_If_Arm_Body;

      function Parse_Elsif_Arms
        (Elsifs : in out Ast.Elsif_Sequence) return Step_Result
      is
         Condition : Ast.Expression;
         Arm_Body  : Ast.Statement;
         Arm_Step  : Step_Result;
      begin
         while not At_End (The_Cursor)
           and then Is_Keyword (Peek (The_Cursor), Tokens.Elsif_Keyword)
         loop
            Arm_Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Elsif_Keyword,
                 Label       => "elsif");
            case Arm_Step.Ok is
               when False =>
                  return Arm_Step;

               when True  =>
                  null;
            end case;

            Arm_Step := Parse_Expression (The_Cursor, Source_Text, Condition);
            case Arm_Step.Ok is
               when False =>
                  return Arm_Step;

               when True  =>
                  null;
            end case;

            Arm_Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Then_Keyword,
                 Label       => "then");
            case Arm_Step.Ok is
               when False =>
                  return Arm_Step;

               when True  =>
                  null;
            end case;

            Arm_Step := Parse_If_Arm_Body (Arm_Body);
            case Arm_Step.Ok is
               when False =>
                  return Arm_Step;

               when True  =>
                  Ast.Append (Elsifs, Condition, Arm_Body);
            end case;
         end loop;

         return (Ok => True);
      end Parse_Elsif_Arms;

      function Parse_If_Statement
        (The_Statement : out Ast.Statement) return Step_Result
      is
         Condition : Ast.Expression;
         Then_Arm  : Ast.Statement;
         Elsifs    : Ast.Elsif_Sequence := Ast.Empty_Elsif_Sequence;
         Else_Arm  : Ast.Statement;
         If_Step   : Step_Result;
      begin
         The_Statement :=
           Ast.Make_Call_Statement
             ((Callee_Name => Ada.Strings.Unbounded.Null_Unbounded_String,
               Name_Span   => Origin_Span,
               Filename    => Source.Absent_Filename,
               Arguments   => Ast.Empty_Expression_Sequence));

         If_Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.If_Keyword,
              Label       => "if");
         case If_Step.Ok is
            when False =>
               return If_Step;

            when True  =>
               null;
         end case;

         If_Step := Parse_Expression (The_Cursor, Source_Text, Condition);
         case If_Step.Ok is
            when False =>
               return If_Step;

            when True  =>
               null;
         end case;

         If_Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Then_Keyword,
              Label       => "then");
         case If_Step.Ok is
            when False =>
               return If_Step;

            when True  =>
               null;
         end case;

         If_Step := Parse_If_Arm_Body (Then_Arm);
         case If_Step.Ok is
            when False =>
               return If_Step;

            when True  =>
               null;
         end case;

         If_Step := Parse_Elsif_Arms (Elsifs);
         case If_Step.Ok is
            when False =>
               return If_Step;

            when True  =>
               null;
         end case;

         if not At_End (The_Cursor)
           and then Is_Keyword (Peek (The_Cursor), Tokens.Else_Keyword)
         then
            If_Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Else_Keyword,
                 Label       => "else");
            case If_Step.Ok is
               when False =>
                  return If_Step;

               when True  =>
                  null;
            end case;

            If_Step := Parse_If_Arm_Body (Else_Arm);
            case If_Step.Ok is
               when False =>
                  return If_Step;

               when True  =>
                  The_Statement :=
                    Ast.Make_If_Statement
                      (Condition, Then_Arm, Elsifs, Else_Arm);
                  return (Ok => True);
            end case;
         end if;

         The_Statement := Ast.Make_If_Statement (Condition, Then_Arm, Elsifs);
         return (Ok => True);
      end Parse_If_Statement;

      function Starts_Assignment return Boolean;
      --  True when the next statement is `id := ...`, `id , ... := ...`,
      --  or `id [ ... ]`.

      function Starts_Result_Assignment return Boolean;
      --  True when the next statement is a bare `:= ...`.

      function Starts_Assignment return Boolean is
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if Current.Kind /= Tokens.Identifier
           or else not Has_Token_At (The_Cursor, 1)
         then
            return False;
         end if;
         declare
            Next : constant Tokens.Token := Peek_At (The_Cursor, 1);
         begin
            return
              Is_Punctuation (Next, Tokens.Colon_Equals)
              or else Is_Punctuation (Next, Tokens.Comma)
              or else Is_Punctuation (Next, Tokens.Left_Bracket);
         end;
      end Starts_Assignment;

      function Starts_Result_Assignment return Boolean is
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         return Is_Punctuation (Current, Tokens.Colon_Equals);
      end Starts_Result_Assignment;

      function Parse_Any_Statement
        (The_Statement : out Ast.Statement) return Step_Result
      is
         Nested : Ast.Block;
      begin
         The_Statement :=
           Ast.Make_Call_Statement
             ((Callee_Name => Ada.Strings.Unbounded.Null_Unbounded_String,
               Name_Span   => Origin_Span,
               Filename    => Source.Absent_Filename,
               Arguments   => Ast.Empty_Expression_Sequence));

         --  The enclosing Parse_Statement already rejected At_End.
         if Is_Keyword (Peek (The_Cursor), Tokens.If_Keyword) then
            return Parse_If_Statement (The_Statement);
         end if;

         if Starts_Loop_Lead_In (The_Cursor) then
            return
              Parse_Loop_Statement (The_Cursor, Source_Text, The_Statement);
         end if;

         if Starts_Block_Lead_In (The_Cursor) then
            Step :=
              Parse_Block
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 The_Body    => Nested);
            case Step.Ok is
               when False =>
                  return Step;

               when True  =>
                  null;
            end case;
            Step :=
              Expect_Punctuation
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Semicolon,
                 Label       => ";");
            case Step.Ok is
               when False =>
                  return Step;

               when True  =>
                  The_Statement := Ast.Make_Nested_Block_Statement (Nested);
                  return (Ok => True);
            end case;
         end if;

         if Starts_Result_Assignment then
            return
              Parse_Result_Assignment_Statement
                (The_Cursor    => The_Cursor,
                 Source_Text   => Source_Text,
                 The_Statement => The_Statement);
         end if;

         if Starts_Assignment then
            return
              Parse_Assignment_Statement
                (The_Cursor    => The_Cursor,
                 Source_Text   => Source_Text,
                 The_Statement => The_Statement);
         end if;

         return
           Parse_Call_Statement
             (The_Cursor    => The_Cursor,
              Source_Text   => Source_Text,
              The_Statement => The_Statement);
      end Parse_Any_Statement;

   begin
      if At_End (The_Cursor) then
         The_Statement := Ast.Empty_Body_Statement;
         return
           Step_End_Of_Input
             (The_Cursor, "expected statement, found end of input");
      end if;

      return Parse_Any_Statement (The_Statement);
   end Parse_Statement;

   --  One loop (while / for / do-while / repeat-until / forever); shared by statement and expression forms.
   function Parse_Loop_Statement
     (The_Cursor    : in out Cursor;
      Source_Text   : String;
      The_Statement : out Ast.Statement) return Step_Result
   is
      function Parse_Loop_Arm_Body
        (The_Body : out Ast.Statement) return Step_Result;
      --  Loop bodies are a single statement (same as if arms).

      function Parse_Loop_Arm_Body
        (The_Body : out Ast.Statement) return Step_Result is
      begin
         return Parse_Statement (The_Cursor, Source_Text, The_Body);
      end Parse_Loop_Arm_Body;

      function Parse_While_Statement
        (The_Statement : out Ast.Statement) return Step_Result
      is
         Condition : Ast.Expression;
         Arm       : Ast.Statement;
         Loop_Step : Step_Result;
      begin
         The_Statement :=
           Ast.Make_Call_Statement
             ((Callee_Name => Ada.Strings.Unbounded.Null_Unbounded_String,
               Name_Span   => Origin_Span,
               Filename    => Source.Absent_Filename,
               Arguments   => Ast.Empty_Expression_Sequence));

         Loop_Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.While_Keyword,
              Label       => "while");
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step := Parse_Expression (The_Cursor, Source_Text, Condition);
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Do_Keyword,
              Label       => "do");
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step := Parse_Loop_Arm_Body (Arm);
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         The_Statement := Ast.Make_While_Statement (Condition, Arm);
         return (Ok => True);
      end Parse_While_Statement;

      function Parse_Do_While_Statement
        (The_Statement : out Ast.Statement) return Step_Result
      is
         Condition : Ast.Expression;
         Arm       : Ast.Statement;
         Loop_Step : Step_Result;
      begin
         The_Statement :=
           Ast.Make_Call_Statement
             ((Callee_Name => Ada.Strings.Unbounded.Null_Unbounded_String,
               Name_Span   => Origin_Span,
               Filename    => Source.Absent_Filename,
               Arguments   => Ast.Empty_Expression_Sequence));

         Loop_Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Do_Keyword,
              Label       => "do");
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step := Parse_Loop_Arm_Body (Arm);
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.While_Keyword,
              Label       => "while");
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step := Parse_Expression (The_Cursor, Source_Text, Condition);
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step :=
           Expect_Punctuation
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Semicolon,
              Label       => ";");
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         The_Statement := Ast.Make_Do_While_Statement (Arm, Condition);
         return (Ok => True);
      end Parse_Do_While_Statement;

      function Parse_Forever_Statement
        (The_Statement : out Ast.Statement) return Step_Result
      is
         Arm       : Ast.Statement;
         Loop_Step : Step_Result;
      begin
         The_Statement :=
           Ast.Make_Call_Statement
             ((Callee_Name => Ada.Strings.Unbounded.Null_Unbounded_String,
               Name_Span   => Origin_Span,
               Filename    => Source.Absent_Filename,
               Arguments   => Ast.Empty_Expression_Sequence));

         Loop_Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Forever_Keyword,
              Label       => "forever");
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step := Parse_Loop_Arm_Body (Arm);
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         The_Statement := Ast.Make_Forever_Statement (Arm);
         return (Ok => True);
      end Parse_Forever_Statement;

      function Parse_For_Statement
        (The_Statement : out Ast.Statement) return Step_Result
      is
         Index     : Ast.Assignment_Target;
         From_Expr : Ast.Expression;
         To_Expr   : Ast.Expression;
         Step_Expr : Ast.Expression_Option := (Present => False);
         Arm       : Ast.Statement;
         Loop_Step : Step_Result;

         function Parse_For_Bounds return Step_Result;
         --  `between` FROM `and` TO into From_Expr / To_Expr.

         function Parse_For_Index return Step_Result;
         --  `for` INDEX into Index.

         function Parse_For_Step_Opt return Step_Result;
         --  Optional `with step` additive into Step_Expr.

         function Parse_For_Bounds return Step_Result is
            Bound_Step : Step_Result;
         begin
            Bound_Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Between_Keyword,
                 Label       => "between");
            case Bound_Step.Ok is
               when False =>
                  return Bound_Step;

               when True  =>
                  null;
            end case;
            Bound_Step :=
              Parse_Additive_Expression (The_Cursor, Source_Text, From_Expr);
            case Bound_Step.Ok is
               when False =>
                  return Bound_Step;

               when True  =>
                  null;
            end case;
            Bound_Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.And_Keyword,
                 Label       => "and");
            case Bound_Step.Ok is
               when False =>
                  return Bound_Step;

               when True  =>
                  null;
            end case;
            return
              Parse_Additive_Expression (The_Cursor, Source_Text, To_Expr);
         end Parse_For_Bounds;

         function Parse_For_Index return Step_Result is
            Index_Token : Tokens.Token := Dummy_Identifier;
            Index_Step  : Step_Result;
         begin
            Index_Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.For_Keyword,
                 Label       => "for");
            case Index_Step.Ok is
               when False =>
                  return Index_Step;

               when True  =>
                  null;
            end case;
            Index_Step :=
              Expect_Identifier
                (The_Cursor => The_Cursor, Source_Text => Source_Text);
            case Index_Step.Ok is
               when False =>
                  return Index_Step;

               when True  =>
                  null;
            end case;
            Index_Token :=
              (Kind     => Tokens.Identifier,
               Span     => The_Cursor.Last_Consumed_Span,
               Filename => The_Cursor.Last_Consumed_Filename);
            Index :=
              (Name      =>
                 Ada.Strings.Unbounded.To_Unbounded_String
                   (Tokens.Lexeme (Source_Text, Index_Token)),
               Name_Span => Index_Token.Span,
               Filename  => Index_Token.Filename,
               Index     => (Present => False));
            return (Ok => True);
         end Parse_For_Index;

         function Parse_For_Step_Opt return Step_Result is
            Step_Value : Ast.Expression;
            Step_Step  : Step_Result;
         begin
            if At_End (The_Cursor)
              or else not Is_Keyword (Peek (The_Cursor), Tokens.With_Keyword)
            then
               return (Ok => True);
            end if;
            Step_Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.With_Keyword,
                 Label       => "with");
            case Step_Step.Ok is
               when False =>
                  return Step_Step;

               when True  =>
                  null;
            end case;
            Step_Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Step_Keyword,
                 Label       => "step");
            case Step_Step.Ok is
               when False =>
                  return Step_Step;

               when True  =>
                  null;
            end case;
            Step_Step :=
              Parse_Additive_Expression (The_Cursor, Source_Text, Step_Value);
            case Step_Step.Ok is
               when False =>
                  return Step_Step;

               when True  =>
                  Step_Expr := (Present => True, Value => Step_Value);
                  return (Ok => True);
            end case;
         end Parse_For_Step_Opt;
      begin
         The_Statement :=
           Ast.Make_Call_Statement
             ((Callee_Name => Ada.Strings.Unbounded.Null_Unbounded_String,
               Name_Span   => Origin_Span,
               Filename    => Source.Absent_Filename,
               Arguments   => Ast.Empty_Expression_Sequence));

         Loop_Step := Parse_For_Index;
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;
         Loop_Step := Parse_For_Bounds;
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;
         Loop_Step := Parse_For_Step_Opt;
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;
         Loop_Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Do_Keyword,
              Label       => "do");
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;
         Loop_Step := Parse_Loop_Arm_Body (Arm);
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               The_Statement :=
                 Ast.Make_For_Statement
                   (Index, From_Expr, To_Expr, Step_Expr, Arm);
               return (Ok => True);
         end case;
      end Parse_For_Statement;

      function Parse_Repeat_Until_Statement
        (The_Statement : out Ast.Statement) return Step_Result
      is
         Condition : Ast.Expression;
         Arm       : Ast.Statement;
         Loop_Step : Step_Result;
      begin
         The_Statement :=
           Ast.Make_Call_Statement
             ((Callee_Name => Ada.Strings.Unbounded.Null_Unbounded_String,
               Name_Span   => Origin_Span,
               Filename    => Source.Absent_Filename,
               Arguments   => Ast.Empty_Expression_Sequence));

         Loop_Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Repeat_Keyword,
              Label       => "repeat");
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step := Parse_Loop_Arm_Body (Arm);
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Until_Keyword,
              Label       => "until");
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step := Parse_Expression (The_Cursor, Source_Text, Condition);
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         Loop_Step :=
           Expect_Punctuation
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Semicolon,
              Label       => ";");
         case Loop_Step.Ok is
            when False =>
               return Loop_Step;

            when True  =>
               null;
         end case;

         The_Statement := Ast.Make_Repeat_Until_Statement (Arm, Condition);
         return (Ok => True);
      end Parse_Repeat_Until_Statement;

   begin
      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if Is_Keyword (Current, Tokens.While_Keyword) then
            return Parse_While_Statement (The_Statement);
         end if;
         if Is_Keyword (Current, Tokens.For_Keyword) then
            return Parse_For_Statement (The_Statement);
         end if;
         if Is_Keyword (Current, Tokens.Do_Keyword) then
            return Parse_Do_While_Statement (The_Statement);
         end if;
         if Is_Keyword (Current, Tokens.Repeat_Keyword) then
            return Parse_Repeat_Until_Statement (The_Statement);
         end if;
         return Parse_Forever_Statement (The_Statement);
      end;
   end Parse_Loop_Statement;

   pragma Style_Checks (On);

   function Parse_Call_Invocation
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Call    : out Ast.Call_Statement) return Step_Result
   is
      Callee_Name : Ada.Strings.Unbounded.Unbounded_String;
      Name_Span   : Source.Source_Span := Origin_Span;
      Filename    : Source.Filename_Option := Source.Absent_Filename;
      Arguments   : Ast.Expression_Sequence;
      Step        : Step_Result;
   begin
      The_Call :=
        (Callee_Name => Ada.Strings.Unbounded.Null_Unbounded_String,
         Name_Span   => Origin_Span,
         Filename    => Source.Absent_Filename,
         Arguments   => Ast.Empty_Expression_Sequence);

      --  call_expression / call_statement head =
      --  callee_name , "(" , [ argument_list ] , ")"
      --  callee_name requires at least one '.' (MODULE.SUBROUTINE).
      Step :=
        Parse_Qualified_Identifier
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Module_Name => Callee_Name,
           Name_Span   => Name_Span,
           Filename    => Filename);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      if Ada.Strings.Fixed.Index
           (Ada.Strings.Unbounded.To_String (Callee_Name), ".")
        = 0
      then
         return
           Make_Failure
             (Code     => Unexpected_Token,
              Span     => Name_Span,
              Filename => Filename,
              Detail   =>
                "call target must be MODULE.SUBROUTINE (dotted name), found """
                & Ada.Strings.Unbounded.To_String (Callee_Name)
                & """");
      end if;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Left_Parenthesis,
           Label       => "(");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Parse_Argument_List
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Arguments   => Arguments);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Right_Parenthesis,
           Label       => ")");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            The_Call :=
              (Callee_Name => Callee_Name,
               Name_Span   => Name_Span,
               Filename    => Filename,
               Arguments   => Arguments);
            return (Ok => True);
      end case;
   end Parse_Call_Invocation;

   function Parse_Call_Statement
     (The_Cursor    : in out Cursor;
      Source_Text   : String;
      The_Statement : out Ast.Statement) return Step_Result
   is
      The_Call : Ast.Call_Statement;
      Step     : Step_Result;
   begin
      The_Statement :=
        Ast.Make_Call_Statement
          ((Callee_Name => Ada.Strings.Unbounded.Null_Unbounded_String,
            Name_Span   => Origin_Span,
            Filename    => Source.Absent_Filename,
            Arguments   => Ast.Empty_Expression_Sequence));

      --  call_statement = call_expression , ";"
      Step := Parse_Call_Invocation (The_Cursor, Source_Text, The_Call);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Semicolon,
           Label       => ";");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            The_Statement := Ast.Make_Call_Statement (The_Call);
            return (Ok => True);
      end case;
   end Parse_Call_Statement;

   function Parse_Compilation_Unit
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Unit    : out Unit_Parse) return Step_Result
   is
      Usings  : Ast.Using_Sequence;
      Version : Ada.Strings.Unbounded.Unbounded_String;
      Step    : Step_Result;
   begin
      The_Unit :=
        (Module_Name  => Ada.Strings.Unbounded.Null_Unbounded_String,
         Name_Span    => Origin_Span,
         Filename     => Source.Absent_Filename,
         Kind         => Ast.Program_Unit,
         Stop_Span    => Origin_Span,
         Usings       => Ast.Empty_Using_Sequence,
         Subroutines  => Ast.Empty_Subroutine_Sequence,
         Program_Body => Ast.Empty_Block,
         Version      => Ada.Strings.Unbounded.Null_Unbounded_String);

      Step :=
        Parse_Using_List
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Usings      => Usings);

      if Step.Ok then
         Step := Parse_Optional_Version (The_Cursor, Source_Text, Version);
      end if;

      if Step.Ok then
         Step :=
           Parse_Unit_Content
             (The_Cursor, Source_Text, Usings, Version, The_Unit);
      end if;

      if Step.Ok then
         Step := Reject_Self_Usings (The_Unit);
      end if;

      return Step;
   end Parse_Compilation_Unit;

   --  Optional "export" prefix; sets Export_Flag when present.
   procedure Parse_Export_Prefix
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Flags       : in out Ast.Subroutine_Flags)
   is
      pragma Unreferenced (Source_Text);
   begin
      if not At_End (The_Cursor)
        and then Is_Keyword (Peek (The_Cursor), Tokens.Export_Keyword)
      then
         --  Peek already matched Export_Keyword; consume it.
         Advance (The_Cursor);
         Flags := Flags or Ast.Export_Flag;
      end if;
   end Parse_Export_Prefix;

   --  One "#if" / "#elsif" / "#else" arm: optional condition, then its declarations.
   function Parse_Flavor_Arm
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Is_Else           : Boolean;
      Matched           : in out Boolean) return Step_Result
   is
      Condition_Flavor : Flavor.Flavor := The_Cursor.Active_Flavor;
      Arm_Keep         : Boolean;
      Step             : Step_Result := (Ok => True);
   begin
      if not Is_Else then
         Step :=
           Parse_Flavor_Condition
             (The_Cursor       => The_Cursor,
              Source_Text      => Source_Text,
              Condition_Flavor => Condition_Flavor);
      end if;

      if Step.Ok then
         Arm_Keep :=
           Keep_Declarations
           and then not Matched
           and then Condition_Flavor = The_Cursor.Active_Flavor;
         Matched := Matched or else Arm_Keep;

         Step :=
           Parse_Module_Declaration_List
             (The_Cursor        => The_Cursor,
              Source_Text       => Source_Text,
              The_Unit          => The_Unit,
              Keep_Declarations => Arm_Keep,
              Stop_At_Arm_End   => True);
      end if;

      return Step;
   end Parse_Flavor_Arm;

   function Parse_Flavor_Condition
     (The_Cursor       : in out Cursor;
      Source_Text      : String;
      Condition_Flavor : out Flavor.Flavor) return Step_Result
   is
      Flavor_Token : Tokens.Token :=
        (Kind     => Tokens.System_Variable,
         Span     => Origin_Span,
         Filename => Source.Absent_Filename);
      String_Token : Tokens.Token :=
        (Kind     => Tokens.String_Literal,
         Span     => Origin_Span,
         Filename => Source.Absent_Filename);
      Step         : Step_Result;
      Content      : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Condition_Flavor := Flavor.Wasi;

      --  flavor_condition = "$flavor" , "=" , string_literal
      Step :=
        Expect_System_Variable
          (The_Cursor => The_Cursor, Source_Text => Source_Text);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            Flavor_Token :=
              (Kind     => Tokens.System_Variable,
               Span     => The_Cursor.Last_Consumed_Span,
               Filename => The_Cursor.Last_Consumed_Filename);
      end case;

      if Tokens.Lexeme (Source_Text, Flavor_Token) /= "$flavor" then
         return
           Make_Failure
             (Code     => Unexpected_Token,
              Span     => Flavor_Token.Span,
              Filename => Flavor_Token.Filename,
              Detail   =>
                "expected system variable ""$flavor"", found "
                & Describe_Token (Source_Text, Flavor_Token));
      end if;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Equals,
           Label       => "=");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor, "expected string literal, found end of input");
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if Current.Kind /= Tokens.String_Literal then
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   "expected string literal, found "
                   & Describe_Token (Source_Text, Current));
         end if;

         String_Token := Current;
         Advance (The_Cursor);
      end;

      Content :=
        Ada.Strings.Unbounded.To_Unbounded_String
          (String_Literal_Content (Source_Text, String_Token));
      if not Flavor.Try_Parse_Name
               (Ada.Strings.Unbounded.To_String (Content), Condition_Flavor)
      then
         return
           Make_Failure
             (Code     => Invalid_Flavor_Condition,
              Span     => String_Token.Span,
              Filename => String_Token.Filename,
              Detail   =>
                "invalid flavor """
                & Ada.Strings.Unbounded.To_String (Content)
                & """; expected ""wasi"", ""native"", or ""web""");
      end if;

      return (Ok => True);
   end Parse_Flavor_Condition;

   function Parse_Flavor_Conditional
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean) return Step_Result
   is
      Step    : Step_Result;
      Matched : Boolean := False;
   begin
      --  flavor_conditional = "#if" , flavor_condition , { module_declaration } ,
      --    { "#elsif" , flavor_condition , { module_declaration } } ,
      --    [ "#else" , { module_declaration } ] , "#end"
      --  Caller only enters on Peek If_Directive; consume and parse the first arm.
      Advance (The_Cursor);
      Step :=
        Parse_Flavor_Arm
          (The_Cursor,
           Source_Text,
           The_Unit,
           Keep_Declarations,
           Is_Else => False,
           Matched => Matched);

      while Step.Ok
        and then not At_End (The_Cursor)
        and then Is_Directive (Peek (The_Cursor), Tokens.Elsif_Directive)
      loop
         Advance (The_Cursor);
         Step :=
           Parse_Flavor_Arm
             (The_Cursor,
              Source_Text,
              The_Unit,
              Keep_Declarations,
              Is_Else => False,
              Matched => Matched);
      end loop;

      if Step.Ok
        and then not At_End (The_Cursor)
        and then Is_Directive (Peek (The_Cursor), Tokens.Else_Directive)
      then
         Advance (The_Cursor);
         Step :=
           Parse_Flavor_Arm
             (The_Cursor,
              Source_Text,
              The_Unit,
              Keep_Declarations,
              Is_Else => True,
              Matched => Matched);
      end if;

      if Step.Ok then
         Step :=
           Expect_Directive
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.End_Directive,
              Label       => "#end");
      end if;

      return Step;
   end Parse_Flavor_Conditional;

   function Parse_Float_Type
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Type    : out Types.Type_Expression) return Step_Result
   is
      Step     : Step_Result;
      The_Size : Types.Float_Size := Types.Bits_32;
   begin
      The_Type := Types.Float_Type (Types.Bits_32);

      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Float_Keyword,
           Label       => "float");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      if At_End (The_Cursor)
        or else not Is_Punctuation (Peek (The_Cursor), Tokens.Less_Than)
      then
         The_Type := Types.Float_Type (Types.Bits_32);
         return (Ok => True);
      end if;

      --  Peek already matched '<'; consume it.
      Advance (The_Cursor);

      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor, "expected float size 32 or 64, found end of input");
      end if;

      declare
         Size_Token : constant Tokens.Token := Peek (The_Cursor);
      begin
         if Size_Token.Kind /= Tokens.Integer_Literal then
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Size_Token.Span,
                 Filename => Size_Token.Filename,
                 Detail   =>
                   "expected float size 32 or 64, found "
                   & Describe_Token (Source_Text, Size_Token));
         end if;

         declare
            Lexeme : constant String :=
              Tokens.Lexeme (Source_Text, Size_Token);
         begin
            if Lexeme = "32" then
               The_Size := Types.Bits_32;
            elsif Lexeme = "64" then
               The_Size := Types.Bits_64;
            else
               return
                 Make_Failure
                   (Code     => Unexpected_Token,
                    Span     => Size_Token.Span,
                    Filename => Size_Token.Filename,
                    Detail   =>
                      "invalid float size """
                      & Lexeme
                      & """; expected 32 or 64");
            end if;
         end;

         Advance (The_Cursor);
      end;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Greater_Than,
           Label       => ">");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            The_Type := Types.Float_Type (The_Size);
            return (Ok => True);
      end case;
   end Parse_Float_Type;

   --  "is" expression { "," expression } ";" for an ordinary function.
   function Parse_Function_Body
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : Procedure_Header) return Step_Result
   is
      Bodies : Ast.Expression_Sequence := Ast.Empty_Expression_Sequence;
      Step   : Step_Result;
   begin
      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Is_Keyword,
           Label       => "is");

      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            Enter_Subroutine_Body (The_Cursor, The_Unit, Header);
            Step := Parse_Expression_List (The_Cursor, Source_Text, Bodies);
            Scope_Pop (The_Cursor.Scope);
      end case;

      --  Parse_Expression_List already consumes the terminating ";".
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            if Keep_Declarations then
               Append_Procedure
                 (The_Cursor,
                  The_Unit,
                  Header,
                  Ast.Empty_Body_Statement,
                  Bodies);
            end if;
            return (Ok => True);
      end case;
   end Parse_Function_Body;

   --  Optional "<" size ">" after "integer"; defaults to 32 bits.
   function Parse_Integer_Size_Clause
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Size    : out Types.Integer_Size) return Step_Result
   is
      Step : Step_Result := (Ok => True);
   begin
      The_Size := Types.Bits_32;

      if not At_End (The_Cursor)
        and then Is_Punctuation (Peek (The_Cursor), Tokens.Less_Than)
      then
         --  Peek already matched '<'; consume and parse the size value.
         Advance (The_Cursor);
         Step := Parse_Integer_Size_Value (The_Cursor, Source_Text, The_Size);

         if Step.Ok then
            Step :=
              Expect_Punctuation
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Greater_Than,
                 Label       => ">");
         end if;
      end if;

      return Step;
   end Parse_Integer_Size_Clause;

   --  Integer size literal (8, 16, 32 or 64) between the angle brackets.
   function Parse_Integer_Size_Value
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Size    : out Types.Integer_Size) return Step_Result
   is
      Step : Step_Result := (Ok => True);
   begin
      The_Size := Types.Bits_32;

      if At_End (The_Cursor) then
         Step :=
           Step_End_Of_Input
             (The_Cursor,
              "expected integer size 8, 16, 32, or 64, found end of input");
      else
         declare
            Current : constant Tokens.Token := Peek (The_Cursor);
         begin
            if Current.Kind /= Tokens.Integer_Literal then
               Step :=
                 Make_Failure
                   (Code     => Unexpected_Token,
                    Span     => Current.Span,
                    Filename => Current.Filename,
                    Detail   =>
                      "expected integer size 8, 16, 32, or 64, found "
                      & Describe_Token (Source_Text, Current));
            elsif Try_Integer_Size
                    (Tokens.Lexeme (Source_Text, Current), The_Size)
            then
               Advance (The_Cursor);
            else
               Step :=
                 Make_Failure
                   (Code     => Unexpected_Token,
                    Span     => Current.Span,
                    Filename => Current.Filename,
                    Detail   =>
                      "invalid integer size """
                      & Tokens.Lexeme (Source_Text, Current)
                      & """; expected 8, 16, 32, or 64");
            end if;
         end;
      end if;

      return Step;
   end Parse_Integer_Size_Value;

   function Parse_Integer_Type
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Type    : out Types.Type_Expression) return Step_Result
   is
      Step           : Step_Result;
      The_Signedness : Types.Signedness;
      The_Size       : Types.Integer_Size := Types.Bits_32;
   begin
      The_Type := Types.Integer_Type (Types.Signed, Types.Bits_32);
      Parse_Signedness_Prefix (The_Cursor, The_Signedness);

      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Integer_Keyword,
           Label       => "integer");

      if Step.Ok then
         Step := Parse_Integer_Size_Clause (The_Cursor, Source_Text, The_Size);
      end if;

      if Step.Ok then
         The_Type := Types.Integer_Type (The_Signedness, The_Size);
      end if;

      return Step;
   end Parse_Integer_Type;

   --  Optional "@intrinsic" marker; sets Intrinsic_Flag when present.
   procedure Parse_Intrinsic_Marker
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Flags       : in out Ast.Subroutine_Flags) is
   begin
      if not At_End (The_Cursor)
        and then Is_Identifier_Lexeme
                   (Source_Text, Peek (The_Cursor), "@intrinsic")
      then
         Advance (The_Cursor);
         Flags := Flags or Ast.Intrinsic_Flag;
      end if;
   end Parse_Intrinsic_Marker;

   function Parse_Module_Declaration
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean) return Step_Result is
   begin
      --  Parse_Module_Declaration_List only calls this when not At_End.
      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin

         if Is_Directive (Current, Tokens.If_Directive) then
            return
              Parse_Flavor_Conditional
                (The_Cursor        => The_Cursor,
                 Source_Text       => Source_Text,
                 The_Unit          => The_Unit,
                 Keep_Declarations => Keep_Declarations);
         end if;

         if Is_Keyword (Current, Tokens.Export_Keyword)
           or else Starts_Subroutine (Source_Text, Current)
         then
            return
              Parse_Procedure_Declaration
                (The_Cursor        => The_Cursor,
                 Source_Text       => Source_Text,
                 The_Unit          => The_Unit,
                 Keep_Declarations => Keep_Declarations);
         end if;

         return
           Make_Failure
             (Code     => Unexpected_Token,
              Span     => Current.Span,
              Filename => Current.Filename,
              Detail   =>
                "expected ""export"", ""@intrinsic"", ""@native"", ""immutable"", "
                & "procedure, function, or ""#if"", found "
                & Describe_Token (Source_Text, Current));
      end;
   end Parse_Module_Declaration;

   function Parse_Module_Declaration_List
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Stop_At_Arm_End   : Boolean) return Step_Result
   is
      Step : Step_Result;
   begin
      loop
         if At_End (The_Cursor) then
            return (Ok => True);
         end if;

         declare
            Current : constant Tokens.Token := Peek (The_Cursor);
         begin
            if Stop_At_Arm_End
              and then (Is_Directive (Current, Tokens.Elsif_Directive)
                        or else Is_Directive (Current, Tokens.Else_Directive)
                        or else Is_Directive (Current, Tokens.End_Directive))
            then
               return (Ok => True);
            end if;

            if not Stop_At_Arm_End
              and then Is_Keyword (Current, Tokens.End_Keyword)
            then
               return (Ok => True);
            end if;
         end;

         Step :=
           Parse_Module_Declaration
             (The_Cursor        => The_Cursor,
              Source_Text       => Source_Text,
              The_Unit          => The_Unit,
              Keep_Declarations => Keep_Declarations);
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               null;
         end case;
      end loop;
   end Parse_Module_Declaration_List;

   function Parse_Module_Unit
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Unit_Usings : Ast.Using_Sequence;
      The_Unit    : out Unit_Parse) return Step_Result
   is
      Step : Step_Result;
   begin
      The_Unit :=
        (Module_Name  => Ada.Strings.Unbounded.Null_Unbounded_String,
         Name_Span    => Origin_Span,
         Filename     => Source.Absent_Filename,
         Kind         => Ast.Module_Unit,
         Stop_Span    => Origin_Span,
         Usings       => Unit_Usings,
         Subroutines  => Ast.Empty_Subroutine_Sequence,
         Program_Body => Ast.Empty_Block,
         Version      => Ada.Strings.Unbounded.Null_Unbounded_String);

      --  module_unit = "module" , qualified_identifier , "is" , { module_declaration } , "end" , "."
      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Module_Keyword,
           Label       => "module");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Parse_Qualified_Identifier
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Module_Name => The_Unit.Module_Name,
           Name_Span   => The_Unit.Name_Span,
           Filename    => The_Unit.Filename);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Is_Keyword,
           Label       => "is");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Parse_Module_Declaration_List
          (The_Cursor        => The_Cursor,
           Source_Text       => Source_Text,
           The_Unit          => The_Unit,
           Keep_Declarations => True,
           Stop_At_Arm_End   => False);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.End_Keyword,
           Label       => "end");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Full_Stop,
           Label       => ".");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            The_Unit.Kind := Ast.Module_Unit;
            The_Unit.Stop_Span := The_Cursor.Last_Consumed_Span;
            return (Ok => True);
      end case;
   end Parse_Module_Unit;

   --  "(" string "," string ")" following an already consumed "@native".
   function Parse_Native_Binding
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Binding     : out Ast.Native_Binding) return Step_Result
   is
      Step : Step_Result;
   begin
      Binding :=
        (Library       => Ada.Strings.Unbounded.Null_Unbounded_String,
         Function_Name => Ada.Strings.Unbounded.Null_Unbounded_String);

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Left_Parenthesis,
           Label       => "(");

      if Step.Ok then
         Step :=
           Parse_String_Argument
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Value       => Binding.Library);
      end if;

      if Step.Ok then
         Step :=
           Expect_Punctuation
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Comma,
              Label       => ",");
      end if;

      if Step.Ok then
         Step :=
           Parse_String_Argument
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Value       => Binding.Function_Name);
      end if;

      if Step.Ok then
         Step :=
           Expect_Punctuation
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Right_Parenthesis,
              Label       => ")");
      end if;

      return Step;
   end Parse_Native_Binding;

   --  Optional "@version" attribute; Version stays empty when absent.
   function Parse_Optional_Index
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Current        : Tokens.Token;
      The_Expression : in out Ast.Expression) return Step_Result
   is
      Index_Expr : Ast.Expression;
      Step       : Step_Result;
   begin
      if At_End (The_Cursor)
        or else not Is_Punctuation (Peek (The_Cursor), Tokens.Left_Bracket)
      then
         return (Ok => True);
      end if;

      Step := Parse_Bracketed_Expression (The_Cursor, Source_Text, Index_Expr);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      if not At_End (The_Cursor)
        and then Is_Punctuation (Peek (The_Cursor), Tokens.Left_Bracket)
      then
         declare
            Nested : constant Tokens.Token := Peek (The_Cursor);
         begin
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Nested.Span,
                 Filename => Nested.Filename,
                 Detail   =>
                   "nested array indexing is not supported, found "
                   & Describe_Token (Source_Text, Nested));
         end;
      end if;

      The_Expression :=
        Ast.Make_Index_Expression
          (Name     => Tokens.Lexeme (Source_Text, Current),
           Index    => Index_Expr,
           Span     =>
             (First => Current.Span.First,
              Last  => The_Cursor.Last_Consumed_Span.Last),
           Filename => Current.Filename);
      return (Ok => True);
   end Parse_Optional_Index;

   function Parse_Optional_Version
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Version     : out Ada.Strings.Unbounded.Unbounded_String)
      return Step_Result
   is
      Step : Step_Result := (Ok => True);
   begin
      Version := Ada.Strings.Unbounded.Null_Unbounded_String;

      if not At_End (The_Cursor)
        and then Is_Identifier_Lexeme
                   (Source_Text, Peek (The_Cursor), "@version")
      then
         Step :=
           Parse_Version_Attribute
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Version     => Version);
      end if;

      return Step;
   end Parse_Optional_Version;

   --  Parameter list contents between the parentheses (may be empty).
   function Parse_Parameter_Clause
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : in out Procedure_Header) return Step_Result
   is
      Step : Step_Result := (Ok => True);
   begin
      if At_End (The_Cursor) then
         Step :=
           Step_End_Of_Input
             (The_Cursor,
              "expected parameter list or punctuation "")"", found end of input");
      elsif not Is_Punctuation (Peek (The_Cursor), Tokens.Right_Parenthesis)
      then
         if Keep_Declarations then
            Step :=
              Parse_Parameter_List
                (The_Cursor     => The_Cursor,
                 Source_Text    => Source_Text,
                 Module_Name    =>
                   Ada.Strings.Unbounded.To_String (The_Unit.Module_Name),
                 Procedure_Name =>
                   Ada.Strings.Unbounded.To_String (Header.Name),
                 Subroutines    => The_Unit.Subroutines,
                 Parameters     => Header.Parameters);
         else
            Step :=
              Parse_Parameter_List
                (The_Cursor     => The_Cursor,
                 Source_Text    => Source_Text,
                 Module_Name    => "",
                 Procedure_Name =>
                   Ada.Strings.Unbounded.To_String (Header.Name),
                 Subroutines    => Ast.Empty_Subroutine_Sequence,
                 Parameters     => Header.Parameters);
         end if;
      end if;

      return Step;
   end Parse_Parameter_Clause;

   function Parse_Parameter_Group
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Module_Name    : String;
      Procedure_Name : String;
      Subroutines    : Ast.Subroutine_Sequence;
      Parameters     : in out Ast.Parameter_Sequence) return Step_Result
   is
      Names     : Pending_Name_Vectors.Vector;
      Step      : Step_Result;
      The_Type  : Types.Type_Expression;
      Immutable : Boolean := False;

      function Sees_Immutable (The_Cursor : Cursor) return Boolean;
      --  True when the next token is the immutable keyword.

      function Sees_Immutable (The_Cursor : Cursor) return Boolean is
      begin
         return
           not At_End (The_Cursor)
           and then Is_Keyword (Peek (The_Cursor), Tokens.Immutable_Keyword);
      end Sees_Immutable;
   begin
      --  parameter_group = identifier , { "," , identifier } , ":" , [ "immutable" ] , type_name
      Step := Parse_Pending_Names (The_Cursor, Source_Text, Names);

      if Step.Ok then
         Step :=
           Expect_Punctuation
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Colon,
              Label       => ":");
      end if;

      if Step.Ok and then Sees_Immutable (The_Cursor) then
         Advance (The_Cursor);
         Immutable := True;
      end if;

      if Step.Ok then
         Step :=
           Parse_Type_Name
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              The_Type    => The_Type);
      end if;

      if Step.Ok then
         Step :=
           Reject_Array_Size_Suffix
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              The_Type    => The_Type);
      end if;

      if Step.Ok then
         Step :=
           Add_Parameters
             (Names,
              The_Type,
              Immutable,
              Module_Name,
              Procedure_Name,
              Subroutines,
              Parameters);
      end if;

      return Step;
   end Parse_Parameter_Group;

   function Parse_Parameter_List
     (The_Cursor     : in out Cursor;
      Source_Text    : String;
      Module_Name    : String;
      Procedure_Name : String;
      Subroutines    : Ast.Subroutine_Sequence;
      Parameters     : out Ast.Parameter_Sequence) return Step_Result
   is
      Step : Step_Result;
   begin
      Parameters := Ast.Empty_Parameter_Sequence;

      --  parameter_list = parameter_group , { ";" , parameter_group }
      Step :=
        Parse_Parameter_Group
          (The_Cursor     => The_Cursor,
           Source_Text    => Source_Text,
           Module_Name    => Module_Name,
           Procedure_Name => Procedure_Name,
           Subroutines    => Subroutines,
           Parameters     => Parameters);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      loop
         if At_End (The_Cursor)
           or else not Is_Punctuation (Peek (The_Cursor), Tokens.Semicolon)
         then
            return (Ok => True);
         end if;

         Advance (The_Cursor);

         Step :=
           Parse_Parameter_Group
             (The_Cursor     => The_Cursor,
              Source_Text    => Source_Text,
              Module_Name    => Module_Name,
              Procedure_Name => Procedure_Name,
              Subroutines    => Subroutines,
              Parameters     => Parameters);
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               null;
         end case;
      end loop;
   end Parse_Parameter_List;

   --  identifier appended to Names.
   function Parse_Pending_Name
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Names       : in out Pending_Name_Vectors.Vector) return Step_Result
   is
      Name_Token : Tokens.Token := Dummy_Identifier;
      Step       : Step_Result;
   begin
      Step :=
        Expect_Identifier
          (The_Cursor => The_Cursor, Source_Text => Source_Text);

      if Step.Ok then
         Name_Token :=
           (Kind     => Tokens.Identifier,
            Span     => The_Cursor.Last_Consumed_Span,
            Filename => The_Cursor.Last_Consumed_Filename);
         Names.Append
           (Pending_Name'
              (Name      =>
                 Ada.Strings.Unbounded.To_Unbounded_String
                   (Tokens.Lexeme (Source_Text, Name_Token)),
               Name_Span => Name_Token.Span,
               Filename  => Name_Token.Filename));
      end if;

      return Step;
   end Parse_Pending_Name;

   --  identifier , { "," , identifier }
   function Parse_Pending_Names
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Names       : in out Pending_Name_Vectors.Vector) return Step_Result
   is
      Step : Step_Result;
   begin
      Step := Parse_Pending_Name (The_Cursor, Source_Text, Names);

      while Step.Ok
        and then not At_End (The_Cursor)
        and then Is_Punctuation (Peek (The_Cursor), Tokens.Comma)
      loop
         Advance (The_Cursor);
         Step := Parse_Pending_Name (The_Cursor, Source_Text, Names);
      end loop;

      return Step;
   end Parse_Pending_Names;

   --  "is" statement for an ordinary procedure (the statement carries its own ";").
   function Parse_Procedure_Body
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : Procedure_Header) return Step_Result
   is
      The_Body : Ast.Statement := Ast.Empty_Body_Statement;
      Step     : Step_Result;
   begin
      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Is_Keyword,
           Label       => "is");
      if not Step.Ok then
         return Step;
      end if;

      Enter_Subroutine_Body (The_Cursor, The_Unit, Header);
      Step :=
        Parse_Statement
          (The_Cursor    => The_Cursor,
           Source_Text   => Source_Text,
           The_Statement => The_Body);
      Scope_Pop (The_Cursor.Scope);

      if Step.Ok and then Keep_Declarations then
         Append_Procedure (The_Cursor, The_Unit, Header, The_Body);
      end if;

      return Step;
   end Parse_Procedure_Body;

   function Parse_Procedure_Declaration
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean) return Step_Result
   is
      Header : Procedure_Header;
      Step   : Step_Result;
   begin
      --  ordinary:   [ export ] procedure ... ( ... ) is statement
      --              [ export ] function ... ( ... ) returns type_name is expression ;
      --  intrinsic:  [ export ] @intrinsic ( procedure | function ) ... ;
      --  native FFI: [ export ] @native ( string , string ) ( procedure | function ) ... ;
      --  Caller already rejected At_End; record the declaration start span.
      declare
         First_Token : constant Tokens.Token := Peek (The_Cursor);
      begin
         Header.Decl_First := First_Token.Span.First;
      end;

      Parse_Export_Prefix (The_Cursor, Source_Text, Header.Flags);
      Step := Parse_Procedure_Markers (The_Cursor, Source_Text, Header);

      if Step.Ok then
         Step := Reject_Immutable_On_Header (The_Cursor);
      end if;

      if Step.Ok then
         Step :=
           Parse_Procedure_Name
             (The_Cursor,
              Source_Text,
              Ada.Strings.Unbounded.To_String (The_Unit.Module_Name),
              Keep_Declarations,
              Header);
      end if;

      if Step.Ok then
         Step :=
           Parse_Procedure_Signature
             (The_Cursor, Source_Text, The_Unit, Keep_Declarations, Header);
      end if;

      if Step.Ok then
         Step :=
           Parse_Procedure_Remainder
             (The_Cursor, Source_Text, The_Unit, Keep_Declarations, Header);
      end if;

      return Step;
   end Parse_Procedure_Declaration;

   --  Optional "@intrinsic" or "@native" ( ... ) marker.
   function Parse_Procedure_Markers
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Header      : in out Procedure_Header) return Step_Result
   is
      Binding : Ast.Native_Binding;
      Step    : Step_Result := (Ok => True);
   begin
      Parse_Intrinsic_Marker (The_Cursor, Source_Text, Header.Flags);

      if not Ast.Has_Intrinsic (Header.Flags)
        and then not At_End (The_Cursor)
        and then Is_Identifier_Lexeme
                   (Source_Text, Peek (The_Cursor), "@native")
      then
         Advance (The_Cursor);
         Header.Flags := Header.Flags or Ast.Native_Flag;
         Step :=
           Parse_Native_Binding
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Binding     => Binding);

         if Step.Ok then
            Header.Native := (Present => True, Value => Binding);
         end if;
      end if;

      return Step;
   end Parse_Procedure_Markers;

   --  ( "procedure" | "function" ) identifier; rejects a name equal to the module name.
   function Parse_Procedure_Name
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      Module_Name       : String;
      Keep_Declarations : Boolean;
      Header            : in out Procedure_Header) return Step_Result
   is
      Name_Token : Tokens.Token := Dummy_Identifier;
      Step       : Step_Result;
   begin
      if not At_End (The_Cursor)
        and then Is_Keyword (Peek (The_Cursor), Tokens.Function_Keyword)
      then
         Advance (The_Cursor);
         Header.Is_Function := True;
         Step := (Ok => True);
      else
         Step :=
           Expect_Keyword
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Procedure_Keyword,
              Label       => "procedure");
      end if;

      if Step.Ok then
         Step :=
           Expect_Identifier
             (The_Cursor => The_Cursor, Source_Text => Source_Text);
      end if;

      if Step.Ok then
         Name_Token :=
           (Kind     => Tokens.Identifier,
            Span     => The_Cursor.Last_Consumed_Span,
            Filename => The_Cursor.Last_Consumed_Filename);
         Header.Name :=
           Ada.Strings.Unbounded.To_Unbounded_String
             (Tokens.Lexeme (Source_Text, Name_Token));
         Header.Name_Span := Name_Token.Span;
         Header.Filename := Name_Token.Filename;

         if Keep_Declarations
           and then Ada.Strings.Unbounded.To_String (Header.Name) = Module_Name
         then
            Step :=
              Make_Failure
                (Code     => Name_Clash,
                 Span     => Name_Token.Span,
                 Filename => Name_Token.Filename,
                 Detail   =>
                   (if Header.Is_Function then "function" else "procedure")
                   & " name """
                   & Ada.Strings.Unbounded.To_String (Header.Name)
                   & """ conflicts with the module name");
         end if;
      end if;

      return Step;
   end Parse_Procedure_Name;

   --  Stub finisher for @intrinsic / @native, body finisher otherwise.
   function Parse_Procedure_Remainder
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : Procedure_Header) return Step_Result is
   begin
      if Ast.Has_Intrinsic (Header.Flags) or else Ast.Has_Native (Header.Flags)
      then
         return
           Parse_Procedure_Stub
             (The_Cursor, Source_Text, The_Unit, Keep_Declarations, Header);
      end if;

      if Header.Is_Function then
         return
           Parse_Function_Body
             (The_Cursor, Source_Text, The_Unit, Keep_Declarations, Header);
      end if;

      return
        Parse_Procedure_Body
          (The_Cursor, Source_Text, The_Unit, Keep_Declarations, Header);
   end Parse_Procedure_Remainder;

   --  "(" parameters ")" [ "returns" type_name { "," type_name } ] after the name.
   function Parse_Procedure_Signature
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : in out Procedure_Header) return Step_Result
   is
      Step : Step_Result;
   begin
      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Left_Parenthesis,
           Label       => "(");

      if Step.Ok then
         Step :=
           Parse_Parameter_Clause
             (The_Cursor, Source_Text, The_Unit, Keep_Declarations, Header);
      end if;

      if Step.Ok then
         Step :=
           Expect_Punctuation
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              Expected    => Tokens.Right_Parenthesis,
              Label       => ")");
      end if;

      if Step.Ok and then Keep_Declarations then
         Step := Check_Signature_Unique (The_Unit, Header);
      end if;

      if Step.Ok and then Header.Is_Function then
         Step := Parse_Return_Clause (The_Cursor, Source_Text, Header);
      end if;

      return Step;
   end Parse_Procedure_Signature;

   --  Body-less subroutine (@intrinsic / @native): only ";" follows the signature; "is" is rejected.
   function Parse_Procedure_Stub
     (The_Cursor        : in out Cursor;
      Source_Text       : String;
      The_Unit          : in out Unit_Parse;
      Keep_Declarations : Boolean;
      Header            : Procedure_Header) return Step_Result
   is
      Step : Step_Result;
   begin
      if not At_End (The_Cursor)
        and then Is_Keyword (Peek (The_Cursor), Tokens.Is_Keyword)
      then
         declare
            Current : constant Tokens.Token := Peek (The_Cursor);
         begin
            return
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   """@intrinsic"" / ""@native"" subroutines are signature-only and must not have ""is"" body");
         end;
      end if;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Semicolon,
           Label       => ";");

      if Step.Ok and then Keep_Declarations then
         Append_Procedure
           (The_Cursor, The_Unit, Header, Ast.Empty_Body_Statement);
      end if;

      return Step;
   end Parse_Procedure_Stub;

   --  { program_local_subroutine } after "program NAME is"; "export" is rejected (LV00036).
   function Parse_Program_Local_Section
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Unit    : in out Unit_Parse) return Step_Result
   is
      Step : Step_Result := (Ok => True);
   begin
      while Step.Ok and then not At_End (The_Cursor) loop
         declare
            Current : constant Tokens.Token := Peek (The_Cursor);
         begin
            if Is_Keyword (Current, Tokens.Export_Keyword) then
               return
                 Make_Failure
                   (Code     => Export_On_Program_Local,
                    Span     => Current.Span,
                    Filename => Current.Filename,
                    Detail   =>
                      "program-local subroutines cannot be exported");
            end if;

            exit when not Starts_Subroutine (Source_Text, Current);

            Step :=
              Parse_Procedure_Declaration
                (The_Cursor, Source_Text, The_Unit, Keep_Declarations => True);
         end;
      end loop;

      return Step;
   end Parse_Program_Local_Section;

   function Parse_Program_Unit
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Unit_Usings : Ast.Using_Sequence;
      The_Unit    : out Unit_Parse) return Step_Result
   is
      Name_Token : Tokens.Token := Dummy_Identifier;
      Step       : Step_Result;
   begin
      The_Unit :=
        (Module_Name  => Ada.Strings.Unbounded.Null_Unbounded_String,
         Name_Span    => Origin_Span,
         Filename     => Source.Absent_Filename,
         Kind         => Ast.Program_Unit,
         Stop_Span    => Origin_Span,
         Usings       => Unit_Usings,
         Subroutines  => Ast.Empty_Subroutine_Sequence,
         Program_Body => Ast.Empty_Block,
         Version      => Ada.Strings.Unbounded.Null_Unbounded_String);

      --  program_unit = "program" , identifier , "is" , { program_local_subroutine } , block , "."
      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Program_Keyword,
           Label       => "program");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Expect_Identifier
          (The_Cursor => The_Cursor, Source_Text => Source_Text);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            Name_Token :=
              (Kind     => Tokens.Identifier,
               Span     => The_Cursor.Last_Consumed_Span,
               Filename => The_Cursor.Last_Consumed_Filename);
      end case;

      The_Unit.Module_Name :=
        Ada.Strings.Unbounded.To_Unbounded_String
          (Tokens.Lexeme (Source_Text, Name_Token));
      The_Unit.Name_Span := Name_Token.Span;
      The_Unit.Filename := Name_Token.Filename;

      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Is_Keyword,
           Label       => "is");

      if Step.Ok then
         Step :=
           Parse_Program_Local_Section (The_Cursor, Source_Text, The_Unit);
      end if;

      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      declare
         Empty_Scope : Scope_Stack;
      begin
         The_Cursor.Scope := Empty_Scope;
         The_Cursor.Unit_Name := The_Unit.Module_Name;
         The_Cursor.Procedure_Name :=
           Ada.Strings.Unbounded.Null_Unbounded_String;
         The_Cursor.Subroutines := The_Unit.Subroutines;
         Bind_Unit_Usings (The_Cursor.Scope, Unit_Usings);
         Step :=
           Parse_Block
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              The_Body    => The_Unit.Program_Body);
      end;
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      Step :=
        Expect_Punctuation
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Full_Stop,
           Label       => ".");
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            The_Unit.Kind := Ast.Program_Unit;
            The_Unit.Stop_Span := The_Cursor.Last_Consumed_Span;
            return (Ok => True);
      end case;
   end Parse_Program_Unit;

   function Parse_Qualified_Identifier
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Module_Name : out Ada.Strings.Unbounded.Unbounded_String;
      Name_Span   : out Source.Source_Span;
      Filename    : out Source.Filename_Option) return Step_Result
   is
      First_Token : Tokens.Token := Dummy_Identifier;
      Step        : Step_Result;
   begin
      Module_Name := Ada.Strings.Unbounded.Null_Unbounded_String;
      Name_Span := Origin_Span;
      Filename := Source.Absent_Filename;

      Step :=
        Expect_Identifier
          (The_Cursor => The_Cursor, Source_Text => Source_Text);
      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            First_Token :=
              (Kind     => Tokens.Identifier,
               Span     => The_Cursor.Last_Consumed_Span,
               Filename => The_Cursor.Last_Consumed_Filename);
      end case;

      Module_Name :=
        Ada.Strings.Unbounded.To_Unbounded_String
          (Tokens.Lexeme (Source_Text, First_Token));
      Name_Span := First_Token.Span;
      Filename := First_Token.Filename;

      loop
         if At_End (The_Cursor) then
            return (Ok => True);
         end if;

         declare
            Current : constant Tokens.Token := Peek (The_Cursor);
         begin
            if not Is_Punctuation (Current, Tokens.Full_Stop) then
               return (Ok => True);
            end if;

            Advance (The_Cursor);

            declare
               Segment_Token : Tokens.Token := Dummy_Identifier;
            begin
               Step :=
                 Expect_Identifier
                   (The_Cursor => The_Cursor, Source_Text => Source_Text);
               case Step.Ok is
                  when False =>
                     return Step;

                  when True  =>
                     Segment_Token :=
                       (Kind     => Tokens.Identifier,
                        Span     => The_Cursor.Last_Consumed_Span,
                        Filename => The_Cursor.Last_Consumed_Filename);
                     Ada.Strings.Unbounded.Append (Module_Name, ".");
                     Ada.Strings.Unbounded.Append
                       (Module_Name,
                        Tokens.Lexeme (Source_Text, Segment_Token));
                     Name_Span.Last := Segment_Token.Span.Last;
               end case;
            end;
         end;
      end loop;
   end Parse_Qualified_Identifier;

   --  Optional "signed" / "unsigned" before "integer"; defaults to signed.
   --  "returns" type_name { "," type_name } after a function's parameter list.
   function Parse_Return_Clause
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Header      : in out Procedure_Header) return Step_Result
   is
      The_Type : Types.Type_Expression;
      Step     : Step_Result;
   begin
      Header.Return_Types := Ast.Empty_Type_Expression_Sequence;

      Step :=
        Expect_Keyword
          (The_Cursor  => The_Cursor,
           Source_Text => Source_Text,
           Expected    => Tokens.Returns_Keyword,
           Label       => "returns");

      case Step.Ok is
         when False =>
            return Step;

         when True  =>
            null;
      end case;

      loop
         Step :=
           Parse_Type_Name
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              The_Type    => The_Type);
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               Ast.Append (Header.Return_Types, The_Type);
         end case;

         Step :=
           Reject_Array_Size_Suffix
             (The_Cursor  => The_Cursor,
              Source_Text => Source_Text,
              The_Type    => The_Type);
         case Step.Ok is
            when False =>
               return Step;

            when True  =>
               null;
         end case;

         if At_End (The_Cursor) then
            return (Ok => True);
         elsif Is_Punctuation (Peek (The_Cursor), Tokens.Comma) then
            Advance (The_Cursor);
         else
            return (Ok => True);
         end if;
      end loop;
   end Parse_Return_Clause;

   procedure Parse_Signedness_Prefix
     (The_Cursor : in out Cursor; The_Signedness : out Types.Signedness) is
   begin
      The_Signedness := Types.Signed;

      if not At_End (The_Cursor)
        and then Is_Keyword (Peek (The_Cursor), Tokens.Unsigned_Keyword)
      then
         Advance (The_Cursor);
         The_Signedness := Types.Unsigned;
      elsif not At_End (The_Cursor)
        and then Is_Keyword (Peek (The_Cursor), Tokens.Signed_Keyword)
      then
         Advance (The_Cursor);
      end if;
   end Parse_Signedness_Prefix;

   function Parse_String_Argument
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Value       : out Ada.Strings.Unbounded.Unbounded_String)
      return Step_Result
   is
      Step : Step_Result := (Ok => True);
   begin
      Value := Ada.Strings.Unbounded.Null_Unbounded_String;

      if At_End (The_Cursor) then
         Step :=
           Step_End_Of_Input
             (The_Cursor, "expected string literal, found end of input");
      else
         declare
            Current : constant Tokens.Token := Peek (The_Cursor);
         begin
            if Current.Kind /= Tokens.String_Literal then
               Step :=
                 Make_Failure
                   (Code     => Unexpected_Token,
                    Span     => Current.Span,
                    Filename => Current.Filename,
                    Detail   =>
                      "expected string literal, found "
                      & Describe_Token (Source_Text, Current));
            else
               Value :=
                 Ada.Strings.Unbounded.To_Unbounded_String
                   (String_Literal_Content (Source_Text, Current));
               Advance (The_Cursor);
            end if;
         end;
      end if;

      return Step;
   end Parse_String_Argument;

   function Parse_Type_Name
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      The_Type    : out Types.Type_Expression) return Step_Result is
   begin
      The_Type := Types.Unit_Type;

      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor,
              "expected type name (""integer"", ""float"", ""boolean"", or ""array""), found end of input");
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
         Step    : Step_Result;
      begin
         if Is_Keyword (Current, Tokens.Array_Keyword) then
            return
              Parse_Array_Type
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 The_Type    => The_Type);
         end if;

         if Is_Keyword (Current, Tokens.Boolean_Keyword) then
            Step :=
              Expect_Keyword
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Expected    => Tokens.Boolean_Keyword,
                 Label       => "boolean");
            case Step.Ok is
               when False =>
                  return Step;

               when True  =>
                  The_Type := Types.Boolean_Type;
                  return (Ok => True);
            end case;
         end if;

         if Is_Keyword (Current, Tokens.Float_Keyword) then
            return
              Parse_Float_Type
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 The_Type    => The_Type);
         end if;

         if Is_Keyword (Current, Tokens.Integer_Keyword)
           or else Is_Keyword (Current, Tokens.Signed_Keyword)
           or else Is_Keyword (Current, Tokens.Unsigned_Keyword)
         then
            return
              Parse_Integer_Type
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 The_Type    => The_Type);
         end if;

         return
           Make_Failure
             (Code     => Unexpected_Token,
              Span     => Current.Span,
              Filename => Current.Filename,
              Detail   =>
                "expected type name (""integer"", ""float"", ""boolean"", or ""array""), found "
                & Describe_Token (Source_Text, Current));
      end;
   end Parse_Type_Name;

   --  "program" or "module" unit following the using list and optional version.
   function Parse_Unit_Content
     (The_Cursor  : in out Cursor;
      Source_Text : String;
      Usings      : Ast.Using_Sequence;
      Version     : Ada.Strings.Unbounded.Unbounded_String;
      The_Unit    : in out Unit_Parse) return Step_Result
   is
      Step : Step_Result;
   begin
      if At_End (The_Cursor) then
         return
           Step_End_Of_Input
             (The_Cursor,
              "expected keyword ""program"" or ""module"", found end of input");
      end if;

      declare
         Current : constant Tokens.Token := Peek (The_Cursor);
      begin
         if Is_Keyword (Current, Tokens.Program_Keyword) then
            Step :=
              Parse_Program_Unit
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Unit_Usings => Usings,
                 The_Unit    => The_Unit);
            The_Unit.Version := Version;
         elsif Is_Keyword (Current, Tokens.Module_Keyword) then
            Step :=
              Parse_Module_Unit
                (The_Cursor  => The_Cursor,
                 Source_Text => Source_Text,
                 Unit_Usings => Usings,
                 The_Unit    => The_Unit);
            The_Unit.Version := Version;
         else
            Step :=
              Make_Failure
                (Code     => Unexpected_Token,
                 Span     => Current.Span,
                 Filename => Current.Filename,
                 Detail   =>
                   "expected keyword ""program"" or ""module"", found "
                   & Describe_Token (Source_Text, Current));
         end if;
      end;

      return Step;
   end Parse_Unit_Content;

   function Peek (The_Cursor : Cursor) return Tokens.Token is
   begin
      return Tokens.Element (The_Cursor.Token_List, The_Cursor.Next_Index);
   end Peek;

   function Peek_At (The_Cursor : Cursor; Offset : Natural) return Tokens.Token
   is
   begin
      return
        Tokens.Element (The_Cursor.Token_List, The_Cursor.Next_Index + Offset);
   end Peek_At;

   function Reject_Array_Size_Suffix
     (The_Cursor  : Cursor;
      Source_Text : String;
      The_Type    : Types.Type_Expression) return Step_Result is
   begin
      if The_Type.Kind = Types.Array_Kind
        and then not At_End (The_Cursor)
        and then Is_Punctuation (Peek (The_Cursor), Tokens.Left_Bracket)
      then
         declare
            Found : constant Tokens.Token := Peek (The_Cursor);
         begin
            return
              Make_Failure
                (Code     => Illegal_Array_Declaration,
                 Span     => Found.Span,
                 Filename => Found.Filename,
                 Detail   =>
                   "array size brackets are not allowed in this type, found "
                   & Describe_Token (Source_Text, Found));
         end;
      end if;

      return (Ok => True);
   end Reject_Array_Size_Suffix;

   --  After export / @intrinsic / @native, a leading `immutable` is parsed for the
   --  later method grammar, then rejected because this slice has no record methods.
   function Reject_Immutable_On_Header
     (The_Cursor : in out Cursor) return Step_Result
   is
      function Sees_Immutable (The_Cursor : Cursor) return Boolean;
      --  True when the next token is the immutable keyword.

      function Sees_Immutable (The_Cursor : Cursor) return Boolean is
      begin
         return
           not At_End (The_Cursor)
           and then Is_Keyword (Peek (The_Cursor), Tokens.Immutable_Keyword);
      end Sees_Immutable;
   begin
      if not Sees_Immutable (The_Cursor) then
         return (Ok => True);
      end if;

      declare
         Immutable_Token : constant Tokens.Token := Peek (The_Cursor);
      begin
         Advance (The_Cursor);

         if At_End (The_Cursor) then
            return
              Step_End_Of_Input
                (The_Cursor,
                 "expected ""procedure"" or ""function"" after ""immutable""");
         end if;

         declare
            Current : constant Tokens.Token := Peek (The_Cursor);
         begin
            if Is_Keyword (Current, Tokens.Procedure_Keyword)
              or else Is_Keyword (Current, Tokens.Function_Keyword)
            then
               return
                 Make_Failure
                   (Code     => Immutable_On_Non_Method,
                    Span     => Immutable_Token.Span,
                    Filename => Immutable_Token.Filename,
                    Detail   =>
                      """immutable"" is legal only on a record method");
            end if;
         end;
      end;

      return (Ok => True);
   end Reject_Immutable_On_Header;

   function Reject_Self_Usings (The_Unit : Unit_Parse) return Step_Result is
      Unit_Name : constant String :=
        Ada.Strings.Unbounded.To_String (The_Unit.Module_Name);
   begin
      for Index in 1 .. Ast.Length (The_Unit.Usings) loop
         declare
            The_Using  : constant Ast.Using_Declaration :=
              Ast.Element (The_Unit.Usings, Index);
            Using_Name : constant String :=
              Ada.Strings.Unbounded.To_String (The_Using.Module_Name);
         begin
            if Using_Name = Unit_Name then
               return
                 Make_Failure
                   (Code     => Name_Clash,
                    Span     => The_Using.Name_Span,
                    Filename => The_Using.Filename,
                    Detail   =>
                      "module cannot use itself """ & Using_Name & '"');
            end if;
         end;
      end loop;

      return (Ok => True);
   end Reject_Self_Usings;

   function Starts_Subroutine
     (Source_Text : String; The_Token : Tokens.Token) return Boolean is
   begin
      return
        Is_Keyword (The_Token, Tokens.Procedure_Keyword)
        or else Is_Keyword (The_Token, Tokens.Function_Keyword)
        or else Is_Keyword (The_Token, Tokens.Immutable_Keyword)
        or else Is_Identifier_Lexeme (Source_Text, The_Token, "@intrinsic")
        or else Is_Identifier_Lexeme (Source_Text, The_Token, "@native");
   end Starts_Subroutine;

   function Step_End_Of_Input
     (The_Cursor : Cursor; Detail : String) return Step_Result is
   begin
      if The_Cursor.Has_Consumed then
         return
           Make_Failure
             (Code     => Unexpected_End_Of_Input,
              Span     => The_Cursor.Last_Consumed_Span,
              Filename => The_Cursor.Last_Consumed_Filename,
              Detail   => Detail);
      end if;

      return
        Make_Failure
          (Code     => Unexpected_End_Of_Input,
           Span     => Origin_Span,
           Filename => Source.Absent_Filename,
           Detail   => Detail);
   end Step_End_Of_Input;

   function String_Literal_Content
     (Source_Text : String; The_Token : Tokens.Token) return String
   is
      Lexeme : constant String := Tokens.Lexeme (Source_Text, The_Token);
   begin
      if Lexeme'Length >= 2
        and then Lexeme (Lexeme'First) = '"'
        and then Lexeme (Lexeme'Last) = '"'
      then
         return Lexeme (Lexeme'First + 1 .. Lexeme'Last - 1);
      end if;

      return Lexeme;
   end String_Literal_Content;

   function Subroutine_Name_Exists
     (Subroutines : Ast.Subroutine_Sequence; Name : String) return Boolean is
   begin
      for Index in 1 .. Ast.Length (Subroutines) loop
         if Ast.Name (Ast.Element (Subroutines, Index)) = Name then
            return True;
         end if;
      end loop;

      return False;
   end Subroutine_Name_Exists;

   function Subroutine_Signature_Exists
     (Subroutines : Ast.Subroutine_Sequence;
      Name        : String;
      Parameters  : Ast.Parameter_Sequence) return Boolean
   is
      use type Types.Type_Expression;

      function Parameter_Immutable
        (The_Parameter : Ast.Parameter) return Boolean;
      --  True when the formal was written immutable.

      function Parameter_Immutable
        (The_Parameter : Ast.Parameter) return Boolean is
      begin
         return The_Parameter.Immutable;
      end Parameter_Immutable;
   begin
      for Index in 1 .. Ast.Length (Subroutines) loop
         declare
            Existing : constant Ast.Subroutine :=
              Ast.Element (Subroutines, Index);
            Formals  : constant Ast.Parameter_Sequence :=
              Ast.Parameters (Existing);
         begin
            if Ast.Name (Existing) = Name
              and then Ast.Length (Formals) = Ast.Length (Parameters)
            then
               declare
                  Same_Signature : Boolean := True;
               begin
                  for Param_Index in 1 .. Ast.Length (Parameters) loop
                     declare
                        Formal_Param : constant Ast.Parameter :=
                          Ast_Parameter_Element (Formals, Param_Index);
                        Actual_Param : constant Ast.Parameter :=
                          Ast_Parameter_Element (Parameters, Param_Index);
                     begin
                        if Formal_Param.Parameter_Type
                          /= Actual_Param.Parameter_Type
                          or else Parameter_Immutable (Formal_Param)
                                    /= Parameter_Immutable (Actual_Param)
                        then
                           Same_Signature := False;
                           exit;
                        end if;
                     end;
                  end loop;

                  if Same_Signature then
                     return True;
                  end if;
               end;
            end if;
         end;
      end loop;

      return False;
   end Subroutine_Signature_Exists;

   function To_Parse_Result
     (First_Span : Source.Source_Span; The_Unit : Unit_Parse)
      return Parse_Result
   is
      Unit_Span   : constant Source.Source_Span :=
        (First => First_Span.First, Last => The_Unit.Stop_Span.Last);
      Module_Name : constant String :=
        Ada.Strings.Unbounded.To_String (The_Unit.Module_Name);
   begin
      case The_Unit.Kind is
         when Ast.Program_Unit =>
            declare
               Subroutines    : Ast.Subroutine_Sequence :=
                 Ast.Empty_Subroutine_Sequence;
               The_Subroutine : constant Ast.Subroutine :=
                 Ast.Create_Subroutine
                   (Name         => Module_Name,
                    Module_Name  => Module_Name,
                    Name_Span    => The_Unit.Name_Span,
                    Filename     => The_Unit.Filename,
                    Span         => Unit_Span,
                    Flags        => Ast.Export_Flag or Ast.Entrypoint_Flag,
                    Return_Types => Ast.From_Single_Return (Types.Unit_Type),
                    Parameters   => Ast.Empty_Parameter_Sequence,
                    The_Body     =>
                      Ast.Make_Nested_Block_Statement (The_Unit.Program_Body),
                    Native       => (Present => False));
               The_Module     : Ast.Module;
            begin
               --  Entrypoint first, then program-local subroutines in source order.
               Ast.Append
                 (Sequence => Subroutines, The_Subroutine => The_Subroutine);
               for Index in 1 .. Ast.Length (The_Unit.Subroutines) loop
                  Ast.Append
                    (Sequence       => Subroutines,
                     The_Subroutine =>
                       Ast.Element (The_Unit.Subroutines, Index));
               end loop;
               The_Module :=
                 Ast.Create_Module
                   (Name        => Module_Name,
                    Name_Span   => The_Unit.Name_Span,
                    Filename    => The_Unit.Filename,
                    Span        => Unit_Span,
                    Kind        => Ast.Program_Unit,
                    Usings      => The_Unit.Usings,
                    Subroutines => Subroutines,
                    Version     =>
                      Ada.Strings.Unbounded.To_String (The_Unit.Version));
               return (Ok => True, The_Module => The_Module);
            end;

         when Ast.Module_Unit  =>
            return
              (Ok         => True,
               The_Module =>
                 Ast.Create_Module
                   (Name        => Module_Name,
                    Name_Span   => The_Unit.Name_Span,
                    Filename    => The_Unit.Filename,
                    Span        => Unit_Span,
                    Kind        => Ast.Module_Unit,
                    Usings      => The_Unit.Usings,
                    Subroutines => The_Unit.Subroutines,
                    Version     =>
                      Ada.Strings.Unbounded.To_String (The_Unit.Version)));
      end case;
   end To_Parse_Result;

   --  Size lexeme -> Integer_Size; False for anything but 8, 16, 32, 64.
   function Try_Integer_Size
     (Lexeme : String; Size : out Types.Integer_Size) return Boolean
   is
      Found : Boolean := True;
   begin
      Size := Types.Bits_32;

      if Lexeme = "8" then
         Size := Types.Bits_8;
      elsif Lexeme = "16" then
         Size := Types.Bits_16;
      elsif Lexeme = "32" then
         Size := Types.Bits_32;
      elsif Lexeme = "64" then
         Size := Types.Bits_64;
      else
         Found := False;
      end if;

      return Found;
   end Try_Integer_Size;

end Lovelace.Compiler.Parser;
