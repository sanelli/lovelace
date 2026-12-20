with Ada.Characters.Handling;
with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;
with Interfaces;

with Lovelace.Compiler.Backend.Native_Print;
with Lovelace.Compiler.Intrinsics;
with Lovelace.Lir.Errors;
with Lovelace.Lir.Instructions;
with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Subroutines;
with Lovelace.Lir.Types;

package body Lovelace.Compiler.Backend.Lowering is

   package Errors renames Lovelace.Lir.Errors;
   package Instructions renames Lovelace.Lir.Instructions;
   package Memory renames Lovelace.Compiler.Backend.Memory;
   package Modules renames Lovelace.Lir.Modules;
   package Opcodes renames Lovelace.Lir.Opcodes;
   package Subroutines renames Lovelace.Lir.Subroutines;
   package Types renames Lovelace.Lir.Types;

   --  Simple-name renames so gnatcov can instrument call coverage (no dotted callees).
   function Get_Signature (The_Subroutine : Subroutines.Subroutine) return Subroutines.Signature
   renames Subroutines.Get_Signature;
   function Instruction_At
     (Sequence : Instructions.Instruction_Sequence; Index : Positive) return Instructions.Instruction
   renames Instructions.Element;
   function Unbounded_Text (Source : Ada.Strings.Unbounded.Unbounded_String) return String
   renames Ada.Strings.Unbounded.To_String;
   function Module_Needs_Memory (The_Module : Modules.Module) return Boolean renames Memory.Module_Needs_Memory;
   function Helper_Index (Helper_Base : Positive; Offset : Natural) return Positive renames Memory.Helper_Index;
   procedure Append_Runtime
     (The_Model   : in out Model.Component_Model;
      Helper_Base : Positive;
      Strategy    : Memory.Memory_Strategy := Memory.Arena)
   renames Memory.Append_Runtime;

   --  Pending short-circuit blocks (innermost last): True = And_Then_I32, False = Or_Else_I32.
   package Pending_Vectors is new Ada.Containers.Vectors (Index_Type => Positive, Element_Type => Boolean);

   --  Open Block / Begin_Loop markers (innermost last): True = Block, False = Begin_Loop.
   package Structure_Vectors is new Ada.Containers.Vectors (Index_Type => Positive, Element_Type => Boolean);

   type Direct_Entry is record
      Present : Boolean := False;
      Kind    : Model.Core_Instruction_Kind := Model.Unreachable;
   end record;
   --  One-to-one LIR opcode -> core instruction kind (Present False: expanded or structural).

   function D (Kind : Model.Core_Instruction_Kind) return Direct_Entry
   is ((Present => True, Kind => Kind));

   Direct_Kinds : constant array (Opcodes.Opcode) of Direct_Entry :=
     [Opcodes.Add_I32           => D (Model.I32_Add),
      Opcodes.Sub_I32           => D (Model.I32_Sub),
      Opcodes.Mul_I32           => D (Model.I32_Mul),
      Opcodes.Div_S_I32         => D (Model.I32_Div_S),
      Opcodes.Rem_S_I32         => D (Model.I32_Rem_S),
      Opcodes.Eq_I32            => D (Model.I32_Eq),
      Opcodes.Ne_I32            => D (Model.I32_Ne),
      Opcodes.Lt_S_I32          => D (Model.I32_Lt_S),
      Opcodes.Gt_S_I32          => D (Model.I32_Gt_S),
      Opcodes.Le_S_I32          => D (Model.I32_Le_S),
      Opcodes.Ge_S_I32          => D (Model.I32_Ge_S),
      Opcodes.And_I32           => D (Model.I32_And),
      Opcodes.Or_I32            => D (Model.I32_Or),
      Opcodes.Eqz_I32           => D (Model.I32_Eqz),
      Opcodes.Div_U_I32         => D (Model.I32_Div_U),
      Opcodes.Rem_U_I32         => D (Model.I32_Rem_U),
      Opcodes.Lt_U_I32          => D (Model.I32_Lt_U),
      Opcodes.Gt_U_I32          => D (Model.I32_Gt_U),
      Opcodes.Le_U_I32          => D (Model.I32_Le_U),
      Opcodes.Ge_U_I32          => D (Model.I32_Ge_U),
      Opcodes.Add_I64           => D (Model.I64_Add),
      Opcodes.Sub_I64           => D (Model.I64_Sub),
      Opcodes.Mul_I64           => D (Model.I64_Mul),
      Opcodes.Div_S_I64         => D (Model.I64_Div_S),
      Opcodes.Rem_S_I64         => D (Model.I64_Rem_S),
      Opcodes.Div_U_I64         => D (Model.I64_Div_U),
      Opcodes.Rem_U_I64         => D (Model.I64_Rem_U),
      Opcodes.Eq_I64            => D (Model.I64_Eq),
      Opcodes.Ne_I64            => D (Model.I64_Ne),
      Opcodes.Lt_S_I64          => D (Model.I64_Lt_S),
      Opcodes.Gt_S_I64          => D (Model.I64_Gt_S),
      Opcodes.Le_S_I64          => D (Model.I64_Le_S),
      Opcodes.Ge_S_I64          => D (Model.I64_Ge_S),
      Opcodes.Lt_U_I64          => D (Model.I64_Lt_U),
      Opcodes.Gt_U_I64          => D (Model.I64_Gt_U),
      Opcodes.Le_U_I64          => D (Model.I64_Le_U),
      Opcodes.Ge_U_I64          => D (Model.I64_Ge_U),
      Opcodes.Add_F32           => D (Model.F32_Add),
      Opcodes.Sub_F32           => D (Model.F32_Sub),
      Opcodes.Mul_F32           => D (Model.F32_Mul),
      Opcodes.Div_F32           => D (Model.F32_Div),
      Opcodes.Eq_F32            => D (Model.F32_Eq),
      Opcodes.Ne_F32            => D (Model.F32_Ne),
      Opcodes.Lt_F32            => D (Model.F32_Lt),
      Opcodes.Gt_F32            => D (Model.F32_Gt),
      Opcodes.Le_F32            => D (Model.F32_Le),
      Opcodes.Ge_F32            => D (Model.F32_Ge),
      Opcodes.Add_F64           => D (Model.F64_Add),
      Opcodes.Sub_F64           => D (Model.F64_Sub),
      Opcodes.Mul_F64           => D (Model.F64_Mul),
      Opcodes.Div_F64           => D (Model.F64_Div),
      Opcodes.Eq_F64            => D (Model.F64_Eq),
      Opcodes.Ne_F64            => D (Model.F64_Ne),
      Opcodes.Lt_F64            => D (Model.F64_Lt),
      Opcodes.Gt_F64            => D (Model.F64_Gt),
      Opcodes.Le_F64            => D (Model.F64_Le),
      Opcodes.Ge_F64            => D (Model.F64_Ge),
      Opcodes.I32_Extend8_S     => D (Model.I32_Extend8_S),
      Opcodes.I32_Extend16_S    => D (Model.I32_Extend16_S),
      Opcodes.I32_Wrap_I64      => D (Model.I32_Wrap_I64),
      Opcodes.I64_Extend_I32_S  => D (Model.I64_Extend_I32_S),
      Opcodes.I64_Extend_I32_U  => D (Model.I64_Extend_I32_U),
      Opcodes.F64_Convert_I32_S => D (Model.F64_Convert_I32_S),
      Opcodes.F64_Convert_I32_U => D (Model.F64_Convert_I32_U),
      Opcodes.I32_Trunc_F32_S   => D (Model.I32_Trunc_F32_S),
      Opcodes.I32_Trunc_F32_U   => D (Model.I32_Trunc_F32_U),
      Opcodes.I32_Trunc_F64_S   => D (Model.I32_Trunc_F64_S),
      Opcodes.I32_Trunc_F64_U   => D (Model.I32_Trunc_F64_U),
      Opcodes.I64_Trunc_F32_S   => D (Model.I64_Trunc_F32_S),
      Opcodes.I64_Trunc_F32_U   => D (Model.I64_Trunc_F32_U),
      Opcodes.I64_Trunc_F64_S   => D (Model.I64_Trunc_F64_S),
      Opcodes.I64_Trunc_F64_U   => D (Model.I64_Trunc_F64_U),
      Opcodes.F64_Promote_F32   => D (Model.F64_Promote_F32),
      Opcodes.F32_Demote_F64    => D (Model.F32_Demote_F64),
      Opcodes.Unreachable       => D (Model.Unreachable),
      Opcodes.Eqz_I64           => D (Model.I64_Eqz),
      Opcodes.Drop              => D (Model.Drop),
      Opcodes.I32_Load8_U       => D (Model.I32_Load8_U),
      Opcodes.I32_Store8        => D (Model.I32_Store8),
      Opcodes.I32_Load          => D (Model.I32_Load),
      Opcodes.I32_Store         => D (Model.I32_Store),
      Opcodes.I64_Load          => D (Model.I64_Load),
      Opcodes.I64_Store         => D (Model.I64_Store),
      Opcodes.F32_Load          => D (Model.F32_Load),
      Opcodes.F32_Store         => D (Model.F32_Store),
      Opcodes.F64_Load          => D (Model.F64_Load),
      Opcodes.F64_Store         => D (Model.F64_Store),
      others                    => (others => <>)];

   --  0-based index of the first scratch local per core type (valid only when allocated).
   type Scratch_Slots is array (Model.Core_Value_Type) of Natural;

   --  Scratch locals allocated per core type: two operands, plus a shift count for i64.
   Scratch_Width : constant array (Model.Core_Value_Type) of Positive :=
     [Model.I32 => 2, Model.I64 => 3, Model.F32 => 2, Model.F64 => 2];

   --  Per-type kinds used by the Mod / Spaceship / ties-away expanders.
   type Typed_Kinds is record
      Rem_S     : Model.Core_Instruction_Kind;
      Eqz       : Model.Core_Instruction_Kind;
      Lt        : Model.Core_Instruction_Kind;
      Gt        : Model.Core_Instruction_Kind;
      Add       : Model.Core_Instruction_Kind;
      Mul       : Model.Core_Instruction_Kind;
      Convert_U : Model.Core_Instruction_Kind;
      If_Result : Model.Core_Instruction_Kind;
   end record;

   Kinds_Of : constant array (Model.Core_Value_Type) of Typed_Kinds :=
     [Model.I32 =>
        (Rem_S     => Model.I32_Rem_S,
         Eqz       => Model.I32_Eqz,
         Lt        => Model.I32_Lt_S,
         Gt        => Model.I32_Gt_S,
         Add       => Model.I32_Add,
         Mul       => Model.I32_Mul,
         Convert_U => Model.Unreachable,
         If_Result => Model.If_I32),
      Model.I64 =>
        (Rem_S     => Model.I64_Rem_S,
         Eqz       => Model.I64_Eqz,
         Lt        => Model.I64_Lt_S,
         Gt        => Model.I64_Gt_S,
         Add       => Model.I64_Add,
         Mul       => Model.I64_Mul,
         Convert_U => Model.Unreachable,
         If_Result => Model.If_I64),
      Model.F32 =>
        (Rem_S     => Model.Unreachable,
         Eqz       => Model.Unreachable,
         Lt        => Model.F32_Lt,
         Gt        => Model.F32_Gt,
         Add       => Model.F32_Add,
         Mul       => Model.F32_Mul,
         Convert_U => Model.F32_Convert_I64_U,
         If_Result => Model.If_F32),
      Model.F64 =>
        (Rem_S     => Model.Unreachable,
         Eqz       => Model.Unreachable,
         Lt        => Model.F64_Lt,
         Gt        => Model.F64_Gt,
         Add       => Model.F64_Add,
         Mul       => Model.F64_Mul,
         Convert_U => Model.F64_Convert_I64_U,
         If_Result => Model.If_F64)];

   --  IEEE bit patterns of +1.0 / -1.0 and significand precision for the float core types.
   type Float_Facts is record
      Plus_One  : Interfaces.Unsigned_64;
      Minus_One : Interfaces.Unsigned_64;
      Precision : Interfaces.Integer_64;
   end record;

   Facts_Of : constant array (Model.Core_Value_Type range Model.F32 .. Model.F64) of Float_Facts :=
     [Model.F32 => (Plus_One => 16#3F80_0000#, Minus_One => 16#BF80_0000#, Precision => 24),
      Model.F64 => (Plus_One => 16#3FF0_0000_0000_0000#, Minus_One => 16#BFF0_0000_0000_0000#, Precision => 53)];

   use type Interfaces.Integer_64;
   use type Interfaces.Unsigned_32;
   use type Model.Core_Instruction_Kind;
   use type Model.Core_Value_Type;
   use type Opcodes.Opcode;
   use type Types.Value_Type;

   procedure Allocate_Scratch
     (The_Instructions : Instructions.Instruction_Sequence;
      Parameter_Count  : Natural;
      Local_Types      : in out Model.Core_Local_Sequence;
      Scratch          : out Scratch_Slots);
   --  Append the scratch locals the expanders in The_Instructions need; record their first indices.

   procedure Append_Constant (Item : Instructions.Instruction; Body_Out : in out Model.Instruction_Sequence);
   --  Lower Constant_I32 / I64 / F32 / F64.

   procedure Append_Convert_Ties_Away
     (Operation : Opcodes.Opcode; Body_Out : in out Model.Instruction_Sequence; Base : Natural);
   --  Integer -> float rounding to nearest with ties away from zero (Wasm converts tie to even).
   --  Base .. Base + 2 are i64 scratch locals (value, magnitude, shift).

   procedure Append_Float_Constant
     (Body_Out : in out Model.Instruction_Sequence; Target : Model.Core_Value_Type; Bits : Interfaces.Unsigned_64);
   --  f32.const / f64.const with an IEEE bit pattern.

   procedure Append_Kind (Body_Out : in out Model.Instruction_Sequence; Kind : Model.Core_Instruction_Kind);
   --  Append one immediate-free core instruction.

   procedure Append_Local
     (Body_Out : in out Model.Instruction_Sequence; Kind : Model.Core_Instruction_Kind; Index : Natural);
   --  Append local.get / local.set Index.

   procedure Append_Magnitude_To_Float
     (Body_Out  : in out Model.Instruction_Sequence;
      Target    : Model.Core_Value_Type;
      Magnitude : Natural;
      Shift     : Natural);
   --  Push the ties-away float for the unsigned i64 in local Magnitude (Shift is scratch).

   procedure Append_Mod
     (Body_Out      : in out Model.Instruction_Sequence;
      Core_Type     : Model.Core_Value_Type;
      Divisor_Local : Natural;
      Rem_Local     : Natural);
   --  Expand Ada `mod` (sign follows divisor) on i32 / i64 from stack [a, b] using scratch locals.

   procedure Append_Reference (Item : Instructions.Instruction; Body_Out : in out Model.Instruction_Sequence);
   --  Lower Call / Local_Get / Local_Set (1-based LIR indices to Wasm indices).

   procedure Append_Spaceship_Ordered
     (Body_Out : in out Model.Instruction_Sequence; Core_Type : Model.Core_Value_Type; Base : Natural);
   --  Expand spaceship as (a > b) - (a < b) for i64 / f32 / f64 (unordered floats give 0).

   procedure Append_Zero (Body_Out : in out Model.Instruction_Sequence; Core_Type : Model.Core_Value_Type);
   --  i32.const 0 or i64.const 0.

   procedure Lower_Expanded
     (Operation : Opcodes.Opcode; Body_Out : in out Model.Instruction_Sequence; Scratch : Scratch_Slots);
   --  Lower opcodes that expand to several core instructions (mod, spaceship, ties-away converts).

   function Scratch_Type_Of (Operation : Opcodes.Opcode; Core_Type : out Model.Core_Value_Type) return Boolean;
   --  True when Operation needs scratch locals of Core_Type.

   procedure Append_Kebab_Byte (Byte : Character; Buffer : in out String; Last : in out Natural);
   --  Map one source byte into Buffer as lowercase alnum or a single '-'.

   procedure Append_Start_Function (The_Model : in out Model.Component_Model; Entrypoint_Index : Positive);
   --  Append the synthesized `_start` wrapper and its WASI run export.

   function Check_Signature (The_Subroutine : Subroutines.Subroutine) return Lower_Result;
   --  Reject entrypoints with parameters.

   function Failure (Code : Backend_Error_Code; Detail : String) return Lower_Result;
   --  Build a Lower_Result failure.

   function Is_Component_Export
     (The_Flags : Subroutines.Subroutine_Flags; Parameter_Count : Natural; Return_Count : Natural) return Boolean;
   --  True for exported Unit subroutines with no parameters (component-level export).

   function Kebab_Export_Name (Name : String) return String;
   --  Component/WIT extern name: ASCII letters/digits lowercased; other bytes become '-'.

   procedure Close_Short_Circuit
     (Body_Out : in out Model.Instruction_Sequence; Pending : in out Pending_Vectors.Vector; Balanced : in out Boolean);
   --  Close the innermost And_Then_I32 / Or_Else_I32 block; clear Balanced when none is open.

   procedure Lower_Instruction_Body
     (The_Instructions : Instructions.Instruction_Sequence;
      Parameter_Count  : Natural;
      Helper_Base      : Natural;
      Local_Types      : in out Model.Core_Local_Sequence;
      Body_Out         : out Model.Instruction_Sequence;
      Outcome          : out Lower_Result);
   --  Fill Body_Out from The_Instructions; may append Mod scratch locals; Outcome.Ok False on failure.

   function Lower_Intrinsic_Body
     (The_Module      : Modules.Module;
      The_Model       : in out Model.Component_Model;
      The_Subroutine  : Subroutines.Subroutine;
      Parameter_Types : Model.Core_Parameter_Sequence;
      Helper_Base     : Natural;
      Local_Types     : out Model.Core_Local_Sequence;
      Body_Out        : out Model.Instruction_Sequence) return Lower_Result;
   --  Synthesize the body of a matched intrinsic.

   procedure Lower_Memory_Helper
     (Operation : Opcodes.Opcode; Helper_Base : Natural; Body_Out : in out Model.Instruction_Sequence);
   --  Lower Memory_Allocate / Deallocate / Save / Restore / Reset / Fill to reserved helper calls.

   procedure Lower_One_Instruction
     (Item        : Instructions.Instruction;
      Helper_Base : Natural;
      Body_Out    : in out Model.Instruction_Sequence;
      Scratch     : Scratch_Slots);
   --  Append the lowered form of one LIR instruction (short-circuit delimiters are handled by Lower_Short_Circuit).

   procedure Lower_Short_Circuit
     (Operation : Opcodes.Opcode;
      Body_Out  : in out Model.Instruction_Sequence;
      Pending   : in out Pending_Vectors.Vector;
      Balanced  : in out Boolean);
   --  Lower And_Then_I32 / Or_Else_I32 / End_Short_Circuit to `if (result i32)` blocks.
   --  And_Then: `if (result i32) <rhs> else i32.const 0 end`.
   --  Or_Else: `if (result i32) i32.const 1 else <rhs> end`.

   procedure Lower_Result_If
     (Operation : Opcodes.Opcode;
      Body_Out  : in out Model.Instruction_Sequence;
      If_Depth  : in out Natural;
      Balanced  : in out Boolean);
   --  Lower If_Result_* / Else_Result / End_If_Result to valued Wasm `if` / `else` / `end`.

   procedure Lower_Structured_If
     (Operation : Opcodes.Opcode;
      Body_Out  : in out Model.Instruction_Sequence;
      If_Depth  : in out Natural;
      Balanced  : in out Boolean);
   --  Lower If_I32 / Else_Branch / End_If to void Wasm `if` / `else` / `end`.

   procedure Lower_Structured_Loop
     (Item     : Instructions.Instruction;
      Body_Out : in out Model.Instruction_Sequence;
      Open     : in out Structure_Vectors.Vector;
      Balanced : in out Boolean);
   --  Lower Block / Begin_Loop / End_* / Br / Br_If; track open structures for End matching.

   function Lower_Subroutine
     (The_Module       : Modules.Module;
      The_Model        : in out Model.Component_Model;
      Subroutine_Index : Positive;
      Helper_Base      : Natural;
      Entrypoint_Index : in out Natural) return Lower_Result;
   --  Lower one LIR subroutine into The_Model (function, export, entrypoint tracking).

   function Lower_Subroutine_Body
     (The_Module      : Modules.Module;
      The_Model       : in out Model.Component_Model;
      The_Subroutine  : Subroutines.Subroutine;
      Parameter_Types : Model.Core_Parameter_Sequence;
      Helper_Base     : Natural;
      Local_Types     : out Model.Core_Local_Sequence;
      Body_Out        : out Model.Instruction_Sequence) return Lower_Result;
   --  Produce locals and body for an intrinsic, native, or ordinary subroutine.

   function Map_Core_Parameter_Type (The_Type : Types.Value_Type; Mapped : out Model.Core_Value_Type) return Boolean;
   --  Map a non-Unit LIR parameter type to a core WASM value type. False when unsupported.

   function Map_Locals
     (Locals : Types.Parameter_Sequence;
      Mapped : in out Model.Core_Local_Sequence;
      Detail : in out Ada.Strings.Unbounded.Unbounded_String) return Boolean;
   --  Map LIR named locals to core local types. False when a local type is unsupported.

   function Map_Parameters
     (Parameters : Types.Parameter_Sequence;
      Mapped     : in out Model.Core_Parameter_Sequence;
      Detail     : in out Ada.Strings.Unbounded.Unbounded_String) return Boolean;
   --  Map LIR named parameters to core types. False when a parameter type is unsupported.

   function Map_Results
     (Returns : Types.Value_Type_Sequence;
      Mapped  : in out Model.Core_Parameter_Sequence;
      Detail  : in out Ada.Strings.Unbounded.Unbounded_String) return Boolean;
   --  Map LIR return types to core result types. False when a result type is unsupported.

   function Module_Has_Stdout (The_Module : Modules.Module) return Boolean;
   --  True when any subroutine is the stdout print intrinsic.

   function Record_Entrypoint
     (The_Flags : Subroutines.Subroutine_Flags; Subroutine_Index : Positive; Entrypoint_Index : in out Natural)
      return Lower_Result;
   --  Remember the entrypoint index; fail on a duplicate.

   function Success return Lower_Result;
   --  Build a successful Lower_Result with an empty placeholder model.

   function Trim_Kebab_Dashes (Buffer : String; Last : Natural) return String;
   --  Strip leading/trailing '-' from Buffer (1 .. Last); "export" if empty.

   procedure Allocate_Scratch
     (The_Instructions : Instructions.Instruction_Sequence;
      Parameter_Count  : Natural;
      Local_Types      : in out Model.Core_Local_Sequence;
      Scratch          : out Scratch_Slots)
   is
      Needed    : array (Model.Core_Value_Type) of Boolean := [others => False];
      Core_Type : Model.Core_Value_Type;
   begin
      Scratch := [others => 0];
      for Index in 1 .. Instructions.Length (The_Instructions) loop
         declare
            Item : constant Lovelace.Lir.Instructions.Instruction := Instruction_At (The_Instructions, Index);
         begin
            if Scratch_Type_Of (Item.Operation, Core_Type) then
               Needed (Core_Type) := True;
            end if;
         end;
      end loop;

      for Slot_Type in Model.Core_Value_Type loop
         if Needed (Slot_Type) then
            Scratch (Slot_Type) := Parameter_Count + Model.Length (Local_Types);
            for Unused in 1 .. Scratch_Width (Slot_Type) loop
               Model.Append (Local_Types, Slot_Type);
            end loop;
         end if;
      end loop;
   end Allocate_Scratch;

   procedure Append_Constant (Item : Instructions.Instruction; Body_Out : in out Model.Instruction_Sequence) is
   begin
      case Item.Operation is
         when Opcodes.Constant_I32 =>
            Model.Append (Body_Out, (Kind => Model.I32_Constant, Value => Item.Immediate_I32));

         when Opcodes.Constant_I64 =>
            Model.Append (Body_Out, (Kind => Model.I64_Constant, Value_I64 => Item.Immediate_I64));

         when Opcodes.Constant_F32 =>
            Model.Append (Body_Out, (Kind => Model.F32_Constant, Value_F32_Bits => Item.Immediate_F32));

         when Opcodes.Constant_F64 =>
            Model.Append (Body_Out, (Kind => Model.F64_Constant, Value_F64_Bits => Item.Immediate_F64));

         when others               =>
            null;
      end case;
   end Append_Constant;

   procedure Append_Convert_Ties_Away
     (Operation : Opcodes.Opcode; Body_Out : in out Model.Instruction_Sequence; Base : Natural)
   is
      Value     : constant Natural := Base;
      Magnitude : constant Natural := Base + 1;
      Shift     : constant Natural := Base + 2;
      Target    : constant Model.Core_Value_Type :=
        (if Operation in Opcodes.F64_Convert_I64_S .. Opcodes.F64_Convert_I64_U then Model.F64 else Model.F32);
      Signed    : constant Boolean :=
        Operation = Opcodes.F32_Convert_I32_S
        or else Operation = Opcodes.F32_Convert_I64_S
        or else Operation = Opcodes.F64_Convert_I64_S;
   begin
      if Operation = Opcodes.F32_Convert_I32_S then
         Append_Kind (Body_Out, Model.I64_Extend_I32_S);
      elsif Operation = Opcodes.F32_Convert_I32_U then
         Append_Kind (Body_Out, Model.I64_Extend_I32_U);
      end if;

      if not Signed then
         Append_Local (Body_Out, Model.Local_Set, Magnitude);
         Append_Magnitude_To_Float (Body_Out, Target, Magnitude, Shift);
         return;
      end if;

      --  Magnitude := |Value| as an unsigned i64 (0 - Integer_64'First wraps to 2**63).
      Append_Local (Body_Out, Model.Local_Set, Value);
      Append_Local (Body_Out, Model.Local_Get, Value);
      Append_Zero (Body_Out, Model.I64);
      Append_Kind (Body_Out, Model.I64_Lt_S);
      Append_Kind (Body_Out, Model.If_I64);
      Append_Zero (Body_Out, Model.I64);
      Append_Local (Body_Out, Model.Local_Get, Value);
      Append_Kind (Body_Out, Model.I64_Sub);
      Append_Kind (Body_Out, Model.Else_Op);
      Append_Local (Body_Out, Model.Local_Get, Value);
      Append_Kind (Body_Out, Model.End_Op);
      Append_Local (Body_Out, Model.Local_Set, Magnitude);

      Append_Magnitude_To_Float (Body_Out, Target, Magnitude, Shift);

      --  Restore the sign by an exact multiply with +/-1.0.
      Append_Local (Body_Out, Model.Local_Get, Value);
      Append_Zero (Body_Out, Model.I64);
      Append_Kind (Body_Out, Model.I64_Lt_S);
      Append_Kind (Body_Out, Kinds_Of (Target).If_Result);
      Append_Float_Constant (Body_Out, Target, Facts_Of (Target).Minus_One);
      Append_Kind (Body_Out, Model.Else_Op);
      Append_Float_Constant (Body_Out, Target, Facts_Of (Target).Plus_One);
      Append_Kind (Body_Out, Model.End_Op);
      Append_Kind (Body_Out, Kinds_Of (Target).Mul);
   end Append_Convert_Ties_Away;

   procedure Append_Float_Constant
     (Body_Out : in out Model.Instruction_Sequence; Target : Model.Core_Value_Type; Bits : Interfaces.Unsigned_64) is
   begin
      if Target = Model.F32 then
         Model.Append (Body_Out, (Kind => Model.F32_Constant, Value_F32_Bits => Interfaces.Unsigned_32 (Bits)));
      else
         Model.Append (Body_Out, (Kind => Model.F64_Constant, Value_F64_Bits => Bits));
      end if;
   end Append_Float_Constant;

   procedure Append_Kebab_Byte (Byte : Character; Buffer : in out String; Last : in out Natural) is
   begin
      if Byte in 'A' .. 'Z' then
         Last := Last + 1;
         Buffer (Last) := Ada.Characters.Handling.To_Lower (Byte);
      elsif Byte in 'a' .. 'z' or else Byte in '0' .. '9' then
         Last := Last + 1;
         Buffer (Last) := Byte;
      elsif Last = 0 or else Buffer (Last) /= '-' then
         --  '.' and other non-alnum become '-'; skip consecutive dashes.
         Last := Last + 1;
         Buffer (Last) := '-';
      end if;
   end Append_Kebab_Byte;

   procedure Append_Kind (Body_Out : in out Model.Instruction_Sequence; Kind : Model.Core_Instruction_Kind) is
      Item : Model.Core_Instruction (Kind);
   begin
      Model.Append (Body_Out, Item);
   end Append_Kind;

   procedure Append_Local
     (Body_Out : in out Model.Instruction_Sequence; Kind : Model.Core_Instruction_Kind; Index : Natural) is
   begin
      if Kind = Model.Local_Set then
         Model.Append (Body_Out, (Kind => Model.Local_Set, Local_Index => Index));
      else
         Model.Append (Body_Out, (Kind => Model.Local_Get, Local_Index => Index));
      end if;
   end Append_Local;

   procedure Append_Magnitude_To_Float
     (Body_Out  : in out Model.Instruction_Sequence;
      Target    : Model.Core_Value_Type;
      Magnitude : Natural;
      Shift     : Natural)
   is
      Kinds     : constant Typed_Kinds := Kinds_Of (Target);
      Exact_Clz : constant Interfaces.Integer_64 := 64 - Facts_Of (Target).Precision;
   begin
      --  At most Precision significant bits (clz >= 64 - Precision): the convert is exact.
      Append_Local (Body_Out, Model.Local_Get, Magnitude);
      Append_Kind (Body_Out, Model.I64_Clz);
      Model.Append (Body_Out, (Kind => Model.I64_Constant, Value_I64 => Exact_Clz));
      Append_Kind (Body_Out, Model.I64_Ge_U);
      Append_Kind (Body_Out, Kinds.If_Result);
      Append_Local (Body_Out, Model.Local_Get, Magnitude);
      Append_Kind (Body_Out, Kinds.Convert_U);
      Append_Kind (Body_Out, Model.Else_Op);

      --  Shift := bits dropped; keep one extra bit, add one, drop it: round half up on |n|.
      Model.Append (Body_Out, (Kind => Model.I64_Constant, Value_I64 => Exact_Clz));
      Append_Local (Body_Out, Model.Local_Get, Magnitude);
      Append_Kind (Body_Out, Model.I64_Clz);
      Append_Kind (Body_Out, Model.I64_Sub);
      Append_Local (Body_Out, Model.Local_Set, Shift);
      Append_Local (Body_Out, Model.Local_Get, Magnitude);
      Append_Local (Body_Out, Model.Local_Get, Shift);
      Model.Append (Body_Out, (Kind => Model.I64_Constant, Value_I64 => 1));
      Append_Kind (Body_Out, Model.I64_Sub);
      Append_Kind (Body_Out, Model.I64_Shr_U);
      Model.Append (Body_Out, (Kind => Model.I64_Constant, Value_I64 => 1));
      Append_Kind (Body_Out, Model.I64_Add);
      Model.Append (Body_Out, (Kind => Model.I64_Constant, Value_I64 => 1));
      Append_Kind (Body_Out, Model.I64_Shr_U);
      Append_Kind (Body_Out, Kinds.Convert_U);

      --  Scale back by 2 ** Shift (exact power-of-two multiply).
      Model.Append (Body_Out, (Kind => Model.I64_Constant, Value_I64 => 1));
      Append_Local (Body_Out, Model.Local_Get, Shift);
      Append_Kind (Body_Out, Model.I64_Shl);
      Append_Kind (Body_Out, Kinds.Convert_U);
      Append_Kind (Body_Out, Kinds.Mul);
      Append_Kind (Body_Out, Model.End_Op);
   end Append_Magnitude_To_Float;

   procedure Append_Mod
     (Body_Out      : in out Model.Instruction_Sequence;
      Core_Type     : Model.Core_Value_Type;
      Divisor_Local : Natural;
      Rem_Local     : Natural)
   is
      Kinds : constant Typed_Kinds := Kinds_Of (Core_Type);
   begin
      --  Stack: [a, b]. Save divisor; rem_s; adjust so result sign follows divisor.
      Append_Local (Body_Out, Model.Local_Set, Divisor_Local);
      Append_Local (Body_Out, Model.Local_Get, Divisor_Local);
      Append_Kind (Body_Out, Kinds.Rem_S);
      Append_Local (Body_Out, Model.Local_Set, Rem_Local);

      Append_Local (Body_Out, Model.Local_Get, Rem_Local);
      Append_Kind (Body_Out, Kinds.Eqz);
      Append_Kind (Body_Out, Kinds.If_Result);
      Append_Local (Body_Out, Model.Local_Get, Rem_Local);
      Append_Kind (Body_Out, Model.Else_Op);

      Append_Local (Body_Out, Model.Local_Get, Rem_Local);
      Append_Zero (Body_Out, Core_Type);
      Append_Kind (Body_Out, Kinds.Lt);
      Append_Local (Body_Out, Model.Local_Get, Divisor_Local);
      Append_Zero (Body_Out, Core_Type);
      Append_Kind (Body_Out, Kinds.Lt);
      Append_Kind (Body_Out, Model.I32_Ne);
      Append_Kind (Body_Out, Kinds.If_Result);
      Append_Local (Body_Out, Model.Local_Get, Rem_Local);
      Append_Local (Body_Out, Model.Local_Get, Divisor_Local);
      Append_Kind (Body_Out, Kinds.Add);
      Append_Kind (Body_Out, Model.Else_Op);
      Append_Local (Body_Out, Model.Local_Get, Rem_Local);
      Append_Kind (Body_Out, Model.End_Op);

      Append_Kind (Body_Out, Model.End_Op);
   end Append_Mod;

   procedure Append_Reference (Item : Instructions.Instruction; Body_Out : in out Model.Instruction_Sequence) is
   begin
      case Item.Operation is
         when Opcodes.Call      =>
            Model.Append (Body_Out, (Kind => Model.Call_Function, Target_Index => Positive (Item.Target_Index)));

         when Opcodes.Local_Get =>
            Append_Local (Body_Out, Model.Local_Get, Natural (Item.Local_Index) - 1);

         when Opcodes.Local_Set =>
            Append_Local (Body_Out, Model.Local_Set, Natural (Item.Local_Index) - 1);

         when others            =>
            null;
      end case;
   end Append_Reference;

   procedure Append_Spaceship_Ordered
     (Body_Out : in out Model.Instruction_Sequence; Core_Type : Model.Core_Value_Type; Base : Natural)
   is
      Left_Local  : constant Natural := Base;
      Right_Local : constant Natural := Base + 1;
   begin
      Append_Local (Body_Out, Model.Local_Set, Right_Local);
      Append_Local (Body_Out, Model.Local_Set, Left_Local);
      Append_Local (Body_Out, Model.Local_Get, Left_Local);
      Append_Local (Body_Out, Model.Local_Get, Right_Local);
      Append_Kind (Body_Out, Kinds_Of (Core_Type).Gt);
      Append_Local (Body_Out, Model.Local_Get, Left_Local);
      Append_Local (Body_Out, Model.Local_Get, Right_Local);
      Append_Kind (Body_Out, Kinds_Of (Core_Type).Lt);
      Append_Kind (Body_Out, Model.I32_Sub);
   end Append_Spaceship_Ordered;

   procedure Append_Start_Function (The_Model : in out Model.Component_Model; Entrypoint_Index : Positive) is
      Start_Body    : Model.Instruction_Sequence := Model.Empty_Instructions;
      Start_Index   : constant Positive := Model.Function_Count (The_Model) + 1;
      Start_Results : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
   begin
      Model.Append (Start_Body, (Kind => Model.Call_Function, Target_Index => Entrypoint_Index));
      Model.Append (Start_Body, (Kind => Model.I32_Constant, Value => 0));
      Model.Append (Sequence => Start_Results, The_Type => Model.I32);

      Model.Append_Function
        (The_Model,
         (Name            => Ada.Strings.Unbounded.To_Unbounded_String ("_start"),
          Parameter_Types => Model.Empty_Parameters,
          Local_Types     => Model.Empty_Locals,
          Result_Types    => Start_Results,
          Instructions    => Start_Body,
          Core_Exported   => True));

      Model.Append_Export
        (The_Model,
         (Export_Name         => Ada.Strings.Unbounded.To_Unbounded_String (Model.Wasi_Cli_Run_Export_Name),
          Core_Function_Index => Start_Index,
          Returns_Result      => True));
   end Append_Start_Function;

   procedure Append_Zero (Body_Out : in out Model.Instruction_Sequence; Core_Type : Model.Core_Value_Type) is
   begin
      if Core_Type = Model.I64 then
         Model.Append (Body_Out, (Kind => Model.I64_Constant, Value_I64 => 0));
      else
         Model.Append (Body_Out, (Kind => Model.I32_Constant, Value => 0));
      end if;
   end Append_Zero;

   function Check_Signature (The_Subroutine : Subroutines.Subroutine) return Lower_Result is
      The_Signature   : constant Subroutines.Signature := Subroutines.Get_Signature (The_Subroutine);
      Source_Name     : constant String := Ada.Strings.Unbounded.To_String (The_Signature.Name);
      Parameter_Count : constant Natural := Types.Length (The_Signature.Parameters);
   begin
      if Subroutines.Has_Entrypoint (Subroutines.Get_Flags (The_Subroutine)) and then Parameter_Count > 0 then
         return
           Failure
             (Unsupported_Type,
              "backend this slice supports parameters only on non-entrypoint procedures; got subroutine "
              & Source_Name);
      end if;

      return Success;
   end Check_Signature;

   procedure Close_Short_Circuit
     (Body_Out : in out Model.Instruction_Sequence; Pending : in out Pending_Vectors.Vector; Balanced : in out Boolean)
   is
   begin
      if Pending.Is_Empty then
         Balanced := False;
         return;
      end if;

      if Pending.Last_Element then
         Model.Append (Body_Out, (Kind => Model.Else_Op));
         Model.Append (Body_Out, (Kind => Model.I32_Constant, Value => 0));
      end if;
      Model.Append (Body_Out, (Kind => Model.End_Op));
      Pending.Delete_Last;
   end Close_Short_Circuit;

   function Failure (Code : Backend_Error_Code; Detail : String) return Lower_Result is
   begin
      return (Ok => False, Error => Make_Error (Code, Detail));
   end Failure;

   function Is_Component_Export
     (The_Flags : Subroutines.Subroutine_Flags; Parameter_Count : Natural; Return_Count : Natural) return Boolean is
   begin
      return Subroutines.Has_Export (The_Flags) and then Parameter_Count = 0 and then Return_Count = 0;
   end Is_Component_Export;

   function Kebab_Export_Name (Name : String) return String is
      --  COMPONENT/WIT export: Module.Name -> module-name (kebab; dots to dashes).
      Buffer : String (1 .. Name'Length);
      Last   : Natural := 0;
   begin
      for Index in Name'Range loop
         Append_Kebab_Byte (Name (Index), Buffer, Last);
      end loop;

      return Trim_Kebab_Dashes (Buffer, Last);
   end Kebab_Export_Name;

   function Lower
     (The_Module : Lovelace.Lir.Modules.Module; Strategy : Memory.Memory_Strategy := Memory.Arena) return Lower_Result
   is
      Validation : constant Errors.Validation_Results.Result := Modules.Validate (The_Module);
   begin
      case Validation.Ok is
         when False =>
            return Failure (Invalid_Module, "LIR Validate failed: " & Errors.Error_Code'Image (Validation.Error));

         when True  =>
            null;
      end case;

      declare
         The_Model        : Model.Component_Model :=
           Model.Create (Modules.Name (The_Module), Modules.Module_Version (The_Module));
         Entrypoint_Index : Natural := 0;
         Needs_Memory     : constant Boolean := Module_Needs_Memory (The_Module) or else Module_Has_Stdout (The_Module);
         Helper_Base      : constant Natural := (if Needs_Memory then Modules.Subroutine_Count (The_Module) + 1 else 0);
      begin
         for Dependency_Index in 1 .. Modules.Dependency_Count (The_Module) loop
            Model.Append_Dependency
              (The_Model,
               Modules.Dependency_Name (The_Module, Dependency_Index),
               Modules.Dependency_Version (The_Module, Dependency_Index));
         end loop;

         for Subroutine_Index in 1 .. Modules.Subroutine_Count (The_Module) loop
            declare
               Outcome : constant Lower_Result :=
                 Lower_Subroutine
                   (The_Module       => The_Module,
                    The_Model        => The_Model,
                    Subroutine_Index => Subroutine_Index,
                    Helper_Base      => Helper_Base,
                    Entrypoint_Index => Entrypoint_Index);
            begin
               if not Outcome.Ok then
                  return Outcome;
               end if;
            end;
         end loop;

         if Helper_Base /= 0 then
            Append_Runtime (The_Model, Positive (Helper_Base), Strategy);
         end if;

         if Entrypoint_Index /= 0 then
            Append_Start_Function (The_Model, Entrypoint_Index);
         end if;

         return (Ok => True, The_Model => The_Model);
      end;
   end Lower;

   procedure Lower_Expanded
     (Operation : Opcodes.Opcode; Body_Out : in out Model.Instruction_Sequence; Scratch : Scratch_Slots) is
   begin
      case Operation is
         when Opcodes.Mod_I32       =>
            Append_Mod (Body_Out, Model.I32, Scratch (Model.I32), Scratch (Model.I32) + 1);

         when Opcodes.Spaceship_I32 =>
            Append_Spaceship_Ordered (Body_Out, Model.I32, Scratch (Model.I32));

         when Opcodes.Mod_I64       =>
            Append_Mod (Body_Out, Model.I64, Scratch (Model.I64), Scratch (Model.I64) + 1);

         when Opcodes.Spaceship_I64 =>
            Append_Spaceship_Ordered (Body_Out, Model.I64, Scratch (Model.I64));

         when Opcodes.Spaceship_F32 =>
            Append_Spaceship_Ordered (Body_Out, Model.F32, Scratch (Model.F32));

         when Opcodes.Spaceship_F64 =>
            Append_Spaceship_Ordered (Body_Out, Model.F64, Scratch (Model.F64));

         when others                =>
            Append_Convert_Ties_Away (Operation, Body_Out, Scratch (Model.I64));
      end case;
   end Lower_Expanded;

   procedure Lower_Instruction_Body
     (The_Instructions : Instructions.Instruction_Sequence;
      Parameter_Count  : Natural;
      Helper_Base      : Natural;
      Local_Types      : in out Model.Core_Local_Sequence;
      Body_Out         : out Model.Instruction_Sequence;
      Outcome          : out Lower_Result)
   is
      Scratch       : Scratch_Slots;
      Pending       : Pending_Vectors.Vector;
      Structures    : Structure_Vectors.Vector;
      If_Depth      : Natural := 0;
      Sc_Balanced   : Boolean := True;
      If_Balanced   : Boolean := True;
      Loop_Balanced : Boolean := True;
   begin
      Body_Out := Model.Empty_Instructions;

      Allocate_Scratch (The_Instructions, Parameter_Count, Local_Types, Scratch);

      for Index in 1 .. Instructions.Length (The_Instructions) loop
         --  LIR Validate already rejected zero Target_Index / Local_Index.
         declare
            Item : constant Instructions.Instruction := Instructions.Element (The_Instructions, Index);
         begin
            case Item.Operation is
               when Opcodes.And_Then_I32 | Opcodes.Or_Else_I32 | Opcodes.End_Short_Circuit =>
                  Lower_Short_Circuit (Item.Operation, Body_Out, Pending, Sc_Balanced);

               when Opcodes.If_I32 | Opcodes.Else_Branch | Opcodes.End_If                  =>
                  Lower_Structured_If (Item.Operation, Body_Out, If_Depth, If_Balanced);

               when Opcodes.If_Result_I32
                  | Opcodes.If_Result_I64
                  | Opcodes.If_Result_F32
                  | Opcodes.If_Result_F64
                  | Opcodes.Else_Result
                  | Opcodes.End_If_Result                                                  =>
                  Lower_Result_If (Item.Operation, Body_Out, If_Depth, If_Balanced);

               when Opcodes.Block
                  | Opcodes.Begin_Loop
                  | Opcodes.End_Block
                  | Opcodes.End_Loop
                  | Opcodes.Br
                  | Opcodes.Br_If                                                          =>
                  Lower_Structured_Loop (Item, Body_Out, Structures, Loop_Balanced);

               when others                                                                 =>
                  Lower_One_Instruction (Item, Helper_Base, Body_Out, Scratch);
            end case;
         end;
      end loop;

      declare
         function Balance_Outcome return Lower_Result;
         --  Map short-circuit / if / block-loop balance flags to Outcome.

         function Balance_Outcome return Lower_Result is
         begin
            if not Sc_Balanced or else not Pending.Is_Empty then
               return Failure (Invalid_Module, "unbalanced short-circuit delimiters in LIR subroutine body");
            end if;
            if not If_Balanced or else If_Depth /= 0 then
               return Failure (Invalid_Module, "unbalanced if delimiters in LIR subroutine body");
            end if;
            if not Loop_Balanced or else not Structures.Is_Empty then
               return Failure (Invalid_Module, "unbalanced block/loop delimiters in LIR subroutine body");
            end if;
            return Success;
         end Balance_Outcome;
      begin
         Outcome := Balance_Outcome;
      end;
   end Lower_Instruction_Body;

   function Lower_Intrinsic_Body
     (The_Module      : Modules.Module;
      The_Model       : in out Model.Component_Model;
      The_Subroutine  : Subroutines.Subroutine;
      Parameter_Types : Model.Core_Parameter_Sequence;
      Helper_Base     : Natural;
      Local_Types     : out Model.Core_Local_Sequence;
      Body_Out        : out Model.Instruction_Sequence) return Lower_Result
   is
      pragma Unreferenced (Parameter_Types);
      The_Signature : constant Subroutines.Signature := Subroutines.Get_Signature (The_Subroutine);
      Source_Name   : constant String := Ada.Strings.Unbounded.To_String (The_Signature.Name);
      Owner_Module  : Ada.Strings.Unbounded.Unbounded_String;
      Proc_Name     : Ada.Strings.Unbounded.Unbounded_String;
      Matched       : Intrinsics.Intrinsic_Kind_Option;
   begin
      Intrinsics.Split_Lir_Subroutine_Name
        (Root_Module_Name => Modules.Name (The_Module),
         Lir_Name         => Source_Name,
         Module_Name      => Owner_Module,
         Subroutine_Name  => Proc_Name);
      Matched :=
        Intrinsics.Match_Intrinsic
          (Module_Name     => Ada.Strings.Unbounded.To_String (Owner_Module),
           Subroutine_Name => Ada.Strings.Unbounded.To_String (Proc_Name),
           Return_Types    => The_Signature.Return_Types,
           Parameters      => The_Signature.Parameters);

      if not Matched.Present then
         return Failure (Internal_Error, "backend intrinsic table miss for subroutine " & Source_Name);
      end if;

      case Matched.Kind is
         when Intrinsics.Arrays_Length        =>
            return Failure (Internal_Error, "length intrinsic is lowered in IR");

         when Intrinsics.Print_Integer_Stdout =>
            if Helper_Base = 0 then
               return Failure (Internal_Error, "stdout print requires the arena helper base");
            end if;

            --  Match_Intrinsic already requires a single I32 parameter.
            Native_Print.Synthesize (Positive (Helper_Base), Local_Types, Body_Out);
            Model.Enable_Wasi_Stdout (The_Model);
      end case;

      return Success;
   end Lower_Intrinsic_Body;

   procedure Lower_Memory_Helper
     (Operation : Opcodes.Opcode; Helper_Base : Natural; Body_Out : in out Model.Instruction_Sequence) is
   begin
      case Operation is
         when Opcodes.Memory_Allocate   =>
            Model.Append
              (Body_Out,
               (Kind         => Model.Call_Function,
                Target_Index => Helper_Index (Positive (Helper_Base), Memory.Allocate_Helper_Offset)));

         when Opcodes.Memory_Deallocate =>
            Model.Append
              (Body_Out,
               (Kind         => Model.Call_Function,
                Target_Index => Helper_Index (Positive (Helper_Base), Memory.Deallocate_Helper_Offset)));

         when Opcodes.Memory_Save       =>
            Model.Append
              (Body_Out,
               (Kind         => Model.Call_Function,
                Target_Index => Helper_Index (Positive (Helper_Base), Memory.Save_Helper_Offset)));

         when Opcodes.Memory_Restore    =>
            Model.Append
              (Body_Out,
               (Kind         => Model.Call_Function,
                Target_Index => Helper_Index (Positive (Helper_Base), Memory.Restore_Helper_Offset)));

         when Opcodes.Memory_Reset      =>
            Model.Append
              (Body_Out,
               (Kind         => Model.Call_Function,
                Target_Index => Helper_Index (Positive (Helper_Base), Memory.Reset_Helper_Offset)));

         when Opcodes.Memory_Fill       =>
            Model.Append
              (Body_Out,
               (Kind         => Model.Call_Function,
                Target_Index => Helper_Index (Positive (Helper_Base), Memory.Fill_Helper_Offset)));

         when others                    =>
            null;
      end case;
   end Lower_Memory_Helper;

   procedure Lower_One_Instruction
     (Item        : Instructions.Instruction;
      Helper_Base : Natural;
      Body_Out    : in out Model.Instruction_Sequence;
      Scratch     : Scratch_Slots) is
   begin
      case Item.Operation is
         when Opcodes.Constant_I32 | Opcodes.Constant_I64 | Opcodes.Constant_F32 | Opcodes.Constant_F64 =>
            Append_Constant (Item, Body_Out);

         when Opcodes.Call | Opcodes.Local_Get | Opcodes.Local_Set                                      =>
            Append_Reference (Item, Body_Out);

         when Opcodes.Mod_I32
            | Opcodes.Spaceship_I32
            | Opcodes.Mod_I64
            | Opcodes.Spaceship_I64
            | Opcodes.Spaceship_F32
            | Opcodes.Spaceship_F64
            | Opcodes.F32_Convert_I32_S
            | Opcodes.F32_Convert_I32_U
            | Opcodes.F32_Convert_I64_S
            | Opcodes.F32_Convert_I64_U
            | Opcodes.F64_Convert_I64_S
            | Opcodes.F64_Convert_I64_U                                                                 =>
            Lower_Expanded (Item.Operation, Body_Out, Scratch);

         when Opcodes.Memory_Allocate
            | Opcodes.Memory_Deallocate
            | Opcodes.Memory_Save
            | Opcodes.Memory_Restore
            | Opcodes.Memory_Reset
            | Opcodes.Memory_Fill                                                                       =>
            Lower_Memory_Helper (Item.Operation, Helper_Base, Body_Out);

         when others                                                                                    =>
            --  Structured delimiters are lowered by Lower_Short_Circuit / Lower_Structured_If /
            --  Lower_Result_If; No_Operation has no direct entry.
            if Direct_Kinds (Item.Operation).Present then
               Append_Kind (Body_Out, Direct_Kinds (Item.Operation).Kind);
            end if;
      end case;
   end Lower_One_Instruction;

   procedure Lower_Result_If
     (Operation : Opcodes.Opcode;
      Body_Out  : in out Model.Instruction_Sequence;
      If_Depth  : in out Natural;
      Balanced  : in out Boolean) is
   begin
      case Operation is
         when Opcodes.If_Result_I32 =>
            Model.Append (Body_Out, (Kind => Model.If_I32));
            If_Depth := If_Depth + 1;

         when Opcodes.If_Result_I64 =>
            Model.Append (Body_Out, (Kind => Model.If_I64));
            If_Depth := If_Depth + 1;

         when Opcodes.If_Result_F32 =>
            Model.Append (Body_Out, (Kind => Model.If_F32));
            If_Depth := If_Depth + 1;

         when Opcodes.If_Result_F64 =>
            Model.Append (Body_Out, (Kind => Model.If_F64));
            If_Depth := If_Depth + 1;

         when Opcodes.Else_Result   =>
            if If_Depth = 0 then
               Balanced := False;
            else
               Model.Append (Body_Out, (Kind => Model.Else_Op));
            end if;

         when Opcodes.End_If_Result =>
            if If_Depth = 0 then
               Balanced := False;
            else
               Model.Append (Body_Out, (Kind => Model.End_Op));
               If_Depth := If_Depth - 1;
            end if;

         when others                =>
            null;
      end case;
   end Lower_Result_If;

   procedure Lower_Short_Circuit
     (Operation : Opcodes.Opcode;
      Body_Out  : in out Model.Instruction_Sequence;
      Pending   : in out Pending_Vectors.Vector;
      Balanced  : in out Boolean) is
   begin
      case Operation is
         when Opcodes.And_Then_I32      =>
            Model.Append (Body_Out, (Kind => Model.If_I32));
            Pending.Append (True);

         when Opcodes.Or_Else_I32       =>
            Model.Append (Body_Out, (Kind => Model.If_I32));
            Model.Append (Body_Out, (Kind => Model.I32_Constant, Value => 1));
            Model.Append (Body_Out, (Kind => Model.Else_Op));
            Pending.Append (False);

         when Opcodes.End_Short_Circuit =>
            Close_Short_Circuit (Body_Out, Pending, Balanced);

         when others                    =>
            null;
      end case;
   end Lower_Short_Circuit;

   procedure Lower_Structured_If
     (Operation : Opcodes.Opcode;
      Body_Out  : in out Model.Instruction_Sequence;
      If_Depth  : in out Natural;
      Balanced  : in out Boolean) is
   begin
      case Operation is
         when Opcodes.If_I32      =>
            --  Statement arms are void; condition is already on the stack.
            Model.Append (Body_Out, (Kind => Model.If_Empty));
            If_Depth := If_Depth + 1;

         when Opcodes.Else_Branch =>
            if If_Depth = 0 then
               Balanced := False;
            else
               Model.Append (Body_Out, (Kind => Model.Else_Op));
            end if;

         when Opcodes.End_If      =>
            if If_Depth = 0 then
               Balanced := False;
            else
               Model.Append (Body_Out, (Kind => Model.End_Op));
               If_Depth := If_Depth - 1;
            end if;

         when others              =>
            null;
      end case;
   end Lower_Structured_If;

   procedure Lower_Structured_Loop
     (Item     : Instructions.Instruction;
      Body_Out : in out Model.Instruction_Sequence;
      Open     : in out Structure_Vectors.Vector;
      Balanced : in out Boolean)
   is
      procedure Close_Open (Expect_Block : Boolean);
      --  Pop matching open structure or mark Balanced false.

      procedure Emit_Branch (Conditional : Boolean);
      --  Emit Br / Br_If when Label_Depth is in range.

      procedure Close_Open (Expect_Block : Boolean) is
      begin
         if Open.Is_Empty or else Open.Last_Element /= Expect_Block then
            Balanced := False;
         else
            Model.Append (Body_Out, (Kind => Model.End_Op));
            Open.Delete_Last;
         end if;
      end Close_Open;

      procedure Emit_Branch (Conditional : Boolean) is
         Depth : constant Natural := Natural (Item.Label_Depth);
      begin
         if Depth >= Natural (Open.Length) then
            Balanced := False;
         elsif Conditional then
            Model.Append (Body_Out, (Kind => Model.Br_If, Label_Depth => Depth));
         else
            Model.Append (Body_Out, (Kind => Model.Br, Label_Depth => Depth));
         end if;
      end Emit_Branch;
   begin
      case Item.Operation is
         when Opcodes.Block      =>
            Model.Append (Body_Out, (Kind => Model.Block_Empty));
            Open.Append (True);

         when Opcodes.Begin_Loop =>
            Model.Append (Body_Out, (Kind => Model.Loop_Empty));
            Open.Append (False);

         when Opcodes.End_Block  =>
            Close_Open (Expect_Block => True);

         when Opcodes.End_Loop   =>
            Close_Open (Expect_Block => False);

         when Opcodes.Br         =>
            Emit_Branch (Conditional => False);

         when Opcodes.Br_If      =>
            Emit_Branch (Conditional => True);

         when others             =>
            null;
      end case;
   end Lower_Structured_Loop;

   function Lower_Subroutine
     (The_Module       : Modules.Module;
      The_Model        : in out Model.Component_Model;
      Subroutine_Index : Positive;
      Helper_Base      : Natural;
      Entrypoint_Index : in out Natural) return Lower_Result
   is
      The_Subroutine    : constant Subroutines.Subroutine := Modules.Get_Subroutine (The_Module, Subroutine_Index);
      The_Signature     : constant Subroutines.Signature := Subroutines.Get_Signature (The_Subroutine);
      The_Flags         : constant Subroutines.Subroutine_Flags := Subroutines.Get_Flags (The_Subroutine);
      Source_Name       : constant String := Ada.Strings.Unbounded.To_String (The_Signature.Name);
      Component_Export  : constant Boolean :=
        Is_Component_Export
          (The_Flags, Types.Length (The_Signature.Parameters), Types.Length (The_Signature.Return_Types));
      Body_Out          : Model.Instruction_Sequence;
      Local_Types       : Model.Core_Local_Sequence;
      Parameter_Types   : Model.Core_Parameter_Sequence;
      Result_Types      : Model.Core_Parameter_Sequence;
      Parameter_Detail  : Ada.Strings.Unbounded.Unbounded_String;
      Result_Detail     : Ada.Strings.Unbounded.Unbounded_String;
      --  Do not keep a mutable Lower_Result across Ok True/False: assigning a
      --  different discriminant finalizes/adjusts controlled The_Model and
      --  CONSTRAINT_ERROR/PROGRAM_ERROR under gnatcov (build-in-place).
      Signature_Outcome : constant Lower_Result := Check_Signature (The_Subroutine);
   begin
      if not Signature_Outcome.Ok then
         return Signature_Outcome;
      end if;

      if not Map_Parameters
               (Parameters => The_Signature.Parameters, Mapped => Parameter_Types, Detail => Parameter_Detail)
      then
         return
           Failure
             (Unsupported_Type,
              "unsupported parameter type in subroutine "
              & Source_Name
              & ": "
              & Ada.Strings.Unbounded.To_String (Parameter_Detail));
      end if;

      pragma Annotate (Xcov, Exempt_On, "Unit in Return_Types rejected by LIR Validate before Map_Results");
      if not Map_Results (Returns => The_Signature.Return_Types, Mapped => Result_Types, Detail => Result_Detail) then
         return
           Failure
             (Unsupported_Type,
              "unsupported result type in subroutine "
              & Source_Name
              & ": "
              & Ada.Strings.Unbounded.To_String (Result_Detail));
      end if;
      pragma Annotate (Xcov, Exempt_Off);

      declare
         Body_Outcome : constant Lower_Result :=
           Lower_Subroutine_Body
             (The_Module      => The_Module,
              The_Model       => The_Model,
              The_Subroutine  => The_Subroutine,
              Parameter_Types => Parameter_Types,
              Helper_Base     => Helper_Base,
              Local_Types     => Local_Types,
              Body_Out        => Body_Out);
      begin
         if not Body_Outcome.Ok then
            return Body_Outcome;
         end if;
      end;

      Model.Append_Function
        (The_Model,
         (Name            =>
            Ada.Strings.Unbounded.To_Unbounded_String
              (if Component_Export then Kebab_Export_Name (Source_Name) else Source_Name),
          Parameter_Types => Parameter_Types,
          Local_Types     => Local_Types,
          Result_Types    => Result_Types,
          Instructions    => Body_Out,
          Core_Exported   => Component_Export));

      if Component_Export then
         Model.Append_Export
           (The_Model,
            (Export_Name         => Ada.Strings.Unbounded.To_Unbounded_String (Kebab_Export_Name (Source_Name)),
             Core_Function_Index => Subroutine_Index,
             Returns_Result      => False));
      end if;

      return Record_Entrypoint (The_Flags, Subroutine_Index, Entrypoint_Index);
   end Lower_Subroutine;

   function Lower_Subroutine_Body
     (The_Module      : Modules.Module;
      The_Model       : in out Model.Component_Model;
      The_Subroutine  : Subroutines.Subroutine;
      Parameter_Types : Model.Core_Parameter_Sequence;
      Helper_Base     : Natural;
      Local_Types     : out Model.Core_Local_Sequence;
      Body_Out        : out Model.Instruction_Sequence) return Lower_Result
   is
      The_Flags : constant Subroutines.Subroutine_Flags := Subroutines.Get_Flags (The_Subroutine);
   begin
      Local_Types := Model.Empty_Locals;
      Body_Out := Model.Empty_Instructions;

      if Subroutines.Has_Intrinsic (The_Flags) then
         return
           Lower_Intrinsic_Body
             (The_Module      => The_Module,
              The_Model       => The_Model,
              The_Subroutine  => The_Subroutine,
              Parameter_Types => Parameter_Types,
              Helper_Base     => Helper_Base,
              Local_Types     => Local_Types,
              Body_Out        => Body_Out);
      end if;

      if Subroutines.Has_Native (The_Flags) then
         --  `@native` FFI is parse/LIR-only in this slice; emit an empty noop body.
         return Success;
      end if;

      declare
         Local_Detail : Ada.Strings.Unbounded.Unbounded_String;
         Locals_Ok    : constant Boolean :=
           Map_Locals
             (Locals => Subroutines.Get_Locals (The_Subroutine), Mapped => Local_Types, Detail => Local_Detail);
      begin
         if not Locals_Ok then
            declare
               The_Signature   : constant Subroutines.Signature := Get_Signature (The_Subroutine);
               Subroutine_Name : constant String := Unbounded_Text (The_Signature.Name);
               Detail_Text     : constant String := Unbounded_Text (Local_Detail);
            begin
               return
                 Failure
                   (Unsupported_Type, "unsupported local type in subroutine " & Subroutine_Name & ": " & Detail_Text);
            end;
         end if;
      end;

      declare
         Body_Outcome : Lower_Result;
      begin
         Lower_Instruction_Body
           (The_Instructions => Subroutines.Get_Instructions (The_Subroutine),
            Parameter_Count  => Model.Length (Parameter_Types),
            Helper_Base      => Helper_Base,
            Local_Types      => Local_Types,
            Body_Out         => Body_Out,
            Outcome          => Body_Outcome);
         return Body_Outcome;
      end;
   end Lower_Subroutine_Body;

   function Map_Core_Parameter_Type (The_Type : Types.Value_Type; Mapped : out Model.Core_Value_Type) return Boolean is
   begin
      case The_Type is
         when Types.Unit                                                          =>
            return False;

         when Types.I8 | Types.I16 | Types.I32 | Types.U8 | Types.U16 | Types.U32 =>
            Mapped := Model.I32;
            return True;

         when Types.I64 | Types.U64                                               =>
            Mapped := Model.I64;
            return True;

         when Types.F32                                                           =>
            Mapped := Model.F32;
            return True;

         when Types.F64                                                           =>
            Mapped := Model.F64;
            return True;
      end case;
   end Map_Core_Parameter_Type;

   function Map_Locals
     (Locals : Types.Parameter_Sequence;
      Mapped : in out Model.Core_Local_Sequence;
      Detail : in out Ada.Strings.Unbounded.Unbounded_String) return Boolean is
   begin
      Mapped := Model.Empty_Locals;
      Detail := Ada.Strings.Unbounded.Null_Unbounded_String;

      for Index in 1 .. Types.Length (Locals) loop
         declare
            The_Local : constant Types.Parameter := Types.Element (Locals, Index);
            Core_Type : Model.Core_Value_Type;
         begin
            if not Map_Core_Parameter_Type (The_Local.The_Type, Core_Type) then
               Detail :=
                 Ada.Strings.Unbounded.To_Unbounded_String
                   (Ada.Strings.Unbounded.To_String (The_Local.Name)
                    & " has type "
                    & Types.Value_Type'Image (The_Local.The_Type));
               return False;
            end if;

            Model.Append (Sequence => Mapped, The_Type => Core_Type);
         end;
      end loop;

      return True;
   end Map_Locals;

   function Map_Parameters
     (Parameters : Types.Parameter_Sequence;
      Mapped     : in out Model.Core_Parameter_Sequence;
      Detail     : in out Ada.Strings.Unbounded.Unbounded_String) return Boolean is
   begin
      Mapped := Model.Empty_Parameters;
      Detail := Ada.Strings.Unbounded.Null_Unbounded_String;

      for Index in 1 .. Types.Length (Parameters) loop
         declare
            The_Parameter : constant Types.Parameter := Types.Element (Parameters, Index);
            Core_Type     : Model.Core_Value_Type;
         begin
            if not Map_Core_Parameter_Type (The_Parameter.The_Type, Core_Type) then
               Detail :=
                 Ada.Strings.Unbounded.To_Unbounded_String
                   (Ada.Strings.Unbounded.To_String (The_Parameter.Name)
                    & " has type "
                    & Types.Value_Type'Image (The_Parameter.The_Type));
               return False;
            end if;

            Model.Append (Sequence => Mapped, The_Type => Core_Type);
         end;
      end loop;

      return True;
   end Map_Parameters;

   function Map_Results
     (Returns : Types.Value_Type_Sequence;
      Mapped  : in out Model.Core_Parameter_Sequence;
      Detail  : in out Ada.Strings.Unbounded.Unbounded_String) return Boolean is
   begin
      Mapped := Model.Empty_Parameters;
      Detail := Ada.Strings.Unbounded.Null_Unbounded_String;

      for Index in 1 .. Types.Length (Returns) loop
         declare
            The_Type  : constant Types.Value_Type := Types.Element (Returns, Index);
            Core_Type : Model.Core_Value_Type;
         begin
            pragma Annotate (Xcov, Exempt_On, "Unit result types rejected by LIR Validate");
            if not Map_Core_Parameter_Type (The_Type, Core_Type) then
               Detail := Ada.Strings.Unbounded.To_Unbounded_String (Types.Value_Type'Image (The_Type));
               return False;
            end if;
            pragma Annotate (Xcov, Exempt_Off);

            Model.Append (Sequence => Mapped, The_Type => Core_Type);
         end;
      end loop;

      return True;
   end Map_Results;

   function Module_Has_Stdout (The_Module : Modules.Module) return Boolean is
   begin
      for Subroutine_Index in 1 .. Modules.Subroutine_Count (The_Module) loop
         declare
            The_Subroutine : constant Subroutines.Subroutine := Modules.Get_Subroutine (The_Module, Subroutine_Index);
            The_Flags      : constant Subroutines.Subroutine_Flags := Subroutines.Get_Flags (The_Subroutine);
         begin
            if Subroutines.Has_Intrinsic (The_Flags) then
               declare
                  The_Signature : constant Subroutines.Signature := Subroutines.Get_Signature (The_Subroutine);
                  Source_Name   : constant String := Ada.Strings.Unbounded.To_String (The_Signature.Name);
                  Owner_Module  : Ada.Strings.Unbounded.Unbounded_String;
                  Proc_Name     : Ada.Strings.Unbounded.Unbounded_String;
                  Matched       : Intrinsics.Intrinsic_Kind_Option;
               begin
                  Intrinsics.Split_Lir_Subroutine_Name
                    (Root_Module_Name => Modules.Name (The_Module),
                     Lir_Name         => Source_Name,
                     Module_Name      => Owner_Module,
                     Subroutine_Name  => Proc_Name);
                  Matched :=
                    Intrinsics.Match_Intrinsic
                      (Module_Name     => Ada.Strings.Unbounded.To_String (Owner_Module),
                       Subroutine_Name => Ada.Strings.Unbounded.To_String (Proc_Name),
                       Return_Types    => The_Signature.Return_Types,
                       Parameters      => The_Signature.Parameters);
                  if Matched.Present then
                     case Matched.Kind is
                        when Intrinsics.Print_Integer_Stdout =>
                           return True;

                        when Intrinsics.Arrays_Length        =>
                           null;
                     end case;
                  end if;
               end;
            end if;
         end;
      end loop;

      return False;
   end Module_Has_Stdout;

   function Record_Entrypoint
     (The_Flags : Subroutines.Subroutine_Flags; Subroutine_Index : Positive; Entrypoint_Index : in out Natural)
      return Lower_Result is
   begin
      if Subroutines.Has_Entrypoint (The_Flags) then
         --  LIR Validate already rejected a second Entrypoint_Flag.
         Entrypoint_Index := Subroutine_Index;
      end if;

      return Success;
   end Record_Entrypoint;

   function Scratch_Type_Of (Operation : Opcodes.Opcode; Core_Type : out Model.Core_Value_Type) return Boolean is
   begin
      Core_Type := Model.I32;
      case Operation is
         when Opcodes.Mod_I32 | Opcodes.Spaceship_I32 =>
            Core_Type := Model.I32;

         when Opcodes.Mod_I64
            | Opcodes.Spaceship_I64
            | Opcodes.F32_Convert_I32_S
            | Opcodes.F32_Convert_I32_U
            | Opcodes.F32_Convert_I64_S
            | Opcodes.F32_Convert_I64_U
            | Opcodes.F64_Convert_I64_S
            | Opcodes.F64_Convert_I64_U               =>
            Core_Type := Model.I64;

         when Opcodes.Spaceship_F32                   =>
            Core_Type := Model.F32;

         when Opcodes.Spaceship_F64                   =>
            Core_Type := Model.F64;

         when others                                  =>
            return False;
      end case;
      return True;
   end Scratch_Type_Of;

   function Success return Lower_Result is
   begin
      return (Ok => True, The_Model => Model.Create (""));
   end Success;

   function Trim_Kebab_Dashes (Buffer : String; Last : Natural) return String is
      First : Natural := 1;
      Stop  : Natural := Last;
   begin
      while First <= Stop and then Buffer (First) = '-' loop
         First := First + 1;
      end loop;

      while Stop >= First and then Buffer (Stop) = '-' loop
         Stop := Stop - 1;
      end loop;

      if Stop < First then
         return "export";
      end if;

      return Buffer (First .. Stop);
   end Trim_Kebab_Dashes;

end Lovelace.Compiler.Backend.Lowering;
