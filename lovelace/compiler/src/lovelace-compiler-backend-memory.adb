with Ada.Strings.Unbounded;
with Interfaces;

with Lovelace.Lir.Instructions;
with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Subroutines;

package body Lovelace.Compiler.Backend.Memory is

   package Instructions renames Lovelace.Lir.Instructions;
   package Modules renames Lovelace.Lir.Modules;
   package Opcodes renames Lovelace.Lir.Opcodes;
   package Subroutines renames Lovelace.Lir.Subroutines;

   use type Interfaces.Integer_64;
   use type Opcodes.Opcode;

   --  Simple-name renames so gnatcov can instrument call coverage (no dotted callees).
   function Get_Subroutine (The_Module : Modules.Module; Index : Positive) return Subroutines.Subroutine
   renames Modules.Get_Subroutine;
   function Get_Instructions (The_Subroutine : Subroutines.Subroutine) return Instructions.Instruction_Sequence
   renames Subroutines.Get_Instructions;
   function Instruction_At
     (Sequence : Instructions.Instruction_Sequence; Index : Positive) return Instructions.Instruction
   renames Instructions.Element;
   function Instruction_Count (Sequence : Instructions.Instruction_Sequence) return Natural renames Instructions.Length;
   function Subroutine_Count (The_Module : Modules.Module) return Natural renames Modules.Subroutine_Count;
   procedure Append_Instruction (Sequence : in out Model.Instruction_Sequence; Item : Model.Core_Instruction)
   renames Model.Append;
   procedure Append_Local (Sequence : in out Model.Core_Local_Sequence; The_Type : Model.Core_Value_Type)
   renames Model.Append;
   procedure Append_Parameter (Sequence : in out Model.Core_Parameter_Sequence; The_Type : Model.Core_Value_Type)
   renames Model.Append;
   procedure Append_Function (The_Model : in out Model.Component_Model; The_Function : Model.Core_Function)
   renames Model.Append_Function;
   procedure Append_Global (The_Model : in out Model.Component_Model; The_Global : Model.Core_Global)
   renames Model.Append_Global;
   procedure Enable_Guest_Memory
     (The_Model     : in out Model.Component_Model;
      Minimum_Pages : Interfaces.Unsigned_64 := 1;
      Shared        : Boolean := False;
      Has_Maximum   : Boolean := False;
      Maximum_Pages : Interfaces.Unsigned_64 := 0)
   renames Model.Enable_Guest_Memory;

   Heap_Base_Address     : constant Interfaces.Integer_64 := 17408;
   Table_Base_Address    : constant Interfaces.Integer_64 := 1024;
   Record_Size           : constant Interfaces.Integer_64 := 64;
   Page_Size             : constant Interfaces.Integer_64 := 65536;
   Maximum_Thread_Count  : constant Interfaces.Integer_32 := 256;
   Grow_Lock_Address     : constant Interfaces.Integer_64 := 8;
   Heap_Offset_Field     : constant Interfaces.Integer_64 := 0;
   Large_Cursor_Field    : constant Interfaces.Integer_64 := 8;
   Large_Watermark_Field : constant Interfaces.Integer_64 := 16;
   Live_Bytes_Field      : constant Interfaces.Integer_64 := 24;
   Region_Base_Field     : constant Interfaces.Integer_64 := 32;
   Region_Limit_Field    : constant Interfaces.Integer_64 := 40;
   In_Use_Field          : constant Interfaces.Integer_64 := 48;
   Last_Alloc_Field      : constant Interfaces.Integer_64 := 56;

   Global_Heap_Base       : constant Natural := 0;
   Global_Thread_Id       : constant Natural := 1;
   Global_Heap_Offset     : constant Natural := 2;
   Global_End_Pages       : constant Natural := 3;
   Global_Live_Bytes      : constant Natural := 4;
   Global_Large_Cursor    : constant Natural := 5;
   Global_Large_Watermark : constant Natural := 6;
   Global_Large_High      : constant Natural := 7;

   Align_Up_Offset          : constant Natural := 0;
   End_Bytes_Offset         : constant Natural := 1;
   Pages_For_Deficit_Offset : constant Natural := 2;
   Arena_Record_Offset      : constant Natural := 3;
   Ensure_Arena_Offset      : constant Natural := 4;
   Acquire_Grow_Lock_Offset : constant Natural := 5;
   Release_Grow_Lock_Offset : constant Natural := 6;
   Claim_Pages_Offset       : constant Natural := 7;
   Align_Down_Offset        : constant Natural := 14;

   Active_Helper_Base : Positive := 1;
   Active_Strategy    : Memory_Strategy := Arena;

   procedure Append_Acquire_Grow_Lock (The_Model : in out Model.Component_Model);
   --  Spin on the i32 grow lock at address 8.

   procedure Append_Align_Down (The_Model : in out Model.Component_Model);
   --  i64 align_down.

   procedure Append_Align_Up (The_Model : in out Model.Component_Model);
   --  Overflow-safe i64 align_up.

   procedure Append_Allocate (The_Model : in out Model.Component_Model);
   --  Arena bump allocate with zero-fill.

   procedure Append_Allocate_Large (The_Model : in out Model.Component_Model);
   --  arena-large allocate: small bump or downward tail.

   procedure Append_Arena_Record (The_Model : in out Model.Component_Model);
   --  Address of arena[$tid].

   procedure Append_Cabi_Realloc (The_Model : in out Model.Component_Model);
   --  Canonical ABI realloc: allocate new_size, copy min bytes, return the heap pointer.

   procedure Append_Claim_Pages (The_Model : in out Model.Component_Model);
   --  Grow under the lock and raise arena[0].region_limit.

   procedure Append_Deallocate (The_Model : in out Model.Component_Model);
   --  LIFO rewind when ptr is the current top; always account live_bytes.

   procedure Append_Deallocate_Large (The_Model : in out Model.Component_Model);
   --  Large pointers skip LIFO rewind; still account live_bytes.

   procedure Append_End_Bytes (The_Model : in out Model.Component_Model);
   --  Refresh end_pages from memory.size and return committed bytes.

   procedure Append_Ensure_Arena (The_Model : in out Model.Component_Model);
   --  Initialize arena[$tid] on first use.

   procedure Append_Fill (The_Model : in out Model.Component_Model);
   --  memory.fill wrapper.

   procedure Append_Globals (The_Model : in out Model.Component_Model);
   --  heap_base, tid, heap_offset, end_pages, live_bytes, and arena-large cursors.

   procedure Append_Helper
     (The_Model       : in out Model.Component_Model;
      Name            : String;
      Parameter_Types : Model.Core_Parameter_Sequence;
      Local_Types     : Model.Core_Local_Sequence;
      Result_Types    : Model.Core_Parameter_Sequence;
      Instructions    : Model.Instruction_Sequence);
   --  Append one non-exported helper function.

   procedure Append_Pages_For_Deficit (The_Model : in out Model.Component_Model);
   --  Overflow-safe ceil(deficit / 65536).

   procedure Append_Release_Grow_Lock (The_Model : in out Model.Component_Model);
   --  Store 0 into the grow lock.

   procedure Append_Reset (The_Model : in out Model.Component_Model);
   --  Restore the current thread to region_base.

   procedure Append_Reset_Large (The_Model : in out Model.Component_Model);
   --  Reset small bump and restore large_cursor / watermark to region_limit.

   procedure Append_Restore (The_Model : in out Model.Component_Model);
   --  Rewind heap_offset to a mark inside the current region.

   procedure Append_Restore_Large (The_Model : in out Model.Component_Model);
   --  Load spilled large_cursor from the mark and rewind the small bump.

   procedure Append_Save (The_Model : in out Model.Component_Model);
   --  Return the current thread heap_offset.

   procedure Append_Save_Large (The_Model : in out Model.Component_Model);
   --  Spill large_cursor into the small arena and return that slot address.

   procedure Emit (Body_Out : in out Model.Instruction_Sequence; Item : Model.Core_Instruction);
   --  Append one core instruction.

   procedure Emit_Call (Body_Out : in out Model.Instruction_Sequence; Offset : Natural);
   --  Call the helper at Active_Helper_Base + Offset.

   procedure Emit_Control_Kind (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind);
   --  Append a structured-control no-operand instruction.

   procedure Emit_Field_Address
     (Body_Out : in out Model.Instruction_Sequence; Record_Local : Natural; Field : Interfaces.Integer_64);
   --  Push rec + Field.

   procedure Emit_Global_Get (Body_Out : in out Model.Instruction_Sequence; Index : Natural);
   --  global.get Index.

   procedure Emit_Global_Set (Body_Out : in out Model.Instruction_Sequence; Index : Natural);
   --  global.set Index.

   procedure Emit_I32 (Body_Out : in out Model.Instruction_Sequence; Value : Interfaces.Integer_32);
   --  i32.const Value.

   procedure Emit_I32_Kind (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind);
   --  Append an i32 no-operand instruction.

   procedure Emit_I64 (Body_Out : in out Model.Instruction_Sequence; Value : Interfaces.Integer_64);
   --  i64.const Value.

   procedure Emit_I64_Compare_Kind
     (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind);
   --  Append an i64 arithmetic / comparison no-operand instruction.

   procedure Emit_I64_Operation_Kind
     (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind);
   --  Append an i64 load / store / remaining numeric no-operand instruction.

   procedure Emit_Kind (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind);
   --  Append a no-operand instruction.

   procedure Emit_Load_I64_Field
     (Body_Out : in out Model.Instruction_Sequence; Record_Local : Natural; Field : Interfaces.Integer_64);
   --  Load i64 at rec + Field.

   procedure Emit_Local_Get (Body_Out : in out Model.Instruction_Sequence; Index : Natural);
   --  local.get Index.

   procedure Emit_Local_Set (Body_Out : in out Model.Instruction_Sequence; Index : Natural);
   --  local.set Index.

   procedure Emit_Memory_Kind (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind);
   --  Append a memory bulk / remaining i64 no-operand instruction.

   procedure Emit_Sync_Large_Globals (Body_Out : in out Model.Instruction_Sequence; Record_Local : Natural);
   --  Copy table large_cursor / watermark into the arena-large globals.

   procedure Emit_Trap (Body_Out : in out Model.Instruction_Sequence);
   --  unreachable inside an already-open if.

   procedure Emit_Trap_If (Body_Out : in out Model.Instruction_Sequence);
   --  if the i32 condition on the stack is true: unreachable.

   procedure Emit_Validate_Align (Body_Out : in out Model.Instruction_Sequence);
   --  Trap unless local 1 (align) is a power of two and >= 1.

   function Helper_Target (Offset : Natural) return Positive;
   --  1-based core index of helper Offset.

   function Is_Memory_Opcode (Operation : Opcodes.Opcode) return Boolean;
   --  True for LIR memory allocate / load / store opcodes.

   function Make_Empty_Results return Model.Core_Parameter_Sequence;
   --  Empty result type list.

   procedure Append_Acquire_Grow_Lock (The_Model : in out Model.Component_Model) is
      Body_Out : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Emit_Kind (Body_Out, Model.Loop_Empty);
      Emit_I64 (Body_Out, Grow_Lock_Address);
      Emit_I32 (Body_Out, 0);
      Emit_I32 (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I32_Atomic_Rmw_Cmpxchg);
      Emit (Body_Out, (Kind => Model.Br_If, Label_Depth => 0));
      Emit_Kind (Body_Out, Model.End_Op);
      Append_Helper
        (The_Model,
         "std.memory.native.$acquire_grow_lock",
         Model.Empty_Parameters,
         Model.Empty_Locals,
         Make_Empty_Results,
         Body_Out);
   end Append_Acquire_Grow_Lock;

   procedure Append_Align_Down (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Result_Types    : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Result_Types, Model.I64);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 1);
      Emit_I64 (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Sub);
      Emit_I64 (Body_Out, -1);
      Emit_Kind (Body_Out, Model.I64_Xor);
      Emit_Kind (Body_Out, Model.I64_And);
      Append_Helper
        (The_Model, "std.memory.native.$align_down", Parameter_Types, Model.Empty_Locals, Result_Types, Body_Out);
   end Append_Align_Down;

   procedure Append_Align_Up (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types     : Model.Core_Local_Sequence := Model.Empty_Locals;
      Result_Types    : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Result_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);

      --  tmp = val + align - 1; trap on wrap.
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Sub);
      Emit_Local_Set (Body_Out, 2);
      Emit_Local_Get (Body_Out, 2);
      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);

      --  result = tmp & ~(align - 1); trap if result < val.
      Emit_Local_Get (Body_Out, 2);
      Emit_Local_Get (Body_Out, 1);
      Emit_I64 (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Sub);
      Emit_I64 (Body_Out, -1);
      Emit_Kind (Body_Out, Model.I64_Xor);
      Emit_Kind (Body_Out, Model.I64_And);
      Emit_Local_Set (Body_Out, 2);
      Emit_Local_Get (Body_Out, 2);
      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 2);

      Append_Helper (The_Model, "std.memory.native.$align_up", Parameter_Types, Local_Types, Result_Types, Body_Out);
   end Append_Align_Up;

   procedure Append_Allocate (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types     : Model.Core_Local_Sequence := Model.Empty_Locals;
      Result_Types    : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Parameter_Types, Model.I32);
      Append_Parameter (Result_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);

      Emit_Call (Body_Out, Ensure_Arena_Offset);
      Emit_Validate_Align (Body_Out);

      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Extend_I32_U);
      Emit_Local_Set (Body_Out, 6);

      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Set (Body_Out, 2);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Eqz);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 6);
      Emit_Local_Set (Body_Out, 2);
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 5);
      Emit_Load_I64_Field (Body_Out, 5, Heap_Offset_Field);
      Emit_Local_Set (Body_Out, 8);

      Emit_Local_Get (Body_Out, 8);
      Emit_Local_Get (Body_Out, 6);
      Emit_Call (Body_Out, Align_Up_Offset);
      Emit_Local_Set (Body_Out, 3);
      Emit_Local_Get (Body_Out, 3);
      Emit_Local_Get (Body_Out, 8);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);

      Emit_Local_Get (Body_Out, 3);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Set (Body_Out, 4);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);

      Emit_Field_Address (Body_Out, 5, Region_Limit_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 7);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 7);
      Emit_Kind (Body_Out, Model.I64_Gt_U);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 4);
      Emit_Call (Body_Out, Claim_Pages_Offset);
      Emit_Field_Address (Body_Out, 5, Region_Limit_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 7);
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 7);
      Emit_Kind (Body_Out, Model.I64_Gt_U);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 4);
      Emit_Call (Body_Out, End_Bytes_Offset);
      Emit_Kind (Body_Out, Model.I64_Gt_U);
      Emit_Trap_If (Body_Out);

      Emit_Local_Get (Body_Out, 3);
      Emit_I32 (Body_Out, 0);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.Memory_Fill);

      Emit_Local_Get (Body_Out, 5);
      Emit_Local_Get (Body_Out, 4);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 4);
      Emit_Global_Set (Body_Out, Global_Heap_Offset);

      Emit_Load_I64_Field (Body_Out, 5, Live_Bytes_Field);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Set (Body_Out, 9);
      Emit_Local_Get (Body_Out, 5);
      Emit_I64 (Body_Out, Live_Bytes_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 9);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 9);
      Emit_Global_Set (Body_Out, Global_Live_Bytes);

      Emit_Local_Get (Body_Out, 5);
      Emit_I64 (Body_Out, Last_Alloc_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Store);

      Emit_Local_Get (Body_Out, 3);

      Append_Helper (The_Model, "std.memory.native.$allocate", Parameter_Types, Local_Types, Result_Types, Body_Out);
   end Append_Allocate;

   procedure Append_Allocate_Large (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types     : Model.Core_Local_Sequence := Model.Empty_Locals;
      Result_Types    : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Parameter_Types, Model.I32);
      Append_Parameter (Result_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);

      Emit_Call (Body_Out, Ensure_Arena_Offset);
      Emit_Validate_Align (Body_Out);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Extend_I32_U);
      Emit_Local_Set (Body_Out, 6);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Set (Body_Out, 2);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Eqz);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 6);
      Emit_Local_Set (Body_Out, 2);
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 5);
      Emit_Load_I64_Field (Body_Out, 5, Heap_Offset_Field);
      Emit_Local_Set (Body_Out, 8);
      Emit_Local_Get (Body_Out, 8);
      Emit_Local_Get (Body_Out, 6);
      Emit_Call (Body_Out, Align_Up_Offset);
      Emit_Local_Set (Body_Out, 3);
      Emit_Local_Get (Body_Out, 3);
      Emit_Local_Get (Body_Out, 8);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);

      Emit_Local_Get (Body_Out, 3);
      Emit_Local_Get (Body_Out, 8);
      Emit_Kind (Body_Out, Model.I64_Sub);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Set (Body_Out, 10);
      Emit_Local_Get (Body_Out, 10);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);

      Emit_Local_Get (Body_Out, 10);
      Emit_I64 (Body_Out, Page_Size);
      Emit_Kind (Body_Out, Model.I64_Le_U);
      Emit_Kind (Body_Out, Model.If_Empty);

      Emit_Local_Get (Body_Out, 3);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Set (Body_Out, 4);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);
      Emit_Load_I64_Field (Body_Out, 5, Large_Cursor_Field);
      Emit_Local_Set (Body_Out, 7);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 7);
      Emit_Kind (Body_Out, Model.I64_Gt_U);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 4);
      Emit_Call (Body_Out, Claim_Pages_Offset);
      Emit_Load_I64_Field (Body_Out, 5, Large_Cursor_Field);
      Emit_Local_Set (Body_Out, 7);
      Emit_Kind (Body_Out, Model.End_Op);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 7);
      Emit_Kind (Body_Out, Model.I64_Gt_U);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 4);
      Emit_Call (Body_Out, End_Bytes_Offset);
      Emit_Kind (Body_Out, Model.I64_Gt_U);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 3);
      Emit_I32 (Body_Out, 0);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.Memory_Fill);
      Emit_Local_Get (Body_Out, 5);
      Emit_Local_Get (Body_Out, 4);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 4);
      Emit_Global_Set (Body_Out, Global_Heap_Offset);
      Emit_Load_I64_Field (Body_Out, 5, Live_Bytes_Field);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Set (Body_Out, 9);
      Emit_Local_Get (Body_Out, 5);
      Emit_I64 (Body_Out, Live_Bytes_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 9);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 9);
      Emit_Global_Set (Body_Out, Global_Live_Bytes);
      Emit_Local_Get (Body_Out, 5);
      Emit_I64 (Body_Out, Last_Alloc_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Store);

      Emit_Kind (Body_Out, Model.Else_Op);

      Emit_Kind (Body_Out, Model.Block_Empty);
      Emit_Kind (Body_Out, Model.Loop_Empty);
      Emit_Load_I64_Field (Body_Out, 5, Large_Cursor_Field);
      Emit_Local_Set (Body_Out, 7);
      Emit_Load_I64_Field (Body_Out, 5, Heap_Offset_Field);
      Emit_Local_Set (Body_Out, 8);
      Emit_Field_Address (Body_Out, 5, Region_Limit_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 12);

      Emit_Local_Get (Body_Out, 2);
      Emit_Local_Get (Body_Out, 7);
      Emit_Kind (Body_Out, Model.I64_Le_U);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 7);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Sub);
      Emit_Local_Get (Body_Out, 6);
      Emit_Call (Body_Out, Align_Down_Offset);
      Emit_Local_Set (Body_Out, 3);
      Emit_Local_Get (Body_Out, 3);
      Emit_Local_Get (Body_Out, 8);
      Emit_Kind (Body_Out, Model.I64_Ge_U);
      Emit (Body_Out, (Kind => Model.Br_If, Label_Depth => 2));
      Emit_Kind (Body_Out, Model.End_Op);

      --  A live large tail cannot use pages grown above region_limit's old top.
      Emit_Global_Get (Body_Out, Global_Large_High);
      Emit_Local_Get (Body_Out, 12);
      Emit_Kind (Body_Out, Model.I64_Ne);
      Emit_Trap_If (Body_Out);

      Emit_Local_Get (Body_Out, 7);
      Emit_Local_Get (Body_Out, 12);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 5);
      Emit_I64 (Body_Out, Large_Cursor_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 12);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 5);
      Emit_I64 (Body_Out, Large_Watermark_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 12);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 12);
      Emit_Global_Set (Body_Out, Global_Large_High);
      Emit_Sync_Large_Globals (Body_Out, 5);
      Emit (Body_Out, (Kind => Model.Br, Label_Depth => 1));
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Local_Get (Body_Out, 8);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Set (Body_Out, 4);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 8);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 4);
      Emit_Call (Body_Out, Claim_Pages_Offset);
      Emit (Body_Out, (Kind => Model.Br, Label_Depth => 0));
      Emit_Kind (Body_Out, Model.End_Op);
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Local_Get (Body_Out, 3);
      Emit_I32 (Body_Out, 0);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.Memory_Fill);
      Emit_Local_Get (Body_Out, 5);
      Emit_I64 (Body_Out, Large_Cursor_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Load_I64_Field (Body_Out, 5, Large_Watermark_Field);
      Emit_Local_Set (Body_Out, 11);
      Emit_Local_Get (Body_Out, 3);
      Emit_Local_Get (Body_Out, 11);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 5);
      Emit_I64 (Body_Out, Large_Watermark_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Kind (Body_Out, Model.End_Op);
      Emit_Global_Get (Body_Out, Global_Large_High);
      Emit_Local_Set (Body_Out, 12);
      Emit_Field_Address (Body_Out, 5, Region_Limit_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Get (Body_Out, 12);
      Emit_Kind (Body_Out, Model.I64_Eq);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 3);
      Emit_Global_Set (Body_Out, Global_Large_High);
      Emit_Kind (Body_Out, Model.End_Op);
      Emit_Sync_Large_Globals (Body_Out, 5);
      Emit_Load_I64_Field (Body_Out, 5, Live_Bytes_Field);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Set (Body_Out, 9);
      Emit_Local_Get (Body_Out, 5);
      Emit_I64 (Body_Out, Live_Bytes_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 9);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 9);
      Emit_Global_Set (Body_Out, Global_Live_Bytes);
      Emit_Kind (Body_Out, Model.End_Op);
      Emit_Local_Get (Body_Out, 3);

      Append_Helper (The_Model, "std.memory.native.$allocate", Parameter_Types, Local_Types, Result_Types, Body_Out);
   end Append_Allocate_Large;

   procedure Append_Arena_Record (The_Model : in out Model.Component_Model) is
      Result_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Body_Out     : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Result_Types, Model.I64);
      Emit_Global_Get (Body_Out, Global_Thread_Id);
      Emit_I32 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I32_Lt_S);
      Emit_Trap_If (Body_Out);
      Emit_Global_Get (Body_Out, Global_Thread_Id);
      Emit_I32 (Body_Out, Maximum_Thread_Count);
      Emit_Kind (Body_Out, Model.I32_Ge_S);
      Emit_Trap_If (Body_Out);
      Emit_I64 (Body_Out, Table_Base_Address);
      Emit_Global_Get (Body_Out, Global_Thread_Id);
      Emit_Kind (Body_Out, Model.I64_Extend_I32_U);
      Emit_I64 (Body_Out, Record_Size);
      Emit_Kind (Body_Out, Model.I64_Mul);
      Emit_Kind (Body_Out, Model.I64_Add);
      Append_Helper
        (The_Model,
         "std.memory.native.$arena_record",
         Model.Empty_Parameters,
         Model.Empty_Locals,
         Result_Types,
         Body_Out);
   end Append_Arena_Record;

   procedure Append_Cabi_Realloc (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Result_Types    : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types     : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Result_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);

      Emit_Local_Get (Body_Out, 3);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I32_Wrap_I64);
      Emit_Call (Body_Out, Allocate_Helper_Offset);
      Emit_Local_Set (Body_Out, 4);

      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Eqz);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Kind (Body_Out, Model.Else_Op);
      Emit_Local_Get (Body_Out, 1);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit (Body_Out, (Kind => Model.If_I64));
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.Else_Op);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.End_Op);
      Emit_Local_Set (Body_Out, 5);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 5);
      Emit_Kind (Body_Out, Model.Memory_Copy);
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Local_Get (Body_Out, 4);
      Append_Function
        (The_Model,
         (Name            => Ada.Strings.Unbounded.To_Unbounded_String ("cabi_realloc"),
          Parameter_Types => Parameter_Types,
          Local_Types     => Local_Types,
          Result_Types    => Result_Types,
          Instructions    => Body_Out,
          Core_Exported   => True));
   end Append_Cabi_Realloc;

   procedure Append_Claim_Pages (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types     : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);

      Emit_Call (Body_Out, Acquire_Grow_Lock_Offset);
      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 6);
      Emit_Field_Address (Body_Out, 6, Region_Limit_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 7);
      Emit_Load_I64_Field (Body_Out, 6, Large_Cursor_Field);
      Emit_Local_Set (Body_Out, 8);
      Emit_Call (Body_Out, End_Bytes_Offset);
      Emit_Local_Set (Body_Out, 1);

      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Gt_U);
      Emit_Kind (Body_Out, Model.If_Empty);

      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Sub);
      Emit_Local_Set (Body_Out, 2);
      Emit_Local_Get (Body_Out, 2);
      Emit_Call (Body_Out, Pages_For_Deficit_Offset);
      Emit_Local_Set (Body_Out, 3);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.Memory_Grow);
      Emit_Local_Set (Body_Out, 4);
      Emit_Local_Get (Body_Out, 4);
      Emit_I64 (Body_Out, -1);
      Emit_Kind (Body_Out, Model.I64_Eq);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Set (Body_Out, 5);
      Emit_Local_Get (Body_Out, 5);
      Emit_Local_Get (Body_Out, 4);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);
      Emit_Call (Body_Out, End_Bytes_Offset);
      Emit_Local_Set (Body_Out, 1);
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Field_Address (Body_Out, 6, Region_Limit_Field);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Atomic_Store);

      if Active_Strategy = Arena_Large then
         Emit_Local_Get (Body_Out, 8);
         Emit_Local_Get (Body_Out, 7);
         Emit_Kind (Body_Out, Model.I64_Eq);
         Emit_Kind (Body_Out, Model.If_Empty);
         Emit_Local_Get (Body_Out, 6);
         Emit_I64 (Body_Out, Large_Cursor_Field);
         Emit_Kind (Body_Out, Model.I64_Add);
         Emit_Local_Get (Body_Out, 1);
         Emit_Kind (Body_Out, Model.I64_Store);
         Emit_Load_I64_Field (Body_Out, 6, Large_Watermark_Field);
         Emit_Local_Get (Body_Out, 7);
         Emit_Kind (Body_Out, Model.I64_Eq);
         Emit_Kind (Body_Out, Model.If_Empty);
         Emit_Local_Get (Body_Out, 6);
         Emit_I64 (Body_Out, Large_Watermark_Field);
         Emit_Kind (Body_Out, Model.I64_Add);
         Emit_Local_Get (Body_Out, 1);
         Emit_Kind (Body_Out, Model.I64_Store);
         Emit_Kind (Body_Out, Model.End_Op);
         Emit_Global_Get (Body_Out, Global_Large_High);
         Emit_Local_Set (Body_Out, 9);
         Emit_Local_Get (Body_Out, 9);
         Emit_Local_Get (Body_Out, 7);
         Emit_Kind (Body_Out, Model.I64_Eq);
         Emit_Kind (Body_Out, Model.If_Empty);
         Emit_Local_Get (Body_Out, 1);
         Emit_Global_Set (Body_Out, Global_Large_High);
         Emit_Kind (Body_Out, Model.End_Op);
         Emit_Sync_Large_Globals (Body_Out, 6);
         Emit_Kind (Body_Out, Model.End_Op);
      end if;

      Emit_Call (Body_Out, Release_Grow_Lock_Offset);
      Append_Helper
        (The_Model, "std.memory.native.$claim_pages", Parameter_Types, Local_Types, Make_Empty_Results, Body_Out);
   end Append_Claim_Pages;

   procedure Append_Deallocate (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types     : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);

      Emit_Call (Body_Out, Ensure_Arena_Offset);
      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Eqz);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 0);
      Emit_Global_Get (Body_Out, Global_Heap_Base);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);

      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 2);
      Emit_Field_Address (Body_Out, 2, Region_Base_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 5);
      Emit_Field_Address (Body_Out, 2, Region_Limit_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 7);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 5);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 7);
      Emit_Kind (Body_Out, Model.I64_Ge_U);
      Emit_Trap_If (Body_Out);

      Emit_Load_I64_Field (Body_Out, 2, Last_Alloc_Field);
      Emit_Local_Set (Body_Out, 3);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Eq);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 2);
      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 0);
      Emit_Global_Set (Body_Out, Global_Heap_Offset);
      Emit_Local_Get (Body_Out, 2);
      Emit_I64 (Body_Out, Last_Alloc_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Load_I64_Field (Body_Out, 2, Live_Bytes_Field);
      Emit_Local_Set (Body_Out, 4);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_I64 (Body_Out, 0);
      Emit_Local_Set (Body_Out, 4);
      Emit_Kind (Body_Out, Model.Else_Op);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Sub);
      Emit_Local_Set (Body_Out, 4);
      Emit_Kind (Body_Out, Model.End_Op);
      Emit_Local_Get (Body_Out, 2);
      Emit_I64 (Body_Out, Live_Bytes_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 4);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 4);
      Emit_Global_Set (Body_Out, Global_Live_Bytes);

      Append_Helper
        (The_Model, "std.memory.native.$deallocate", Parameter_Types, Local_Types, Make_Empty_Results, Body_Out);
   end Append_Deallocate;

   procedure Append_Deallocate_Large (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types     : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);

      Emit_Call (Body_Out, Ensure_Arena_Offset);
      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Eqz);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 0);
      Emit_Global_Get (Body_Out, Global_Heap_Base);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);

      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 2);
      Emit_Field_Address (Body_Out, 2, Region_Base_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 5);
      Emit_Field_Address (Body_Out, 2, Region_Limit_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 7);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 5);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 7);
      Emit_Kind (Body_Out, Model.I64_Ge_U);
      Emit_Trap_If (Body_Out);

      Emit_Load_I64_Field (Body_Out, 2, Large_Watermark_Field);
      Emit_Local_Set (Body_Out, 8);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 8);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Load_I64_Field (Body_Out, 2, Last_Alloc_Field);
      Emit_Local_Set (Body_Out, 3);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Eq);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 2);
      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 0);
      Emit_Global_Set (Body_Out, Global_Heap_Offset);
      Emit_Local_Get (Body_Out, 2);
      Emit_I64 (Body_Out, Last_Alloc_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Kind (Body_Out, Model.End_Op);
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Load_I64_Field (Body_Out, 2, Live_Bytes_Field);
      Emit_Local_Set (Body_Out, 4);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_I64 (Body_Out, 0);
      Emit_Local_Set (Body_Out, 4);
      Emit_Kind (Body_Out, Model.Else_Op);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Sub);
      Emit_Local_Set (Body_Out, 4);
      Emit_Kind (Body_Out, Model.End_Op);
      Emit_Local_Get (Body_Out, 2);
      Emit_I64 (Body_Out, Live_Bytes_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 4);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 4);
      Emit_Global_Set (Body_Out, Global_Live_Bytes);

      Append_Helper
        (The_Model, "std.memory.native.$deallocate", Parameter_Types, Local_Types, Make_Empty_Results, Body_Out);
   end Append_Deallocate_Large;

   procedure Append_End_Bytes (The_Model : in out Model.Component_Model) is
      Result_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Body_Out     : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Result_Types, Model.I64);
      Emit_Kind (Body_Out, Model.Memory_Size);
      Emit_Global_Set (Body_Out, Global_End_Pages);
      Emit_Global_Get (Body_Out, Global_End_Pages);
      Emit_I64 (Body_Out, Page_Size);
      Emit_Kind (Body_Out, Model.I64_Mul);
      Append_Helper
        (The_Model, "std.memory.native.$end_bytes", Model.Empty_Parameters, Model.Empty_Locals, Result_Types, Body_Out);
   end Append_End_Bytes;

   procedure Append_Ensure_Arena (The_Model : in out Model.Component_Model) is
      Local_Types : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out    : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 0);
      Emit_Field_Address (Body_Out, 0, In_Use_Field);
      Emit_Kind (Body_Out, Model.I32_Atomic_Load);
      Emit_Kind (Body_Out, Model.I32_Eqz);
      Emit_Kind (Body_Out, Model.If_Empty);

      Emit_Local_Get (Body_Out, 0);
      Emit_Global_Get (Body_Out, Global_Heap_Base);
      Emit_Kind (Body_Out, Model.I64_Store);

      Emit_Field_Address (Body_Out, 0, Region_Base_Field);
      Emit_Global_Get (Body_Out, Global_Heap_Base);
      Emit_Kind (Body_Out, Model.I64_Atomic_Store);

      Emit_Call (Body_Out, End_Bytes_Offset);
      Emit_Local_Set (Body_Out, 1);

      Emit_Field_Address (Body_Out, 0, Region_Limit_Field);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Atomic_Store);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Live_Bytes_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Large_Cursor_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Store);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Large_Watermark_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Store);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Last_Alloc_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);

      Emit_Field_Address (Body_Out, 0, In_Use_Field);
      Emit_I32 (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I32_Atomic_Store);

      Emit_Global_Get (Body_Out, Global_Heap_Base);
      Emit_Global_Set (Body_Out, Global_Heap_Offset);
      Emit_I64 (Body_Out, 0);
      Emit_Global_Set (Body_Out, Global_Live_Bytes);
      if Active_Strategy = Arena_Large then
         Emit_Local_Get (Body_Out, 1);
         Emit_Global_Set (Body_Out, Global_Large_High);
         Emit_Sync_Large_Globals (Body_Out, 0);
      end if;
      Emit_Kind (Body_Out, Model.End_Op);

      Append_Helper
        (The_Model,
         "std.memory.native.$ensure_arena",
         Model.Empty_Parameters,
         Local_Types,
         Make_Empty_Results,
         Body_Out);
   end Append_Ensure_Arena;

   procedure Append_Fill (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Parameter_Types, Model.I32);
      Append_Parameter (Parameter_Types, Model.I64);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 1);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.Memory_Fill);
      Append_Helper
        (The_Model, "std.memory.native.$fill", Parameter_Types, Model.Empty_Locals, Make_Empty_Results, Body_Out);
   end Append_Fill;

   procedure Append_Globals (The_Model : in out Model.Component_Model) is
   begin
      Append_Global
        (The_Model,
         (Name        => Ada.Strings.Unbounded.To_Unbounded_String ("heap_base"),
          Value_Type  => Model.I64,
          Mutable     => False,
          Initial_I32 => 0,
          Initial_I64 => Heap_Base_Address));
      Append_Global
        (The_Model,
         (Name        => Ada.Strings.Unbounded.To_Unbounded_String ("tid"),
          Value_Type  => Model.I32,
          Mutable     => True,
          Initial_I32 => 0,
          Initial_I64 => 0));
      Append_Global
        (The_Model,
         (Name        => Ada.Strings.Unbounded.To_Unbounded_String ("heap_offset"),
          Value_Type  => Model.I64,
          Mutable     => True,
          Initial_I32 => 0,
          Initial_I64 => Heap_Base_Address));
      Append_Global
        (The_Model,
         (Name        => Ada.Strings.Unbounded.To_Unbounded_String ("end_pages"),
          Value_Type  => Model.I64,
          Mutable     => True,
          Initial_I32 => 0,
          Initial_I64 => 1));
      Append_Global
        (The_Model,
         (Name        => Ada.Strings.Unbounded.To_Unbounded_String ("live_bytes"),
          Value_Type  => Model.I64,
          Mutable     => True,
          Initial_I32 => 0,
          Initial_I64 => 0));
      if Active_Strategy = Arena_Large then
         Append_Global
           (The_Model,
            (Name        => Ada.Strings.Unbounded.To_Unbounded_String ("large_cursor"),
             Value_Type  => Model.I64,
             Mutable     => True,
             Initial_I32 => 0,
             Initial_I64 => 65536));
         Append_Global
           (The_Model,
            (Name        => Ada.Strings.Unbounded.To_Unbounded_String ("large_watermark"),
             Value_Type  => Model.I64,
             Mutable     => True,
             Initial_I32 => 0,
             Initial_I64 => 65536));
         Append_Global
           (The_Model,
            (Name        => Ada.Strings.Unbounded.To_Unbounded_String ("large_high"),
             Value_Type  => Model.I64,
             Mutable     => True,
             Initial_I32 => 0,
             Initial_I64 => 65536));
      end if;
   end Append_Globals;

   procedure Append_Helper
     (The_Model       : in out Model.Component_Model;
      Name            : String;
      Parameter_Types : Model.Core_Parameter_Sequence;
      Local_Types     : Model.Core_Local_Sequence;
      Result_Types    : Model.Core_Parameter_Sequence;
      Instructions    : Model.Instruction_Sequence) is
   begin
      Append_Function
        (The_Model,
         (Name            => Ada.Strings.Unbounded.To_Unbounded_String (Name),
          Parameter_Types => Parameter_Types,
          Local_Types     => Local_Types,
          Result_Types    => Result_Types,
          Instructions    => Instructions,
          Core_Exported   => False));
   end Append_Helper;

   procedure Append_Pages_For_Deficit (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types     : Model.Core_Local_Sequence := Model.Empty_Locals;
      Result_Types    : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Parameter (Result_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);

      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Eqz);
      Emit_Trap_If (Body_Out);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Page_Size);
      Emit_Kind (Body_Out, Model.I64_Div_U);
      Emit_Local_Set (Body_Out, 1);
      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Page_Size);
      Emit_Kind (Body_Out, Model.I64_Rem_U);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Ne);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Local_Get (Body_Out, 1);
      Emit_I64 (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Set (Body_Out, 1);
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Eqz);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 1);

      Append_Helper
        (The_Model, "std.memory.native.$pages_for_deficit", Parameter_Types, Local_Types, Result_Types, Body_Out);
   end Append_Pages_For_Deficit;

   procedure Append_Release_Grow_Lock (The_Model : in out Model.Component_Model) is
      Body_Out : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Emit_I64 (Body_Out, Grow_Lock_Address);
      Emit_I32 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I32_Atomic_Store);
      Append_Helper
        (The_Model,
         "std.memory.native.$release_grow_lock",
         Model.Empty_Parameters,
         Model.Empty_Locals,
         Make_Empty_Results,
         Body_Out);
   end Append_Release_Grow_Lock;

   procedure Append_Reset (The_Model : in out Model.Component_Model) is
      Local_Types : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out    : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Emit_Call (Body_Out, Ensure_Arena_Offset);
      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 0);
      Emit_Field_Address (Body_Out, 0, Region_Base_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 1);
      Emit_Field_Address (Body_Out, 0, Region_Limit_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 2);

      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 1);
      Emit_Global_Set (Body_Out, Global_Heap_Offset);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Live_Bytes_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_I64 (Body_Out, 0);
      Emit_Global_Set (Body_Out, Global_Live_Bytes);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Large_Cursor_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Store);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Last_Alloc_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);

      Append_Helper
        (The_Model, "std.memory.native.$reset", Model.Empty_Parameters, Local_Types, Make_Empty_Results, Body_Out);
   end Append_Reset;

   procedure Append_Reset_Large (The_Model : in out Model.Component_Model) is
      Local_Types : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out    : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Emit_Call (Body_Out, Ensure_Arena_Offset);
      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 0);
      Emit_Field_Address (Body_Out, 0, Region_Base_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 1);
      Emit_Field_Address (Body_Out, 0, Region_Limit_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 2);

      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 1);
      Emit_Global_Set (Body_Out, Global_Heap_Offset);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Live_Bytes_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_I64 (Body_Out, 0);
      Emit_Global_Set (Body_Out, Global_Live_Bytes);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Large_Cursor_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Store);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Large_Watermark_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Store);

      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, Last_Alloc_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 2);
      Emit_Global_Set (Body_Out, Global_Large_High);
      Emit_Sync_Large_Globals (Body_Out, 0);

      Append_Helper
        (The_Model, "std.memory.native.$reset", Model.Empty_Parameters, Local_Types, Make_Empty_Results, Body_Out);
   end Append_Reset_Large;

   procedure Append_Restore (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types     : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Emit_Call (Body_Out, Ensure_Arena_Offset);
      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 1);
      Emit_Field_Address (Body_Out, 1, Region_Base_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 2);
      Emit_Load_I64_Field (Body_Out, 1, Heap_Offset_Field);
      Emit_Local_Set (Body_Out, 3);

      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Gt_U);
      Emit_Trap_If (Body_Out);

      Emit_Local_Get (Body_Out, 1);
      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 0);
      Emit_Global_Set (Body_Out, Global_Heap_Offset);

      Emit_Local_Get (Body_Out, 1);
      Emit_I64 (Body_Out, Last_Alloc_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);

      Append_Helper
        (The_Model, "std.memory.native.$restore", Parameter_Types, Local_Types, Make_Empty_Results, Body_Out);
   end Append_Restore;

   procedure Append_Restore_Large (The_Model : in out Model.Component_Model) is
      Parameter_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types     : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out        : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Parameter_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Emit_Call (Body_Out, Ensure_Arena_Offset);
      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 1);
      Emit_Field_Address (Body_Out, 1, Region_Base_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 2);
      Emit_Load_I64_Field (Body_Out, 1, Heap_Offset_Field);
      Emit_Local_Set (Body_Out, 3);
      Emit_Field_Address (Body_Out, 1, Region_Limit_Field);
      Emit_Kind (Body_Out, Model.I64_Atomic_Load);
      Emit_Local_Set (Body_Out, 5);

      Emit_Local_Get (Body_Out, 0);
      Emit_Local_Get (Body_Out, 2);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 0);
      Emit_I64 (Body_Out, 8);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Set (Body_Out, 4);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Lt_U);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 3);
      Emit_Kind (Body_Out, Model.I64_Gt_U);
      Emit_Trap_If (Body_Out);

      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Load);
      Emit_Local_Set (Body_Out, 4);
      Emit_Local_Get (Body_Out, 4);
      Emit_Local_Get (Body_Out, 5);
      Emit_Kind (Body_Out, Model.I64_Gt_U);
      Emit_Trap_If (Body_Out);

      --  A live large start at or above the spilled cursor keeps that cursor.
      --  Otherwise the saved tail was empty, so reclaim the committed top.
      Emit_Global_Get (Body_Out, Global_Large_High);
      Emit_Local_Set (Body_Out, 6);
      Emit_Local_Get (Body_Out, 6);
      Emit_Local_Get (Body_Out, 4);
      Emit_Kind (Body_Out, Model.I64_Ge_U);
      Emit_Local_Get (Body_Out, 6);
      Emit_Local_Get (Body_Out, 5);
      Emit_Kind (Body_Out, Model.I64_Ne);
      Emit_Kind (Body_Out, Model.I32_And);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Kind (Body_Out, Model.Else_Op);
      Emit_Local_Get (Body_Out, 5);
      Emit_Local_Set (Body_Out, 4);
      Emit_Local_Get (Body_Out, 5);
      Emit_Global_Set (Body_Out, Global_Large_High);
      Emit_Kind (Body_Out, Model.End_Op);

      Emit_Local_Get (Body_Out, 1);
      Emit_I64 (Body_Out, Large_Cursor_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 4);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 1);
      Emit_I64 (Body_Out, Large_Watermark_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_Local_Get (Body_Out, 4);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 1);
      Emit_Local_Get (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 0);
      Emit_Global_Set (Body_Out, Global_Heap_Offset);
      Emit_Local_Get (Body_Out, 1);
      Emit_I64 (Body_Out, Last_Alloc_Field);
      Emit_Kind (Body_Out, Model.I64_Add);
      Emit_I64 (Body_Out, 0);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Sync_Large_Globals (Body_Out, 1);

      Append_Helper
        (The_Model, "std.memory.native.$restore", Parameter_Types, Local_Types, Make_Empty_Results, Body_Out);
   end Append_Restore_Large;

   procedure Append_Runtime
     (The_Model : in out Model.Component_Model; Helper_Base : Positive; Strategy : Memory_Strategy := Arena) is
   begin
      Active_Helper_Base := Helper_Base;
      Active_Strategy := Strategy;
      Enable_Guest_Memory (The_Model, Minimum_Pages => 1);
      Append_Globals (The_Model);
      Append_Align_Up (The_Model);
      Append_End_Bytes (The_Model);
      Append_Pages_For_Deficit (The_Model);
      Append_Arena_Record (The_Model);
      Append_Ensure_Arena (The_Model);
      Append_Acquire_Grow_Lock (The_Model);
      Append_Release_Grow_Lock (The_Model);
      Append_Claim_Pages (The_Model);
      if Strategy = Arena_Large then
         Append_Allocate_Large (The_Model);
         Append_Deallocate_Large (The_Model);
         Append_Save_Large (The_Model);
         Append_Restore_Large (The_Model);
         Append_Reset_Large (The_Model);
      else
         Append_Allocate (The_Model);
         Append_Deallocate (The_Model);
         Append_Save (The_Model);
         Append_Restore (The_Model);
         Append_Reset (The_Model);
      end if;
      Append_Fill (The_Model);
      Append_Align_Down (The_Model);
      Append_Cabi_Realloc (The_Model);
   end Append_Runtime;

   procedure Append_Save (The_Model : in out Model.Component_Model) is
      Result_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types  : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out     : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Result_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Emit_Call (Body_Out, Ensure_Arena_Offset);
      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 0);
      Emit_Load_I64_Field (Body_Out, 0, Heap_Offset_Field);
      Append_Helper (The_Model, "std.memory.native.$save", Model.Empty_Parameters, Local_Types, Result_Types, Body_Out);
   end Append_Save;

   procedure Append_Save_Large (The_Model : in out Model.Component_Model) is
      Result_Types : Model.Core_Parameter_Sequence := Model.Empty_Parameters;
      Local_Types  : Model.Core_Local_Sequence := Model.Empty_Locals;
      Body_Out     : Model.Instruction_Sequence := Model.Empty_Instructions;
   begin
      Append_Parameter (Result_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Append_Local (Local_Types, Model.I64);
      Emit_Call (Body_Out, Ensure_Arena_Offset);
      Emit_Call (Body_Out, Arena_Record_Offset);
      Emit_Local_Set (Body_Out, 0);
      Emit_Load_I64_Field (Body_Out, 0, Large_Cursor_Field);
      Emit_Local_Set (Body_Out, 1);
      Emit_I64 (Body_Out, 8);
      Emit_I32 (Body_Out, 8);
      Emit_Call (Body_Out, Allocate_Helper_Offset);
      Emit_Local_Set (Body_Out, 2);
      Emit_Local_Get (Body_Out, 2);
      Emit_Local_Get (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I64_Store);
      Emit_Local_Get (Body_Out, 2);
      Append_Helper (The_Model, "std.memory.native.$save", Model.Empty_Parameters, Local_Types, Result_Types, Body_Out);
   end Append_Save_Large;

   function Default return Memory_Strategy is
   begin
      return Arena;
   end Default;

   procedure Emit (Body_Out : in out Model.Instruction_Sequence; Item : Model.Core_Instruction) is
   begin
      Append_Instruction (Body_Out, Item);
   end Emit;

   procedure Emit_Call (Body_Out : in out Model.Instruction_Sequence; Offset : Natural) is
   begin
      Emit (Body_Out, (Kind => Model.Call_Function, Target_Index => Helper_Target (Offset)));
   end Emit_Call;

   procedure Emit_Control_Kind (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind)
   is
   begin
      case Operation is
         when Model.Block_Empty =>
            Emit (Body_Out, (Kind => Model.Block_Empty));

         when Model.Else_Op     =>
            Emit (Body_Out, (Kind => Model.Else_Op));

         when Model.End_Op      =>
            Emit (Body_Out, (Kind => Model.End_Op));

         when Model.If_Empty    =>
            Emit (Body_Out, (Kind => Model.If_Empty));

         when Model.Loop_Empty  =>
            Emit (Body_Out, (Kind => Model.Loop_Empty));

         when Model.Unreachable =>
            Emit (Body_Out, (Kind => Model.Unreachable));

         when others            =>
            Emit (Body_Out, (Kind => Model.Unreachable));
      end case;
   end Emit_Control_Kind;

   procedure Emit_Field_Address
     (Body_Out : in out Model.Instruction_Sequence; Record_Local : Natural; Field : Interfaces.Integer_64) is
   begin
      Emit_Local_Get (Body_Out, Record_Local);
      if Field /= 0 then
         Emit_I64 (Body_Out, Field);
         Emit_Kind (Body_Out, Model.I64_Add);
      end if;
   end Emit_Field_Address;

   procedure Emit_Global_Get (Body_Out : in out Model.Instruction_Sequence; Index : Natural) is
   begin
      Emit (Body_Out, (Kind => Model.Global_Get, Global_Index => Index));
   end Emit_Global_Get;

   procedure Emit_Global_Set (Body_Out : in out Model.Instruction_Sequence; Index : Natural) is
   begin
      Emit (Body_Out, (Kind => Model.Global_Set, Global_Index => Index));
   end Emit_Global_Set;

   procedure Emit_I32 (Body_Out : in out Model.Instruction_Sequence; Value : Interfaces.Integer_32) is
   begin
      Emit (Body_Out, (Kind => Model.I32_Constant, Value => Value));
   end Emit_I32;

   procedure Emit_I32_Kind (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind) is
   begin
      case Operation is
         when Model.I32_And                =>
            Emit (Body_Out, (Kind => Model.I32_And));

         when Model.I32_Atomic_Load        =>
            Emit (Body_Out, (Kind => Model.I32_Atomic_Load));

         when Model.I32_Atomic_Rmw_Cmpxchg =>
            Emit (Body_Out, (Kind => Model.I32_Atomic_Rmw_Cmpxchg));

         when Model.I32_Atomic_Store       =>
            Emit (Body_Out, (Kind => Model.I32_Atomic_Store));

         when Model.I32_Eqz                =>
            Emit (Body_Out, (Kind => Model.I32_Eqz));

         when Model.I32_Ge_S               =>
            Emit (Body_Out, (Kind => Model.I32_Ge_S));

         when Model.I32_Lt_S               =>
            Emit (Body_Out, (Kind => Model.I32_Lt_S));

         when Model.I32_Sub                =>
            Emit (Body_Out, (Kind => Model.I32_Sub));

         when Model.I32_Wrap_I64           =>
            Emit (Body_Out, (Kind => Model.I32_Wrap_I64));

         when others                       =>
            Emit (Body_Out, (Kind => Model.Unreachable));
      end case;
   end Emit_I32_Kind;

   procedure Emit_I64 (Body_Out : in out Model.Instruction_Sequence; Value : Interfaces.Integer_64) is
   begin
      Emit (Body_Out, (Kind => Model.I64_Constant, Value_I64 => Value));
   end Emit_I64;

   procedure Emit_I64_Compare_Kind
     (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind) is
   begin
      case Operation is
         when Model.I64_Add   =>
            Emit (Body_Out, (Kind => Model.I64_Add));

         when Model.I64_And   =>
            Emit (Body_Out, (Kind => Model.I64_And));

         when Model.I64_Div_U =>
            Emit (Body_Out, (Kind => Model.I64_Div_U));

         when Model.I64_Eq    =>
            Emit (Body_Out, (Kind => Model.I64_Eq));

         when Model.I64_Eqz   =>
            Emit (Body_Out, (Kind => Model.I64_Eqz));

         when Model.I64_Ge_U  =>
            Emit (Body_Out, (Kind => Model.I64_Ge_U));

         when Model.I64_Gt_U  =>
            Emit (Body_Out, (Kind => Model.I64_Gt_U));

         when Model.I64_Le_U  =>
            Emit (Body_Out, (Kind => Model.I64_Le_U));

         when Model.I64_Lt_U  =>
            Emit (Body_Out, (Kind => Model.I64_Lt_U));

         when others          =>
            Emit (Body_Out, (Kind => Model.Unreachable));
      end case;
   end Emit_I64_Compare_Kind;

   procedure Emit_I64_Operation_Kind
     (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind) is
   begin
      case Operation is
         when Model.I64_Atomic_Load  =>
            Emit (Body_Out, (Kind => Model.I64_Atomic_Load));

         when Model.I64_Atomic_Store =>
            Emit (Body_Out, (Kind => Model.I64_Atomic_Store));

         when Model.I64_Extend_I32_U =>
            Emit (Body_Out, (Kind => Model.I64_Extend_I32_U));

         when Model.I64_Load         =>
            Emit (Body_Out, (Kind => Model.I64_Load));

         when Model.I64_Mul          =>
            Emit (Body_Out, (Kind => Model.I64_Mul));

         when Model.I64_Ne           =>
            Emit (Body_Out, (Kind => Model.I64_Ne));

         when Model.I64_Rem_U        =>
            Emit (Body_Out, (Kind => Model.I64_Rem_U));

         when Model.I64_Store        =>
            Emit (Body_Out, (Kind => Model.I64_Store));

         when Model.I64_Sub          =>
            Emit (Body_Out, (Kind => Model.I64_Sub));

         when others                 =>
            Emit (Body_Out, (Kind => Model.Unreachable));
      end case;
   end Emit_I64_Operation_Kind;

   procedure Emit_Kind (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind) is
   begin
      case Operation is
         when Model.Block_Empty | Model.Else_Op | Model.End_Op | Model.If_Empty | Model.Loop_Empty | Model.Unreachable
         =>
            Emit_Control_Kind (Body_Out, Operation);

         when Model.I32_And
            | Model.I32_Atomic_Load
            | Model.I32_Atomic_Rmw_Cmpxchg
            | Model.I32_Atomic_Store
            | Model.I32_Eqz
            | Model.I32_Ge_S
            | Model.I32_Lt_S
            | Model.I32_Sub
            | Model.I32_Wrap_I64
         =>
            Emit_I32_Kind (Body_Out, Operation);

         when Model.I64_Add
            | Model.I64_And
            | Model.I64_Div_U
            | Model.I64_Eq
            | Model.I64_Eqz
            | Model.I64_Ge_U
            | Model.I64_Gt_U
            | Model.I64_Le_U
            | Model.I64_Lt_U
         =>
            Emit_I64_Compare_Kind (Body_Out, Operation);

         when Model.I64_Atomic_Load
            | Model.I64_Atomic_Store
            | Model.I64_Extend_I32_U
            | Model.I64_Load
            | Model.I64_Mul
            | Model.I64_Ne
            | Model.I64_Rem_U
            | Model.I64_Store
            | Model.I64_Sub
         =>
            Emit_I64_Operation_Kind (Body_Out, Operation);

         when Model.I64_Xor | Model.Memory_Copy | Model.Memory_Fill | Model.Memory_Grow | Model.Memory_Size
         =>
            Emit_Memory_Kind (Body_Out, Operation);

         when others
         =>
            Emit (Body_Out, (Kind => Model.Unreachable));
      end case;
   end Emit_Kind;

   procedure Emit_Load_I64_Field
     (Body_Out : in out Model.Instruction_Sequence; Record_Local : Natural; Field : Interfaces.Integer_64) is
   begin
      Emit_Field_Address (Body_Out, Record_Local, Field);
      Emit_Kind (Body_Out, Model.I64_Load);
   end Emit_Load_I64_Field;

   procedure Emit_Local_Get (Body_Out : in out Model.Instruction_Sequence; Index : Natural) is
   begin
      Emit (Body_Out, (Kind => Model.Local_Get, Local_Index => Index));
   end Emit_Local_Get;

   procedure Emit_Local_Set (Body_Out : in out Model.Instruction_Sequence; Index : Natural) is
   begin
      Emit (Body_Out, (Kind => Model.Local_Set, Local_Index => Index));
   end Emit_Local_Set;

   procedure Emit_Memory_Kind (Body_Out : in out Model.Instruction_Sequence; Operation : Model.Core_Instruction_Kind) is
   begin
      case Operation is
         when Model.I64_Xor     =>
            Emit (Body_Out, (Kind => Model.I64_Xor));

         when Model.Memory_Copy =>
            Emit (Body_Out, (Kind => Model.Memory_Copy));

         when Model.Memory_Fill =>
            Emit (Body_Out, (Kind => Model.Memory_Fill));

         when Model.Memory_Grow =>
            Emit (Body_Out, (Kind => Model.Memory_Grow));

         when Model.Memory_Size =>
            Emit (Body_Out, (Kind => Model.Memory_Size));

         when others            =>
            Emit (Body_Out, (Kind => Model.Unreachable));
      end case;
   end Emit_Memory_Kind;

   procedure Emit_Sync_Large_Globals (Body_Out : in out Model.Instruction_Sequence; Record_Local : Natural) is
   begin
      Emit_Load_I64_Field (Body_Out, Record_Local, Large_Cursor_Field);
      Emit_Global_Set (Body_Out, Global_Large_Cursor);
      Emit_Load_I64_Field (Body_Out, Record_Local, Large_Watermark_Field);
      Emit_Global_Set (Body_Out, Global_Large_Watermark);
   end Emit_Sync_Large_Globals;

   procedure Emit_Trap (Body_Out : in out Model.Instruction_Sequence) is
   begin
      Emit_Kind (Body_Out, Model.Unreachable);
   end Emit_Trap;

   procedure Emit_Trap_If (Body_Out : in out Model.Instruction_Sequence) is
   begin
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Trap (Body_Out);
      Emit_Kind (Body_Out, Model.End_Op);
   end Emit_Trap_If;

   procedure Emit_Validate_Align (Body_Out : in out Model.Instruction_Sequence) is
   begin
      Emit_Local_Get (Body_Out, 1);
      Emit_I32 (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I32_Lt_S);
      Emit_Trap_If (Body_Out);
      Emit_Local_Get (Body_Out, 1);
      Emit_Local_Get (Body_Out, 1);
      Emit_I32 (Body_Out, 1);
      Emit_Kind (Body_Out, Model.I32_Sub);
      Emit_Kind (Body_Out, Model.I32_And);
      Emit_Kind (Body_Out, Model.If_Empty);
      Emit_Trap (Body_Out);
      Emit_Kind (Body_Out, Model.End_Op);
   end Emit_Validate_Align;

   function Helper_Index (Helper_Base : Positive; Offset : Natural) return Positive is
   begin
      return Helper_Base + Offset;
   end Helper_Index;

   function Helper_Target (Offset : Natural) return Positive is
   begin
      return Active_Helper_Base + Offset;
   end Helper_Target;

   function Is_Memory_Opcode (Operation : Opcodes.Opcode) return Boolean is
   begin
      case Operation is
         when Opcodes.Memory_Allocate
            | Opcodes.Memory_Deallocate
            | Opcodes.Memory_Save
            | Opcodes.Memory_Restore
            | Opcodes.Memory_Reset
            | Opcodes.Memory_Fill
            | Opcodes.I32_Load8_U
            | Opcodes.I32_Store8
            | Opcodes.I32_Load
            | Opcodes.I32_Store
            | Opcodes.I64_Load
            | Opcodes.I64_Store
            | Opcodes.F32_Load
            | Opcodes.F32_Store
            | Opcodes.F64_Load
            | Opcodes.F64_Store =>
            return True;

         when others            =>
            return False;
      end case;
   end Is_Memory_Opcode;

   function Make_Empty_Results return Model.Core_Parameter_Sequence is
   begin
      return Model.Empty_Parameters;
   end Make_Empty_Results;

   function Module_Needs_Memory (The_Module : Modules.Module) return Boolean is
   begin
      for Subroutine_Index in 1 .. Subroutine_Count (The_Module) loop
         declare
            The_Subroutine : constant Subroutines.Subroutine := Get_Subroutine (The_Module, Subroutine_Index);
            Body_Items     : constant Instructions.Instruction_Sequence := Get_Instructions (The_Subroutine);
         begin
            for Instruction_Index in 1 .. Instruction_Count (Body_Items) loop
               declare
                  Item : constant Instructions.Instruction := Instruction_At (Body_Items, Instruction_Index);
               begin
                  if Is_Memory_Opcode (Item.Operation) then
                     return True;
                  end if;
               end;
            end loop;
         end;
      end loop;

      return False;
   end Module_Needs_Memory;

   function Name (Strategy : Memory_Strategy) return String is
   begin
      case Strategy is
         when Arena       =>
            return "arena";

         when Arena_Large =>
            return "arena-large";
      end case;
   end Name;

   function Try_Parse_Name (Text : String; Strategy : out Memory_Strategy) return Boolean is
   begin
      if Text = "arena" then
         Strategy := Arena;
         return True;
      elsif Text = "arena-large" then
         Strategy := Arena_Large;
         return True;
      else
         Strategy := Arena;
         return False;
      end if;
   end Try_Parse_Name;

end Lovelace.Compiler.Backend.Memory;
