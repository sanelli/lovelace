with Ada.Containers.Vectors;
with Ada.Directories;
with Ada.Strings;
with Ada.Strings.Fixed;
with Interfaces;

with Lovelace.Compiler.Intrinsics;
with Lovelace.Compiler.Ir_Generator.Numeric;
with Lovelace.Compiler.Literals;
with Lovelace.Compiler.Semantics.Lovelace_Types;
with Lovelace.Compiler.Semantics.Typecheck;
with Lovelace.Compiler.Types;
with Lovelace.Lir.Errors;
with Lovelace.Lir.Instructions;
with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Subroutines;
with Lovelace.Lir.Types;

package body Lovelace.Compiler.Ir_Generator is

   use type Ada.Strings.Unbounded.Unbounded_String;
   use type Ast.Statement_Kind;
   use type Ast.Expression_Kind;
   use type Ast.Loop_Kind;
   use type Ast.Unary_Operator;
   use type Lovelace.Compiler.Types.Float_Size;
   use type Lovelace.Compiler.Types.Integer_Size;
   use type Lovelace.Compiler.Types.Signedness;
   use type Lovelace.Compiler.Types.Type_Kind;
   use type Lovelace.Lir.Subroutines.Subroutine_Flags;
   use type Lovelace.Lir.Types.Value_Type;
   use type Ast.Expression_Access;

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
   use type Numeric.Op_Class;
   use type Intrinsics.Intrinsic_Kind;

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
   function Ast_Local_Element
     (Sequence : Ast.Local_Sequence; Index : Positive)
      return Ast.Local_Variable
   renames Ast.Element;
   function Ast_Local_Length (Sequence : Ast.Local_Sequence) return Natural
   renames Ast.Length;
   function Array_Element_Of
     (The_Type : Lovelace_Types.Lovelace_Type)
      return Lovelace_Types.Lovelace_Type
   renames Lovelace_Types.Array_Element;
   function Types_Array_Element
     (The_Type : Lovelace.Compiler.Types.Type_Expression)
      return Lovelace.Compiler.Types.Type_Expression
   renames Lovelace.Compiler.Types.Array_Element;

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

   package Actual_Immutable_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Boolean);

   function Actual_Immutable_At
     (Sequence : Actual_Immutable_Vectors.Vector; Index : Positive)
      return Boolean;
   --  True when the actual at Index is an immutable name; missing slots count as mutable.

   --  One name -> 1-based LIR local slot binding in a scope frame.
   type Local_Binding is record
      Name         : Ada.Strings.Unbounded.Unbounded_String;
      Index        : Positive;
      Value_Type   : Lovelace_Types.Lovelace_Type;
      Is_Immutable : Boolean := False;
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

   pragma Style_Checks (Off);

   --  One result temporary slot for a value-yielding block/loop construct.
   type Result_Slot is record
      Index      : Interfaces.Unsigned_32 := 0;
      Value_Type : Lovelace_Types.Lovelace_Type := Lovelace_Types.Unknown_Type;
   end record;

   package Result_Slot_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Result_Slot);

   function Result_Slot_At
     (Sequence : Result_Slot_Vectors.Vector; Index : Positive)
      return Result_Slot;
   --  Wrapper so call sites are not dotted (gnatcov call coverage).

   --  One yielding construct frame (inactive when the construct has no bare :=).
   type Yielding_Frame is record
      Active : Boolean := False;
      Slots  : Result_Slot_Vectors.Vector;
   end record;

   package Yielding_Frame_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Yielding_Frame);

   --  Joined result profile for a yielding construct (mirrors semantics Results).
   type Yielding_Profile is record
      Saw    : Boolean := False;
      Arity  : Natural := 0;
      --  Unit until the first := site; Yielding_Expression_Type can always return Joined.
      Joined : Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Lovelace.Compiler.Types.Unit_Type);
   end record;

   --  Scoped name->slot map; params occupy 1 .. Param_Count, then flattened locals.
   --  Yielding frames and Symbols are threaded so block/loop expressions can lower.
   --  Bound_Checks True emits INDEX >= length traps on array access.
   type Local_Map is record
      Scopes       : Scope_Vectors.Vector;
      Next_Slot    : Positive := 1;
      Yielding     : Yielding_Frame_Vectors.Vector;
      Symbols      : Flat_Symbol_Vectors.Vector;
      Bound_Checks : Boolean := True;
   end record;

   function Failure
     (Code   : Ir_Generator_Error_Code;
      Span   : Source.Source_Span;
      Detail : String) return Generate_Result;

   procedure Add_Dependencies
     (Lir_Module : in out Lovelace.Lir.Modules.Module;
      Units      : Unit_Graph.Compilation_Set;
      Root_Unit  : Ast.Module);

   procedure Append_Boolean_Opcode
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operator       : Ast.Binary_Operator);
   --  Emit eager And_I32 / Or_I32 for Operator (no-op otherwise).

   procedure Append_Opening_Result_If
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Opening        : Lovelace.Lir.Opcodes.Opcode);
   --  Emit If_Result_I32 / I64 / F32 / F64 selected by Opening (no-op otherwise).

   procedure Append_Usings_From_Block
     (The_Block : Ast.Block; Into : in out Ast.Using_Sequence);
   procedure Append_Usings_From_Statement
     (The_Statement : Ast.Statement; Into : in out Ast.Using_Sequence);

   function Binary_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;
   --  Result type of a Binary_Expression (arithmetic, comparison, boolean, spaceship).

   function Binary_Operand_Type
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Context        : Lovelace_Types.Lovelace_Type)
      return Lovelace_Types.Lovelace_Type;
   --  Shared concrete type of both operands of a Binary_Expression (literals bind to the concrete peer, then to
   --  Context for arithmetic, else signed integer<32>).

   procedure Bind_Local
     (The_Map      : in out Local_Map;
      Name         : String;
      Index        : Positive;
      Value_Type   : Lovelace_Types.Lovelace_Type;
      Is_Immutable : Boolean := False);

   function Build_Symbols
     (Units : Unit_Graph.Compilation_Set) return Flat_Symbol_Vectors.Vector;

   function Collect_Unique_Dependencies
     (The_Module : Ast.Module) return Ast.Using_Sequence;

   function Component_Type_At
     (The_Type : Lovelace_Types.Lovelace_Type; Index : Positive)
      return Lovelace_Types.Lovelace_Type;
   --  Tuple component Index, or The_Type when not a tuple.

   function Compute_Yielding_Profile_From_Block
     (The_Block : Ast.Block; Locals : Local_Map) return Yielding_Profile;
   --  Join bare := sites inside The_Block (not nested Nested_Block/Loop constructs).

   function Compute_Yielding_Profile_From_Loop
     (The_Loop : Ast.Statement; Locals : Local_Map) return Yielding_Profile;
   --  Profile for a loop construct (body Nested_Block shares the loop frame).

   procedure Enter_Yielding
     (Profile        : Yielding_Profile;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine);
   --  Alloc/init result temps when Profile.Saw; push yielding frame.

   procedure Leave_Yielding
     (Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Load_Values    : Boolean);
   --  Optionally Local_Get result slots; pop yielding frame.

   function Lower_Block_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Loop_Body
     (The_Body       : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Loop body Nested_Block lowers without a separate yielding construct.

   function Lower_Loop_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Name_Reference
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Local_Get for a resolved Name_Reference.

   function Lower_Result_Assignment
     (Values         : Ast.Expression_Sequence;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Yielding_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Block_Expression or Loop_Expression.

   function Lower_Call_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Call_Expression as a valued call (results left on the stack).

   function Lower_Call_Or_Index_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Lower a valued call or VARIABLE[INDEX].

   function Yielding_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;
   --  Joined result type of a Block_Expression / Loop_Expression.

   function Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;

   function Literal_Expression_Type
     (The_Expression : Ast.Expression) return Lovelace_Types.Lovelace_Type;
   --  Type of Boolean_Literal / Integer_Literal (Unknown on failure).

   function Call_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;
   --  Declared return type of a Call_Expression (Unknown when unresolved).

   function Call_Or_Index_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;
   --  Result type of a valued call or VARIABLE[INDEX].

   function Name_Reference_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;
   --  Bound local type, or Unknown when unresolved.

   function Store_Yielding_Unpack
     (Values         : Ast.Expression_Sequence;
      Frame          : Yielding_Frame;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Count=1 RHS into Slot_Count>1 frame (call/tuple unpack, reverse Local_Set).

   function Store_Yielding_Scalars
     (Values         : Ast.Expression_Sequence;
      Frame          : Yielding_Frame;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  One expression per yielding slot.

   function Find_Local
     (The_Map : Local_Map; Name : String; Index : out Positive) return Boolean;

   function Find_Local
     (The_Map    : Local_Map;
      Name       : String;
      Index      : out Positive;
      Value_Type : out Lovelace_Types.Lovelace_Type) return Boolean;

   function Find_Symbol
     (Callee_Name        : String;
      Symbols            : Flat_Symbol_Vectors.Vector;
      Actual_Types       : Actual_Type_Vectors.Vector;
      Actual_Immutables  : Actual_Immutable_Vectors.Vector;
      Target_Index       : out Positive;
      Callee_Ast         : out Ast.Subroutine) return Boolean;

   function Formals_Match
     (The_Subroutine : Ast.Subroutine;
      Actual_Types   : Actual_Type_Vectors.Vector) return Boolean;

   function If_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;
   --  Join then / elsif / else arm types for an If_Expression.

   function Lower_Assignment
     (The_Assignment : Ast.Assignment_Statement;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Lower each Targets(i) := Values(i) pair in order (Local_Set per pair).

   function Lower_Between_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit Y <= X and X <= Z as two typed less-or-equal opcodes plus And_I32.

   function Lower_Binary_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Context        : Lovelace_Types.Lovelace_Type) return Generate_Result;
   --  Emit left, right, then the typed binary arithmetic / comparison / boolean opcode.

   function Lower_Call
     (The_Call        : Ast.Call_Statement;
      Symbols         : Flat_Symbol_Vectors.Vector;
      Locals          : in out Local_Map;
      Lir_Subroutine  : in out Lovelace.Lir.Subroutines.Subroutine;
      Discard_Results : Boolean := False) return Generate_Result;
   --  Push actuals + Call; when Discard_Results, emit Drop for each return.

   function Lower_Cast_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit the operand, then the numeric conversion to the cast target.

   function Lower_Elsif_Expr_From
     (Elsifs         : Ast.Elsif_Expression_Sequence;
      From_Index     : Positive;
      Else_Arm       : Ast.Expression;
      Opening        : Lovelace.Lir.Opcodes.Opcode;
      Arm_Type       : Lovelace_Types.Lovelace_Type;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Nest elsif value arms From_Index .. Length as valued if/else-of-if ending in Else_Arm.
   --  Arm_Type is the resolved join type every arm is lowered against.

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
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Context        : Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.Unknown_Type) return Generate_Result;
   --  Context is the type expected by the surrounding construct; bare integer literals bind to it.

   function Lower_If_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Context        : Lovelace_Types.Lovelace_Type) return Generate_Result;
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
   --  True when Arm_Type lowers to If_Result_I32 / I64 / F32 / F64; sets Operation.

   function Lower_Intrinsic_Subroutine
     (Symbol         : Flat_Symbol;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Literal_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Context        : Lovelace_Types.Lovelace_Type) return Generate_Result;
   --  Emit Constant_I32 for Boolean_Literal; Constant_I32 / I64 for Integer_Literal bound to Context.

   function Lower_Loop_Statement
     (The_Statement  : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit Block/Begin_Loop/Br/Br_If for while/for/do-while/repeat-until/forever.

   function Lower_Native_Subroutine
     (Symbol         : Flat_Symbol;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Short_Circuit_Binary
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Emit left, And_Then_I32/Or_Else_I32, right, End_Short_Circuit.

   function Lower_Source_Subroutine
     (Symbol         : Flat_Symbol;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Bound_Checks   : Boolean;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Statement
     (The_Statement  : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Lower one statement (call, assignment, nested block, if, or loop).

   function Lower_Statement_Body
     (The_Body       : Ast.Block;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Lower_Unary_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Context        : Lovelace_Types.Lovelace_Type) return Generate_Result;
   --  Emit unary + (noop), unary - as typed negation, or not as Eqz_I32.

   function Prefer_Concrete
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Lovelace_Types.Lovelace_Type
   is (if Left.Class = Lovelace_Types.Integer_Literal_Class
       then Right
       else Left);
   --  Left unless it is a bare literal, in which case its peer Right.

   function Lower_Symbol
     (Units        : Unit_Graph.Compilation_Set;
      Symbols      : Flat_Symbol_Vectors.Vector;
      Symbol       : Flat_Symbol;
      Bound_Checks : Boolean;
      Lir_Module   : in out Lovelace.Lir.Modules.Module)
      return Generate_Result;

   function Lower_Symbol_Flags
     (Symbol         : Flat_Symbol;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Bound_Checks   : Boolean;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;

   function Map_Flags
     (Flags : Ast.Subroutine_Flags)
      return Lovelace.Lir.Subroutines.Subroutine_Flags;

   function Map_Parameters
     (Parameters : Ast.Parameter_Sequence)
      return Lovelace.Lir.Types.Parameter_Sequence;

   function Map_Return_Types
     (Returns : Ast.Type_Expression_Sequence)
      return Lovelace.Lir.Types.Value_Type_Sequence;
   --  Empty -> empty LIR sequence (Unit); otherwise Map_Value_Type per component.

   function Map_Value_Type
     (The_Type : Lovelace.Compiler.Types.Type_Expression)
      return Lovelace.Lir.Types.Value_Type;

   procedure Append_Op
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operation      : Lovelace.Lir.Opcodes.Opcode);
   --  Append one immediate-free instruction.

   function Alloc_Hidden
     (Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Prefix         : String;
      The_Type       : Lovelace.Lir.Types.Value_Type) return Positive;
   --  Append a synthetic local and keep Locals.Next_Slot in sync.

   function Block_Has_Array (The_Body : Ast.Block) return Boolean;
   --  True when The_Body declares at least one array local.

   function Same_Size_Group
     (Left : Ast.Local_Variable; Right : Ast.Local_Variable) return Boolean;
   --  Consecutive sized arrays that share one declaration-group SIZE id.

   function Slot_Size_Of
     (Element : Lovelace.Compiler.Types.Type_Expression)
      return Interfaces.Integer_64;
   --  Payload slot size: 4 for 32-bit-or-narrow / f32, 8 for i64 / u64 / f64.

   type Element_Layout is (Narrow, Wide_Integer, Single_Float, Wide_Float);
   --  Storage class for an array element: 32-bit slot, i64/u64, f32, or f64.

   function Layout_Of
     (Element : Lovelace.Compiler.Types.Type_Expression) return Element_Layout;
   --  Map Element onto its payload layout.

   function Load_Opcode_Of
     (Element : Lovelace.Compiler.Types.Type_Expression)
      return Lovelace.Lir.Opcodes.Opcode;
   --  Memory load opcode for Element.

   function Store_Opcode_Of
     (Element : Lovelace.Compiler.Types.Type_Expression)
      return Lovelace.Lir.Opcodes.Opcode;
   --  Memory store opcode for Element.

   procedure Append_Element_Narrow
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Element        : Lovelace_Types.Lovelace_Type);
   --  Re-narrow i32-stored 8/16-bit values after I32_Load.

   function Index_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type;
   --  Element type of VARIABLE[INDEX].

   function Prepare_Element_Address
     (Array_Name     : String;
      Index_Expr     : Ast.Expression;
      Span           : Source.Source_Span;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Pointer, INDEX, optional bound check; leave payload address on the stack.

   function Lower_Index_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Load VARIABLE[INDEX] onto the stack.

   function Store_Indexed_Value
     (The_Target     : Ast.Assignment_Target;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Store the value currently on the stack into The_Target's array element.

   function Lower_Size_Value
     (The_Size       : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Size_Slot      : Positive;
      Length_Slot    : Positive) return Generate_Result;
   --  Evaluate SIZE, trap out of 0 .. 2^32-1, store i64 size and i32 length.

   function Allocate_One_Array
     (The_Local      : Ast.Local_Variable;
      Size_Slot      : Positive;
      Length_Slot    : Positive;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Allocate one array from a prepared SIZE / length and store the length field.

   function Allocate_Block_Arrays
     (The_Body       : Ast.Block;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result;
   --  Evaluate SIZE once per declaration group and allocate each array.

   function Lir_Create_Flags
     (Symbol : Flat_Symbol) return Lovelace.Lir.Subroutines.Subroutine_Flags;
   --  Map AST flags; std.arrays.length keeps a body so Intrinsic_Flag is omitted.

   function Size_Uses_Signed_Range
     (The_Type : Lovelace_Types.Lovelace_Type) return Boolean;
   --  True when SIZE may be negative (signed integers and integer literals).

   function Type_From_Return_Types
     (Return_Types : Ast.Type_Expression_Sequence)
      return Lovelace_Types.Lovelace_Type;
   --  Empty -> unit; length 1 -> scalar; length >= 2 -> Tuple_Class.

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

   function Actual_Immutable_At
     (Sequence : Actual_Immutable_Vectors.Vector; Index : Positive)
      return Boolean is
   begin
      if Index > Natural (Sequence.Length) then
         return False;
      end if;
      return Sequence.Element (Index);
   end Actual_Immutable_At;

   function Actual_Is_Immutable
     (The_Expression : Ast.Expression; Locals : Local_Map) return Boolean
   is
      Inner : Ast.Expression := The_Expression;
      Name  : Ada.Strings.Unbounded.Unbounded_String;

      function Binding_Immutable
        (The_Binding : Local_Binding) return Boolean;
      --  True when the local / parameter binding is immutable.

      function Binding_Immutable
        (The_Binding : Local_Binding) return Boolean is
      begin
         return The_Binding.Is_Immutable;
      end Binding_Immutable;
   begin
      while Inner.Kind = Ast.Group_Expression loop
         Inner := Inner.Operand.all;
      end loop;

      case Inner.Kind is
         when Ast.Name_Reference =>
            Name := Inner.Lexeme;
            for Scope_Index in reverse 1 .. Natural (Locals.Scopes.Length) loop
               declare
                  Frame : constant Binding_Vectors.Vector :=
                    Locals.Scopes.Element (Scope_Index);
               begin
                  for Binding_Index in reverse 1 .. Natural (Frame.Length) loop
                     declare
                        Binding : constant Local_Binding :=
                          Frame.Element (Binding_Index);
                     begin
                        if Binding.Name = Name then
                           return Binding_Immutable (Binding);
                        end if;
                     end;
                  end loop;
               end;
            end loop;
            return False;

         when others             =>
            return False;
      end case;
   end Actual_Is_Immutable;

   function Result_Slot_At
     (Sequence : Result_Slot_Vectors.Vector; Index : Positive)
      return Result_Slot is
   begin
      return Sequence.Element (Index);
   end Result_Slot_At;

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

   procedure Append_Opening_Result_If
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Opening        : Lovelace.Lir.Opcodes.Opcode) is
   begin
      case Opening is
         when Lovelace.Lir.Opcodes.If_Result_I32 =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation => Lovelace.Lir.Opcodes.If_Result_I32));

         when Lovelace.Lir.Opcodes.If_Result_I64 =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation => Lovelace.Lir.Opcodes.If_Result_I64));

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
         when Ast.Nested_Block                                  =>
            Append_Usings_From_Block (Ast.Block_Of (The_Statement), Into);

         when Ast.If_Statement                                  =>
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

         when Ast.Loop_Statement                                =>
            Append_Usings_From_Statement (Ast.Loop_Body (The_Statement), Into);

         when Ast.Call | Ast.Assignment | Ast.Result_Assignment =>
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

   function Binary_Operand_Type
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Context        : Lovelace_Types.Lovelace_Type)
      return Lovelace_Types.Lovelace_Type
   is
      Peer : constant Lovelace_Types.Lovelace_Type :=
        Prefer_Concrete
          (Expression_Type (The_Expression.Left.all, Locals),
           Expression_Type (The_Expression.Right.all, Locals));
   begin
      --  Only arithmetic results carry the operand type; comparison / spaceship Context is the result type.
      if The_Expression.Binary_Op in Ast.Add .. Ast.Remainder then
         return Numeric.Resolve (Peer, Context);
      end if;
      return Numeric.Resolve (Peer, Lovelace_Types.Unknown_Type);
   end Binary_Operand_Type;

   procedure Bind_Local
     (The_Map      : in out Local_Map;
      Name         : String;
      Index        : Positive;
      Value_Type   : Lovelace_Types.Lovelace_Type;
      Is_Immutable : Boolean := False)
   is
      Last_Index : constant Positive := The_Map.Scopes.Last_Index;
      Frame      : Binding_Vectors.Vector :=
        The_Map.Scopes.Element (Last_Index);
   begin
      Frame.Append
        (Local_Binding'
           (Name         => Ada.Strings.Unbounded.To_Unbounded_String (Name),
            Index        => Index,
            Value_Type   => Value_Type,
            Is_Immutable => Is_Immutable));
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
         Append_Usings_From_Statement
           (Ast.Get_Body_Statement
              (Ast.Get_Subroutine (The_Module, Sub_Index)),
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
      return Lovelace_Types.Lovelace_Type is
   begin
      case The_Expression.Kind is
         when Ast.Boolean_Literal | Ast.Integer_Literal  =>
            return Literal_Expression_Type (The_Expression);

         when Ast.Name_Reference                         =>
            return Name_Reference_Type (The_Expression, Locals);

         when Ast.Group_Expression                       =>
            return Expression_Type (The_Expression.Operand.all, Locals);

         when Ast.Unary_Expression                       =>
            return Unary_Expression_Type (The_Expression, Locals);

         when Ast.Binary_Expression                      =>
            return Binary_Expression_Type (The_Expression, Locals);

         when Ast.Between_Expression                     =>
            return Lovelace_Types.Boolean_Type;

         when Ast.If_Expression                          =>
            return If_Expression_Type (The_Expression, Locals);

         when Ast.Cast_Expression                        =>
            return Lovelace_Types.From_Expression (The_Expression.Target_Type);

         when Ast.Block_Expression | Ast.Loop_Expression =>
            return Yielding_Expression_Type (The_Expression, Locals);

         when Ast.Call_Expression | Ast.Index_Expression =>
            return Call_Or_Index_Expression_Type (The_Expression, Locals);
      end case;
   end Expression_Type;

   function Call_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type
   is
      The_Call     : constant Ast.Call_Statement :=
        Ast.Call_Of (The_Expression);
      Callee_Text  : constant String :=
        Ada.Strings.Unbounded.To_String (The_Call.Callee_Name);
      Actual_Types      : Actual_Type_Vectors.Vector;
      Actual_Immutables : Actual_Immutable_Vectors.Vector;
      Target_Index      : Positive;
      Callee_Ast        : Ast.Subroutine;

      function Argument_Count return Natural;
      --  Number of actuals on The_Call.

      function Argument_Count return Natural is
      begin
         return Ast.Length (The_Call.Arguments);
      end Argument_Count;
   begin
      for Arg_Index in 1 .. Argument_Count loop
         declare
            The_Actual : constant Ast.Expression :=
              Ast.Element (The_Call.Arguments, Arg_Index);
         begin
            Actual_Types.Append (Expression_Type (The_Actual, Locals));
            Actual_Immutables.Append
              (Actual_Is_Immutable (The_Actual, Locals));
         end;
      end loop;

      if Find_Symbol
           (Callee_Text,
            Locals.Symbols,
            Actual_Types,
            Actual_Immutables,
            Target_Index,
            Callee_Ast)
      then
         return Type_From_Return_Types (Ast.Return_Types (Callee_Ast));
      end if;

      return Lovelace_Types.Unknown_Type;
   end Call_Expression_Type;

   function Call_Or_Index_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type is
   begin
      if The_Expression.Kind = Ast.Call_Expression then
         return Call_Expression_Type (The_Expression, Locals);
      end if;
      return Index_Expression_Type (The_Expression, Locals);
   end Call_Or_Index_Expression_Type;

   function Failure
     (Code   : Ir_Generator_Error_Code;
      Span   : Source.Source_Span;
      Detail : String) return Generate_Result is
   begin
      return
        (Ok         => False,
         The_Module => Lovelace.Lir.Modules.Create (""),
         Error      =>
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
     (Callee_Name        : String;
      Symbols            : Flat_Symbol_Vectors.Vector;
      Actual_Types       : Actual_Type_Vectors.Vector;
      Actual_Immutables  : Actual_Immutable_Vectors.Vector;
      Target_Index       : out Positive;
      Callee_Ast         : out Ast.Subroutine) return Boolean
   is
      Module_Prefix  : Ada.Strings.Unbounded.Unbounded_String;
      Procedure_Name : Ada.Strings.Unbounded.Unbounded_String;
      Match_Count    : Natural := 0;
      Exact_Count    : Natural := 0;
      Exact_Index    : Positive := 1;
      Exact_Ast      : Ast.Subroutine;
      Compatible     : Natural := 0;
      Compat_Index   : Positive := 1;
      Compat_Ast     : Ast.Subroutine;

      function Accepts_Immutables
        (The_Subroutine : Ast.Subroutine) return Boolean;
      --  False when an immutable actual is passed to a mutable formal.

      function Exact_Match (The_Subroutine : Ast.Subroutine) return Boolean;
      --  True when every mutable actual is bound to a mutable formal.

      function Is_Length (The_Subroutine : Ast.Subroutine) return Boolean;
      --  True for the compiler-matched std.arrays.length family.

      function Parameter_Immutable
        (The_Parameter : Ast.Parameter) return Boolean;
      --  True when the formal was written immutable.

      function Accepts_Immutables
        (The_Subroutine : Ast.Subroutine) return Boolean
      is
         Formals : constant Ast.Parameter_Sequence :=
           Ast.Parameters (The_Subroutine);
      begin
         case Is_Length (The_Subroutine) is
            when True  =>
               return True;

            when False =>
               null;
         end case;

         for Index in 1 .. Ast.Length (Formals) loop
            declare
               Formal_Param : constant Ast.Parameter :=
                 Ast_Parameter_Element (Formals, Index);
            begin
               if Actual_Immutable_At (Actual_Immutables, Index)
                 and then not Parameter_Immutable (Formal_Param)
               then
                  return False;
               end if;
            end;
         end loop;

         return True;
      end Accepts_Immutables;

      function Exact_Match (The_Subroutine : Ast.Subroutine) return Boolean is
         Formals : constant Ast.Parameter_Sequence :=
           Ast.Parameters (The_Subroutine);
      begin
         for Index in 1 .. Ast.Length (Formals) loop
            declare
               Formal_Param : constant Ast.Parameter :=
                 Ast_Parameter_Element (Formals, Index);
            begin
               if not Actual_Immutable_At (Actual_Immutables, Index)
                 and then Parameter_Immutable (Formal_Param)
               then
                  return False;
               end if;
            end;
         end loop;

         return True;
      end Exact_Match;

      function Is_Length (The_Subroutine : Ast.Subroutine) return Boolean is
         function Full_Name (The_Subroutine : Ast.Subroutine) return String
         renames Ast.Full_Name;
      begin
         return Full_Name (The_Subroutine) = "std.arrays.length";
      end Is_Length;

      function Parameter_Immutable
        (The_Parameter : Ast.Parameter) return Boolean is
      begin
         return The_Parameter.Immutable;
      end Parameter_Immutable;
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
              and then Accepts_Immutables (Symbol.The_Subroutine)
            then
               Compatible := Compatible + 1;
               Compat_Index := Index;
               Compat_Ast := Symbol.The_Subroutine;
               if Exact_Match (Symbol.The_Subroutine) then
                  Exact_Count := Exact_Count + 1;
                  Exact_Index := Index;
                  Exact_Ast := Symbol.The_Subroutine;
               end if;
            end if;
         end;
      end loop;

      case Exact_Count is
         when 1      =>
            Target_Index := Exact_Index;
            Callee_Ast := Exact_Ast;
            return True;

         when others =>
            null;
      end case;

      case Compatible is
         when 1      =>
            Target_Index := Compat_Index;
            Callee_Ast := Compat_Ast;
            return True;

         when others =>
            Match_Count := Compatible;
            return Match_Count = 1;
      end case;
   end Find_Symbol;

   function Formals_Match
     (The_Subroutine : Ast.Subroutine;
      Actual_Types   : Actual_Type_Vectors.Vector) return Boolean
   is
      Formals : constant Ast.Parameter_Sequence :=
        Ast.Parameters (The_Subroutine);

      function Formal_Type
        (The_Parameter : Ast.Parameter) return Lovelace_Types.Lovelace_Type;
      --  Lovelace type of one formal.

      function Formal_Type
        (The_Parameter : Ast.Parameter) return Lovelace_Types.Lovelace_Type is
      begin
         return From_Expression (The_Parameter.Parameter_Type);
      end Formal_Type;
   begin
      if Ast.Length (Formals) /= Natural (Actual_Types.Length) then
         return False;
      end if;

      for Index in 1 .. Ast.Length (Formals) loop
         declare
            Formal_Param    : constant Ast.Parameter :=
              Ast_Parameter_Element (Formals, Index);
            The_Formal_Type : constant Lovelace_Types.Lovelace_Type :=
              Formal_Type (Formal_Param);
            Actual_Type     : constant Lovelace_Types.Lovelace_Type :=
              Actual_At (Actual_Types, Index);
         begin
            if not Typecheck.Is_Assignable (The_Formal_Type, Actual_Type) then
               return False;
            end if;
         end;
      end loop;

      return True;
   end Formals_Match;

   function Generate
     (The_Module : Ast.Module; Bound_Checks : Boolean := True)
      return Generate_Result
   is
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
      return Generate (Units, Bound_Checks);
   end Generate;

   function Generate
     (Units : Unit_Graph.Compilation_Set; Bound_Checks : Boolean := True)
      return Generate_Result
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
                (Units        => Units,
                 Symbols      => Symbols,
                 Symbol       => Symbols.Element (Symbol_Index),
                 Bound_Checks => Bound_Checks,
                 Lir_Module   => Lir_Module);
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

   function Literal_Expression_Type
     (The_Expression : Ast.Expression) return Lovelace_Types.Lovelace_Type
   is
      Typed : constant Typecheck.Type_Result :=
        Typecheck.Type_Of_Literal (The_Expression);
   begin
      case Typed.Ok is
         when True  =>
            return Typed.The_Type;

         when False =>
            return Lovelace_Types.Unknown_Type;
      end case;
   end Literal_Expression_Type;

   function Lower_Assignment
     (The_Assignment : Ast.Assignment_Statement;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Target_Count : constant Natural := Ast.Length (The_Assignment.Targets);
      Value_Count  : constant Natural := Ast.Length (The_Assignment.Values);
      Rhs_Result   : Generate_Result;

      function Store_Target (Index : Positive) return Generate_Result;
      --  Store the value currently on the stack into Targets(Index).

      function Lower_Paired_Assignment return Generate_Result;
      --  Lower each Targets(i) := Values(i) pair when the counts match.

      function Store_Target (Index : Positive) return Generate_Result is
         The_Target  : constant Ast.Assignment_Target :=
           Ast.Element (The_Assignment.Targets, Index);
         Target_Name : constant String :=
           Ada.Strings.Unbounded.To_String (The_Target.Name);
         Slot        : Positive;
         Target_Type : Lovelace_Types.Lovelace_Type;
      begin
         --  Tuple destructure targets were bound with the parallel-assignment path's checks.
         pragma
           Annotate
             (Xcov, Exempt_On, "semantic miss unreachable after typecheck");
         if not Find_Local (Locals, Target_Name, Slot, Target_Type) then
            return
              Failure
                (Internal_Error,
                 The_Target.Name_Span,
                 "assignment target '"
                 & Target_Name
                 & "' was not resolved by semantic analysis");
         end if;
         pragma Annotate (Xcov, Exempt_Off);

         case The_Target.Index.Present is
            when True  =>
               return Store_Indexed_Value (The_Target, Locals, Lir_Subroutine);

            when False =>
               Lovelace.Lir.Subroutines.Append_Instruction
                 (Lir_Subroutine,
                  (Operation   => Lovelace.Lir.Opcodes.Local_Set,
                   Local_Index => Interfaces.Unsigned_32 (Slot)));
               return Success;
         end case;
      end Store_Target;

      function Lower_Paired_Assignment return Generate_Result is
         Pair_Result : Generate_Result;
      begin
         for Index in 1 .. Target_Count loop
            declare
               The_Target  : constant Ast.Assignment_Target :=
                 Ast.Element (The_Assignment.Targets, Index);
               Target_Name : constant String :=
                 Ada.Strings.Unbounded.To_String (The_Target.Name);
               Slot        : Positive;
               Target_Type : Lovelace_Types.Lovelace_Type;
               Rhs_Context : Lovelace_Types.Lovelace_Type;
               Addr_Result : Generate_Result;
            begin
               if not Find_Local (Locals, Target_Name, Slot, Target_Type) then
                  return
                    Failure
                      (Internal_Error,
                       The_Target.Name_Span,
                       "assignment target '"
                       & Target_Name
                       & "' was not resolved by semantic analysis");
               end if;

               Rhs_Context := Target_Type;
               case The_Target.Index.Present is
                  when True  =>
                     Addr_Result :=
                       Prepare_Element_Address
                         (Target_Name,
                          The_Target.Index.Value,
                          The_Target.Name_Span,
                          Locals,
                          Lir_Subroutine);
                     case Addr_Result.Ok is
                        when False =>
                           return Addr_Result;

                        when True  =>
                           null;
                     end case;
                     Rhs_Context := Array_Element_Of (Target_Type);

                  when False =>
                     null;
               end case;

               Pair_Result :=
                 Lower_Expression
                   (Ast.Element (The_Assignment.Values, Index),
                    Locals,
                    Lir_Subroutine,
                    Rhs_Context);
               case Pair_Result.Ok is
                  when False =>
                     return Pair_Result;

                  when True  =>
                     null;
               end case;

               case The_Target.Index.Present is
                  when True  =>
                     Append_Op
                       (Lir_Subroutine,
                        Store_Opcode_Of
                          (Types_Array_Element (Target_Type.Expression)));

                  when False =>
                     Lovelace.Lir.Subroutines.Append_Instruction
                       (Lir_Subroutine,
                        (Operation   => Lovelace.Lir.Opcodes.Local_Set,
                         Local_Index => Interfaces.Unsigned_32 (Slot)));
               end case;
            end;
         end loop;
         return Success;
      end Lower_Paired_Assignment;
   begin
      if Target_Count = Value_Count then
         return Lower_Paired_Assignment;
      end if;

      case Value_Count is
         when 1      =>
            Rhs_Result :=
              Lower_Expression
                (Ast.Element (The_Assignment.Values, 1),
                 Locals,
                 Lir_Subroutine);
            case Rhs_Result.Ok is
               when False =>
                  return Rhs_Result;

               when True  =>
                  null;
            end case;
            --  Tuple components were pushed left-to-right; Local_Set pops, so store
            --  targets from last to first so LHS1 receives component 1.
            for Index in reverse 1 .. Target_Count loop
               declare
                  Store_Result : constant Generate_Result :=
                    Store_Target (Index);
               begin
                  case Store_Result.Ok is
                     when False =>
                        return Store_Result;

                     when True  =>
                        null;
                  end case;
               end;
            end loop;
            return Success;

         when others =>
            declare
               First_Target : constant Ast.Assignment_Target :=
                 Ast.Element (The_Assignment.Targets, 1);
            begin
               return
                 Failure
                   (Internal_Error,
                    First_Target.Name_Span,
                    "assignment arity was not resolved by semantic analysis");
            end;
      end case;
   end Lower_Assignment;

   function Lower_Between_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      --  Y <= X and X <= Z  (Operand=Low, Left=Value, Right=High)
      Operand_Type : constant Lovelace_Types.Lovelace_Type :=
        Numeric.Resolve
          (Prefer_Concrete
             (Prefer_Concrete
                (Expression_Type (The_Expression.Left.all, Locals),
                 Expression_Type (The_Expression.Operand.all, Locals)),
              Expression_Type (The_Expression.Right.all, Locals)),
           Lovelace_Types.Unknown_Type);
      Part_Result  : Generate_Result :=
        Lower_Expression
          (The_Expression.Operand.all, Locals, Lir_Subroutine, Operand_Type);
   begin
      case Part_Result.Ok is
         when False =>
            return Part_Result;

         when True  =>
            null;
      end case;

      Part_Result :=
        Lower_Expression
          (The_Expression.Left.all, Locals, Lir_Subroutine, Operand_Type);
      case Part_Result.Ok is
         when False =>
            return Part_Result;

         when True  =>
            null;
      end case;
      Numeric.Append_Less_Equal (Lir_Subroutine, Operand_Type);

      --  Same Left again for the X <= Z half; prior Ok means this cannot fail.
      Part_Result :=
        Lower_Expression
          (The_Expression.Left.all, Locals, Lir_Subroutine, Operand_Type);
      pragma Assert (Part_Result.Ok);

      Part_Result :=
        Lower_Expression
          (The_Expression.Right.all, Locals, Lir_Subroutine, Operand_Type);
      case Part_Result.Ok is
         when False =>
            return Part_Result;

         when True  =>
            null;
      end case;
      Numeric.Append_Less_Equal (Lir_Subroutine, Operand_Type);

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.And_I32));
      return Success;
   end Lower_Between_Expression;

   function Lower_Binary_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Context        : Lovelace_Types.Lovelace_Type) return Generate_Result
   is
      Operator     : constant Ast.Binary_Operator := The_Expression.Binary_Op;
      Operand_Type : Lovelace_Types.Lovelace_Type;
   begin
      if Operator in Ast.Logical_And_Then | Ast.Logical_Or_Else then
         return
           Lower_Short_Circuit_Binary (The_Expression, Locals, Lir_Subroutine);
      end if;

      Operand_Type := Binary_Operand_Type (The_Expression, Locals, Context);

      declare
         Part_Result : constant Generate_Result :=
           Lower_Expression
             (The_Expression.Left.all, Locals, Lir_Subroutine, Operand_Type);
      begin
         case Part_Result.Ok is
            when False =>
               return Part_Result;

            when True  =>
               null;
         end case;
      end;
      Numeric.Append_Operand_Bias (Lir_Subroutine, Operand_Type, Operator);

      declare
         Part_Result : constant Generate_Result :=
           Lower_Expression
             (The_Expression.Right.all, Locals, Lir_Subroutine, Operand_Type);
      begin
         case Part_Result.Ok is
            when False =>
               return Part_Result;

            when True  =>
               null;
         end case;
      end;
      Numeric.Append_Operand_Bias (Lir_Subroutine, Operand_Type, Operator);

      --  Exactly one of these emits: Append_Binary skips boolean operators, Append_Boolean_Opcode the rest.
      Numeric.Append_Binary (Lir_Subroutine, Operand_Type, Operator);
      Append_Boolean_Opcode (Lir_Subroutine, Operator);
      return Success;
   end Lower_Binary_Expression;

   function Lower_Call
     (The_Call        : Ast.Call_Statement;
      Symbols         : Flat_Symbol_Vectors.Vector;
      Locals          : in out Local_Map;
      Lir_Subroutine  : in out Lovelace.Lir.Subroutines.Subroutine;
      Discard_Results : Boolean := False) return Generate_Result
   is
      Callee_Text  : constant String :=
        Ada.Strings.Unbounded.To_String (The_Call.Callee_Name);
      Actual_Types      : Actual_Type_Vectors.Vector;
      Actual_Immutables : Actual_Immutable_Vectors.Vector;
      Target_Index      : Positive;
      Callee_Ast        : Ast.Subroutine;

      function Argument_Count return Natural;
      --  Number of actuals on The_Call.

      function Argument_Count return Natural is
      begin
         return Ast.Length (The_Call.Arguments);
      end Argument_Count;
   begin
      for Arg_Index in 1 .. Argument_Count loop
         declare
            The_Actual : constant Ast.Expression :=
              Ast.Element (The_Call.Arguments, Arg_Index);
         begin
            Actual_Types.Append (Expression_Type (The_Actual, Locals));
            Actual_Immutables.Append
              (Actual_Is_Immutable (The_Actual, Locals));
         end;
      end loop;

      --  Semantics already resolved and typed this call; the lookup recovers the flat overload index.
      if not Find_Symbol
               (Callee_Text,
                Symbols,
                Actual_Types,
                Actual_Immutables,
                Target_Index,
                Callee_Ast)
      then
         return
           Failure
             (Internal_Error,
              The_Call.Name_Span,
              "call '"
              & Callee_Text
              & "' was not resolved by semantic analysis");
      end if;

      for Arg_Index in 1 .. Argument_Count loop
         declare
            Formal     : constant Ast.Parameter :=
              Ast_Parameter_Element (Ast.Parameters (Callee_Ast), Arg_Index);
            Arg_Result : constant Generate_Result :=
              Lower_Expression
                (Ast.Element (The_Call.Arguments, Arg_Index),
                 Locals,
                 Lir_Subroutine,
                 From_Expression (Formal.Parameter_Type));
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

      if Discard_Results then
         for Drop_Index in 1 .. Ast.Return_Arity (Callee_Ast) loop
            pragma Unreferenced (Drop_Index);
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Drop));
         end loop;
      end if;

      return Success;
   end Lower_Call;

   function Lower_Cast_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      --  A bare literal operand is materialized as integer<32> and then range-checked like any other source.
      Source         : constant Lovelace_Types.Lovelace_Type :=
        Numeric.Resolve
          (Expression_Type (The_Expression.Operand.all, Locals),
           Lovelace_Types.Unknown_Type);
      Operand_Result : constant Generate_Result :=
        Lower_Expression
          (The_Expression.Operand.all, Locals, Lir_Subroutine, Source);
   begin
      case Operand_Result.Ok is
         when False =>
            return Operand_Result;

         when True  =>
            null;
      end case;

      Numeric.Append_Cast
        (Lir_Subroutine, Source, From_Expression (The_Expression.Target_Type));
      return Success;
   end Lower_Cast_Expression;

   function Lower_Elsif_Expr_From
     (Elsifs         : Ast.Elsif_Expression_Sequence;
      From_Index     : Positive;
      Else_Arm       : Ast.Expression;
      Opening        : Lovelace.Lir.Opcodes.Opcode;
      Arm_Type       : Lovelace_Types.Lovelace_Type;
      Locals         : in out Local_Map;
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
      case Cond_Result.Ok is
         when False =>
            return Cond_Result;

         when True  =>
            null;
      end case;

      Append_Opening_Result_If (Lir_Subroutine, Opening);

      Then_Result :=
        Lower_Expression
          (Ast.Elsif_Expression_Then (Elsifs, From_Index),
           Locals,
           Lir_Subroutine,
           Arm_Type);
      case Then_Result.Ok is
         when False =>
            return Then_Result;

         when True  =>
            null;
      end case;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Else_Result));

      if From_Index < Ast.Length (Elsifs) then
         Tail_Result :=
           Lower_Elsif_Expr_From
             (Elsifs,
              From_Index + 1,
              Else_Arm,
              Opening,
              Arm_Type,
              Locals,
              Lir_Subroutine);
      else
         Tail_Result :=
           Lower_Expression (Else_Arm, Locals, Lir_Subroutine, Arm_Type);
      end if;
      case Tail_Result.Ok is
         when False =>
            return Tail_Result;

         when True  =>
            null;
      end case;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.End_If_Result));
      return
        (Ok         => True,
         The_Module => Lovelace.Lir.Modules.Create (""),
         others     => <>);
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
      case Cond_Result.Ok is
         when False =>
            return Cond_Result;

         when True  =>
            null;
      end case;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.If_I32));

      Body_Result :=
        Lower_Statement
          (Ast.Elsif_Body (Elsifs, From_Index),
           Symbols,
           Locals,
           Lir_Subroutine);
      case Body_Result.Ok is
         when False =>
            return Body_Result;

         when True  =>
            null;
      end case;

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
         case Tail_Result.Ok is
            when False =>
               return Tail_Result;

            when True  =>
               null;
         end case;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.End_If));
      return
        (Ok         => True,
         The_Module => Lovelace.Lir.Modules.Create (""),
         others     => <>);
   end Lower_Elsif_From;

   function Lower_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Context        : Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.Unknown_Type) return Generate_Result is
   begin
      case The_Expression.Kind is
         when Ast.Boolean_Literal | Ast.Integer_Literal  =>
            return
              Lower_Literal_Expression
                (The_Expression, Locals, Lir_Subroutine, Context);

         when Ast.Name_Reference                         =>
            return
              Lower_Name_Reference (The_Expression, Locals, Lir_Subroutine);

         when Ast.Group_Expression                       =>
            return
              Lower_Expression
                (The_Expression.Operand.all, Locals, Lir_Subroutine, Context);

         when Ast.Unary_Expression                       =>
            return
              Lower_Unary_Expression
                (The_Expression, Locals, Lir_Subroutine, Context);

         when Ast.Binary_Expression                      =>
            return
              Lower_Binary_Expression
                (The_Expression, Locals, Lir_Subroutine, Context);

         when Ast.Between_Expression                     =>
            return
              Lower_Between_Expression
                (The_Expression, Locals, Lir_Subroutine);

         when Ast.If_Expression                          =>
            return
              Lower_If_Expression
                (The_Expression, Locals, Lir_Subroutine, Context);

         when Ast.Cast_Expression                        =>
            return
              Lower_Cast_Expression (The_Expression, Locals, Lir_Subroutine);

         when Ast.Block_Expression | Ast.Loop_Expression =>
            return
              Lower_Yielding_Expression
                (The_Expression, Locals, Lir_Subroutine);

         when Ast.Call_Expression | Ast.Index_Expression =>
            return
              Lower_Call_Or_Index_Expression
                (The_Expression, Locals, Lir_Subroutine);
      end case;
   end Lower_Expression;

   function Lower_Yielding_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result is
   begin
      case The_Expression.Kind is
         when Ast.Block_Expression =>
            return
              Lower_Block_Expression (The_Expression, Locals, Lir_Subroutine);

         when others               =>
            return
              Lower_Loop_Expression (The_Expression, Locals, Lir_Subroutine);
      end case;
   end Lower_Yielding_Expression;

   function Lower_Call_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result is
   begin
      return
        Lower_Call
          (The_Call        => Ast.Call_Of (The_Expression),
           Symbols         => Locals.Symbols,
           Locals          => Locals,
           Lir_Subroutine  => Lir_Subroutine,
           Discard_Results => False);
   end Lower_Call_Expression;

   function Lower_Call_Or_Index_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result is
   begin
      if The_Expression.Kind = Ast.Call_Expression then
         return Lower_Call_Expression (The_Expression, Locals, Lir_Subroutine);
      end if;
      return Lower_Index_Expression (The_Expression, Locals, Lir_Subroutine);
   end Lower_Call_Or_Index_Expression;

   function Lower_If_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Context        : Lovelace_Types.Lovelace_Type) return Generate_Result
   is
      Elsifs      : constant Ast.Elsif_Expression_Sequence :=
        The_Expression.Elsifs;
      Join_Type   : constant Lovelace_Types.Lovelace_Type :=
        Numeric.Resolve (Expression_Type (The_Expression, Locals), Context);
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
      case Cond_Result.Ok is
         when False =>
            return Cond_Result;

         when True  =>
            null;
      end case;

      Append_Opening_Result_If (Lir_Subroutine, Opening);

      Then_Result :=
        Lower_Expression
          (The_Expression.Operand.all, Locals, Lir_Subroutine, Join_Type);
      case Then_Result.Ok is
         when False =>
            return Then_Result;

         when True  =>
            null;
      end case;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Else_Result));

      if Ast.Length (Elsifs) > 0 then
         Tail_Result :=
           Lower_Elsif_Expr_From
             (Elsifs,
              1,
              The_Expression.Right.all,
              Opening,
              Join_Type,
              Locals,
              Lir_Subroutine);
      else
         Tail_Result :=
           Lower_Expression
             (The_Expression.Right.all, Locals, Lir_Subroutine, Join_Type);
      end if;
      case Tail_Result.Ok is
         when False =>
            return Tail_Result;

         when True  =>
            null;
      end case;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.End_If_Result));
      return
        (Ok         => True,
         The_Module => Lovelace.Lir.Modules.Create (""),
         others     => <>);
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
      case Cond_Result.Ok is
         when False =>
            return Cond_Result;

         when True  =>
            null;
      end case;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.If_I32));

      Then_Result :=
        Lower_Statement
          (Ast.Then_Body (The_Statement), Symbols, Locals, Lir_Subroutine);
      case Then_Result.Ok is
         when False =>
            return Then_Result;

         when True  =>
            null;
      end case;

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
         case Tail_Result.Ok is
            when False =>
               return Tail_Result;

            when True  =>
               null;
         end case;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.End_If));
      return
        (Ok         => True,
         The_Module => Lovelace.Lir.Modules.Create (""),
         others     => <>);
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

      case Matched.Kind is
         when Intrinsics.Print_Integer_Stdout =>
            Lovelace.Lir.Subroutines.Set_Intrinsic (Lir_Subroutine);
            return Success;

         when Intrinsics.Arrays_Length        =>
            --  Ordinary LIR body: load u32 length at pointer + 0.
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation   => Lovelace.Lir.Opcodes.Local_Get,
                Local_Index => 1));
            Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.I32_Load);
            return Success;
      end case;
   end Lower_Intrinsic_Subroutine;

   function Lower_Literal_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Context        : Lovelace_Types.Lovelace_Type) return Generate_Result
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
              (Ok         => True,
               The_Module => Lovelace.Lir.Modules.Create (""),
               others     => <>);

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
                     Numeric.Append_Integer_Constant
                       (Lir_Subroutine,
                        Numeric.Resolve
                          (Expression_Type (The_Expression, Locals), Context),
                        Interfaces.Integer_64 (Evaluated.Value));
                     return Success;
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

   function Lower_Loop_Statement
     (The_Statement  : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      package Opcodes renames Lovelace.Lir.Opcodes;
      package Subroutines renames Lovelace.Lir.Subroutines;

      procedure Append_Br (Depth : Interfaces.Unsigned_32);
      --  Append unconditional Br with relative label depth.

      procedure Append_Br_If (Depth : Interfaces.Unsigned_32);
      --  Append Br_If with relative label depth.

      procedure Append_Nullary (Operation : Opcodes.Opcode);
      --  Append a nullary opcode (defaults for unused discriminants).

      function Lower_Body_Then_Continue return Generate_Result;
      --  Lower body then Br 0.

      function Lower_Condition_Then_Exit return Generate_Result;
      --  Lower while-shaped exit: condition; Eqz_I32; Br_If 1.

      function Lower_For_Loop return Generate_Result;
      --  Temps + INDEX:=FROM + while-shaped range continue test + INDEX+=STEP.

      function Lower_While_Shaped return Generate_Result;
      --  block / loop / cond / eqz / br_if 1 / body / br 0 / end / end.

      function Lower_Do_While_Loop return Generate_Result;
      --  body first, then condition; Br_If 0 to continue while true.

      function Lower_Repeat_Until_Loop return Generate_Result;
      --  body first, then condition; Eqz + Br_If 0 to continue until true.

      function Lower_Forever_Loop return Generate_Result;
      --  loop / body / br 0 / end (no exit condition).

      procedure Append_Br (Depth : Interfaces.Unsigned_32) is
      begin
         Subroutines.Append_Instruction
           (Lir_Subroutine, (Operation => Opcodes.Br, Label_Depth => Depth));
      end Append_Br;

      procedure Append_Br_If (Depth : Interfaces.Unsigned_32) is
      begin
         Subroutines.Append_Instruction
           (Lir_Subroutine,
            (Operation => Opcodes.Br_If, Label_Depth => Depth));
      end Append_Br_If;

      procedure Append_Nullary (Operation : Opcodes.Opcode) is
      begin
         case Operation is
            when Opcodes.Block      =>
               Subroutines.Append_Instruction
                 (Lir_Subroutine, (Operation => Opcodes.Block));

            when Opcodes.Begin_Loop =>
               Subroutines.Append_Instruction
                 (Lir_Subroutine, (Operation => Opcodes.Begin_Loop));

            when Opcodes.End_Block  =>
               Subroutines.Append_Instruction
                 (Lir_Subroutine, (Operation => Opcodes.End_Block));

            when Opcodes.End_Loop   =>
               Subroutines.Append_Instruction
                 (Lir_Subroutine, (Operation => Opcodes.End_Loop));

            when Opcodes.Eqz_I32    =>
               Subroutines.Append_Instruction
                 (Lir_Subroutine, (Operation => Opcodes.Eqz_I32));

            when Opcodes.And_I32    =>
               Subroutines.Append_Instruction
                 (Lir_Subroutine, (Operation => Opcodes.And_I32));

            when Opcodes.Or_I32     =>
               Subroutines.Append_Instruction
                 (Lir_Subroutine, (Operation => Opcodes.Or_I32));

            when others             =>
               null;
         end case;
      end Append_Nullary;

      function Lower_Body_Then_Continue return Generate_Result is
         Body_Result : constant Generate_Result :=
           Lower_Loop_Body
             (Ast.Loop_Body (The_Statement), Symbols, Locals, Lir_Subroutine);
      begin
         case Body_Result.Ok is
            when False =>
               return Body_Result;

            when True  =>
               null;
         end case;
         Append_Br (0);
         return Success;
      end Lower_Body_Then_Continue;

      function Lower_Condition_Then_Exit return Generate_Result is
         Cond_Result : constant Generate_Result :=
           Lower_Expression
             (Ast.Loop_Condition (The_Statement), Locals, Lir_Subroutine);
      begin
         case Cond_Result.Ok is
            when False =>
               return Cond_Result;

            when True  =>
               null;
         end case;
         Append_Nullary (Opcodes.Eqz_I32);
         Append_Br_If (1);
         return Success;
      end Lower_Condition_Then_Exit;

      function Lower_For_Loop return Generate_Result is
         Index_Target : constant Ast.Assignment_Target :=
           Ast.For_Index (The_Statement);
         Index_Name   : constant String :=
           Ada.Strings.Unbounded.To_String (Index_Target.Name);
         Index_Slot   : Positive;
         Index_Type   : Lovelace_Types.Lovelace_Type;
         Storage      : Lovelace.Lir.Types.Value_Type;
         From_Slot    : Interfaces.Unsigned_32;
         To_Slot      : Interfaces.Unsigned_32;
         Step_Slot    : Interfaces.Unsigned_32;
         Step_Opt     : constant Ast.Expression_Option :=
           Ast.For_Step (The_Statement);
         Eval_Result  : Generate_Result;
         Body_Result  : Generate_Result;

         function Alloc_Temp (Suffix : String) return Interfaces.Unsigned_32;
         --  Append a synthetic for.* local; bump Locals.Next_Slot when needed.

         procedure Emit_Continue_Test;
         --  continue = (STEP >= 0 and INDEX <= TO) or (STEP < 0 and INDEX >= TO);
         --  then Eqz / Br_If 1 to exit when false.

         procedure Local_Get (Slot : Interfaces.Unsigned_32);
         procedure Local_Set (Slot : Interfaces.Unsigned_32);

         function Alloc_Temp (Suffix : String) return Interfaces.Unsigned_32 is
            Slot       : constant Positive :=
              Numeric.Next_Local_Slot (Lir_Subroutine);
            Slot_Image : constant String :=
              Ada.Strings.Fixed.Trim (Positive'Image (Slot), Ada.Strings.Left);
         begin
            Subroutines.Append_Local
              (Lir_Subroutine, "for." & Suffix & "." & Slot_Image, Storage);
            --  Slot is the next free LIR index; keep the binder map in sync.
            Locals.Next_Slot := Slot + 1;
            return Interfaces.Unsigned_32 (Slot);
         end Alloc_Temp;

         procedure Emit_Continue_Test is
         begin
            Local_Get (Step_Slot);
            Numeric.Append_Integer_Constant (Lir_Subroutine, Index_Type, 0);
            Numeric.Append_Binary
              (Lir_Subroutine, Index_Type, Ast.Greater_Equal);
            Local_Get (Interfaces.Unsigned_32 (Index_Slot));
            Local_Get (To_Slot);
            Numeric.Append_Binary (Lir_Subroutine, Index_Type, Ast.Less_Equal);
            Append_Nullary (Opcodes.And_I32);

            Local_Get (Step_Slot);
            Numeric.Append_Integer_Constant (Lir_Subroutine, Index_Type, 0);
            Numeric.Append_Binary (Lir_Subroutine, Index_Type, Ast.Less);
            Local_Get (Interfaces.Unsigned_32 (Index_Slot));
            Local_Get (To_Slot);
            Numeric.Append_Binary
              (Lir_Subroutine, Index_Type, Ast.Greater_Equal);
            Append_Nullary (Opcodes.And_I32);

            Append_Nullary (Opcodes.Or_I32);
            Append_Nullary (Opcodes.Eqz_I32);
            Append_Br_If (1);
         end Emit_Continue_Test;

         procedure Local_Get (Slot : Interfaces.Unsigned_32) is
         begin
            Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation => Opcodes.Local_Get, Local_Index => Slot));
         end Local_Get;

         procedure Local_Set (Slot : Interfaces.Unsigned_32) is
         begin
            Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation => Opcodes.Local_Set, Local_Index => Slot));
         end Local_Set;
      begin
         case Find_Local (Locals, Index_Name, Index_Slot, Index_Type) is
            when False =>
               return
                 Failure
                   (Internal_Error,
                    Index_Target.Name_Span,
                    "for index '"
                    & Index_Name
                    & "' was not resolved by semantic analysis");

            when True  =>
               null;
         end case;

         case Index_Type.Class = Lovelace_Types.Integer_Class is
            when True  =>
               Storage := Map_Value_Type (Index_Type.Expression);

            when False =>
               Storage := Lovelace.Lir.Types.I32;
         end case;

         From_Slot := Alloc_Temp ("from");
         To_Slot := Alloc_Temp ("to");
         Step_Slot := Alloc_Temp ("step");

         Eval_Result :=
           Lower_Expression
             (Ast.For_From (The_Statement),
              Locals,
              Lir_Subroutine,
              Index_Type);
         case Eval_Result.Ok is
            when False =>
               return Eval_Result;

            when True  =>
               null;
         end case;
         Local_Set (From_Slot);

         Eval_Result :=
           Lower_Expression
             (Ast.For_To (The_Statement), Locals, Lir_Subroutine, Index_Type);
         case Eval_Result.Ok is
            when False =>
               return Eval_Result;

            when True  =>
               null;
         end case;
         Local_Set (To_Slot);

         if Step_Opt.Present then
            Eval_Result :=
              Lower_Expression
                (Step_Opt.Value, Locals, Lir_Subroutine, Index_Type);
            case Eval_Result.Ok is
               when False =>
                  return Eval_Result;

               when True  =>
                  null;
            end case;
         else
            Numeric.Append_Integer_Constant (Lir_Subroutine, Index_Type, 1);
         end if;
         Local_Set (Step_Slot);

         Local_Get (From_Slot);
         Local_Set (Interfaces.Unsigned_32 (Index_Slot));

         Append_Nullary (Opcodes.Block);
         Append_Nullary (Opcodes.Begin_Loop);
         Emit_Continue_Test;

         Body_Result :=
           Lower_Loop_Body
             (Ast.Loop_Body (The_Statement), Symbols, Locals, Lir_Subroutine);
         case Body_Result.Ok is
            when False =>
               return Body_Result;

            when True  =>
               null;
         end case;

         Local_Get (Interfaces.Unsigned_32 (Index_Slot));
         Local_Get (Step_Slot);
         Numeric.Append_Binary (Lir_Subroutine, Index_Type, Ast.Add);
         Local_Set (Interfaces.Unsigned_32 (Index_Slot));
         Append_Br (0);
         Append_Nullary (Opcodes.End_Loop);
         Append_Nullary (Opcodes.End_Block);
         return Success;
      end Lower_For_Loop;

      function Lower_While_Shaped return Generate_Result is
         Exit_Result : Generate_Result;
         Cont_Result : Generate_Result;
      begin
         Append_Nullary (Opcodes.Block);
         Append_Nullary (Opcodes.Begin_Loop);
         Exit_Result := Lower_Condition_Then_Exit;
         case Exit_Result.Ok is
            when False =>
               return Exit_Result;

            when True  =>
               null;
         end case;
         Cont_Result := Lower_Body_Then_Continue;
         case Cont_Result.Ok is
            when False =>
               return Cont_Result;

            when True  =>
               null;
         end case;
         Append_Nullary (Opcodes.End_Loop);
         Append_Nullary (Opcodes.End_Block);
         return Success;
      end Lower_While_Shaped;

      function Lower_Do_While_Loop return Generate_Result is
         Body_Result : Generate_Result;
         Cond_Result : Generate_Result;
      begin
         Append_Nullary (Opcodes.Block);
         Append_Nullary (Opcodes.Begin_Loop);
         Body_Result :=
           Lower_Loop_Body
             (Ast.Loop_Body (The_Statement), Symbols, Locals, Lir_Subroutine);
         case Body_Result.Ok is
            when False =>
               return Body_Result;

            when True  =>
               null;
         end case;
         Cond_Result :=
           Lower_Expression
             (Ast.Loop_Condition (The_Statement), Locals, Lir_Subroutine);
         case Cond_Result.Ok is
            when False =>
               return Cond_Result;

            when True  =>
               null;
         end case;
         Append_Br_If (0);
         Append_Nullary (Opcodes.End_Loop);
         Append_Nullary (Opcodes.End_Block);
         return Success;
      end Lower_Do_While_Loop;

      function Lower_Repeat_Until_Loop return Generate_Result is
         Body_Result : Generate_Result;
         Cond_Result : Generate_Result;
      begin
         Append_Nullary (Opcodes.Block);
         Append_Nullary (Opcodes.Begin_Loop);
         Body_Result :=
           Lower_Loop_Body
             (Ast.Loop_Body (The_Statement), Symbols, Locals, Lir_Subroutine);
         case Body_Result.Ok is
            when False =>
               return Body_Result;

            when True  =>
               null;
         end case;
         Cond_Result :=
           Lower_Expression
             (Ast.Loop_Condition (The_Statement), Locals, Lir_Subroutine);
         case Cond_Result.Ok is
            when False =>
               return Cond_Result;

            when True  =>
               null;
         end case;
         Append_Nullary (Opcodes.Eqz_I32);
         Append_Br_If (0);
         Append_Nullary (Opcodes.End_Loop);
         Append_Nullary (Opcodes.End_Block);
         return Success;
      end Lower_Repeat_Until_Loop;

      function Lower_Forever_Loop return Generate_Result is
         Cont_Result : Generate_Result;
      begin
         Append_Nullary (Opcodes.Begin_Loop);
         Cont_Result := Lower_Body_Then_Continue;
         case Cont_Result.Ok is
            when False =>
               return Cont_Result;

            when True  =>
               null;
         end case;
         Append_Nullary (Opcodes.End_Loop);
         return Success;
      end Lower_Forever_Loop;
   begin
      case Ast.Loop_Kind_Of (The_Statement) is
         when Ast.While_Loop        =>
            return Lower_While_Shaped;

         when Ast.Do_While_Loop     =>
            return Lower_Do_While_Loop;

         when Ast.Repeat_Until_Loop =>
            return Lower_Repeat_Until_Loop;

         when Ast.Forever_Loop      =>
            return Lower_Forever_Loop;

         when Ast.For_Loop          =>
            return Lower_For_Loop;
      end case;
   end Lower_Loop_Statement;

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
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Left_Result : constant Generate_Result :=
        Lower_Expression (The_Expression.Left.all, Locals, Lir_Subroutine);
   begin
      case Left_Result.Ok is
         when False =>
            return Left_Result;

         when True  =>
            null;
      end case;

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
         case Right_Result.Ok is
            when False =>
               return Right_Result;

            when True  =>
               null;
         end case;
      end;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation => Lovelace.Lir.Opcodes.End_Short_Circuit));
      return
        (Ok         => True,
         The_Module => Lovelace.Lir.Modules.Create (""),
         others     => <>);
   end Lower_Short_Circuit_Binary;

   function Lower_Source_Subroutine
     (Symbol         : Flat_Symbol;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Bound_Checks   : Boolean;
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

      Locals.Symbols := Symbols;
      Locals.Bound_Checks := Bound_Checks;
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
               Lovelace_Types.From_Expression (The_Parameter.Parameter_Type),
               The_Parameter.Immutable);
         end;
      end loop;
      Locals.Next_Slot := Param_Count + 1;

      if Ast.Has_Expression_Body (Symbol.The_Subroutine) then
         declare
            Bodies       : constant Ast.Expression_Sequence :=
              Ast.Body_Expressions (Symbol.The_Subroutine);
            Returns      : constant Ast.Type_Expression_Sequence :=
              Ast.Return_Types (Symbol.The_Subroutine);
            Body_Arity   : constant Natural :=
              Ast.Body_Arity (Symbol.The_Subroutine);
            Return_Arity : constant Natural :=
              Ast.Return_Arity (Symbol.The_Subroutine);
         begin
            if Body_Arity = 1 then
               declare
                  Expected    : constant Lovelace_Types.Lovelace_Type :=
                    Type_From_Return_Types (Returns);
                  Body_Result : constant Generate_Result :=
                    Lower_Expression
                      (Ast.Element (Bodies, 1),
                       Locals,
                       Lir_Subroutine,
                       Expected);
               begin
                  case Body_Result.Ok is
                     when False =>
                        return Body_Result;

                     when True  =>
                        null;
                  end case;
               end;
            else
               for Index in 1 .. Body_Arity loop
                  declare
                     Expected    : Lovelace_Types.Lovelace_Type :=
                       Lovelace_Types.Unknown_Type;
                     Body_Result : Generate_Result;
                  begin
                     pragma
                       Annotate
                         (Xcov,
                          Exempt_On,
                          "Body_Arity > Return_Arity rejected by semantics");
                     if Index <= Return_Arity then
                        Expected :=
                          From_Expression (Ast.Element (Returns, Index));
                     end if;
                     pragma Annotate (Xcov, Exempt_Off);

                     Body_Result :=
                       Lower_Expression
                         (Ast.Element (Bodies, Index),
                          Locals,
                          Lir_Subroutine,
                          Expected);
                     case Body_Result.Ok is
                        when False =>
                           return Body_Result;

                        when True  =>
                           null;
                     end case;
                  end;
               end loop;
            end if;

            return Success;
         end;
      end if;

      return
        Lower_Statement
          (The_Statement  => Ast.Get_Body_Statement (Symbol.The_Subroutine),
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
         when Ast.Call              =>
            return
              Lower_Call
                (The_Call        => Ast.Call_Of (The_Statement),
                 Symbols         => Symbols,
                 Locals          => Locals,
                 Lir_Subroutine  => Lir_Subroutine,
                 Discard_Results => True);

         when Ast.Assignment        =>
            return
              Lower_Assignment
                (Ast.Assignment_Of (The_Statement), Locals, Lir_Subroutine);

         when Ast.Result_Assignment =>
            return
              Lower_Result_Assignment
                (Ast.Result_Values (The_Statement), Locals, Lir_Subroutine);

         when Ast.Nested_Block      =>
            declare
               The_Block   : constant Ast.Block :=
                 Ast.Block_Of (The_Statement);
               Profile     : constant Yielding_Profile :=
                 Compute_Yielding_Profile_From_Block (The_Block, Locals);
               Body_Result : Generate_Result;
            begin
               Enter_Yielding (Profile, Locals, Lir_Subroutine);
               Body_Result :=
                 Lower_Statement_Body
                   (The_Body       => The_Block,
                    Symbols        => Symbols,
                    Locals         => Locals,
                    Lir_Subroutine => Lir_Subroutine);
               Leave_Yielding (Locals, Lir_Subroutine, Load_Values => False);
               return Body_Result;
            end;

         when Ast.If_Statement      =>
            return
              Lower_If_Statement
                (The_Statement, Symbols, Locals, Lir_Subroutine);

         when Ast.Loop_Statement    =>
            declare
               Profile     : constant Yielding_Profile :=
                 Compute_Yielding_Profile_From_Loop (The_Statement, Locals);
               Loop_Result : Generate_Result;
            begin
               Enter_Yielding (Profile, Locals, Lir_Subroutine);
               Loop_Result :=
                 Lower_Loop_Statement
                   (The_Statement, Symbols, Locals, Lir_Subroutine);
               Leave_Yielding (Locals, Lir_Subroutine, Load_Values => False);
               return Loop_Result;
            end;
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

      declare
         Has_Arrays : constant Boolean := Block_Has_Array (The_Body);
         Mark_Slot  : Positive := 1;
      begin
         if Has_Arrays then
            Mark_Slot :=
              Alloc_Hidden
                (Locals, Lir_Subroutine, "array.mark", Lovelace.Lir.Types.I64);
            Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Memory_Save);
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation   => Lovelace.Lir.Opcodes.Local_Set,
                Local_Index => Interfaces.Unsigned_32 (Mark_Slot)));

            declare
               Alloc_Result : constant Generate_Result :=
                 Allocate_Block_Arrays (The_Body, Locals, Lir_Subroutine);
            begin
               case Alloc_Result.Ok is
                  when False =>
                     Pop_Scope (Locals);
                     return Alloc_Result;

                  when True  =>
                     null;
               end case;
            end;
         end if;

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

         if Has_Arrays then
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation   => Lovelace.Lir.Opcodes.Local_Get,
                Local_Index => Interfaces.Unsigned_32 (Mark_Slot)));
            Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Memory_Restore);
         end if;
      end;

      Pop_Scope (Locals);
      return
        (Ok         => True,
         The_Module => Lovelace.Lir.Modules.Create (""),
         others     => <>);
   end Lower_Statement_Body;

   function Lower_Symbol
     (Units        : Unit_Graph.Compilation_Set;
      Symbols      : Flat_Symbol_Vectors.Vector;
      Symbol       : Flat_Symbol;
      Bound_Checks : Boolean;
      Lir_Module   : in out Lovelace.Lir.Modules.Module) return Generate_Result
   is
      The_Signature  : constant Lovelace.Lir.Subroutines.Signature :=
        (Name         => Symbol.Lir_Name,
         Return_Types =>
           Map_Return_Types (Ast.Return_Types (Symbol.The_Subroutine)),
         Parameters   =>
           Map_Parameters (Ast.Parameters (Symbol.The_Subroutine)));
      Lir_Subroutine : Lovelace.Lir.Subroutines.Subroutine :=
        Lovelace.Lir.Subroutines.Create
          (The_Signature => The_Signature, Flags => Lir_Create_Flags (Symbol));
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

      Body_Result :=
        Lower_Symbol_Flags (Symbol, Symbols, Bound_Checks, Lir_Subroutine);
      case Body_Result.Ok is
         when False =>
            return Body_Result;

         when True  =>
            null;
      end case;

      Lovelace.Lir.Modules.Append_Subroutine (Lir_Module, Lir_Subroutine);
      return Success;
   end Lower_Symbol;

   function Lower_Symbol_Flags
     (Symbol         : Flat_Symbol;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Bound_Checks   : Boolean;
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
         return
           Lower_Source_Subroutine
             (Symbol, Symbols, Bound_Checks, Lir_Subroutine);
      end if;
   end Lower_Symbol_Flags;

   function Lower_Unary_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Context        : Lovelace_Types.Lovelace_Type) return Generate_Result
   is
      Operand_Type   : constant Lovelace_Types.Lovelace_Type :=
        Numeric.Resolve
          (Expression_Type (The_Expression.Operand.all, Locals), Context);
      Operand_Result : Generate_Result;
   begin
      if The_Expression.Unary_Op = Ast.Unary_Minus then
         Numeric.Append_Negate_Prefix (Lir_Subroutine, Operand_Type);
      end if;

      Operand_Result :=
        Lower_Expression
          (The_Expression.Operand.all, Locals, Lir_Subroutine, Operand_Type);
      case Operand_Result.Ok is
         when False =>
            return Operand_Result;

         when True  =>
            null;
      end case;

      case The_Expression.Unary_Op is
         when Ast.Unary_Plus  =>
            null;

         when Ast.Unary_Minus =>
            Numeric.Append_Negate_Suffix (Lir_Subroutine, Operand_Type);

         when Ast.Unary_Not   =>
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Lovelace.Lir.Opcodes.Eqz_I32));
      end case;
      return Success;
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

   function Map_Return_Types
     (Returns : Ast.Type_Expression_Sequence)
      return Lovelace.Lir.Types.Value_Type_Sequence
   is
      Result : Lovelace.Lir.Types.Value_Type_Sequence :=
        Lovelace.Lir.Types.Empty_Sequence;
   begin
      for Index in 1 .. Ast.Length (Returns) loop
         Lovelace.Lir.Types.Append
           (Result, Map_Value_Type (Ast.Element (Returns, Index)));
      end loop;

      return Result;
   end Map_Return_Types;

   function Type_From_Return_Types
     (Return_Types : Ast.Type_Expression_Sequence)
      return Lovelace_Types.Lovelace_Type
   is
      Count : constant Natural := Ast.Length (Return_Types);
   begin
      pragma
        Annotate
          (Xcov,
           Exempt_On,
           "empty Return_Types is procedure/unit; rare as call-expression type");
      if Count = 0 then
         return From_Expression (Lovelace.Compiler.Types.Unit_Type);
      end if;
      pragma Annotate (Xcov, Exempt_Off);

      if Count = 1 then
         return From_Expression (Ast.Element (Return_Types, 1));
      end if;

      declare
         Components : Lovelace_Types.Component_Sequence :=
           Lovelace_Types.Empty_Component_Sequence;
      begin
         for Index in 1 .. Count loop
            Lovelace_Types.Append
              (Components,
               From_Expression (Ast.Element (Return_Types, Index)));
         end loop;
         return Lovelace_Types.Tuple_Type (Components);
      end;
   end Type_From_Return_Types;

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

         when Lovelace.Compiler.Types.Array_Kind   =>
            return Lovelace.Lir.Types.I64;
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
      --  Every Push_Scope has a matching Pop_Scope.
      The_Map.Scopes.Delete_Last;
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
      return Numeric.Result_If_Opcode (Arm_Type, Operation);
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
      return
        (Ok         => True,
         The_Module => Lovelace.Lir.Modules.Create (""),
         Error      =>
           (Code   => Internal_Error,
            Span   =>
              (First => (Byte_Index => 1, Line => 1, Column => 1),
               Last  => (Byte_Index => 1, Line => 1, Column => 1)),
            Detail => Ada.Strings.Unbounded.Null_Unbounded_String));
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
            return (Ok => True, The_Module => Lir_Module, others => <>);

         when False =>
            return
              Failure
                (Internal_Error,
                 Ast.Name_Span (Root_Unit),
                 "LIR Validate failed: "
                 & Lovelace.Lir.Errors.Error_Code'Image (Validation.Error));
      end case;
   end Validate_Module;

   function Component_Type_At
     (The_Type : Lovelace_Types.Lovelace_Type; Index : Positive)
      return Lovelace_Types.Lovelace_Type is
   begin
      if The_Type.Class = Lovelace_Types.Tuple_Class then
         return Lovelace_Types.Component (The_Type, Index);
      end if;
      return The_Type;
   end Component_Type_At;

   procedure Join_Result_Site
     (Profile   : in out Yielding_Profile;
      Site_Type : Lovelace_Types.Lovelace_Type;
      Arity     : Natural);
   --  First site sets Profile; later sites require matching arity and Check_Join.

   procedure Join_Result_Site
     (Profile   : in out Yielding_Profile;
      Site_Type : Lovelace_Types.Lovelace_Type;
      Arity     : Natural)
   is
      Outcome : Typecheck.Type_Result;
   begin
      if not Profile.Saw then
         Profile := (Saw => True, Arity => Arity, Joined => Site_Type);
         return;
      end if;
      if Profile.Arity /= Arity then
         Profile.Joined := Lovelace_Types.Unknown_Type;
         return;
      end if;
      Outcome := Typecheck.Check_Join (Profile.Joined, Site_Type);
      case Outcome.Ok is
         when True  =>
            Profile.Joined := Outcome.The_Type;

         when False =>
            Profile.Joined := Lovelace_Types.Unknown_Type;
      end case;
   end Join_Result_Site;

   procedure Walk_Result_Sites
     (The_Statement          : Ast.Statement;
      Locals                 : Local_Map;
      Profile                : in out Yielding_Profile;
      Inside_Loop_Body_Block : Boolean);
   --  Collect := sites. Nested_Block is a separate construct unless Inside_Loop_Body_Block.

   procedure Walk_Result_Sites
     (The_Statement          : Ast.Statement;
      Locals                 : Local_Map;
      Profile                : in out Yielding_Profile;
      Inside_Loop_Body_Block : Boolean)
   is
      Values     : Ast.Expression_Sequence;
      Count      : Natural;
      Components : Lovelace_Types.Component_Sequence;
      Value_Type : Lovelace_Types.Lovelace_Type;
      Site_Type  : Lovelace_Types.Lovelace_Type;
   begin
      case Ast.Kind (The_Statement) is
         when Ast.Result_Assignment                          =>
            Values := Ast.Result_Values (The_Statement);
            Count := Ast.Length (Values);
            Components := Lovelace_Types.Empty_Component_Sequence;
            for Index in 1 .. Count loop
               Value_Type :=
                 Expression_Type (Ast.Element (Values, Index), Locals);
               Lovelace_Types.Append (Components, Value_Type);
            end loop;
            Site_Type :=
              (if Count = 1
               then Lovelace_Types.Element (Components, 1)
               else Lovelace_Types.Tuple_Type (Components));
            Join_Result_Site (Profile, Site_Type, Count);

         when Ast.Nested_Block                               =>
            if Inside_Loop_Body_Block then
               declare
                  Body_Items : constant Ast.Statement_Sequence :=
                    Ast.Statements (Ast.Block_Of (The_Statement));
               begin
                  for Index in 1 .. Ast.Length (Body_Items) loop
                     Walk_Result_Sites
                       (Ast.Element (Body_Items, Index),
                        Locals,
                        Profile,
                        Inside_Loop_Body_Block => False);
                  end loop;
               end;
            end if;

         when Ast.If_Statement                               =>
            Walk_Result_Sites
              (Ast.Then_Body (The_Statement),
               Locals,
               Profile,
               Inside_Loop_Body_Block => False);
            declare
               Elsifs : constant Ast.Elsif_Sequence :=
                 Ast.Elsifs (The_Statement);
            begin
               for Index in 1 .. Ast.Length (Elsifs) loop
                  Walk_Result_Sites
                    (Ast.Elsif_Body (Elsifs, Index),
                     Locals,
                     Profile,
                     Inside_Loop_Body_Block => False);
               end loop;
            end;
            if Ast.Has_Else (The_Statement) then
               Walk_Result_Sites
                 (Ast.Else_Body (The_Statement),
                  Locals,
                  Profile,
                  Inside_Loop_Body_Block => False);
            end if;

         when Ast.Call | Ast.Assignment | Ast.Loop_Statement =>
            null;
      end case;
   end Walk_Result_Sites;

   function Compute_Yielding_Profile_From_Block
     (The_Block : Ast.Block; Locals : Local_Map) return Yielding_Profile
   is
      Profile    : Yielding_Profile;
      Body_Items : constant Ast.Statement_Sequence :=
        Ast.Statements (The_Block);
   begin
      for Index in 1 .. Ast.Length (Body_Items) loop
         Walk_Result_Sites
           (Ast.Element (Body_Items, Index),
            Locals,
            Profile,
            Inside_Loop_Body_Block => False);
      end loop;
      return Profile;
   end Compute_Yielding_Profile_From_Block;

   function Compute_Yielding_Profile_From_Loop
     (The_Loop : Ast.Statement; Locals : Local_Map) return Yielding_Profile
   is
      Profile   : Yielding_Profile;
      Loop_Body : constant Ast.Statement := Ast.Loop_Body (The_Loop);
   begin
      case Ast.Kind (Loop_Body) is
         when Ast.Nested_Block =>
            Walk_Result_Sites
              (Loop_Body, Locals, Profile, Inside_Loop_Body_Block => True);

         when others           =>
            Walk_Result_Sites
              (Loop_Body, Locals, Profile, Inside_Loop_Body_Block => False);
      end case;
      return Profile;
   end Compute_Yielding_Profile_From_Loop;

   procedure Append_Default_Init
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      The_Type       : Lovelace_Types.Lovelace_Type);
   --  Push a typed zero / false for result-temp initialization.

   procedure Append_Default_Init
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      The_Type       : Lovelace_Types.Lovelace_Type) is
   begin
      case The_Type.Class is
         when Lovelace_Types.Boolean_Class
            | Lovelace_Types.Integer_Class
            | Lovelace_Types.Integer_Literal_Class =>
            Numeric.Append_Integer_Constant (Lir_Subroutine, The_Type, 0);

         when Lovelace_Types.Float_Class           =>
            case The_Type.Expression.Float_Bit_Size is
               when Lovelace.Compiler.Types.Bits_64 =>
                  Lovelace.Lir.Subroutines.Append_Instruction
                    (Lir_Subroutine,
                     (Operation     => Lovelace.Lir.Opcodes.Constant_F64,
                      Immediate_F64 => 0));

               when Lovelace.Compiler.Types.Bits_32 =>
                  Lovelace.Lir.Subroutines.Append_Instruction
                    (Lir_Subroutine,
                     (Operation     => Lovelace.Lir.Opcodes.Constant_F32,
                      Immediate_F32 => 0));
            end case;

         when others                               =>
            Numeric.Append_Integer_Constant
              (Lir_Subroutine, Lovelace_Types.Boolean_Type, 0);
      end case;
   end Append_Default_Init;

   procedure Enter_Yielding
     (Profile        : Yielding_Profile;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
   is
      Frame : Yielding_Frame;
      Count : Natural;
      Comp  : Lovelace_Types.Lovelace_Type;
      Slot  : Positive;
      Image : Ada.Strings.Unbounded.Unbounded_String;
   begin
      --  Backend: result temps are ordinary Local_Get/Local_Set (no new opcodes).
      if not Profile.Saw then
         Frame.Active := False;
         Yielding_Frame_Vectors.Append (Locals.Yielding, Frame);
         return;
      end if;

      Count :=
        (if Profile.Joined.Class = Lovelace_Types.Tuple_Class
         then Lovelace_Types.Component_Count (Profile.Joined)
         else 1);
      Frame.Active := True;
      for Index in 1 .. Count loop
         Comp := Component_Type_At (Profile.Joined, Index);
         Slot := Numeric.Next_Local_Slot (Lir_Subroutine);
         Image :=
           Ada.Strings.Unbounded.To_Unbounded_String
             ("result."
              & Ada.Strings.Fixed.Trim
                  (Positive'Image (Index), Ada.Strings.Left)
              & "."
              & Ada.Strings.Fixed.Trim
                  (Positive'Image (Slot), Ada.Strings.Left));
         Lovelace.Lir.Subroutines.Append_Local
           (Lir_Subroutine,
            Ada.Strings.Unbounded.To_String (Image),
            Map_Value_Type (Comp.Expression));
         Locals.Next_Slot := Slot + 1;
         Append_Default_Init (Lir_Subroutine, Comp);
         Lovelace.Lir.Subroutines.Append_Instruction
           (Lir_Subroutine,
            (Operation   => Lovelace.Lir.Opcodes.Local_Set,
             Local_Index => Interfaces.Unsigned_32 (Slot)));
         Result_Slot_Vectors.Append
           (Frame.Slots,
            Result_Slot'
              (Index => Interfaces.Unsigned_32 (Slot), Value_Type => Comp));
      end loop;
      Yielding_Frame_Vectors.Append (Locals.Yielding, Frame);
   end Enter_Yielding;

   procedure Leave_Yielding
     (Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Load_Values    : Boolean)
   is
      Frame : Yielding_Frame;
   begin
      --  Every Enter_Yielding pushes a frame; Leave always pairs with Enter.
      Frame := Locals.Yielding.Last_Element;
      Locals.Yielding.Delete_Last;
      if Load_Values and then Frame.Active then
         for Index in 1 .. Natural (Frame.Slots.Length) loop
            declare
               Slot : constant Result_Slot :=
                 Result_Slot_At (Frame.Slots, Index);
            begin
               Lovelace.Lir.Subroutines.Append_Instruction
                 (Lir_Subroutine,
                  (Operation   => Lovelace.Lir.Opcodes.Local_Get,
                   Local_Index => Slot.Index));
            end;
         end loop;
      end if;
   end Leave_Yielding;

   function Lower_Block_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      The_Block   : constant Ast.Block := Ast.Block_Of (The_Expression);
      Profile     : constant Yielding_Profile :=
        Compute_Yielding_Profile_From_Block (The_Block, Locals);
      Body_Result : Generate_Result;
   begin
      Enter_Yielding (Profile, Locals, Lir_Subroutine);
      Body_Result :=
        Lower_Statement_Body
          (The_Body       => The_Block,
           Symbols        => Locals.Symbols,
           Locals         => Locals,
           Lir_Subroutine => Lir_Subroutine);
      case Body_Result.Ok is
         when False =>
            Leave_Yielding (Locals, Lir_Subroutine, Load_Values => False);
            return Body_Result;

         when True  =>
            null;
      end case;
      Leave_Yielding (Locals, Lir_Subroutine, Load_Values => True);
      return Success;
   end Lower_Block_Expression;

   function Lower_Loop_Body
     (The_Body       : Ast.Statement;
      Symbols        : Flat_Symbol_Vectors.Vector;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result is
   begin
      case Ast.Kind (The_Body) is
         when Ast.Nested_Block =>
            return
              Lower_Statement_Body
                (Ast.Block_Of (The_Body), Symbols, Locals, Lir_Subroutine);

         when others           =>
            return Lower_Statement (The_Body, Symbols, Locals, Lir_Subroutine);
      end case;
   end Lower_Loop_Body;

   function Lower_Loop_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      The_Loop    : constant Ast.Statement := Ast.Loop_Of (The_Expression);
      Profile     : constant Yielding_Profile :=
        Compute_Yielding_Profile_From_Loop (The_Loop, Locals);
      Loop_Result : Generate_Result;
   begin
      Enter_Yielding (Profile, Locals, Lir_Subroutine);
      Loop_Result :=
        Lower_Loop_Statement
          (The_Loop, Locals.Symbols, Locals, Lir_Subroutine);
      case Loop_Result.Ok is
         when False =>
            Leave_Yielding (Locals, Lir_Subroutine, Load_Values => False);
            return Loop_Result;

         when True  =>
            null;
      end case;
      Leave_Yielding (Locals, Lir_Subroutine, Load_Values => True);
      return Success;
   end Lower_Loop_Expression;

   function Lower_Name_Reference
     (The_Expression : Ast.Expression;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Lexeme : constant String :=
        Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
      Slot   : Positive;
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
        (Ok         => True,
         The_Module => Lovelace.Lir.Modules.Create (""),
         others     => <>);
   end Lower_Name_Reference;

   function Store_Yielding_Unpack
     (Values         : Ast.Expression_Sequence;
      Frame          : Yielding_Frame;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Slot_Count : constant Natural := Natural (Frame.Slots.Length);
      Rhs        : Generate_Result;
   begin
      Rhs :=
        Lower_Expression (Ast.Element (Values, 1), Locals, Lir_Subroutine);
      pragma
        Annotate (Xcov, Exempt_On, "expression lower failure after typecheck");
      case Rhs.Ok is
         when False =>
            return Rhs;

         when True  =>
            null;
      end case;
      pragma Annotate (Xcov, Exempt_Off);
      for Index in reverse 1 .. Slot_Count loop
         declare
            Slot : constant Result_Slot := Result_Slot_At (Frame.Slots, Index);
         begin
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation   => Lovelace.Lir.Opcodes.Local_Set,
                Local_Index => Slot.Index));
         end;
      end loop;
      return Success;
   end Store_Yielding_Unpack;

   function Store_Yielding_Scalars
     (Values         : Ast.Expression_Sequence;
      Frame          : Yielding_Frame;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Count : constant Natural := Ast.Length (Values);
      Rhs   : Generate_Result;
   begin
      for Index in 1 .. Count loop
         declare
            Slot : constant Result_Slot := Result_Slot_At (Frame.Slots, Index);
         begin
            Rhs :=
              Lower_Expression
                (Ast.Element (Values, Index),
                 Locals,
                 Lir_Subroutine,
                 Slot.Value_Type);
            pragma
              Annotate
                (Xcov, Exempt_On, "expression lower failure after typecheck");
            case Rhs.Ok is
               when False =>
                  return Rhs;

               when True  =>
                  null;
            end case;
            pragma Annotate (Xcov, Exempt_Off);
            Lovelace.Lir.Subroutines.Append_Instruction
              (Lir_Subroutine,
               (Operation   => Lovelace.Lir.Opcodes.Local_Set,
                Local_Index => Slot.Index));
         end;
      end loop;
      return Success;
   end Store_Yielding_Scalars;

   function Lower_Result_Assignment
     (Values         : Ast.Expression_Sequence;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Count      : constant Natural := Ast.Length (Values);
      Frame      : Yielding_Frame;
      Slot_Count : Natural;
      Span       : Source.Source_Span :=
        (First => (Byte_Index => 1, Line => 1, Column => 1),
         Last  => (Byte_Index => 1, Line => 1, Column => 1));
   begin
      for Index in 1 .. Count loop
         declare
            First_Value : constant Ast.Expression :=
              Ast.Element (Values, Index);
         begin
            Span := First_Value.Span;
         end;
         exit;
      end loop;
      pragma
        Annotate
          (Xcov,
           Exempt_On,
           "yielding Length=0 True often missed by gnatcov decision");
      if Natural (Locals.Yielding.Length) = 0 then
         return
           Failure
             (Internal_Error,
              Span,
              "result assignment without an active yielding frame");
      end if;
      pragma Annotate (Xcov, Exempt_Off);
      Frame := Locals.Yielding.Last_Element;
      Slot_Count := Natural (Frame.Slots.Length);

      --  Inactive frames have no slots; Count=1 allows call/tuple unpack.
      if (if Count = 1 then Slot_Count = 0 else Slot_Count /= Count) then
         return
           Failure
             (Internal_Error,
              Span,
              "result assignment arity does not match yielding frame");
      end if;

      if Count = 1 and then Slot_Count > 1 then
         return Store_Yielding_Unpack (Values, Frame, Locals, Lir_Subroutine);
      end if;

      return Store_Yielding_Scalars (Values, Frame, Locals, Lir_Subroutine);
   end Lower_Result_Assignment;

   function Name_Reference_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type
   is
      Lexeme     : constant String :=
        Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
      Slot       : Positive;
      Value_Type : Lovelace_Types.Lovelace_Type;
   begin
      if Find_Local (Locals, Lexeme, Slot, Value_Type) then
         return Value_Type;
      end if;
      return Lovelace_Types.Unknown_Type;
   end Name_Reference_Type;

   function Yielding_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type
   is
      Profile : Yielding_Profile;
   begin
      case The_Expression.Kind is
         when Ast.Block_Expression =>
            Profile :=
              Compute_Yielding_Profile_From_Block
                (Ast.Block_Of (The_Expression), Locals);

         when Ast.Loop_Expression  =>
            Profile :=
              Compute_Yielding_Profile_From_Loop
                (Ast.Loop_Of (The_Expression), Locals);

         when others               =>
            return Lovelace_Types.Unknown_Type;
      end case;
      return Profile.Joined;
   end Yielding_Expression_Type;

   procedure Append_Op
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operation      : Lovelace.Lir.Opcodes.Opcode)
   is
      Item : Lovelace.Lir.Instructions.Instruction (Operation);
   begin
      Lovelace.Lir.Subroutines.Append_Instruction (Lir_Subroutine, Item);
   end Append_Op;

   function Alloc_Hidden
     (Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Prefix         : String;
      The_Type       : Lovelace.Lir.Types.Value_Type) return Positive
   is
      Slot       : constant Positive :=
        Numeric.Next_Local_Slot (Lir_Subroutine);
      Slot_Image : constant String :=
        Ada.Strings.Fixed.Trim (Positive'Image (Slot), Ada.Strings.Left);
   begin
      Lovelace.Lir.Subroutines.Append_Local
        (Lir_Subroutine, Prefix & "." & Slot_Image, The_Type);
      Locals.Next_Slot := Slot + 1;
      return Slot;
   end Alloc_Hidden;

   function Block_Has_Array (The_Body : Ast.Block) return Boolean is
      Block_Locals : constant Ast.Local_Sequence := Ast.Locals (The_Body);
   begin
      for Local_Index in 1 .. Ast_Local_Length (Block_Locals) loop
         declare
            The_Local : constant Ast.Local_Variable :=
              Ast_Local_Element (Block_Locals, Local_Index);
         begin
            if The_Local.Parameter_Type.Kind
              = Lovelace.Compiler.Types.Array_Kind
            then
               return True;
            end if;
         end;
      end loop;
      return False;
   end Block_Has_Array;

   function Same_Size_Group
     (Left : Ast.Local_Variable; Right : Ast.Local_Variable) return Boolean is
   begin
      return Left.Size_Group > 0 and then Left.Size_Group = Right.Size_Group;
   end Same_Size_Group;

   function Layout_Of
     (Element : Lovelace.Compiler.Types.Type_Expression) return Element_Layout
   is
   begin
      if Element.Kind = Lovelace.Compiler.Types.Float_Kind then
         if Element.Float_Bit_Size = Lovelace.Compiler.Types.Bits_64 then
            return Wide_Float;
         end if;
         return Single_Float;
      end if;

      if Element.Kind = Lovelace.Compiler.Types.Integer_Kind
        and then Element.Integer_Bit_Size = Lovelace.Compiler.Types.Bits_64
      then
         return Wide_Integer;
      end if;

      return Narrow;
   end Layout_Of;

   function Slot_Size_Of
     (Element : Lovelace.Compiler.Types.Type_Expression)
      return Interfaces.Integer_64
   is
      Slot_Sizes : constant array (Element_Layout) of Interfaces.Integer_64 :=
        [Narrow => 4, Wide_Integer => 8, Single_Float => 4, Wide_Float => 8];
   begin
      return Slot_Sizes (Layout_Of (Element));
   end Slot_Size_Of;

   function Load_Opcode_Of
     (Element : Lovelace.Compiler.Types.Type_Expression)
      return Lovelace.Lir.Opcodes.Opcode
   is
      Load_Ops :
        constant array (Element_Layout) of Lovelace.Lir.Opcodes.Opcode :=
          [Narrow       => Lovelace.Lir.Opcodes.I32_Load,
           Wide_Integer => Lovelace.Lir.Opcodes.I64_Load,
           Single_Float => Lovelace.Lir.Opcodes.F32_Load,
           Wide_Float   => Lovelace.Lir.Opcodes.F64_Load];
   begin
      return Load_Ops (Layout_Of (Element));
   end Load_Opcode_Of;

   function Store_Opcode_Of
     (Element : Lovelace.Compiler.Types.Type_Expression)
      return Lovelace.Lir.Opcodes.Opcode
   is
      Store_Ops :
        constant array (Element_Layout) of Lovelace.Lir.Opcodes.Opcode :=
          [Narrow       => Lovelace.Lir.Opcodes.I32_Store,
           Wide_Integer => Lovelace.Lir.Opcodes.I64_Store,
           Single_Float => Lovelace.Lir.Opcodes.F32_Store,
           Wide_Float   => Lovelace.Lir.Opcodes.F64_Store];
   begin
      return Store_Ops (Layout_Of (Element));
   end Store_Opcode_Of;

   procedure Append_Element_Narrow
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Element        : Lovelace_Types.Lovelace_Type) is
   begin
      if Element.Class /= Lovelace_Types.Integer_Class then
         return;
      end if;

      case Element.Expression.Integer_Bit_Size is
         when Lovelace.Compiler.Types.Bits_8  =>
            if Element.Expression.The_Signedness
              = Lovelace.Compiler.Types.Signed
            then
               Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.I32_Extend8_S);
            else
               Numeric.Append_Integer_Constant (Lir_Subroutine, Element, 255);
               Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.And_I32);
            end if;

         when Lovelace.Compiler.Types.Bits_16 =>
            if Element.Expression.The_Signedness
              = Lovelace.Compiler.Types.Signed
            then
               Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.I32_Extend16_S);
            else
               Numeric.Append_Integer_Constant
                 (Lir_Subroutine, Element, 65_535);
               Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.And_I32);
            end if;

         when others                          =>
            null;
      end case;
   end Append_Element_Narrow;

   function Index_Expression_Type
     (The_Expression : Ast.Expression; Locals : Local_Map)
      return Lovelace_Types.Lovelace_Type
   is
      Lexeme     : constant String :=
        Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
      Slot       : Positive;
      Value_Type : Lovelace_Types.Lovelace_Type;
   begin
      if Find_Local (Locals, Lexeme, Slot, Value_Type)
        and then Value_Type.Class = Lovelace_Types.Array_Class
      then
         return Array_Element_Of (Value_Type);
      end if;
      return Lovelace_Types.Unknown_Type;
   end Index_Expression_Type;

   function Size_Uses_Signed_Range
     (The_Type : Lovelace_Types.Lovelace_Type) return Boolean is
   begin
      case The_Type.Class is
         when Lovelace_Types.Integer_Literal_Class =>
            return True;

         when Lovelace_Types.Integer_Class         =>
            return
              The_Type.Expression.The_Signedness
              = Lovelace.Compiler.Types.Signed;

         when others                               =>
            return True;
      end case;
   end Size_Uses_Signed_Range;

   function Lir_Create_Flags
     (Symbol : Flat_Symbol) return Lovelace.Lir.Subroutines.Subroutine_Flags
   is
      Flags   : Lovelace.Lir.Subroutines.Subroutine_Flags :=
        Map_Flags (Ast.Get_Flags (Symbol.The_Subroutine));
      Matched : Intrinsics.Intrinsic_Kind_Option;
   begin
      if Ast.Has_Intrinsic (Ast.Get_Flags (Symbol.The_Subroutine)) then
         Matched :=
           Intrinsics.Match_Intrinsic
             (Ada.Strings.Unbounded.To_String (Symbol.Module_Name),
              Symbol.The_Subroutine);
         if Matched.Present then
            case Matched.Kind is
               when Intrinsics.Arrays_Length        =>
                  Flags :=
                    Flags and not Lovelace.Lir.Subroutines.Intrinsic_Flag;

               when Intrinsics.Print_Integer_Stdout =>
                  null;
            end case;
         end if;
      end if;
      return Flags;
   end Lir_Create_Flags;

   function Prepare_Element_Address
     (Array_Name     : String;
      Index_Expr     : Ast.Expression;
      Span           : Source.Source_Span;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Slot         : Positive;
      Array_Type   : Lovelace_Types.Lovelace_Type;
      Ptr_Slot     : Positive;
      Idx_Slot     : Positive;
      Index_Type   : constant Lovelace_Types.Lovelace_Type :=
        From_Expression
          (Lovelace.Compiler.Types.Integer_Type
             (Lovelace.Compiler.Types.Unsigned,
              Lovelace.Compiler.Types.Bits_32));
      Index_Result : Generate_Result;
      Slot_Size    : Interfaces.Integer_64;
   begin
      if not Find_Local (Locals, Array_Name, Slot, Array_Type) then
         return
           Failure
             (Internal_Error,
              Span,
              "array '"
              & Array_Name
              & "' was not resolved by semantic analysis");
      end if;

      if Array_Type.Class /= Lovelace_Types.Array_Class then
         return
           Failure (Internal_Error, Span, "indexed access requires an array");
      end if;

      Ptr_Slot :=
        Alloc_Hidden
          (Locals, Lir_Subroutine, "array.ptr", Lovelace.Lir.Types.I64);
      Idx_Slot :=
        Alloc_Hidden
          (Locals, Lir_Subroutine, "array.idx", Lovelace.Lir.Types.I32);

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Get,
          Local_Index => Interfaces.Unsigned_32 (Slot)));
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Set,
          Local_Index => Interfaces.Unsigned_32 (Ptr_Slot)));

      Index_Result :=
        Lower_Expression (Index_Expr, Locals, Lir_Subroutine, Index_Type);
      case Index_Result.Ok is
         when False =>
            return Index_Result;

         when True  =>
            null;
      end case;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Set,
          Local_Index => Interfaces.Unsigned_32 (Idx_Slot)));

      if Locals.Bound_Checks then
         --  Trap when INDEX >= length (unsigned). Stack order is index, then length.
         Lovelace.Lir.Subroutines.Append_Instruction
           (Lir_Subroutine,
            (Operation   => Lovelace.Lir.Opcodes.Local_Get,
             Local_Index => Interfaces.Unsigned_32 (Idx_Slot)));
         Lovelace.Lir.Subroutines.Append_Instruction
           (Lir_Subroutine,
            (Operation   => Lovelace.Lir.Opcodes.Local_Get,
             Local_Index => Interfaces.Unsigned_32 (Ptr_Slot)));
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.I32_Load);
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Ge_U_I32);
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.If_I32);
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Unreachable);
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.End_If);
      end if;

      Slot_Size := Slot_Size_Of (Types_Array_Element (Array_Type.Expression));
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Get,
          Local_Index => Interfaces.Unsigned_32 (Ptr_Slot)));
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 8));
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Add_I64);
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Get,
          Local_Index => Interfaces.Unsigned_32 (Idx_Slot)));
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.I64_Extend_I32_U);
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation     => Lovelace.Lir.Opcodes.Constant_I64,
          Immediate_I64 => Slot_Size));
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Mul_I64);
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Add_I64);
      return Success;
   end Prepare_Element_Address;

   function Lower_Index_Expression
     (The_Expression : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Lexeme      : constant String :=
        Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
      Slot        : Positive;
      Array_Type  : Lovelace_Types.Lovelace_Type;
      Addr_Result : Generate_Result;
      Element     : Lovelace_Types.Lovelace_Type;
   begin
      if The_Expression.Operand = null then
         return
           Failure
             (Internal_Error,
              The_Expression.Span,
              "index expression is missing INDEX");
      end if;

      if not Find_Local (Locals, Lexeme, Slot, Array_Type) then
         return
           Failure
             (Internal_Error,
              The_Expression.Span,
              "array '" & Lexeme & "' was not resolved by semantic analysis");
      end if;
      pragma Unreferenced (Slot);

      Addr_Result :=
        Prepare_Element_Address
          (Lexeme,
           The_Expression.Operand.all,
           The_Expression.Span,
           Locals,
           Lir_Subroutine);
      case Addr_Result.Ok is
         when False =>
            return Addr_Result;

         when True  =>
            null;
      end case;

      Element := Array_Element_Of (Array_Type);
      Append_Op
        (Lir_Subroutine,
         Load_Opcode_Of (Types_Array_Element (Array_Type.Expression)));
      Append_Element_Narrow (Lir_Subroutine, Element);
      return Success;
   end Lower_Index_Expression;

   function Store_Indexed_Value
     (The_Target     : Ast.Assignment_Target;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Target_Name : constant String :=
        Ada.Strings.Unbounded.To_String (The_Target.Name);
      Slot        : Positive;
      Target_Type : Lovelace_Types.Lovelace_Type;
      Value_Slot  : Positive;
      Addr_Result : Generate_Result;
      Storage     : Lovelace.Lir.Types.Value_Type;
   begin
      if not The_Target.Index.Present then
         return
           Failure
             (Internal_Error,
              The_Target.Name_Span,
              "indexed store requires an INDEX");
      end if;

      if not Find_Local (Locals, Target_Name, Slot, Target_Type) then
         return
           Failure
             (Internal_Error,
              The_Target.Name_Span,
              "assignment target '"
              & Target_Name
              & "' was not resolved by semantic analysis");
      end if;
      pragma Unreferenced (Slot);

      Storage := Map_Value_Type (Types_Array_Element (Target_Type.Expression));
      Value_Slot :=
        Alloc_Hidden (Locals, Lir_Subroutine, "array.val", Storage);
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Set,
          Local_Index => Interfaces.Unsigned_32 (Value_Slot)));

      Addr_Result :=
        Prepare_Element_Address
          (Target_Name,
           The_Target.Index.Value,
           The_Target.Name_Span,
           Locals,
           Lir_Subroutine);
      case Addr_Result.Ok is
         when False =>
            return Addr_Result;

         when True  =>
            null;
      end case;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Get,
          Local_Index => Interfaces.Unsigned_32 (Value_Slot)));
      Append_Op
        (Lir_Subroutine,
         Store_Opcode_Of (Types_Array_Element (Target_Type.Expression)));
      return Success;
   end Store_Indexed_Value;

   function Lower_Size_Value
     (The_Size       : Ast.Expression;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Size_Slot      : Positive;
      Length_Slot    : Positive) return Generate_Result
   is
      Size_Type   : constant Lovelace_Types.Lovelace_Type :=
        Numeric.Resolve
          (Expression_Type (The_Size, Locals), Lovelace_Types.Unknown_Type);
      Size_Result : Generate_Result;
      Wide        : Boolean;
      Unsigned_64 : Boolean;
   begin
      Size_Result :=
        Lower_Expression (The_Size, Locals, Lir_Subroutine, Size_Type);
      case Size_Result.Ok is
         when False =>
            return Size_Result;

         when True  =>
            null;
      end case;

      Wide :=
        Numeric.Class_Of (Size_Type)
        in Numeric.Signed_64 | Numeric.Unsigned_64;
      Unsigned_64 := Numeric.Class_Of (Size_Type) = Numeric.Unsigned_64;

      if not Wide then
         if Size_Uses_Signed_Range (Size_Type) then
            Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.I64_Extend_I32_S);
         else
            Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.I64_Extend_I32_U);
         end if;
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Set,
          Local_Index => Interfaces.Unsigned_32 (Size_Slot)));

      if Size_Uses_Signed_Range (Size_Type) then
         Lovelace.Lir.Subroutines.Append_Instruction
           (Lir_Subroutine,
            (Operation   => Lovelace.Lir.Opcodes.Local_Get,
             Local_Index => Interfaces.Unsigned_32 (Size_Slot)));
         Lovelace.Lir.Subroutines.Append_Instruction
           (Lir_Subroutine,
            (Operation     => Lovelace.Lir.Opcodes.Constant_I64,
             Immediate_I64 => 0));
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Lt_S_I64);
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.If_I32);
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Unreachable);
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.End_If);
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Get,
          Local_Index => Interfaces.Unsigned_32 (Size_Slot)));
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation     => Lovelace.Lir.Opcodes.Constant_I64,
          Immediate_I64 => 16#FFFF_FFFF#));
      if Unsigned_64 then
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Gt_U_I64);
      else
         Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Gt_S_I64);
      end if;
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.If_I32);
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Unreachable);
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.End_If);

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Get,
          Local_Index => Interfaces.Unsigned_32 (Size_Slot)));
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.I32_Wrap_I64);
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Set,
          Local_Index => Interfaces.Unsigned_32 (Length_Slot)));
      return Success;
   end Lower_Size_Value;

   function Allocate_One_Array
     (The_Local      : Ast.Local_Variable;
      Size_Slot      : Positive;
      Length_Slot    : Positive;
      Locals         : Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Name      : constant String :=
        Ada.Strings.Unbounded.To_String (The_Local.Parameter_Name);
      Slot      : Positive;
      Slot_Size : constant Interfaces.Integer_64 :=
        Slot_Size_Of (Types_Array_Element (The_Local.Parameter_Type));
   begin
      if not Find_Local (Locals, Name, Slot) then
         return
           Failure
             (Internal_Error,
              The_Local.Name_Span,
              "array local '"
              & Name
              & "' was not resolved by semantic analysis");
      end if;

      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Get,
          Local_Index => Interfaces.Unsigned_32 (Size_Slot)));
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation     => Lovelace.Lir.Opcodes.Constant_I64,
          Immediate_I64 => Slot_Size));
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Mul_I64);
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 8));
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Add_I64);
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.Memory_Allocate);
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Set,
          Local_Index => Interfaces.Unsigned_32 (Slot)));
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Get,
          Local_Index => Interfaces.Unsigned_32 (Slot)));
      Lovelace.Lir.Subroutines.Append_Instruction
        (Lir_Subroutine,
         (Operation   => Lovelace.Lir.Opcodes.Local_Get,
          Local_Index => Interfaces.Unsigned_32 (Length_Slot)));
      Append_Op (Lir_Subroutine, Lovelace.Lir.Opcodes.I32_Store);
      return Success;
   end Allocate_One_Array;

   function Allocate_Block_Arrays
     (The_Body       : Ast.Block;
      Locals         : in out Local_Map;
      Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine)
      return Generate_Result
   is
      Block_Locals : constant Ast.Local_Sequence := Ast.Locals (The_Body);
      Local_Index  : Positive := 1;
      Last_Index   : constant Natural := Ast_Local_Length (Block_Locals);
   begin
      while Local_Index <= Last_Index loop
         declare
            The_Local : constant Ast.Local_Variable :=
              Ast_Local_Element (Block_Locals, Local_Index);
         begin
            if The_Local.Parameter_Type.Kind
              = Lovelace.Compiler.Types.Array_Kind
            then
               if not The_Local.Size.Present then
                  return
                    Failure
                      (Internal_Error,
                       The_Local.Name_Span,
                       "array local is missing SIZE");
               end if;

               declare
                  Group_End    : Positive := Local_Index;
                  Size_Slot    : constant Positive :=
                    Alloc_Hidden
                      (Locals,
                       Lir_Subroutine,
                       "array.size",
                       Lovelace.Lir.Types.I64);
                  Length_Slot  : constant Positive :=
                    Alloc_Hidden
                      (Locals,
                       Lir_Subroutine,
                       "array.len",
                       Lovelace.Lir.Types.I32);
                  Size_Result  : Generate_Result;
                  Alloc_Result : Generate_Result;
               begin
                  while Group_End < Last_Index
                    and then Same_Size_Group
                               (The_Local,
                                Ast_Local_Element
                                  (Block_Locals, Group_End + 1))
                  loop
                     Group_End := Group_End + 1;
                  end loop;

                  Size_Result :=
                    Lower_Size_Value
                      (The_Local.Size.Value,
                       Locals,
                       Lir_Subroutine,
                       Size_Slot,
                       Length_Slot);
                  case Size_Result.Ok is
                     when False =>
                        return Size_Result;

                     when True  =>
                        null;
                  end case;

                  for Group_Index in Local_Index .. Group_End loop
                     Alloc_Result :=
                       Allocate_One_Array
                         (Ast_Local_Element (Block_Locals, Group_Index),
                          Size_Slot,
                          Length_Slot,
                          Locals,
                          Lir_Subroutine);
                     case Alloc_Result.Ok is
                        when False =>
                           return Alloc_Result;

                        when True  =>
                           null;
                     end case;
                  end loop;

                  Local_Index := Group_End + 1;
               end;
            else
               Local_Index := Local_Index + 1;
            end if;
         end;
      end loop;

      return Success;
   end Allocate_Block_Arrays;

end Lovelace.Compiler.Ir_Generator;
