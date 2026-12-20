with Ada.Strings;
with Ada.Strings.Bounded;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Interfaces;

with Lovelace.Compiler.Backend.Lowering;
with Lovelace.Compiler.Backend.Names;
with Lovelace.Compiler.Backend.Wit;

package body Lovelace.Compiler.Backend.Wat is

   --  Simple-name renames so gnatcov can instrument call coverage (no dotted callees).
   function Get_Export (The_Model : Model.Component_Model; Index : Positive) return Model.Lifted_Export
   renames Model.Get_Export;
   function Get_Function (The_Model : Model.Component_Model; Index : Positive) return Model.Core_Function
   renames Model.Get_Function;
   function Export_Count (The_Model : Model.Component_Model) return Natural renames Model.Export_Count;
   function Function_Count (The_Model : Model.Component_Model) return Natural renames Model.Function_Count;
   function Get_Global (The_Model : Model.Component_Model; Index : Positive) return Model.Core_Global
   renames Model.Get_Global;
   function Global_Count (The_Model : Model.Component_Model) return Natural renames Model.Global_Count;
   function Has_Guest_Memory (The_Model : Model.Component_Model) return Boolean renames Model.Has_Guest_Memory;
   function Memory_Has_Maximum (The_Model : Model.Component_Model) return Boolean renames Model.Memory_Has_Maximum;
   function Memory_Is_Shared (The_Model : Model.Component_Model) return Boolean renames Model.Memory_Is_Shared;
   function Memory_Maximum_Pages (The_Model : Model.Component_Model) return Interfaces.Unsigned_64
   renames Model.Memory_Maximum_Pages;
   function Memory_Minimum_Pages (The_Model : Model.Component_Model) return Interfaces.Unsigned_64
   renames Model.Memory_Minimum_Pages;
   function Unbounded_Text (Source : Ada.Strings.Unbounded.Unbounded_String) return String
   renames Ada.Strings.Unbounded.To_String;

   function Core_Func_Alias_Index (The_Model : Model.Component_Model; Core_Function_Index : Positive) return Natural;
   --  0-based alias index among Core_Exported functions for Core_Function_Index.

   function Core_Value_Type_Name (The_Type : Model.Core_Value_Type) return String;
   --  WAT spelling for a core value type.

   function Dollar_Name (Name : String) return String;
   --  WAT $Name form (Name is already a safe identifier in this slice).

   function Function_Text (The_Model : Model.Component_Model; Func_Index : Positive) return String;
   --  "(func ...)" definition for core function Func_Index.

   function Global_Text (The_Global : Model.Core_Global) return String;
   --  One WAT global declaration.

   function Hex_Digits_Of (Value : Interfaces.Unsigned_64; Count : Positive) return String;
   --  Exactly Count lower-case hex digits of Value (most significant first).

   function Hex_Float (Bits : Interfaces.Unsigned_64; Exponent_Bits : Positive; Fraction_Bits : Positive) return String;
   --  Exact WAT spelling of an IEEE-754 bit pattern (`-0x1.8p+1`, `0x0p+0`, `inf`, `nan:0x...`).

   function Image_Without_Leading_Space (Value : Integer) return String;
   --  Decimal image without the leading blank Ada puts on positive'Image.

   function Import_Name (Import_Index : Natural) return String;
   --  WAT $name of the fixed WASI stdout core import slot Import_Index.

   function Instruction_Text (The_Model : Model.Component_Model; Item : Model.Core_Instruction) return String;
   --  One WAT instruction line (indented, LF-terminated) for Item.

   function Is_Wat_Id_Char (Byte : Character) return Boolean;
   --  True when Byte may appear unescaped in a WAT `$id`.

   function Locals_Text (The_Function : Model.Core_Function) return String;
   --  Optional "(local ...)" line (LF-terminated); empty when there are no locals.

   function Memory_Text (The_Model : Model.Component_Model) return String;
   --  WAT memory declaration for guest wasm64 memory.

   package Mnemonic_Strings is new Ada.Strings.Bounded.Generic_Bounded_Length (Max => 32);

   function M (Text : String; Drop : Ada.Strings.Truncation := Ada.Strings.Error) return Mnemonic_Strings.Bounded_String
   renames Mnemonic_Strings.To_Bounded_String;

   Mnemonic_Table : constant array (Model.Core_Instruction_Kind) of Mnemonic_Strings.Bounded_String :=
     [Model.Call_Function          => M ("call"),
      Model.Call_Import            => M ("call"),
      Model.I32_Constant           => M ("i32.const"),
      Model.I64_Constant           => M ("i64.const"),
      Model.F32_Constant           => M ("f32.const"),
      Model.F64_Constant           => M ("f64.const"),
      Model.Local_Get              => M ("local.get"),
      Model.Local_Set              => M ("local.set"),
      Model.I32_Add                => M ("i32.add"),
      Model.I32_Sub                => M ("i32.sub"),
      Model.I32_Mul                => M ("i32.mul"),
      Model.I32_Div_S              => M ("i32.div_s"),
      Model.I32_Div_U              => M ("i32.div_u"),
      Model.I32_Rem_S              => M ("i32.rem_s"),
      Model.I32_Rem_U              => M ("i32.rem_u"),
      Model.I32_And                => M ("i32.and"),
      Model.I32_Or                 => M ("i32.or"),
      Model.I32_Eqz                => M ("i32.eqz"),
      Model.I32_Eq                 => M ("i32.eq"),
      Model.I32_Ne                 => M ("i32.ne"),
      Model.I32_Lt_S               => M ("i32.lt_s"),
      Model.I32_Lt_U               => M ("i32.lt_u"),
      Model.I32_Gt_S               => M ("i32.gt_s"),
      Model.I32_Gt_U               => M ("i32.gt_u"),
      Model.I32_Le_S               => M ("i32.le_s"),
      Model.I32_Le_U               => M ("i32.le_u"),
      Model.I32_Ge_S               => M ("i32.ge_s"),
      Model.I32_Ge_U               => M ("i32.ge_u"),
      Model.I32_Extend8_S          => M ("i32.extend8_s"),
      Model.I32_Extend16_S         => M ("i32.extend16_s"),
      Model.I32_Store8             => M ("i32.store8"),
      Model.I32_Load8_U            => M ("i32.load8_u"),
      Model.I32_Load               => M ("i32.load"),
      Model.I32_Store              => M ("i32.store"),
      Model.I32_Wrap_I64           => M ("i32.wrap_i64"),
      Model.I64_Add                => M ("i64.add"),
      Model.I64_Sub                => M ("i64.sub"),
      Model.I64_Mul                => M ("i64.mul"),
      Model.I64_Div_S              => M ("i64.div_s"),
      Model.I64_Div_U              => M ("i64.div_u"),
      Model.I64_Rem_S              => M ("i64.rem_s"),
      Model.I64_Rem_U              => M ("i64.rem_u"),
      Model.I64_And                => M ("i64.and"),
      Model.I64_Xor                => M ("i64.xor"),
      Model.I64_Eqz                => M ("i64.eqz"),
      Model.I64_Eq                 => M ("i64.eq"),
      Model.I64_Ne                 => M ("i64.ne"),
      Model.I64_Lt_S               => M ("i64.lt_s"),
      Model.I64_Lt_U               => M ("i64.lt_u"),
      Model.I64_Gt_S               => M ("i64.gt_s"),
      Model.I64_Gt_U               => M ("i64.gt_u"),
      Model.I64_Le_S               => M ("i64.le_s"),
      Model.I64_Le_U               => M ("i64.le_u"),
      Model.I64_Ge_S               => M ("i64.ge_s"),
      Model.I64_Ge_U               => M ("i64.ge_u"),
      Model.I64_Clz                => M ("i64.clz"),
      Model.I64_Shl                => M ("i64.shl"),
      Model.I64_Shr_U              => M ("i64.shr_u"),
      Model.I64_Extend_I32_S       => M ("i64.extend_i32_s"),
      Model.I64_Extend_I32_U       => M ("i64.extend_i32_u"),
      Model.I64_Load               => M ("i64.load"),
      Model.I64_Store              => M ("i64.store"),
      Model.F32_Add                => M ("f32.add"),
      Model.F32_Sub                => M ("f32.sub"),
      Model.F32_Mul                => M ("f32.mul"),
      Model.F32_Div                => M ("f32.div"),
      Model.F32_Eq                 => M ("f32.eq"),
      Model.F32_Ne                 => M ("f32.ne"),
      Model.F32_Lt                 => M ("f32.lt"),
      Model.F32_Gt                 => M ("f32.gt"),
      Model.F32_Le                 => M ("f32.le"),
      Model.F32_Ge                 => M ("f32.ge"),
      Model.F32_Load               => M ("f32.load"),
      Model.F32_Store              => M ("f32.store"),
      Model.F64_Add                => M ("f64.add"),
      Model.F64_Sub                => M ("f64.sub"),
      Model.F64_Mul                => M ("f64.mul"),
      Model.F64_Div                => M ("f64.div"),
      Model.F64_Eq                 => M ("f64.eq"),
      Model.F64_Ne                 => M ("f64.ne"),
      Model.F64_Lt                 => M ("f64.lt"),
      Model.F64_Gt                 => M ("f64.gt"),
      Model.F64_Le                 => M ("f64.le"),
      Model.F64_Ge                 => M ("f64.ge"),
      Model.F64_Load               => M ("f64.load"),
      Model.F64_Store              => M ("f64.store"),
      Model.F32_Convert_I32_S      => M ("f32.convert_i32_s"),
      Model.F32_Convert_I32_U      => M ("f32.convert_i32_u"),
      Model.F32_Convert_I64_S      => M ("f32.convert_i64_s"),
      Model.F32_Convert_I64_U      => M ("f32.convert_i64_u"),
      Model.F64_Convert_I32_S      => M ("f64.convert_i32_s"),
      Model.F64_Convert_I32_U      => M ("f64.convert_i32_u"),
      Model.F64_Convert_I64_S      => M ("f64.convert_i64_s"),
      Model.F64_Convert_I64_U      => M ("f64.convert_i64_u"),
      Model.I32_Trunc_F32_S        => M ("i32.trunc_f32_s"),
      Model.I32_Trunc_F32_U        => M ("i32.trunc_f32_u"),
      Model.I32_Trunc_F64_S        => M ("i32.trunc_f64_s"),
      Model.I32_Trunc_F64_U        => M ("i32.trunc_f64_u"),
      Model.I64_Trunc_F32_S        => M ("i64.trunc_f32_s"),
      Model.I64_Trunc_F32_U        => M ("i64.trunc_f32_u"),
      Model.I64_Trunc_F64_S        => M ("i64.trunc_f64_s"),
      Model.I64_Trunc_F64_U        => M ("i64.trunc_f64_u"),
      Model.F32_Demote_F64         => M ("f32.demote_f64"),
      Model.F64_Promote_F32        => M ("f64.promote_f32"),
      Model.Unreachable            => M ("unreachable"),
      Model.If_Empty               => M ("if"),
      Model.If_I32                 => M ("if (result i32)"),
      Model.If_I64                 => M ("if (result i64)"),
      Model.If_F32                 => M ("if (result f32)"),
      Model.If_F64                 => M ("if (result f64)"),
      Model.Else_Op                => M ("else"),
      Model.End_Op                 => M ("end"),
      Model.Block_Empty            => M ("block"),
      Model.Loop_Empty             => M ("loop"),
      Model.Br                     => M ("br"),
      Model.Br_If                  => M ("br_if"),
      Model.Drop                   => M ("drop"),
      Model.Global_Get             => M ("global.get"),
      Model.Global_Set             => M ("global.set"),
      Model.Memory_Size            => M ("memory.size"),
      Model.Memory_Grow            => M ("memory.grow"),
      Model.Memory_Fill            => M ("memory.fill"),
      Model.Memory_Copy            => M ("memory.copy"),
      Model.I32_Atomic_Load        => M ("i32.atomic.load"),
      Model.I32_Atomic_Store       => M ("i32.atomic.store"),
      Model.I32_Atomic_Rmw_Cmpxchg => M ("i32.atomic.rmw.cmpxchg"),
      Model.I64_Atomic_Load        => M ("i64.atomic.load"),
      Model.I64_Atomic_Store       => M ("i64.atomic.store")];
   --  WAT mnemonic per instruction kind; operands are appended by Operand_Text.

   function Mnemonic_Name (Kind : Model.Core_Instruction_Kind) return String;
   --  WAT mnemonic for Kind (without operands).

   function Name_Count (The_Model : Model.Component_Model; Name : String) return Natural;
   --  How many core functions share Name (overloads share a LIR name).

   function Needs_Dollar_Prefix_Guard (First : Character) return Boolean;
   --  True when a leading digit or '-' requires a `$n_` prefix.

   function Operand_Text (The_Model : Model.Component_Model; Item : Model.Core_Instruction) return String;
   --  WAT operand text for call, const, local and branch instructions.

   function To_Wat (The_Model : Model.Component_Model) return String;
   --  Render The_Model as component WAT text.

   function Unsigned_64_Image (Value : Interfaces.Unsigned_64) return String;
   --  Decimal image without a leading blank.

   type Component_Bases is record
      Type_Base        : Natural;
      Core_Func_Base   : Natural;
      Lifted_Func_Base : Natural;
      Instance_Base    : Natural;
   end record;
   --  Index bases that shift when the stdout prelude (component types, funcs, instances) is present.

   type Export_Type_Layout is record
      Unit_Type_Index       : Integer := -1;
      Result_Valtype_Index  : Integer := -1;
      Result_Functype_Index : Integer := -1;
      Next_Type_Index       : Natural := 0;
   end record;
   --  Component type indices allocated for lifted exports (-1 when unused).

   procedure Append_Alias_Section
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Model : Model.Component_Model; Stdout : Boolean);
   --  Alias lines for every Core_Exported guest function.

   procedure Append_Canon_Lifts
     (Buffer    : in out Ada.Strings.Unbounded.Unbounded_String;
      The_Model : Model.Component_Model;
      Layout    : Export_Type_Layout;
      Bases     : Component_Bases);
   --  Canon lift lines, one per lifted export.

   procedure Append_Core_Instances
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Model : Model.Component_Model; Stdout : Boolean);
   --  Stdout prelude (when present), the guest core module and its core instance.

   procedure Append_Core_Module_Functions
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Model : Model.Component_Model);
   --  Core function definitions, core exports and the closing paren of the core module.

   procedure Append_Dependency_Sections
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Model : Model.Component_Model);
   --  One "lovelace-dependency" custom line per dependency.

   procedure Append_Export_Section
     (Buffer    : in out Ada.Strings.Unbounded.Unbounded_String;
      The_Model : Model.Component_Model;
      Bases     : Component_Bases);
   --  Component export lines for lifted exports.

   procedure Append_Guest_Memory_And_Globals
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Model : Model.Component_Model);
   --  Wasm64 memory and globals when the guest owns linear memory.

   procedure Append_Lifted_Exports
     (Buffer    : in out Ada.Strings.Unbounded.Unbounded_String;
      The_Model : Model.Component_Model;
      Layout    : Export_Type_Layout;
      Bases     : Component_Bases);
   --  Canon lifts, result instances and exports.

   procedure Append_Line (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Text : String);
   --  Append Text and a line feed to Buffer.

   procedure Append_Result_Instances
     (Buffer           : in out Ada.Strings.Unbounded.Unbounded_String;
      The_Model        : Model.Component_Model;
      Lifted_Func_Base : Natural);
   --  Instance bundles ("run") for exports that return a result.

   procedure Append_Stdout_Guest_Instances (Buffer : in out Ada.Strings.Unbounded.Unbounded_String);
   --  Stdout guest core instance with the trampoline import bundle.

   procedure Append_Stdout_Guest_Module_Header (Buffer : in out Ada.Strings.Unbounded.Unbounded_String);
   --  Opening of the stdout guest core module with its imports.

   procedure Append_Stdout_Imports (Buffer : in out Ada.Strings.Unbounded.Unbounded_String);
   --  Stdout prelude: wasi:cli/types and wasi:cli/stdout types and imports.

   procedure Append_Stdout_Libc (Buffer : in out Ada.Strings.Unbounded.Unbounded_String);
   --  Stdout libc: import guest memory and cabi_realloc, re-export both.

   procedure Append_Stdout_Linker (Buffer : in out Ada.Strings.Unbounded.Unbounded_String);
   --  Fill the stream trampoline table with the canon builtins.

   procedure Append_Stdout_Streams (Buffer : in out Ada.Strings.Unbounded.Unbounded_String);
   --  Stdout prelude: stream/future types and canon builtins.

   procedure Append_Stdout_Tables (Buffer : in out Ada.Strings.Unbounded.Unbounded_String);
   --  Empty funcref table shared by the trampoline and linker modules.

   procedure Append_Stdout_Trampoline (Buffer : in out Ada.Strings.Unbounded.Unbounded_String);
   --  Guest-facing stream imports that call_indirect through the shared table.

   procedure Append_Type_Section
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Layout : Export_Type_Layout; Type_Base : Natural);
   --  Component type lines for the allocated export functypes.

   function Assign_Export_Types (The_Model : Model.Component_Model; Type_Base : Natural) return Export_Type_Layout;
   --  Allocate unit / result type indices for the lifted exports, starting at Type_Base.

   function Component_Bases_For (Stdout : Boolean) return Component_Bases;
   --  Index bases with or without the stdout prelude.

   function Wat_Func_Id (The_Model : Model.Component_Model; Func_Index : Positive) return String;
   --  Unique WAT $id for Func_Index; appends _<index> when the LIR name is shared.

   procedure Append_Alias_Section
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Model : Model.Component_Model; Stdout : Boolean) is
   begin
      for Func_Index in 1 .. Model.Function_Count (The_Model) loop
         declare
            The_Function : constant Model.Core_Function := Get_Function (The_Model, Func_Index);
            Func_Name    : constant String := Ada.Strings.Unbounded.To_String (The_Function.Name);
         begin
            if The_Function.Core_Exported then
               Append_Line
                 (Buffer,
                  "  (alias core export " & (if Stdout then "$guest" else "0") & " """ & Func_Name & """ (core func))");
            end if;
         end;
      end loop;
   end Append_Alias_Section;

   procedure Append_Canon_Lifts
     (Buffer    : in out Ada.Strings.Unbounded.Unbounded_String;
      The_Model : Model.Component_Model;
      Layout    : Export_Type_Layout;
      Bases     : Component_Bases) is
   begin
      for Export_Index in 1 .. Model.Export_Count (The_Model) loop
         declare
            The_Export  : constant Model.Lifted_Export := Get_Export (The_Model, Export_Index);
            Alias_Index : constant Natural := Core_Func_Alias_Index (The_Model, The_Export.Core_Function_Index);
            Type_Index  : constant Natural :=
              Natural (if The_Export.Returns_Result then Layout.Result_Functype_Index else Layout.Unit_Type_Index);
         begin
            Append_Line
              (Buffer,
               "  (func (type "
               & Image_Without_Leading_Space (Integer (Type_Index))
               & ") (canon lift (core func "
               & Image_Without_Leading_Space (Integer (Alias_Index + Bases.Core_Func_Base))
               & ")))");
         end;
      end loop;
   end Append_Canon_Lifts;

   procedure Append_Core_Instances
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Model : Model.Component_Model; Stdout : Boolean) is
   begin
      if Stdout then
         Append_Stdout_Imports (Buffer);
         Append_Line (Buffer, "  (alias export $stdout ""write-via-stream"" (func $write-via-stream))");
         Append_Stdout_Tables (Buffer);
         Append_Stdout_Trampoline (Buffer);
         Append_Stdout_Guest_Module_Header (Buffer);
      else
         Append_Line (Buffer, "  (core module");
      end if;

      Append_Core_Module_Functions (Buffer, The_Model);

      if Stdout then
         Append_Stdout_Guest_Instances (Buffer);
         Append_Line (Buffer, "  (alias core export $guest ""memory"" (core memory $mem))");
         Append_Stdout_Streams (Buffer);
         Append_Line (Buffer, "  (alias core export $guest ""cabi_realloc"" (core func $realloc))");
         Append_Stdout_Linker (Buffer);
         Append_Stdout_Libc (Buffer);
      else
         Append_Line (Buffer, "  (core instance (instantiate 0))");
      end if;
   end Append_Core_Instances;

   procedure Append_Core_Module_Functions
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Model : Model.Component_Model) is
   begin
      Append_Guest_Memory_And_Globals (Buffer, The_Model);

      for Func_Index in 1 .. Model.Function_Count (The_Model) loop
         Ada.Strings.Unbounded.Append (Buffer, Function_Text (The_Model, Func_Index));
      end loop;

      for Func_Index in 1 .. Model.Function_Count (The_Model) loop
         declare
            The_Function : constant Model.Core_Function := Get_Function (The_Model, Func_Index);
            Func_Name    : constant String := Ada.Strings.Unbounded.To_String (The_Function.Name);
         begin
            if The_Function.Core_Exported then
               Append_Line
                 (Buffer, "    (export """ & Func_Name & """ (func " & Wat_Func_Id (The_Model, Func_Index) & "))");
            end if;
         end;
      end loop;

      Append_Line (Buffer, "  )");
   end Append_Core_Module_Functions;

   procedure Append_Dependency_Sections
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Model : Model.Component_Model) is
   begin
      for Dependency_Index in 1 .. Model.Dependency_Count (The_Model) loop
         declare
            Dep : constant Model.Dependency := Model.Get_Dependency (The_Model, Dependency_Index);
         begin
            Append_Line
              (Buffer,
               "  (@custom ""lovelace-dependency"" """
               & Names.Component_Identity
                   (Ada.Strings.Unbounded.To_String (Dep.Name), Ada.Strings.Unbounded.To_String (Dep.Version))
               & """)");
         end;
      end loop;
   end Append_Dependency_Sections;

   procedure Append_Export_Section
     (Buffer    : in out Ada.Strings.Unbounded.Unbounded_String;
      The_Model : Model.Component_Model;
      Bases     : Component_Bases)
   is
      Lifted_Func_Cursor : Natural := Bases.Lifted_Func_Base;
      Instance_Cursor    : Natural := Bases.Instance_Base;
   begin
      for Export_Index in 1 .. Model.Export_Count (The_Model) loop
         declare
            The_Export  : constant Model.Lifted_Export := Get_Export (The_Model, Export_Index);
            Export_Name : constant String := Ada.Strings.Unbounded.To_String (The_Export.Export_Name);
         begin
            if The_Export.Returns_Result then
               Append_Line
                 (Buffer,
                  "  (export """
                  & Export_Name
                  & """ (instance "
                  & Image_Without_Leading_Space (Integer (Instance_Cursor))
                  & "))");
               Instance_Cursor := Instance_Cursor + 1;
            else
               Append_Line
                 (Buffer,
                  "  (export """
                  & Export_Name
                  & """ (func "
                  & Image_Without_Leading_Space (Integer (Lifted_Func_Cursor))
                  & "))");
            end if;

            Lifted_Func_Cursor := Lifted_Func_Cursor + 1;
         end;
      end loop;
   end Append_Export_Section;

   procedure Append_Guest_Memory_And_Globals
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Model : Model.Component_Model) is
   begin
      if not Has_Guest_Memory (The_Model) then
         return;
      end if;

      Append_Line (Buffer, Memory_Text (The_Model));

      for Global_Index in 1 .. Global_Count (The_Model) loop
         declare
            The_Global : constant Model.Core_Global := Get_Global (The_Model, Global_Index);
         begin
            Append_Line (Buffer, Global_Text (The_Global));
         end;
      end loop;
   end Append_Guest_Memory_And_Globals;

   procedure Append_Lifted_Exports
     (Buffer    : in out Ada.Strings.Unbounded.Unbounded_String;
      The_Model : Model.Component_Model;
      Layout    : Export_Type_Layout;
      Bases     : Component_Bases) is
   begin
      Append_Canon_Lifts (Buffer, The_Model, Layout, Bases);
      Append_Result_Instances (Buffer, The_Model, Bases.Lifted_Func_Base);
      Append_Export_Section (Buffer, The_Model, Bases);
   end Append_Lifted_Exports;

   procedure Append_Line (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Text : String) is
   begin
      Ada.Strings.Unbounded.Append (Buffer, Text & ASCII.LF);
   end Append_Line;

   procedure Append_Result_Instances
     (Buffer           : in out Ada.Strings.Unbounded.Unbounded_String;
      The_Model        : Model.Component_Model;
      Lifted_Func_Base : Natural)
   is
      Lifted_Func_Cursor : Natural := Lifted_Func_Base;
   begin
      for Export_Index in 1 .. Export_Count (The_Model) loop
         declare
            The_Export : constant Model.Lifted_Export := Get_Export (The_Model, Export_Index);
         begin
            if The_Export.Returns_Result then
               Append_Line
                 (Buffer,
                  "  (instance (export ""run"" (func "
                  & Image_Without_Leading_Space (Integer (Lifted_Func_Cursor))
                  & ")))");
            end if;
         end;

         Lifted_Func_Cursor := Lifted_Func_Cursor + 1;
      end loop;
   end Append_Result_Instances;

   procedure Append_Stdout_Guest_Instances (Buffer : in out Ada.Strings.Unbounded.Unbounded_String) is
   begin
      Append_Line (Buffer, "  (alias core export $tramp ""stream-new"" (core func $t-stream-new))");
      Append_Line (Buffer, "  (alias core export $tramp ""stream-write"" (core func $t-stream-write))");
      Append_Line (Buffer, "  (alias core export $tramp ""stream-drop-writable"" (core func $t-stream-drop-writable))");
      Append_Line (Buffer, "  (alias core export $tramp ""future-read"" (core func $t-future-read))");
      Append_Line (Buffer, "  (alias core export $tramp ""future-drop-readable"" (core func $t-future-drop-readable))");
      Append_Line (Buffer, "  (alias core export $tramp ""write-via-stream"" (core func $t-write-via-stream))");
      Append_Line (Buffer, "  (core instance $guest (instantiate $guest (with """" (instance");
      Append_Line (Buffer, "    (export ""stream-new"" (func $t-stream-new))");
      Append_Line (Buffer, "    (export ""stream-write"" (func $t-stream-write))");
      Append_Line (Buffer, "    (export ""stream-drop-writable"" (func $t-stream-drop-writable))");
      Append_Line (Buffer, "    (export ""future-read"" (func $t-future-read))");
      Append_Line (Buffer, "    (export ""future-drop-readable"" (func $t-future-drop-readable))");
      Append_Line (Buffer, "    (export ""write-via-stream"" (func $t-write-via-stream))");
      Append_Line (Buffer, "  ))))");
   end Append_Stdout_Guest_Instances;

   procedure Append_Stdout_Guest_Module_Header (Buffer : in out Ada.Strings.Unbounded.Unbounded_String) is
   begin
      Append_Line (Buffer, "  (core module $guest");
      Append_Line (Buffer, "    (import """" ""stream-new"" (func $stream-new (result i64)))");
      Append_Line (Buffer, "    (import """" ""stream-write"" (func $stream-write (param i32 i64 i64) (result i64)))");
      Append_Line (Buffer, "    (import """" ""stream-drop-writable"" (func $stream-drop-writable (param i32)))");
      Append_Line (Buffer, "    (import """" ""future-read"" (func $future-read (param i32 i64) (result i32)))");
      Append_Line (Buffer, "    (import """" ""future-drop-readable"" (func $future-drop-readable (param i32)))");
      Append_Line (Buffer, "    (import """" ""write-via-stream"" (func $write-via-stream (param i32) (result i32)))");
   end Append_Stdout_Guest_Module_Header;

   procedure Append_Stdout_Imports (Buffer : in out Ada.Strings.Unbounded.Unbounded_String) is
   begin
      Append_Line (Buffer, "  (type $ty-types");
      Append_Line (Buffer, "    (instance");
      Append_Line (Buffer, "      (type (;0;) (enum ""io"" ""illegal-byte-sequence"" ""pipe""))");
      Append_Line (Buffer, "      (export (;1;) ""error-code"" (type (eq 0)))");
      Append_Line (Buffer, "    )");
      Append_Line (Buffer, "  )");
      Append_Line
        (Buffer, "  (import """ & Model.Wasi_Cli_Types_Import_Name & """ (instance $types (type $ty-types)))");
      Append_Line (Buffer, "  (alias export $types ""error-code"" (type $error-code))");
      Append_Line (Buffer, "  (type $ty-stdout");
      Append_Line (Buffer, "    (instance");
      Append_Line (Buffer, "      (alias outer 1 $error-code (type (;0;)))");
      Append_Line (Buffer, "      (export (;1;) ""error-code"" (type (eq 0)))");
      Append_Line (Buffer, "      (type (;2;) (stream u8))");
      Append_Line (Buffer, "      (type (;3;) (result (error 1)))");
      Append_Line (Buffer, "      (type (;4;) (future 3))");
      Append_Line (Buffer, "      (type (;5;) (func (param ""data"" 2) (result 4)))");
      Append_Line (Buffer, "      (export (;0;) ""write-via-stream"" (func (type 5)))");
      Append_Line (Buffer, "    )");
      Append_Line (Buffer, "  )");
      Append_Line
        (Buffer, "  (import """ & Model.Wasi_Cli_Stdout_Import_Name & """ (instance $stdout (type $ty-stdout)))");
   end Append_Stdout_Imports;

   procedure Append_Stdout_Libc (Buffer : in out Ada.Strings.Unbounded.Unbounded_String) is
   begin
      Append_Line (Buffer, "  (core module $libc");
      Append_Line (Buffer, "    (import """" ""memory"" (memory i64 1))");
      Append_Line
        (Buffer, "    (import """" ""cabi_realloc"" (func $guest-realloc (param i64 i64 i64 i64) (result i64)))");
      Append_Line (Buffer, "    (export ""memory"" (memory 0))");
      Append_Line (Buffer, "    (func (export ""cabi_realloc"") (param i64 i64 i64 i64) (result i64)");
      Append_Line (Buffer, "      local.get 0");
      Append_Line (Buffer, "      local.get 1");
      Append_Line (Buffer, "      local.get 2");
      Append_Line (Buffer, "      local.get 3");
      Append_Line (Buffer, "      call $guest-realloc)");
      Append_Line (Buffer, "  )");
      Append_Line (Buffer, "  (core instance $libc (instantiate $libc (with """" (instance");
      Append_Line (Buffer, "    (export ""memory"" (memory $mem))");
      Append_Line (Buffer, "    (export ""cabi_realloc"" (func $realloc))");
      Append_Line (Buffer, "  ))))");
   end Append_Stdout_Libc;

   procedure Append_Stdout_Linker (Buffer : in out Ada.Strings.Unbounded.Unbounded_String) is
   begin
      Append_Line (Buffer, "  (core module $linker");
      Append_Line (Buffer, "    (import """" ""table"" (table 6 funcref))");
      Append_Line (Buffer, "    (import """" ""stream-new"" (func $stream-new (result i64)))");
      Append_Line (Buffer, "    (import """" ""stream-write"" (func $stream-write (param i32 i64 i64) (result i64)))");
      Append_Line (Buffer, "    (import """" ""stream-drop-writable"" (func $stream-drop-writable (param i32)))");
      Append_Line (Buffer, "    (import """" ""future-read"" (func $future-read (param i32 i64) (result i32)))");
      Append_Line (Buffer, "    (import """" ""future-drop-readable"" (func $future-drop-readable (param i32)))");
      Append_Line (Buffer, "    (import """" ""write-via-stream"" (func $write-via-stream (param i32) (result i32)))");
      Append_Line
        (Buffer,
         "    (elem (table 0) (i32.const 0) func $stream-new $stream-write $stream-drop-writable"
         & " $future-read $future-drop-readable $write-via-stream)");
      Append_Line (Buffer, "  )");
      Append_Line (Buffer, "  (core instance $linker (instantiate $linker (with """" (instance");
      Append_Line (Buffer, "    (export ""table"" (table $stream-table))");
      Append_Line (Buffer, "    (export ""stream-new"" (func $stream-new))");
      Append_Line (Buffer, "    (export ""stream-write"" (func $stream-write))");
      Append_Line (Buffer, "    (export ""stream-drop-writable"" (func $stream-drop-writable))");
      Append_Line (Buffer, "    (export ""future-read"" (func $future-read))");
      Append_Line (Buffer, "    (export ""future-drop-readable"" (func $future-drop-readable))");
      Append_Line (Buffer, "    (export ""write-via-stream"" (func $write-lower))");
      Append_Line (Buffer, "  ))))");
   end Append_Stdout_Linker;

   procedure Append_Stdout_Streams (Buffer : in out Ada.Strings.Unbounded.Unbounded_String) is
   begin
      Append_Line (Buffer, "  (type $stream-u8 (stream u8))");
      Append_Line (Buffer, "  (type $result-error (result (error $error-code)))");
      Append_Line (Buffer, "  (type $future-result (future $result-error))");
      Append_Line (Buffer, "  (core func $stream-new (canon stream.new $stream-u8))");
      Append_Line (Buffer, "  (core func $stream-write (canon stream.write $stream-u8 async (memory $mem)))");
      Append_Line (Buffer, "  (core func $stream-drop-writable (canon stream.drop-writable $stream-u8))");
      Append_Line (Buffer, "  (core func $future-read (canon future.read $future-result async (memory $mem)))");
      Append_Line (Buffer, "  (core func $future-drop-readable (canon future.drop-readable $future-result))");
      Append_Line (Buffer, "  (core func $write-lower (canon lower (func $write-via-stream)))");
   end Append_Stdout_Streams;

   procedure Append_Stdout_Tables (Buffer : in out Ada.Strings.Unbounded.Unbounded_String) is
   begin
      Append_Line (Buffer, "  (core module $tables");
      Append_Line (Buffer, "    (table (export ""table"") 6 funcref)");
      Append_Line (Buffer, "  )");
      Append_Line (Buffer, "  (core instance $tables (instantiate $tables))");
      Append_Line (Buffer, "  (alias core export $tables ""table"" (core table $stream-table))");
   end Append_Stdout_Tables;

   procedure Append_Stdout_Trampoline (Buffer : in out Ada.Strings.Unbounded.Unbounded_String) is
   begin
      Append_Line (Buffer, "  (core module $tramp");
      Append_Line (Buffer, "    (import """" ""table"" (table 6 funcref))");
      Append_Line (Buffer, "    (type $t0 (func (result i64)))");
      Append_Line (Buffer, "    (type $t1 (func (param i32 i64 i64) (result i64)))");
      Append_Line (Buffer, "    (type $t2 (func (param i32)))");
      Append_Line (Buffer, "    (type $t3 (func (param i32 i64) (result i32)))");
      Append_Line (Buffer, "    (type $t4 (func (param i32) (result i32)))");
      Append_Line (Buffer, "    (func (export ""stream-new"") (result i64)");
      Append_Line (Buffer, "      i32.const 0");
      Append_Line (Buffer, "      call_indirect (type $t0))");
      Append_Line (Buffer, "    (func (export ""stream-write"") (param i32 i64 i64) (result i64)");
      Append_Line (Buffer, "      local.get 0");
      Append_Line (Buffer, "      local.get 1");
      Append_Line (Buffer, "      local.get 2");
      Append_Line (Buffer, "      i32.const 1");
      Append_Line (Buffer, "      call_indirect (type $t1))");
      Append_Line (Buffer, "    (func (export ""stream-drop-writable"") (param i32)");
      Append_Line (Buffer, "      local.get 0");
      Append_Line (Buffer, "      i32.const 2");
      Append_Line (Buffer, "      call_indirect (type $t2))");
      Append_Line (Buffer, "    (func (export ""future-read"") (param i32 i64) (result i32)");
      Append_Line (Buffer, "      local.get 0");
      Append_Line (Buffer, "      local.get 1");
      Append_Line (Buffer, "      i32.const 3");
      Append_Line (Buffer, "      call_indirect (type $t3))");
      Append_Line (Buffer, "    (func (export ""future-drop-readable"") (param i32)");
      Append_Line (Buffer, "      local.get 0");
      Append_Line (Buffer, "      i32.const 4");
      Append_Line (Buffer, "      call_indirect (type $t2))");
      Append_Line (Buffer, "    (func (export ""write-via-stream"") (param i32) (result i32)");
      Append_Line (Buffer, "      local.get 0");
      Append_Line (Buffer, "      i32.const 5");
      Append_Line (Buffer, "      call_indirect (type $t4))");
      Append_Line (Buffer, "  )");
      Append_Line (Buffer, "  (core instance $tramp (instantiate $tramp (with """" (instance");
      Append_Line (Buffer, "    (export ""table"" (table $stream-table))");
      Append_Line (Buffer, "  ))))");
   end Append_Stdout_Trampoline;

   procedure Append_Type_Section
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Layout : Export_Type_Layout; Type_Base : Natural) is
   begin
      for Type_Index in Integer (Type_Base) .. Layout.Next_Type_Index - 1 loop
         if Layout.Unit_Type_Index = Type_Index then
            Append_Line (Buffer, "  (type (func))");
         elsif Layout.Result_Valtype_Index = Type_Index then
            Append_Line (Buffer, "  (type (result))");
         elsif Layout.Result_Functype_Index = Type_Index then
            Append_Line
              (Buffer, "  (type (func (result " & Image_Without_Leading_Space (Layout.Result_Valtype_Index) & ")))");
         else
            raise Program_Error with "unassigned export type index in Append_Type_Section";
         end if;
      end loop;
   end Append_Type_Section;

   function Assign_Export_Types (The_Model : Model.Component_Model; Type_Base : Natural) return Export_Type_Layout is
      Layout : Export_Type_Layout := (Next_Type_Index => Type_Base, others => <>);
   begin
      for Export_Index in 1 .. Export_Count (The_Model) loop
         declare
            The_Export : constant Model.Lifted_Export := Get_Export (The_Model, Export_Index);
         begin
            if The_Export.Returns_Result then
               --  LIR Validate allows at most one entrypoint (one result functype).
               if Layout.Result_Functype_Index >= 0 then
                  raise Program_Error with "duplicate result functype in Assign_Export_Types";
               end if;
               Layout.Result_Valtype_Index := Layout.Next_Type_Index;
               Layout.Result_Functype_Index := Layout.Next_Type_Index + 1;
               Layout.Next_Type_Index := Layout.Next_Type_Index + 2;
            elsif Layout.Unit_Type_Index < 0 then
               Layout.Unit_Type_Index := Layout.Next_Type_Index;
               Layout.Next_Type_Index := Layout.Next_Type_Index + 1;
            end if;
         end;
      end loop;

      return Layout;
   end Assign_Export_Types;

   function Component_Bases_For (Stdout : Boolean) return Component_Bases is
   begin
      if Stdout then
         --  Component type indices 0 .. 5 are the stdout prelude (types, error-code,
         --  stdout instance type, stream-u8, result-error, future-result).
         --  Core funcs before guest exports: 6 trampoline aliases, 6 canon builtins, cabi_realloc alias.
         return (Type_Base => 6, Core_Func_Base => 13, Lifted_Func_Base => 1, Instance_Base => 2);
      end if;

      return (others => 0);
   end Component_Bases_For;

   function Core_Func_Alias_Index (The_Model : Model.Component_Model; Core_Function_Index : Positive) return Natural is
      Alias_Index : Natural := 0;
   begin
      for Index in 1 .. Core_Function_Index loop
         declare
            The_Function : constant Model.Core_Function := Get_Function (The_Model, Index);
         begin
            if The_Function.Core_Exported then
               if Index = Core_Function_Index then
                  return Alias_Index;
               end if;

               Alias_Index := Alias_Index + 1;
            end if;
         end;
      end loop;

      return 0;
   end Core_Func_Alias_Index;

   function Core_Value_Type_Name (The_Type : Model.Core_Value_Type) return String is
   begin
      case The_Type is
         when Model.I32 =>
            return "i32";

         when Model.I64 =>
            return "i64";

         when Model.F32 =>
            return "f32";

         when Model.F64 =>
            return "f64";
      end case;
   end Core_Value_Type_Name;

   function Dollar_Name (Name : String) return String is
      --  WAT `$id` only allows a closed ASCII idchar set; map other bytes to `_HH`.
      Hex    : constant String := "0123456789abcdef";
      Buffer : String (1 .. 1 + Name'Length * 3);
      Last   : Natural := 0;
   begin
      for Index in Name'Range loop
         declare
            Byte : constant Character := Name (Index);
            Code : constant Natural := Character'Pos (Byte);
         begin
            if Is_Wat_Id_Char (Byte) then
               Last := Last + 1;
               Buffer (Last) := Byte;
            else
               Last := Last + 1;
               Buffer (Last) := '_';
               Last := Last + 1;
               Buffer (Last) := Hex (1 + Code / 16);
               Last := Last + 1;
               Buffer (Last) := Hex (1 + Code mod 16);
            end if;
         end;
      end loop;

      if Last = 0 or else Needs_Dollar_Prefix_Guard (Buffer (1)) then
         return "$n_" & Buffer (1 .. Last);
      end if;

      return "$" & Buffer (1 .. Last);
   end Dollar_Name;

   function Emit_Wat
     (The_Module : Lovelace.Lir.Modules.Module; Strategy : Memory.Memory_Strategy := Memory.Arena)
      return Wat_Emit_Result
   is
      Lowered : constant Lowering.Lower_Result := Lowering.Lower (The_Module, Strategy);
   begin
      case Lowered.Ok is
         when False =>
            return (Ok => False, Error => Lowered.Error);

         when True  =>
            return Emit_Wat (Lowered.The_Model);
      end case;
   end Emit_Wat;

   function Emit_Wat (The_Model : Model.Component_Model) return Wat_Emit_Result is
   begin
      return
        (Ok       => True,
         Wat_Text => Ada.Strings.Unbounded.To_Unbounded_String (To_Wat (The_Model)),
         Wit_Text => Ada.Strings.Unbounded.To_Unbounded_String (Wit.To_Wit (The_Model)));
   end Emit_Wat;

   function Function_Text (The_Model : Model.Component_Model; Func_Index : Positive) return String is
      Buffer       : Ada.Strings.Unbounded.Unbounded_String;
      The_Function : constant Model.Core_Function := Get_Function (The_Model, Func_Index);
   begin
      Ada.Strings.Unbounded.Append (Buffer, "    (func " & Wat_Func_Id (The_Model, Func_Index));

      if Model.Length (The_Function.Parameter_Types) > 0 then
         Ada.Strings.Unbounded.Append (Buffer, " (param");
         for Parameter_Index in 1 .. Model.Length (The_Function.Parameter_Types) loop
            Ada.Strings.Unbounded.Append
              (Buffer, " " & Core_Value_Type_Name (Model.Element (The_Function.Parameter_Types, Parameter_Index)));
         end loop;
         Ada.Strings.Unbounded.Append (Buffer, ")");
      end if;

      if Model.Length (The_Function.Result_Types) > 0 then
         Ada.Strings.Unbounded.Append (Buffer, " (result");
         for Result_Index in 1 .. Model.Length (The_Function.Result_Types) loop
            Ada.Strings.Unbounded.Append
              (Buffer, " " & Core_Value_Type_Name (Model.Element (The_Function.Result_Types, Result_Index)));
         end loop;
         Ada.Strings.Unbounded.Append (Buffer, ")");
      end if;

      Ada.Strings.Unbounded.Append (Buffer, ASCII.LF);
      Ada.Strings.Unbounded.Append (Buffer, Locals_Text (The_Function));

      for Instr_Index in 1 .. Model.Length (The_Function.Instructions) loop
         Ada.Strings.Unbounded.Append
           (Buffer, Instruction_Text (The_Model, Model.Element (The_Function.Instructions, Instr_Index)));
      end loop;

      Ada.Strings.Unbounded.Append (Buffer, "    )" & ASCII.LF);
      return Ada.Strings.Unbounded.To_String (Buffer);
   end Function_Text;

   function Global_Text (The_Global : Model.Core_Global) return String is
      use type Model.Core_Value_Type;

      Mutable_Text : constant String :=
        (if The_Global.Mutable
         then "(mut " & Core_Value_Type_Name (The_Global.Value_Type) & ")"
         else Core_Value_Type_Name (The_Global.Value_Type));
      Initial_Text : constant String :=
        (if The_Global.Value_Type = Model.I64
         then
           "(i64.const "
           & Ada.Strings.Fixed.Trim (Interfaces.Integer_64'Image (The_Global.Initial_I64), Ada.Strings.Left)
           & ")"
         else
           "(i32.const "
           & Ada.Strings.Fixed.Trim (Interfaces.Integer_32'Image (The_Global.Initial_I32), Ada.Strings.Left)
           & ")");
   begin
      return
        "    (global "
        & Dollar_Name (Ada.Strings.Unbounded.To_String (The_Global.Name))
        & " "
        & Mutable_Text
        & " "
        & Initial_Text
        & ")";
   end Global_Text;

   function Hex_Digits_Of (Value : Interfaces.Unsigned_64; Count : Positive) return String is
      use type Interfaces.Unsigned_64;

      Hex     : constant String := "0123456789abcdef";
      Result  : String (1 .. Count);
      Scratch : Interfaces.Unsigned_64 := Value;
   begin
      for Position in reverse Result'Range loop
         Result (Position) := Hex (Natural (Scratch and 16#F#) + 1);
         Scratch := Interfaces.Shift_Right (Scratch, 4);
      end loop;
      return Result;
   end Hex_Digits_Of;

   function Hex_Float (Bits : Interfaces.Unsigned_64; Exponent_Bits : Positive; Fraction_Bits : Positive) return String
   is
      use type Interfaces.Unsigned_64;

      Fraction_Mask : constant Interfaces.Unsigned_64 := Interfaces.Shift_Left (1, Fraction_Bits) - 1;
      Exponent_Max  : constant Interfaces.Unsigned_64 := Interfaces.Shift_Left (1, Exponent_Bits) - 1;
      Fraction      : constant Interfaces.Unsigned_64 := Bits and Fraction_Mask;
      Exponent      : constant Interfaces.Unsigned_64 := Interfaces.Shift_Right (Bits, Fraction_Bits) and Exponent_Max;
      Negative      : constant Boolean := (Interfaces.Shift_Right (Bits, Exponent_Bits + Fraction_Bits) and 1) = 1;
      Sign          : constant String := (if Negative then "-" else "");
      Bias          : constant Integer := 2**(Exponent_Bits - 1) - 1;
      Digit_Count   : constant Positive := (Fraction_Bits + 3) / 4;
      Digits_Text   : constant String :=
        Hex_Digits_Of (Interfaces.Shift_Left (Fraction, Digit_Count * 4 - Fraction_Bits), Digit_Count);
      Power         : constant Integer := (if Exponent = 0 then 1 - Bias else Integer (Exponent) - Bias);
      Power_Text    : constant String := (if Power >= 0 then "+" else "-") & Image_Without_Leading_Space (abs Power);
   begin
      if Exponent = Exponent_Max then
         return Sign & (if Fraction = 0 then "inf" else "nan:0x" & Hex_Digits_Of (Fraction, Digit_Count));
      elsif Exponent = 0 and then Fraction = 0 then
         return Sign & "0x0p+0";
      elsif Exponent = 0 then
         return Sign & "0x0." & Digits_Text & "p" & Power_Text;
      end if;
      return Sign & "0x1." & Digits_Text & "p" & Power_Text;
   end Hex_Float;

   function Image_Without_Leading_Space (Value : Integer) return String is
      Raw : constant String := Integer'Image (Value);
   begin
      if Raw'Length > 0 and then Raw (Raw'First) = ' ' then
         return Raw (Raw'First + 1 .. Raw'Last);
      end if;

      return Raw;
   end Image_Without_Leading_Space;

   function Import_Name (Import_Index : Natural) return String is
   begin
      case Import_Index is
         when Model.Stream_New_Import_Index           =>
            return "$stream-new";

         when Model.Stream_Write_Import_Index         =>
            return "$stream-write";

         when Model.Stream_Drop_Writable_Import_Index =>
            return "$stream-drop-writable";

         when Model.Future_Read_Import_Index          =>
            return "$future-read";

         when Model.Future_Drop_Readable_Import_Index =>
            return "$future-drop-readable";

         when Model.Write_Via_Stream_Import_Index     =>
            return "$write-via-stream";

         when others                                  =>
            return "$import-" & Image_Without_Leading_Space (Import_Index);
      end case;
   end Import_Name;

   function Instruction_Text (The_Model : Model.Component_Model; Item : Model.Core_Instruction) return String is
      Indent : constant String := "      ";
      Name   : constant String := Mnemonic_Name (Item.Kind);
   begin
      case Item.Kind is
         when Model.Call_Function
            | Model.Call_Import
            | Model.I32_Constant
            | Model.I64_Constant
            | Model.F32_Constant
            | Model.F64_Constant
            | Model.Local_Get
            | Model.Local_Set
            | Model.Br
            | Model.Br_If
            | Model.Global_Get
            | Model.Global_Set =>
            return Indent & Name & " " & Operand_Text (The_Model, Item) & ASCII.LF;

         when others           =>
            return Indent & Name & ASCII.LF;
      end case;
   end Instruction_Text;

   function Is_Wat_Id_Char (Byte : Character) return Boolean is
   begin
      case Byte is
         when 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '-' | '$' =>
            return True;

         when others                                                 =>
            return False;
      end case;
   end Is_Wat_Id_Char;

   function Locals_Text (The_Function : Model.Core_Function) return String is
      Buffer : Ada.Strings.Unbounded.Unbounded_String;
   begin
      if Model.Length (The_Function.Local_Types) = 0 then
         return "";
      end if;

      Ada.Strings.Unbounded.Append (Buffer, "      (local");

      for Local_Index in 1 .. Model.Length (The_Function.Local_Types) loop
         Ada.Strings.Unbounded.Append
           (Buffer, " " & Core_Value_Type_Name (Model.Element (The_Function.Local_Types, Local_Index)));
      end loop;

      Ada.Strings.Unbounded.Append (Buffer, ")" & ASCII.LF);
      return Ada.Strings.Unbounded.To_String (Buffer);
   end Locals_Text;

   function Memory_Text (The_Model : Model.Component_Model) return String is
      Limits : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Ada.Strings.Unbounded.Append (Limits, "i64 ");
      Ada.Strings.Unbounded.Append (Limits, Unsigned_64_Image (Memory_Minimum_Pages (The_Model)));
      if Memory_Has_Maximum (The_Model) or else Memory_Is_Shared (The_Model) then
         Ada.Strings.Unbounded.Append (Limits, " ");
         if Memory_Has_Maximum (The_Model) then
            Ada.Strings.Unbounded.Append (Limits, Unsigned_64_Image (Memory_Maximum_Pages (The_Model)));
         else
            Ada.Strings.Unbounded.Append (Limits, Unsigned_64_Image (Memory_Minimum_Pages (The_Model)));
         end if;
      end if;
      if Memory_Is_Shared (The_Model) then
         Ada.Strings.Unbounded.Append (Limits, " shared");
      end if;
      return "    (memory (export ""memory"") " & Unbounded_Text (Limits) & ")";
   end Memory_Text;

   function Mnemonic_Name (Kind : Model.Core_Instruction_Kind) return String is
   begin
      return Mnemonic_Strings.To_String (Mnemonic_Table (Kind));
   end Mnemonic_Name;

   function Name_Count (The_Model : Model.Component_Model; Name : String) return Natural is
      Total : Natural := 0;
   begin
      for Index in 1 .. Function_Count (The_Model) loop
         declare
            The_Function : constant Model.Core_Function := Get_Function (The_Model, Index);
            Func_Name    : constant String := Unbounded_Text (The_Function.Name);
         begin
            if Func_Name = Name then
               Total := Total + 1;
            end if;
         end;
      end loop;
      return Total;
   end Name_Count;

   function Needs_Dollar_Prefix_Guard (First : Character) return Boolean is
   begin
      return First in '0' .. '9' or else First = '-';
   end Needs_Dollar_Prefix_Guard;

   function Operand_Text (The_Model : Model.Component_Model; Item : Model.Core_Instruction) return String is
   begin
      case Item.Kind is
         when Model.Call_Function                 =>
            return Wat_Func_Id (The_Model, Item.Target_Index);

         when Model.Call_Import                   =>
            return Import_Name (Item.Import_Index);

         when Model.I32_Constant                  =>
            return Image_Without_Leading_Space (Integer (Item.Value));

         when Model.I64_Constant                  =>
            declare
               Raw : constant String := Interfaces.Integer_64'Image (Item.Value_I64);
            begin
               --  Integer_64'Image always puts a leading space on non-negative values.
               return Ada.Strings.Fixed.Trim (Raw, Ada.Strings.Left);
            end;

         when Model.F32_Constant                  =>
            return Hex_Float (Interfaces.Unsigned_64 (Item.Value_F32_Bits), Exponent_Bits => 8, Fraction_Bits => 23);

         when Model.F64_Constant                  =>
            return Hex_Float (Item.Value_F64_Bits, Exponent_Bits => 11, Fraction_Bits => 52);

         when Model.Local_Get | Model.Local_Set   =>
            return Image_Without_Leading_Space (Item.Local_Index);

         when Model.Br | Model.Br_If              =>
            return Image_Without_Leading_Space (Item.Label_Depth);

         when Model.Global_Get | Model.Global_Set =>
            return Image_Without_Leading_Space (Item.Global_Index);

         when others                              =>
            return "";
      end case;
   end Operand_Text;

   function To_Wat (The_Model : Model.Component_Model) return String is
      Stdout : constant Boolean := Model.Has_Wasi_Stdout (The_Model);
      Buffer : Ada.Strings.Unbounded.Unbounded_String;
      Bases  : constant Component_Bases := Component_Bases_For (Stdout);
      Layout : constant Export_Type_Layout := Assign_Export_Types (The_Model, Bases.Type_Base);
   begin
      Append_Line
        (Buffer,
         "(component $" & Names.Component_Identity (Model.Module_Name (The_Model), Model.Module_Version (The_Model)));
      Append_Core_Instances (Buffer, The_Model, Stdout);
      Append_Alias_Section (Buffer, The_Model, Stdout);
      Append_Type_Section (Buffer, Layout, Bases.Type_Base);
      Append_Lifted_Exports (Buffer, The_Model, Layout, Bases);
      Append_Dependency_Sections (Buffer, The_Model);
      Ada.Strings.Unbounded.Append (Buffer, ")" & ASCII.LF);
      return Ada.Strings.Unbounded.To_String (Buffer);
   end To_Wat;

   function Unsigned_64_Image (Value : Interfaces.Unsigned_64) return String is
      Raw : constant String := Interfaces.Unsigned_64'Image (Value);
   begin
      return Ada.Strings.Fixed.Trim (Raw, Ada.Strings.Left);
   end Unsigned_64_Image;

   function Wat_Func_Id (The_Model : Model.Component_Model; Func_Index : Positive) return String is
      The_Function : constant Model.Core_Function := Get_Function (The_Model, Func_Index);
      Func_Name    : constant String := Unbounded_Text (The_Function.Name);
      Base         : constant String := Dollar_Name (Func_Name);
   begin
      if Name_Count (The_Model, Func_Name) > 1 then
         return Base & "_" & Image_Without_Leading_Space (Func_Index);
      end if;
      return Base;
   end Wat_Func_Id;

end Lovelace.Compiler.Backend.Wat;
