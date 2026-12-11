with Ada.Containers.Vectors;
with Ada.Directories;
with Ada.Strings;
with Ada.Strings.Fixed;
with Interfaces;

with Lovelace.Compiler.Intrinsics;
with Lovelace.Compiler.Literals;
with Lovelace.Compiler.Semantics.Lovelace_Types;
with Lovelace.Compiler.Semantics.Typecheck;
with Lovelace.Compiler.Types;
with Lovelace.Lir.Errors;
with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Subroutines;
with Lovelace.Lir.Types;

package body Lovelace.Compiler.Ir_Generator is

   use type Ada.Strings.Unbounded.Unbounded_String;
   use type Ast.Statement_Kind;
   use type Lovelace.Compiler.Types.Float_Size;
   use type Lovelace.Compiler.Types.Type_Kind;
   use type Lovelace.Lir.Subroutines.Subroutine_Flags;
   use type Lovelace.Lir.Types.Value_Type;

   --  One flattened subroutine slot in the combined LIR module.
   type Flat_Symbol is record
      Unit_Index     : Positive;
      Local_Index    : Positive;
      Module_Name    : Ada.Strings.Unbounded.Unbounded_String;
      Procedure_Name : Ada.Strings.Unbounded.Unbounded_String;
      Lir_Name       : Ada.Strings.Unbounded.Unbounded_String;
      Exported       : Boolean;
      The_Subroutine : Ast.Subroutine;
   end record;

   package Flat_Symbol_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Flat_Symbol);

   package Lovelace_Types renames Lovelace.Compiler.Semantics.Lovelace_Types;
   package Typecheck renames Lovelace.Compiler.Semantics.Typecheck;

   use type Lovelace_Types.Type_Class;

   --  Simple-name renames so gnatcov can instrument call coverage (no dotted callees).
   function Ast_Element
     (Sequence : Ast.Using_Sequence; Index : Positive)
      return Ast.Using_Declaration
   renames Ast.Element;
   function Ast_Parameter_Element
     (Sequence : Ast.Parameter_Sequence; Index : Positive) return Ast.Parameter
   renames Ast.Element;
   function Native_Of
     (The_Subroutine : Ast.Subroutine) return Ast.Native_Binding_Option
   renames Ast.Native;
   function From_Expression
     (Expression : Lovelace.Compiler.Types.Type_Expression)
      return Lovelace_Types.Lovelace_Type
   renames Lovelace_Types.From_Expression;

   function Unit_At
     (Units : Unit_Graph.Compilation_Set; Index : Positive)
      return Unit_Graph.Loaded_Unit;
   --  Wrapper so call sites are not dotted (gnatcov call coverage).

   package Actual_Type_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Lovelace_Types.Lovelace_Type,
        "="          => Lovelace_Types."=");

   function Actual_At
     (Sequence : Actual_Type_Vectors.Vector; Index : Positive)
      return Lovelace_Types.Lovelace_Type;
   --  Wrapper so call sites are not dotted (gnatcov call coverage).

   --  One name -> 1-based LIR local slot binding in a scope frame.
   type Local_Binding is record
      Name       : Ada.Strings.Unbounded.Unbounded_String;
      Index      : Positive;
      Value_Type : Lovelace_Types.Lovelace_Type;
   end record;

   package Binding_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Local_Binding);

   package Scope_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Binding_Vectors.Vector,
        "="          => Binding_Vectors."=");

   --  Scoped name->slot map; params occupy 1 .. Param_Count, then flattened locals.
   type Local_Map is record
      Scopes    : Scope_Vectors.Vector;
      Next_Slot : Positive := 1;
   end record;

   function Failure
     (Code   : Ir_Generator_Error_Code;
      Span   : Source.Source_Span;
      Detail : String) return Generate_Result;

   procedure Add_Dependencies
     (Lir_Module : in out Lovelace.Lir.Modules.Module;
      Units      : Unit_Graph.Compilation_Set;
      Root_Unit  : Ast.Module);

   procedure Append_Arithmetic_Opcode
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operator       : Ast.Binary_Operator);
   --  Emit one arithmetic LIR opcode for Operator (no-op for non-arithmetic).

   procedure Append_Binary_Opcode
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operator       : Ast.Binary_Operator);
   --  Emit the LIR opcode for a binary arithmetic, comparison, or boolean operator.

   procedure Append_Boolean_Opcode
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operator       : Ast.Binary_Operator);
   --  Emit eager And_I32 / Or_I32 for Operator (no-op otherwise).

   procedure Append_Compare_Opcode
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operator       : Ast.Binary_Operator);
   --  Emit one comparison / spaceship LIR opcode for Operator (no-op otherwise).

   procedure Append_Opening_Result_If
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Opening        : Lovelace.Lir.Opcodes.Opcode);
   --  Emit If_Result_I32 / F32 / F64 selected by Opening (no-op otherwise).

   procedure Append_Usings_From_Block
     (The_Block : Ast.Block; Into : in out Ast.Using_Sequence);
   procedure Append_Usings_From_Statement
     (The_Statement : Ast.Statement; Into : in out Ast.Using_Sequence);

   function Binary_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;
   --  Result type of a Binary_Expression (arithmetic, comparison, boolean, spaceship).

   procedure Bind_Local
     (The_Map    : in out Local_Map;
      Name       : String;
      Index      : Positive;
      Value_Type : Lovelace_Types.Lovelace_Type);

   function Build_Symbols
     (Units : Unit_Graph.Compilation_Set) return Flat_Symbol_Vectors.Vector;

   function Collect_Unique_Dependencies
     (The_Module : Ast.Module) return Ast.Using_Sequence;

   function Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;

   function Find_Local
     (The_Map : Local_Map; Name : String; Index : out Positive) return Boolean;

   function Find_Local
     (The_Map    : Local_Map;
      Name       : String;
      Index      : out Positive;
      Value_Type : out Lovelace_Types.Lovelace_Type) return Boolean;

   function Find_Symbol
     (Callee_Name  : String;
      Symbols      : Flat_Symbol_Vectors.Vector;
      Actual_Types : Actual_Type_Vectors.Vector;
      Target_Index : out Positive;
      Callee_Ast   : out Ast.Subroutine) return Boolean;

   function Formals_Match
     (The_Subroutine : Ast.Subroutine;
      Actual_Types   : Actual_Type_Vectors.Vector) return Boolean;

   function If_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;
   --  Join then / elsif / else arm types for an If_Expression.

   function Lower_Between_Expression
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit Y <= X and X <= Z as two Le_S_I32 plus And_I32.

   function Lower_Binary_Expression
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit left, right, then the binary arithmetic / comparison / boolean opcode.

   function Lower_Call
     (The_Call       : Ast.Call_Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Elsif_Expr_From
     (Elsifs         : Ast.Elsif_Expression_Sequence;
      From_Index     : Positive;
      Else_Arm       : Ast.Expression;
      Opening        : Lovelace.Lir.Opcodes.Opcode;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Nest elsif value arms From_Index .. Length as valued if/else-of-if ending in Else_Arm.

   function Lower_Elsif_From
     (Elsifs         : Ast.Elsif_Sequence;
      From_Index     : Positive;
      Has_Else_Arm   : Boolean;
      Else_Arm       : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Nest elsif From_Index .. Length as if/else-of-if; optional final else.

   function Lower_Expression
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_If_Expression
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit valued If_Result_*, then arm, Else_Result + elsif nest / else, End_If_Result.

   function Lower_If_Statement
     (The_Statement  : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit condition, If_I32, then arm, optional Else_Branch + elsif nest / else, End_If.

   function Result_If_Opening
     (Arm_Type  : Lovelace_Types.Lovelace_Type;
      Operation : out Lovelace.Lir.Opcodes.Opcode) return Boolean;
   --  True when Arm_Type lowers to If_Result_I32 / F32 / F64; sets Operation.

   function Lower_Intrinsic_Subroutine
     (Symbol         : Flat_Symbol;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Literal_Expression
     (The_Expression : Ast.Expression;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit Constant_I32 for Boolean_Literal / Integer_Literal.

   function Lower_Native_Subroutine
     (Symbol         : Flat_Symbol;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Short_Circuit_Binary
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit left, And_Then_I32/Or_Else_I32, right, End_Short_Circuit.

   function Lower_Source_Subroutine
     (Symbol         : Flat_Symbol;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Statement
     (The_Statement  : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Lower one statement (call, assignment, nested block, or if).

   function Lower_Statement_Body
     (The_Body       : Ast.Block;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Unary_Expression
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit unary + (noop) or unary - as 0 - operand.

   function Lower_Symbol
     (Units      : Unit_Graph.Compilation_Set;
      Symbols    : Flat_Symbol_Vectors.Vector;
      Symbol     : Flat_Symbol;
      Lir_Module : in out Lovelace.Lir.Modules.Module) return Generate_Result;

   function Lower_Symbol_Flags
     (Symbol         : Flat_Symbol;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Map_Flags
     (Flags : Ast.Subroutine_Flags)
      return Lovelace.Lir.Subroutines.Subroutine_Flags;

   function Map_Parameters
     (Parameters : Ast.Parameter_Sequence)
      return Lovelace.Lir.Types.Parameter_Sequence;

   function Map_Value_Type
     (The_Type : Lovelace.Compiler.Types.Type_Expression)
      return Lovelace.Lir.Types.Value_Type;

   --  Prefer absolute Source_Path from the compilation set; else AST filename.
   function Origin_Filename
     (Unit : Unit_Graph.Loaded_Unit; Fallback : Source.Filename_Option)
      return Source.Filename_Option;

   procedure Pop_Scope (The_Map : in out Local_Map);

   procedure Push_Scope (The_Map : in out Local_Map);

   function Split_Callee
     (Callee_Name    : String;
      Module_Prefix  : out Ada.Strings.Unbounded.Unbounded_String;
      Procedure_Name : out Ada.Strings.Unbounded.Unbounded_String)
      return Boolean;

   --  Resolved version of the unit named Module_Name in Units, else the default.
   function Success return Generate_Result;

   function Unary_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;
   --  Result type of a Unary_Expression (+ / - / not).

   function Unit_Version
     (Units : Unit_Graph.Compilation_Set; Module_Name : String) return String;

   function Validate_Module
     (Lir_Module : Lovelace.Lir.Modules.Module; Root_Unit : Ast.Module)
      return Generate_Result;

   function Actual_At
     (Sequence : Actual_Type_Vectors.Vector; Index : Positive)
      return Lovelace_Types.Lovelace_Type is
   begin
      return Sequence.Element (Index);
   end Actual_At;

   procedure Add_Dependencies
     (Lir_Module : in out Lovelace.Lir.Modules.Module;
      Units      : Unit_Graph.Compilation_Set;
      Root_Unit  : Ast.Module)
   is
      Dependencies : constant Ast.Using_Sequence :=
        Collect_Unique_Dependencies (Root_Unit);
   begin
      for Index in 1 .. Ast.Length (Dependencies) loop
         declare
            The_Import : constant Ast.Using_Declaration :=
              Ast.Element (Dependencies, Index);
         begin
            Lovelace.Lir.Modules.Append_Dependency
              (Lir_Module,
               Ada.Strings.Unbounded.To_String (The_Import.Module_Name),
               Unit_Version
                 (Units,
                  Ada.Strings.Unbounded.To_String (The_Import.Module_Name)));
         end;
      end loop;
   end Add_Dependencies;

   procedure Append_Arithmetic_Opcode
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operator       : Ast.Binary_Operator) is
   begin
      case Operator is
         when Ast.Add       =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Add_I32));

         when Ast.Subtract  =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Sub_I32));

         when Ast.Multiply  =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Mul_I32));

         when Ast.Divide    =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Div_S_I32));

         when Ast.Modulo    =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Mod_I32));

         when Ast.Remainder =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Rem_S_I32));

         when others        =>
            null;
      end case;
   end Append_Arithmetic_Opcode;

   procedure Append_Binary_Opcode
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operator       : Ast.Binary_Operator) is
   begin
      case Operator is
         when Ast.Add
            | Ast.Subtract
            | Ast.Multiply
            | Ast.Divide
            | Ast.Modulo
            | Ast.Remainder                              =>
            Append_Arithmetic_Opcode (Lir_Subroutine, Operator);

         when Ast.Equal
            | Ast.Not_Equal
            | Ast.Less
            | Ast.Less_Equal
            | Ast.Greater
            | Ast.Greater_Equal
            | Ast.Spaceship                              =>
            Append_Compare_Opcode (Lir_Subroutine, Operator);

         when Ast.Logical_And | Ast.Logical_Or           =>
            Append_Boolean_Opcode (Lir_Subroutine, Operator);

         when Ast.Logical_And_Then | Ast.Logical_Or_Else =>
            null; --  Emitted by Lower_Short_Circuit_Binary.
      end case;
   end Append_Binary_Opcode;

   procedure Append_Boolean_Opcode
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operator       : Ast.Binary_Operator) is
   begin
      case Operator is
         when Ast.Logical_And =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.And_I32));

         when Ast.Logical_Or  =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Or_I32));

         when others          =>
            null;
      end case;
   end Append_Boolean_Opcode;

   procedure Append_Compare_Opcode
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operator       : Ast.Binary_Operator) is
   begin
      case Operator is
         when Ast.Equal         =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Eq_I32));

         when Ast.Not_Equal     =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Ne_I32));

         when Ast.Less          =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Lt_S_I32));

         when Ast.Less_Equal    =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Le_S_I32));

         when Ast.Greater       =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Gt_S_I32));

         when Ast.Greater_Equal =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Ge_S_I32));

         when Ast.Spaceship     =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation => Lovelace.Lir.Opcodes.Spaceship_I32));

         when others            =>
            null;
      end case;
   end Append_Compare_Opcode;

   procedure Append_Opening_Result_If
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Opening        : Lovelace.Lir.Opcodes.Opcode) is
   begin
      case Opening is
         when Lovelace.Lir.Opcodes.If_Result_I32 =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation => Lovelace.Lir.Opcodes.If_Result_I32));

         when Lovelace.Lir.Opcodes.If_Result_F32 =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation => Lovelace.Lir.Opcodes.If_Result_F32));

         when Lovelace.Lir.Opcodes.If_Result_F64 =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation => Lovelace.Lir.Opcodes.If_Result_F64));

         when others                             =>
            null;
      end case;
   end Append_Opening_Result_If;

   procedure Append_Usings_From_Block
     (The_Block : Ast.Block; Into : in out Ast.Using_Sequence)
   is
      Block_Usings : constant Ast.Using_Sequence := Ast.Usings (The_Block);
      Statements   : constant Ast.Statement_Sequence :=
        Ast.Statements (The_Block);
   begin
      for Index in 1 .. Ast.Length (Block_Usings) loop
         Ast.Append (Into, Ast.Element (Block_Usings, Index));
      end loop;

      for Index in 1 .. Ast.Length (Statements) loop
         Append_Usings_From_Statement (Ast.Element (Statements, Index), Into);
      end loop;
   end Append_Usings_From_Block;

   procedure Append_Usings_From_Statement
     (The_Statement : Ast.Statement; Into : in out Ast.Using_Sequence)
   is
      Elsifs : Ast.Elsif_Sequence;
   begin
      case Ast.Kind (The_Statement) is
         when Ast.Nested_Block          =>
            Append_Usings_From_Block (Ast.Block_Of (The_Statement), Into);

         when Ast.If_Statement          =>
            Append_Usings_From_Statement (Ast.Then_Body (The_Statement), Into);
            Elsifs := Ast.Elsifs (The_Statement);
            for Index in 1 .. Ast.Length (Elsifs) loop
               Append_Usings_From_Statement
                 (Ast.Elsif_Body (Elsifs, Index), Into);
            end loop;
            if Ast.Has_Else (The_Statement) then
               Append_Usings_From_Statement
                 (Ast.Else_Body (The_Statement), Into);
            end if;

         when Ast.Call | Ast.Assignment =>
            null;
      end case;
   end Append_Usings_From_Statement;

   function Binary_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type is
   begin
      case The_Expression.Binary_Op is
         when Ast.Add
            | Ast.Subtract
            | Ast.Multiply
            | Ast.Divide
            | Ast.Modulo
            | Ast.Remainder       =>
            return Expression_Type (The_Expression.Left.all, Locals);

         when Ast.Spaceship       =>
            return
              From_Expression
                (Lovelace.Compiler.Types.Integer_Type
                   (Lovelace.Compiler.Types.Signed,
                    Lovelace.Compiler.Types.Bits_8));

         when Ast.Equal
            | Ast.Not_Equal
            | Ast.Less
            | Ast.Less_Equal
            | Ast.Greater
            | Ast.Greater_Equal
            | Ast.Logical_And
            | Ast.Logical_Or
            | Ast.Logical_And_Then
            | Ast.Logical_Or_Else =>
            return Lovelace_Types.Boolean_Type;
      end case;
   end Binary_Expression_Type;

   procedure Bind_Local
     (The_Map    : in out Local_Map;
      Name       : String;
      Index      : Positive;
      Value_Type : Lovelace_Types.Lovelace_Type)
   is
      Last_Index : constant Positive := The_Map.Scopes.Last_Index;
      Frame      : Binding_Vectors.Vector :=
        The_Map.Scopes.Element (Last_Index);
   begin
      Frame.Append
        (Local_Binding'
           (Name       => Ada.Strings.Unbounded.To_Unbounded_String (Name),
            Index      => Index,
            Value_Type => Value_Type));
      The_Map.Scopes.Replace_Element (Last_Index, Frame);
   end Bind_Local;

   function Build_Symbols
     (Units : Unit_Graph.Compilation_Set) return Flat_Symbol_Vectors.Vector
   is
      Symbols : Flat_Symbol_Vectors.Vector;
   begin
      for Unit_Index in 1 .. Natural (Units.Length) loop
         declare
            Loaded : constant Unit_Graph.Loaded_Unit :=
              Units.Element (Unit_Index);
         begin
            for Local_Index in 1 .. Ast.Subroutine_Count (Loaded.The_Module)
            loop
               declare
                  Ast_Sub   : constant Ast.Subroutine :=
                    Ast.Get_Subroutine (Loaded.The_Module, Local_Index);
                  Proc_Name : constant String := Ast.Name (Ast_Sub);
                  Mod_Name  : constant String := Ast.Name (Loaded.The_Module);
               begin
                  --  Always Module.Proc (overloads share a name); Call targets are by index.
                  Symbols.Append
                    (Flat_Symbol'
                       (Unit_Index     => Unit_Index,
                        Local_Index    => Local_Index,
                        Module_Name    =>
                          Ada.Strings.Unbounded.To_Unbounded_String (Mod_Name),
                        Procedure_Name =>
                          Ada.Strings.Unbounded.To_Unbounded_String
                            (Proc_Name),
                        Lir_Name       =>
                          Ada.Strings.Unbounded.To_Unbounded_String
                            (Mod_Name & "." & Proc_Name),
                        Exported       =>
                          Ast.Has_Export (Ast.Get_Flags (Ast_Sub)),
                        The_Subroutine => Ast_Sub));
               end;
            end loop;
         end;
      end loop;

      return Symbols;
   end Build_Symbols;

   function Collect_Unique_Dependencies
     (The_Module : Ast.Module) return Ast.Using_Sequence
   is
      All_Usings : Ast.Using_Sequence := Ast.Empty_Using_Sequence;
      Result     : Ast.Using_Sequence := Ast.Empty_Using_Sequence;
   begin
      for Index in 1 .. Ast.Using_Count (The_Module) loop
         Ast.Append (All_Usings, Ast.Get_Using (The_Module, Index));
      end loop;

      for Sub_Index in 1 .. Ast.Subroutine_Count (The_Module) loop
         Append_Usings_From_Block
           (Ast.Get_Body (Ast.Get_Subroutine (The_Module, Sub_Index)),
            All_Usings);
      end loop;

      for Index in 1 .. Ast.Length (All_Usings) loop
         declare
            Candidate : constant Ast.Using_Declaration :=
              Ast.Element (All_Usings, Index);
            Seen      : Boolean := False;
         begin
            for Prior in 1 .. Ast.Length (Result) loop
               declare
                  Prior_Using : constant Ast.Using_Declaration :=
                    Ast_Element (Result, Prior);
               begin
                  if Prior_Using.Module_Name = Candidate.Module_Name then
                     Seen := True;
                     exit;
                  end if;
               end;
            end loop;

            if not Seen then
               Ast.Append (Result, Candidate);
            end if;
         end;
      end loop;

      return Result;
   end Collect_Unique_Dependencies;

   function Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type
   is
      Lexeme : constant String :=
        Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
   begin
      case The_Expression.Kind is
         when Ast.Boolean_Literal | Ast.Integer_Literal =>
            declare
               Typed : constant Typecheck.Type_Result :=
                 Typecheck.Type_Of_Literal (The_Expression);
            begin
               case Typed.Ok is
                  when True  =>
                     return Typed.The_Type;

                  when False =>
                     return Lovelace_Types.Unknown_Type;
               end case;
            end;

         when Ast.Name_Reference                        =>
            declare
               Slot       : Positive;
               Value_Type : Lovelace_Types.Lovelace_Type;
            begin
               if Find_Local (Locals, Lexeme, Slot, Value_Type) then
                  return Value_Type;
               end if;
               return Lovelace_Types.Unknown_Type;
            end;

         when Ast.Group_Expression                      =>
            return Expression_Type (The_Expression.Operand.all, Locals);

         when Ast.Unary_Expression                      =>
            return Unary_Expression_Type (The_Expression, Locals);

         when Ast.Binary_Expression                     =>
            return Binary_Expression_Type (The_Expression, Locals);

         when Ast.Between_Expression                    =>
            return Lovelace_Types.Boolean_Type;

         when Ast.If_Expression                         =>
            return If_Expression_Type (The_Expression, Locals);

         when Ast.Cast_Expression                       =>
            return Lovelace_Types.From_Expression (The_Expression.Target_Type);
      end case;
   end Expression_Type;

   function Failure
     (Code   : Ir_Generator_Error_Code;
      Span   : Source.Source_Span;
      Detail : String) return Generate_Result is
   begin
      return
        (Ok    => False,
         Error =>
           (Code   => Code,
            Span   => Span,
            Detail => Ada.Strings.Unbounded.To_Unbounded_String (Detail)));
   end Failure;

   function Find_Local
     (The_Map : Local_Map; Name : String; Index : out Positive) return Boolean
   is
      Value_Type : Lovelace_Types.Lovelace_Type;
   begin
      return Find_Local (The_Map, Name, Index, Value_Type);
   end Find_Local;

   function Find_Local
     (The_Map    : Local_Map;
      Name       : String;
      Index      : out Positive;
      Value_Type : out Lovelace_Types.Lovelace_Type) return Boolean is
   begin
      Index := 1;
      Value_Type := Lovelace_Types.Unknown_Type;
      for Scope_Index in reverse 1 .. Natural (The_Map.Scopes.Length) loop
         declare
            Frame : constant Binding_Vectors.Vector :=
              The_Map.Scopes.Element (Scope_Index);
         begin
            for Binding_Index in reverse 1 .. Natural (Frame.Length) loop
               declare
                  Binding : constant Local_Binding :=
                    Frame.Element (Binding_Index);
               begin
                  if Ada.Strings.Unbounded.To_String (Binding.Name) = Name then
                     Index := Binding.Index;
                     Value_Type := Binding.Value_Type;
                     return True;
                  end if;
               end;
            end loop;
         end;
      end loop;

      return False;
   end Find_Local;

   function Find_Symbol
     (Callee_Name  : String;
      Symbols      : Flat_Symbol_Vectors.Vector;
      Actual_Types : Actual_Type_Vectors.Vector;
      Target_Index : out Positive;
      Callee_Ast   : out Ast.Subroutine) return Boolean
   is
      Module_Prefix  : Ada.Strings.Unbounded.Unbounded_String;
      Procedure_Name : Ada.Strings.Unbounded.Unbounded_String;
      Match_Count    : Natural := 0;
   begin
      Target_Index := 1;
      if not Split_Callee (Callee_Name, Module_Prefix, Procedure_Name) then
         return False;
      end if;

      for Index in 1 .. Natural (Symbols.Length) loop
         declare
            Symbol : constant Flat_Symbol := Symbols.Element (Index);
         begin
            if Symbol.Module_Name = Module_Prefix
              and then Symbol.Procedure_Name = Procedure_Name
              and then Formals_Match (Symbol.The_Subroutine, Actual_Types)
            then
               Match_Count := Match_Count + 1;
               Target_Index := Index;
               Callee_Ast := Symbol.The_Subroutine;
            end if;
         end;
      end loop;

      return Match_Count = 1;
   end Find_Symbol;

   function Formals_Match
     (The_Subroutine : Ast.Subroutine;
      Actual_Types   : Actual_Type_Vectors.Vector) return Boolean
   is
      Formals : constant Ast.Parameter_Sequence :=
        Ast.Parameters (The_Subroutine);
   begin
      if Ast.Length (Formals) /= Natural (Actual_Types.Length) then
         return False;
      end if;

      for Index in 1 .. Ast.Length (Formals) loop
         declare
            Formal_Param : constant Ast.Parameter :=
              Ast_Parameter_Element (Formals, Index);
            Formal_Type  : constant Lovelace_Types.Lovelace_Type :=
              From_Expression (Formal_Param.Parameter_Type);
            Actual_Type  : constant Lovelace_Types.Lovelace_Type :=
              Actual_At (Actual_Types, Index);
         begin
            if not Typecheck.Is_Assignable (Formal_Type, Actual_Type) then
               return False;
            end if;
         end;
      end loop;

      return True;
   end Formals_Match;

   function Generate (The_Module : Ast.Module) return Generate_Result is
      Units : Unit_Graph.Compilation_Set;
   begin
      Units.Append
        (Unit_Graph.Loaded_Unit'
           (The_Module  => The_Module,
            Source_Path => Ada.Strings.Unbounded.Null_Unbounded_String,
            Source_Text => Ada.Strings.Unbounded.Null_Unbounded_String,
            Version     =>
              Ada.Strings.Unbounded.To_Unbounded_String
                (if Ast.Has_Version_Attribute (The_Module)
                 then Ast.Version_Attribute (The_Module)
                 else Lovelace.Lir.Modules.Default_Module_Version)));
      return Generate (Units);
   end Generate;

   function Generate
     (Units : Unit_Graph.Compilation_Set) return Generate_Result
   is
      Symbols    : Flat_Symbol_Vectors.Vector;
      Root_Unit  : Ast.Module;
      Lir_Module : Lovelace.Lir.Modules.Module;
   begin
      if Natural (Units.Length) = 0 then
         return
           Failure
             (Internal_Error,
              (First => (Byte_Index => 1, Line => 1, Column => 1),
               Last  => (Byte_Index => 1, Line => 1, Column => 1)),
              "empty compilation set");
      end if;

      declare
         First_Unit : constant Unit_Graph.Loaded_Unit := Unit_At (Units, 1);
      begin
         Root_Unit := First_Unit.The_Module;
         Lir_Module := Lovelace.Lir.Modules.Create (Ast.Name (Root_Unit));
         Lovelace.Lir.Modules.Set_Module_Version
           (Lir_Module, Unit_Version (Units, Ast.Name (Root_Unit)));
         Lovelace.Lir.Modules.Set_Origin
           (Lir_Module,
            (Name_Span => Ast.Name_Span (Root_Unit),
             Span      => Ast.Span (Root_Unit),
             Filename  =>
               Origin_Filename (First_Unit, Ast.Filename (Root_Unit))));
      end;

      Add_Dependencies (Lir_Module, Units, Root_Unit);
      Symbols := Build_Symbols (Units);

      for Symbol_Index in 1 .. Natural (Symbols.Length) loop
         declare
            Symbol_Result : constant Generate_Result :=
              Lower_Symbol
                (Units      => Units,
                 Symbols    => Symbols,
                 Symbol     => Symbols.Element (Symbol_Index),
                 Lir_Module => Lir_Module);
         begin
            if not Symbol_Result.Ok then
               return Symbol_Result;
            end if;
         end;
      end loop;

      return Validate_Module (Lir_Module, Root_Unit);
   end Generate;

   function If_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type
   is
      Join    : Lovelace_Types.Lovelace_Type :=
        Expression_Type (The_Expression.Operand.all, Locals);
      Arm     : Lovelace_Types.Lovelace_Type;
      Outcome : Typecheck.Type_Result;
      Elsifs  : constant Ast.Elsif_Expression_Sequence :=
        The_Expression.Elsifs;
   begin
      for Index in 1 .. Ast.Length (Elsifs) loop
         Arm :=
           Expression_Type (Ast.Elsif_Expression_Then (Elsifs, Index), Locals);
         Outcome := Typecheck.Check_Join (Join, Arm);
         if not Outcome.Ok then
            return Lovelace_Types.Unknown_Type;
         end if;
         Join := Outcome.The_Type;
      end loop;

      Arm := Expression_Type (The_Expression.Right.all, Locals);
      Outcome := Typecheck.Check_Join (Join, Arm);
      if not Outcome.Ok then
         return Lovelace_Types.Unknown_Type;
      end if;
      return Outcome.The_Type;
   end If_Expression_Type;

   function Lower_Between_Expression
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      --  Y <= X and X <= Z  (Operand=Low, Left=Value, Right=High)
      Low_Result : constant Generate_Result :=
        Lower_Expression (The_Expression.Operand.all, Locals, Lir_Subroutine);
   begin
      if not Low_Result.Ok then
         return Low_Result;
      end if;

      declare
         Value_Result : constant Generate_Result :=
           Lower_Expression (The_Expression.Left.all, Locals, Lir_Subroutine);
      begin
         if not Value_Result.Ok then
            return Value_Result;
         end if;
      end;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Le_S_I32));

      declare
         Value_Result : constant Generate_Result :=
           Lower_Expression (The_Expression.Left.all, Locals, Lir_Subroutine);
      begin
         if not Value_Result.Ok then
            return Value_Result;
         end if;
      end;

      declare
         High_Result : constant Generate_Result :=
           Lower_Expression (The_Expression.Right.all, Locals, Lir_Subroutine);
      begin
         if not High_Result.Ok then
            return High_Result;
         end if;
      end;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Le_S_I32));
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.And_I32));
      return (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
   end Lower_Between_Expression;

   function Lower_Binary_Expression
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result is
   begin
      case The_Expression.Binary_Op is
         when Ast.Logical_And_Then | Ast.Logical_Or_Else =>
            return
              Lower_Short_Circuit_Binary
                (The_Expression, Locals, Lir_Subroutine);

         when others                                     =>
            declare
               Left_Result : constant Generate_Result :=
                 Lower_Expression
                   (The_Expression.Left.all, Locals, Lir_Subroutine);
            begin
               if not Left_Result.Ok then
                  return Left_Result;
               end if;

               declare
                  Right_Result : constant Generate_Result :=
                    Lower_Expression
                      (The_Expression.Right.all, Locals, Lir_Subroutine);
               begin
                  if not Right_Result.Ok then
                     return Right_Result;
                  end if;
               end;

               Append_Binary_Opcode (Lir_Subroutine, The_Expression.Binary_Op);
               return
                 (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
            end;
      end case;
   end Lower_Binary_Expression;

   function Lower_Call
     (The_Call       : Ast.Call_Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Callee_Text  : constant String :=
        Ada.Strings.Unbounded.To_String (The_Call.Callee_Name);
      Actual_Types : Actual_Type_Vectors.Vector;
      Target_Index : Positive;
      Callee_Ast   : Ast.Subroutine;
   begin
      for Arg_Index in 1 .. Ast.Length (The_Call.Arguments) loop
         Actual_Types.Append
           (Expression_Type
              (Ast.Element (The_Call.Arguments, Arg_Index), Locals));
      end loop;

      --  Semantics already resolved and typed this call; the lookup recovers the flat overload index.
      if not Find_Symbol
               (Callee_Text, Symbols, Actual_Types, Target_Index, Callee_Ast)
      then
         return
           Failure
             (Internal_Error,
              The_Call.Name_Span,
              "call '"
              & Callee_Text
              & "' was not resolved by semantic analysis");
      end if;
      pragma Unreferenced (Callee_Ast);

      for Arg_Index in 1 .. Ast.Length (The_Call.Arguments) loop
         declare
            Arg_Result : constant Generate_Result :=
              Lower_Expression
                (Ast.Element (The_Call.Arguments, Arg_Index),
                 Locals,
                 Lir_Subroutine);
         begin
            case Arg_Result.Ok is
               when False =>
                  return Arg_Result;

               when True  =>
                  null;
            end case;
         end;
      end loop;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation    => Lovelace.Lir.Opcodes.Call,
          Target_Index => Interfaces.Unsigned_32 (Target_Index)));
      return (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
   end Lower_Call;

   function Lower_Elsif_Expr_From
     (Elsifs         : Ast.Elsif_Expression_Sequence;
      From_Index     : Positive;
      Else_Arm       : Ast.Expression;
      Opening        : Lovelace.Lir.Opcodes.Opcode;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Cond_Result : constant Generate_Result :=
        Lower_Expression
          (Ast.Elsif_Expression_Condition (Elsifs, From_Index),
           Locals,
           Lir_Subroutine);
      Then_Result : Generate_Result;
      Tail_Result : Generate_Result;
   begin
      if not Cond_Result.Ok then
         return Cond_Result;
      end if;

      Append_Opening_Result_If (Lir_Subroutine, Opening);

      Then_Result :=
        Lower_Expression
          (Ast.Elsif_Expression_Then (Elsifs, From_Index),
           Locals,
           Lir_Subroutine);
      if not Then_Result.Ok then
         return Then_Result;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Else_Result));

      if From_Index < Ast.Length (Elsifs) then
         Tail_Result :=
           Lower_Elsif_Expr_From
             (Elsifs,
              From_Index + 1,
              Else_Arm,
              Opening,
              Locals,
              Lir_Subroutine);
      else
         Tail_Result := Lower_Expression (Else_Arm, Locals, Lir_Subroutine);
      end if;
      if not Tail_Result.Ok then
         return Tail_Result;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.End_If_Result));
      return (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
   end Lower_Elsif_Expr_From;

   function Lower_Elsif_From
     (Elsifs         : Ast.Elsif_Sequence;
      From_Index     : Positive;
      Has_Else_Arm   : Boolean;
      Else_Arm       : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Cond_Result : constant Generate_Result :=
        Lower_Expression
          (Ast.Elsif_Condition (Elsifs, From_Index), Locals, Lir_Subroutine);
      Body_Result : Generate_Result;
      Tail_Result : Generate_Result;
   begin
      if not Cond_Result.Ok then
         return Cond_Result;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.If_I32));

      Body_Result :=
        Lower_Statement
          (Ast.Elsif_Body (Elsifs, From_Index),
           Symbols,
           Locals,
           Lir_Subroutine);
      if not Body_Result.Ok then
         return Body_Result;
      end if;

      if From_Index < Ast.Length (Elsifs) or else Has_Else_Arm then
         Lovelace.Lir.Subroutines.Append_Instruction
           (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Else_Branch));
         if From_Index < Ast.Length (Elsifs) then
            Tail_Result :=
              Lower_Elsif_From
                (Elsifs,
                 From_Index + 1,
                 Has_Else_Arm,
                 Else_Arm,
                 Symbols,
                 Locals,
                 Lir_Subroutine);
         else
            Tail_Result :=
              Lower_Statement (Else_Arm, Symbols, Locals, Lir_Subroutine);
         end if;
         if not Tail_Result.Ok then
            return Tail_Result;
         end if;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.End_If));
      return (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
   end Lower_Elsif_From;

   function Lower_Expression
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Lexeme : constant String :=
        Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
   begin
      case The_Expression.Kind is
         when Ast.Boolean_Literal | Ast.Integer_Literal =>
            return Lower_Literal_Expression (The_Expression, Lir_Subroutine);

         when Ast.Name_Reference     =>
            declare
               Slot : Positive;
            begin
               if not Find_Local (Locals, Lexeme, Slot) then
                  return
                    Failure
                      (Internal_Error,
                       The_Expression.Span,
                       "identifier '"
                       & Lexeme
                       & "' was not resolved by semantic analysis");
               end if;

               Lovelace.Lir.Subroutines.Append_Instruction
                 (Lir_Subroutine,
                  (Operation   => Lovelace.Lir.Opcodes.Local_Get,
                   Local_Index => Interfaces.Unsigned_32 (Slot)));
               return
                 (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
            end;

         when Ast.Group_Expression   =>
            return
              Lower_Expression
                (The_Expression.Operand.all, Locals, Lir_Subroutine);

         when Ast.Unary_Expression   =>
            return
              Lower_Unary_Expression (The_Expression, Locals, Lir_Subroutine);

         when Ast.Binary_Expression  =>
            return
              Lower_Binary_Expression (The_Expression, Locals, Lir_Subroutine);

         when Ast.Between_Expression =>
            return
              Lower_Between_Expression
                (The_Expression, Locals, Lir_Subroutine);

         when Ast.If_Expression      =>
            return
              Lower_If_Expression (The_Expression, Locals, Lir_Subroutine);

         when Ast.Cast_Expression    =>
            return
              Failure
                (Internal_Error,
                 The_Expression.Span,
                 "cast expression lowering is not implemented yet");
      end case;
   end Lower_Expression;

   function Lower_If_Expression
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Elsifs      : constant Ast.Elsif_Expression_Sequence :=
        The_Expression.Elsifs;
      Join_Type   : constant Lovelace_Types.Lovelace_Type :=
        Expression_Type (The_Expression, Locals);
      Opening     : Lovelace.Lir.Opcodes.Opcode;
      Cond_Result : Generate_Result;
      Then_Result : Generate_Result;
      Tail_Result : Generate_Result;
   begin
      if not Result_If_Opening (Join_Type, Opening) then
         return
           Failure
             (Internal_Error,
              The_Expression.Span,
              "if-expression result type has no LIR valued-if opcode");
      end if;

      Cond_Result :=
        Lower_Expression (The_Expression.Left.all, Locals, Lir_Subroutine);
      if not Cond_Result.Ok then
         return Cond_Result;
      end if;

      Append_Opening_Result_If (Lir_Subroutine, Opening);

      Then_Result :=
        Lower_Expression (The_Expression.Operand.all, Locals, Lir_Subroutine);
      if not Then_Result.Ok then
         return Then_Result;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Else_Result));

      if Ast.Length (Elsifs) > 0 then
         Tail_Result :=
           Lower_Elsif_Expr_From
             (Elsifs,
              1,
              The_Expression.Right.all,
              Opening,
              Locals,
              Lir_Subroutine);
      else
         Tail_Result :=
           Lower_Expression (The_Expression.Right.all, Locals, Lir_Subroutine);
      end if;
      if not Tail_Result.Ok then
         return Tail_Result;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.End_If_Result));
      return (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
   end Lower_If_Expression;

   function Lower_If_Statement
     (The_Statement  : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Elsifs      : constant Ast.Elsif_Sequence := Ast.Elsifs (The_Statement);
      Cond_Result : constant Generate_Result :=
        Lower_Expression
          (Ast.If_Condition (The_Statement), Locals, Lir_Subroutine);
      Then_Result : Generate_Result;
      Tail_Result : Generate_Result;
   begin
      if not Cond_Result.Ok then
         return Cond_Result;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.If_I32));

      Then_Result :=
        Lower_Statement
          (Ast.Then_Body (The_Statement), Symbols, Locals, Lir_Subroutine);
      if not Then_Result.Ok then
         return Then_Result;
      end if;

      if Ast.Length (Elsifs) > 0 or else Ast.Has_Else (The_Statement) then
         Lovelace.Lir.Subroutines.Append_Instruction
           (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Else_Branch));
         if Ast.Length (Elsifs) > 0 then
            if Ast.Has_Else (The_Statement) then
               Tail_Result :=
                 Lower_Elsif_From
                   (Elsifs,
                    1,
                    True,
                    Ast.Else_Body (The_Statement),
                    Symbols,
                    Locals,
                    Lir_Subroutine);
            else
               declare
                  No_Else : Ast.Statement;
               begin
                  Tail_Result :=
                    Lower_Elsif_From
                      (Elsifs,
                       1,
                       False,
                       No_Else,
                       Symbols,
                       Locals,
                       Lir_Subroutine);
               end;
            end if;
         else
            Tail_Result :=
              Lower_Statement
                (Ast.Else_Body (The_Statement),
                 Symbols,
                 Locals,
                 Lir_Subroutine);
         end if;
         if not Tail_Result.Ok then
            return Tail_Result;
         end if;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.End_If));
      return (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
   end Lower_If_Statement;

   function Lower_Intrinsic_Subroutine
     (Symbol         : Flat_Symbol;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Matched    : constant Intrinsics.Intrinsic_Kind_Option :=
        Intrinsics.Match_Intrinsic
          (Ada.Strings.Unbounded.To_String (Symbol.Module_Name),
           Symbol.The_Subroutine);
      The_Native : constant Ast.Native_Binding_Option :=
        Native_Of (Symbol.The_Subroutine);
   begin
      if The_Native.Present then
         return
           Failure
             (Internal_Error,
              Ast.Name_Span (Symbol.The_Subroutine),
              "intrinsic procedure must not carry a native binding");
      end if;

      if not Matched.Present then
         return
           Failure
             (Unknown_Intrinsic,
              Ast.Name_Span (Symbol.The_Subroutine),
              "unknown @intrinsic signature for procedure '"
              & Ada.Strings.Unbounded.To_String (Symbol.Procedure_Name)
              & "'");
      end if;

      Lovelace.Lir.Subroutines.Set_Intrinsic (Lir_Subroutine);
      return Success;
   end Lower_Intrinsic_Subroutine;

   function Lower_Literal_Expression
     (The_Expression : Ast.Expression;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Lexeme : constant String :=
        Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
   begin
      case The_Expression.Kind is
         when Ast.Boolean_Literal =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation     => Lovelace.Lir.Opcodes.Constant_I32,
                Immediate_I32 => (if Lexeme = "true" then 1 else 0)));
            return
              (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));

         when Ast.Integer_Literal =>
            declare
               Evaluated : constant Literals.Integer_32_Results.Result :=
                 Literals.To_Integer_32 (Lexeme);
            begin
               case Evaluated.Ok is
                  when False =>
                     return
                       Failure
                         (Internal_Error,
                          The_Expression.Span,
                          "integer literal rejected by semantic analysis: "
                          & Ada.Strings.Unbounded.To_String
                              (Evaluated.Error.Detail));

                  when True  =>
                     Lovelace.Lir.Subroutines.Append_Instruction
                       (Lir_Subroutine,
                        (Operation     => Lovelace.Lir.Opcodes.Constant_I32,
                         Immediate_I32 => Evaluated.Value));
                     return
                       (Ok         => True,
                        The_Module => Lovelace.Lir.Modules.Create (""));
               end case;
            end;

         when others              =>
            return
              Failure
                (Internal_Error,
                 The_Expression.Span,
                 "Lower_Literal_Expression expects a boolean or integer literal");
      end case;
   end Lower_Literal_Expression;

   function Lower_Native_Subroutine
     (Symbol         : Flat_Symbol;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Ast_Native : constant Ast.Native_Binding_Option :=
        Ast.Native (Symbol.The_Subroutine);
   begin
      if not Ast_Native.Present then
         return
           Failure
             (Internal_Error,
              Ast.Name_Span (Symbol.The_Subroutine),
              "native flag without binding on procedure '"
              & Ada.Strings.Unbounded.To_String (Symbol.Procedure_Name)
              & "'");
      end if;

      Lovelace.Lir.Subroutines.Set_Native_Binding
        (Lir_Subroutine,
         Ada.Strings.Unbounded.To_String (Ast_Native.Value.Library),
         Ada.Strings.Unbounded.To_String (Ast_Native.Value.Function_Name));
      return Success;
   end Lower_Native_Subroutine;

   function Lower_Short_Circuit_Binary
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Left_Result : constant Generate_Result :=
        Lower_Expression (The_Expression.Left.all, Locals, Lir_Subroutine);
   begin
      if not Left_Result.Ok then
         return Left_Result;
      end if;

      case The_Expression.Binary_Op is
         when Ast.Logical_And_Then =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation => Lovelace.Lir.Opcodes.And_Then_I32));

         when Ast.Logical_Or_Else  =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation => Lovelace.Lir.Opcodes.Or_Else_I32));

         when others               =>
            null;
      end case;

      declare
         Right_Result : constant Generate_Result :=
           Lower_Expression (The_Expression.Right.all, Locals, Lir_Subroutine);
      begin
         if not Right_Result.Ok then
            return Right_Result;
         end if;
      end;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation => Lovelace.Lir.Opcodes.End_Short_Circuit));
      return (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
   end Lower_Short_Circuit_Binary;

   function Lower_Source_Subroutine
     (Symbol         : Flat_Symbol;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Locals      : Local_Map;
      Ast_Params  : constant Ast.Parameter_Sequence :=
        Ast.Parameters (Symbol.The_Subroutine);
      Param_Count : constant Natural := Ast.Length (Ast_Params);
      The_Native  : constant Ast.Native_Binding_Option :=
        Native_Of (Symbol.The_Subroutine);
   begin
      if The_Native.Present then
         return
           Failure
             (Internal_Error,
              Ast.Name_Span (Symbol.The_Subroutine),
              "native binding without flag on procedure '"
              & Ada.Strings.Unbounded.To_String (Symbol.Procedure_Name)
              & "'");
      end if;

      Push_Scope (Locals);
      for Param_Index in 1 .. Param_Count loop
         declare
            The_Parameter : constant Ast.Parameter :=
              Ast.Element (Ast_Params, Param_Index);
         begin
            Bind_Local
              (Locals,
               Ada.Strings.Unbounded.To_String (The_Parameter.Parameter_Name),
               Param_Index,
               Lovelace_Types.From_Expression (The_Parameter.Parameter_Type));
         end;
      end loop;
      Locals.Next_Slot := Param_Count + 1;

      return
        Lower_Statement_Body
          (The_Body       => Ast.Get_Body (Symbol.The_Subroutine),
           Symbols        => Symbols,
           Locals         => Locals,
           Lir_Subroutine => Lir_Subroutine);
   end Lower_Source_Subroutine;

   function Lower_Statement
     (The_Statement  : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result is
   begin
      case Ast.Kind (The_Statement) is
         when Ast.Call         =>
            return
              Lower_Call
                (The_Call       => Ast.Call_Of (The_Statement),
                 Symbols        => Symbols,
                 Locals         => Locals,
                 Lir_Subroutine => Lir_Subroutine);

         when Ast.Assignment   =>
            declare
               The_Assignment : constant Ast.Assignment_Statement :=
                 Ast.Assignment_Of (The_Statement);
               Target_Name    : constant String :=
                 Ada.Strings.Unbounded.To_String (The_Assignment.Target_Name);
               Slot           : Positive;
               Rhs_Result     : Generate_Result;
            begin
               if not Find_Local (Locals, Target_Name, Slot) then
                  return
                    Failure
                      (Internal_Error,
                       The_Assignment.Name_Span,
                       "assignment target '"
                       & Target_Name
                       & "' was not resolved by semantic analysis");
               end if;

               Rhs_Result :=
                 Lower_Expression
                   (The_Assignment.Value, Locals, Lir_Subroutine);
               case Rhs_Result.Ok is
                  when False =>
                     return Rhs_Result;

                  when True  =>
                     Lovelace.Lir.Subroutines.Append_Instruction
                       (Lir_Subroutine,
                        (Operation   => Lovelace.Lir.Opcodes.Local_Set,
                         Local_Index => Interfaces.Unsigned_32 (Slot)));
                     return
                       (Ok         => True,
                        The_Module => Lovelace.Lir.Modules.Create (""));
               end case;
            end;

         when Ast.Nested_Block =>
            return
              Lower_Statement_Body
                (The_Body       => Ast.Block_Of (The_Statement),
                 Symbols        => Symbols,
                 Locals         => Locals,
                 Lir_Subroutine => Lir_Subroutine);

         when Ast.If_Statement =>
            return
              Lower_If_Statement
                (The_Statement, Symbols, Locals, Lir_Subroutine);
      end case;
   end Lower_Statement;

   function Lower_Statement_Body
     (The_Body       : Ast.Block;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Block_Locals : constant Ast.Local_Sequence := Ast.Locals (The_Body);
      Statements   : constant Ast.Statement_Sequence :=
        Ast.Statements (The_Body);
   begin
      Push_Scope (Locals);

      for Local_Index in 1 .. Ast.Length (Block_Locals) loop
         declare
            The_Local : constant Ast.Local_Variable :=
              Ast.Element (Block_Locals, Local_Index);
            Slot      : constant Positive := Locals.Next_Slot;
         begin
            Lovelace.Lir.Subroutines.Append_Local
              (Lir_Subroutine,
               Ada.Strings.Unbounded.To_String (The_Local.Parameter_Name),
               Map_Value_Type (The_Local.Parameter_Type));
            Bind_Local
              (Locals,
               Ada.Strings.Unbounded.To_String (The_Local.Parameter_Name),
               Slot,
               Lovelace_Types.From_Expression (The_Local.Parameter_Type));
            Locals.Next_Slot := Slot + 1;
         end;
      end loop;

      for Index in 1 .. Ast.Length (Statements) loop
         declare
            Nested_Result : constant Generate_Result :=
              Lower_Statement
                (Ast.Element (Statements, Index),
                 Symbols,
                 Locals,
                 Lir_Subroutine);
         begin
            case Nested_Result.Ok is
               when False =>
                  Pop_Scope (Locals);
                  return Nested_Result;

               when True  =>
                  null;
            end case;
         end;
      end loop;

      Pop_Scope (Locals);
      return (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
   end Lower_Statement_Body;

   function Lower_Symbol
     (Units      : Unit_Graph.Compilation_Set;
      Symbols    : Flat_Symbol_Vectors.Vector;
      Symbol     : Flat_Symbol;
      Lir_Module : in out Lovelace.Lir.Modules.Module) return Generate_Result
   is
      The_Signature  : constant Lovelace.Lir.Subroutines.Signature :=
        (Name        => Symbol.Lir_Name,
         Return_Type =>
           Map_Value_Type (Ast.Return_Type (Symbol.The_Subroutine)),
         Parameters  =>
           Map_Parameters (Ast.Parameters (Symbol.The_Subroutine)));
      Lir_Subroutine : Lovelace.Lir.Subroutines.Subroutine :=
        Lovelace.Lir.Subroutines.Create
          (The_Signature => The_Signature,
           Flags         => Map_Flags (Ast.Get_Flags (Symbol.The_Subroutine)));
      Body_Result    : Generate_Result;
   begin
      Lovelace.Lir.Subroutines.Set_Origin
        (Lir_Subroutine,
         (Name_Span => Ast.Name_Span (Symbol.The_Subroutine),
          Span      => Ast.Span (Symbol.The_Subroutine),
          Filename  =>
            Origin_Filename
              (Units.Element (Symbol.Unit_Index),
               Ast.Filename (Symbol.The_Subroutine))));

      if Symbol.Unit_Index /= 1 then
         Lovelace.Lir.Subroutines.Set_From_Dependency
           (Lir_Subroutine,
            Ada.Strings.Unbounded.To_String (Symbol.Module_Name));
      end if;

      Body_Result := Lower_Symbol_Flags (Symbol, Symbols, Lir_Subroutine);
      if not Body_Result.Ok then
         return Body_Result;
      end if;

      Lovelace.Lir.Modules.Append_Subroutine (Lir_Module, Lir_Subroutine);
      return Success;
   end Lower_Symbol;

   function Lower_Symbol_Flags
     (Symbol         : Flat_Symbol;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Sub_Flags : constant Ast.Subroutine_Flags :=
        Ast.Get_Flags (Symbol.The_Subroutine);
   begin
      if Ast.Has_Intrinsic (Sub_Flags) and then Ast.Has_Native (Sub_Flags) then
         return
           Failure
             (Internal_Error,
              Ast.Name_Span (Symbol.The_Subroutine),
              "procedure cannot be both @intrinsic and @native");
      end if;

      if Ast.Has_Intrinsic (Sub_Flags) then
         return Lower_Intrinsic_Subroutine (Symbol, Lir_Subroutine);
      elsif Ast.Has_Native (Sub_Flags) then
         return Lower_Native_Subroutine (Symbol, Lir_Subroutine);
      else
         return Lower_Source_Subroutine (Symbol, Symbols, Lir_Subroutine);
      end if;
   end Lower_Symbol_Flags;

   function Lower_Unary_Expression
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result is
   begin
      case The_Expression.Unary_Op is
         when Ast.Unary_Plus  =>
            return
              Lower_Expression
                (The_Expression.Operand.all, Locals, Lir_Subroutine);

         when Ast.Unary_Minus =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation     => Lovelace.Lir.Opcodes.Constant_I32,
                Immediate_I32 => 0));
            declare
               Operand_Result : constant Generate_Result :=
                 Lower_Expression
                   (The_Expression.Operand.all, Locals, Lir_Subroutine);
            begin
               if not Operand_Result.Ok then
                  return Operand_Result;
               end if;
            end;
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Sub_I32));
            return
              (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));

         when Ast.Unary_Not   =>
            declare
               Operand_Result : constant Generate_Result :=
                 Lower_Expression
                   (The_Expression.Operand.all, Locals, Lir_Subroutine);
            begin
               if not Operand_Result.Ok then
                  return Operand_Result;
               end if;
            end;
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Eqz_I32));
            return
              (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
      end case;
   end Lower_Unary_Expression;

   function Map_Flags
     (Flags : Ast.Subroutine_Flags)
      return Lovelace.Lir.Subroutines.Subroutine_Flags
   is
      Result : Lovelace.Lir.Subroutines.Subroutine_Flags := 0;
   begin
      if Ast.Has_Export (Flags) then
         Result := Result or Lovelace.Lir.Subroutines.Export_Flag;
      end if;

      if Ast.Has_Entrypoint (Flags) then
         Result := Result or Lovelace.Lir.Subroutines.Entrypoint_Flag;
      end if;

      if Ast.Has_Native (Flags) then
         Result := Result or Lovelace.Lir.Subroutines.Native_Flag;
      end if;

      if Ast.Has_Intrinsic (Flags) then
         Result := Result or Lovelace.Lir.Subroutines.Intrinsic_Flag;
      end if;

      return Result;
   end Map_Flags;

   function Map_Parameters
     (Parameters : Ast.Parameter_Sequence)
      return Lovelace.Lir.Types.Parameter_Sequence
   is
      Result : Lovelace.Lir.Types.Parameter_Sequence :=
        Lovelace.Lir.Types.Empty_Sequence;
   begin
      for Index in 1 .. Ast.Length (Parameters) loop
         declare
            The_Parameter : constant Ast.Parameter :=
              Ast.Element (Parameters, Index);
         begin
            Lovelace.Lir.Types.Append
              (Sequence => Result,
               Name     =>
                 Ada.Strings.Unbounded.To_String
                   (The_Parameter.Parameter_Name),
               The_Type => Map_Value_Type (The_Parameter.Parameter_Type));
         end;
      end loop;

      return Result;
   end Map_Parameters;

   Signed_Integer_Map :
     constant array (Lovelace.Compiler.Types.Integer_Size)
     of Lovelace.Lir.Types.Value_Type :=
       [Lovelace.Compiler.Types.Bits_8  => Lovelace.Lir.Types.I8,
        Lovelace.Compiler.Types.Bits_16 => Lovelace.Lir.Types.I16,
        Lovelace.Compiler.Types.Bits_32 => Lovelace.Lir.Types.I32,
        Lovelace.Compiler.Types.Bits_64 => Lovelace.Lir.Types.I64];

   Unsigned_Integer_Map :
     constant array (Lovelace.Compiler.Types.Integer_Size)
     of Lovelace.Lir.Types.Value_Type :=
       [Lovelace.Compiler.Types.Bits_8  => Lovelace.Lir.Types.U8,
        Lovelace.Compiler.Types.Bits_16 => Lovelace.Lir.Types.U16,
        Lovelace.Compiler.Types.Bits_32 => Lovelace.Lir.Types.U32,
        Lovelace.Compiler.Types.Bits_64 => Lovelace.Lir.Types.U64];

   Float_Map :
     constant array (Lovelace.Compiler.Types.Float_Size)
     of Lovelace.Lir.Types.Value_Type :=
       [Lovelace.Compiler.Types.Bits_32 => Lovelace.Lir.Types.F32,
        Lovelace.Compiler.Types.Bits_64 => Lovelace.Lir.Types.F64];

   function Map_Value_Type
     (The_Type : Lovelace.Compiler.Types.Type_Expression)
      return Lovelace.Lir.Types.Value_Type is
   begin
      case The_Type.Kind is
         when Lovelace.Compiler.Types.Unit         =>
            return Lovelace.Lir.Types.Unit;

         when Lovelace.Compiler.Types.Boolean_Kind =>
            return Lovelace.Lir.Types.I32;

         when Lovelace.Compiler.Types.Integer_Kind =>
            case The_Type.The_Signedness is
               when Lovelace.Compiler.Types.Signed   =>
                  return Signed_Integer_Map (The_Type.Integer_Bit_Size);

               when Lovelace.Compiler.Types.Unsigned =>
                  return Unsigned_Integer_Map (The_Type.Integer_Bit_Size);
            end case;

         when Lovelace.Compiler.Types.Float_Kind   =>
            return Float_Map (The_Type.Float_Bit_Size);
      end case;
   end Map_Value_Type;

   function Origin_Filename
     (Unit : Unit_Graph.Loaded_Unit; Fallback : Source.Filename_Option)
      return Source.Filename_Option
   is
      Path : constant String :=
        Ada.Strings.Unbounded.To_String (Unit.Source_Path);
   begin
      if Path'Length = 0 then
         return Fallback;
      end if;

      declare
         Absolute : constant String := Ada.Directories.Full_Name (Path);
      begin
         return Source.Some_Filename (Source.From_Utf_8 (Absolute));
      end;
   exception
      when Ada.Directories.Use_Error | Ada.Directories.Name_Error =>
         return Source.Some_Filename (Source.From_Utf_8 (Path));
   end Origin_Filename;

   procedure Pop_Scope (The_Map : in out Local_Map) is
   begin
      if not The_Map.Scopes.Is_Empty then
         The_Map.Scopes.Delete_Last;
      end if;
   end Pop_Scope;

   procedure Push_Scope (The_Map : in out Local_Map) is
      Empty_Frame : Binding_Vectors.Vector;
   begin
      The_Map.Scopes.Append (Empty_Frame);
   end Push_Scope;

   function Result_If_Opening
     (Arm_Type  : Lovelace_Types.Lovelace_Type;
      Operation : out Lovelace.Lir.Opcodes.Opcode) return Boolean is
   begin
      case Arm_Type.Class is
         when Lovelace_Types.Boolean_Class
            | Lovelace_Types.Integer_Class
            | Lovelace_Types.Integer_Literal_Class                     =>
            Operation := Lovelace.Lir.Opcodes.If_Result_I32;
            return True;

         when Lovelace_Types.Float_Class                               =>
            case Arm_Type.Expression.Float_Bit_Size is
               when Lovelace.Compiler.Types.Bits_32 =>
                  Operation := Lovelace.Lir.Opcodes.If_Result_F32;
                  return True;

               when Lovelace.Compiler.Types.Bits_64 =>
                  Operation := Lovelace.Lir.Opcodes.If_Result_F64;
                  return True;
            end case;

         when Lovelace_Types.Unknown_Class | Lovelace_Types.Unit_Class =>
            return False;
      end case;
   end Result_If_Opening;

   function Split_Callee
     (Callee_Name    : String;
      Module_Prefix  : out Ada.Strings.Unbounded.Unbounded_String;
      Procedure_Name : out Ada.Strings.Unbounded.Unbounded_String)
      return Boolean
   is
      Dot : Natural;
   begin
      Module_Prefix := Ada.Strings.Unbounded.Null_Unbounded_String;
      Procedure_Name := Ada.Strings.Unbounded.Null_Unbounded_String;
      Dot :=
        Ada.Strings.Fixed.Index
          (Callee_Name, ".", Going => Ada.Strings.Backward);
      if Dot = 0 or else Dot = Callee_Name'First or else Dot = Callee_Name'Last
      then
         return False;
      end if;
      Module_Prefix :=
        Ada.Strings.Unbounded.To_Unbounded_String
          (Callee_Name (Callee_Name'First .. Dot - 1));
      Procedure_Name :=
        Ada.Strings.Unbounded.To_Unbounded_String
          (Callee_Name (Dot + 1 .. Callee_Name'Last));
      return True;
   end Split_Callee;

   function Success return Generate_Result is
   begin
      return (Ok => True, The_Module => Lovelace.Lir.Modules.Create (""));
   end Success;

   function Unary_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type is
   begin
      case The_Expression.Unary_Op is
         when Ast.Unary_Plus | Ast.Unary_Minus =>
            return Expression_Type (The_Expression.Operand.all, Locals);

         when Ast.Unary_Not                    =>
            return Lovelace_Types.Boolean_Type;
      end case;
   end Unary_Expression_Type;

   function Unit_At
     (Units : Unit_Graph.Compilation_Set; Index : Positive)
      return Unit_Graph.Loaded_Unit is
   begin
      return Units.Element (Index);
   end Unit_At;

   function Unit_Version
     (Units : Unit_Graph.Compilation_Set; Module_Name : String) return String
   is
   begin
      for Unit of Units loop
         if Ast.Name (Unit.The_Module) = Module_Name
           and then Ada.Strings.Unbounded.Length (Unit.Version) > 0
         then
            return Ada.Strings.Unbounded.To_String (Unit.Version);
         end if;
      end loop;

      return Lovelace.Lir.Modules.Default_Module_Version;
   end Unit_Version;

   function Validate_Module
     (Lir_Module : Lovelace.Lir.Modules.Module; Root_Unit : Ast.Module)
      return Generate_Result
   is
      Validation : constant Lovelace.Lir.Errors.Validation_Results.Result :=
        Lovelace.Lir.Modules.Validate (Lir_Module);
   begin
      case Validation.Ok is
         when True  =>
            return (Ok => True, The_Module => Lir_Module);

         when False =>
            return
              Failure
                (Internal_Error,
                 Ast.Name_Span (Root_Unit),
                 "LIR Validate failed: "
                 & Lovelace.Lir.Errors.Error_Code'Image (Validation.Error));
      end case;
   end Validate_Module;

end Lovelace.Compiler.Ir_Generator;
