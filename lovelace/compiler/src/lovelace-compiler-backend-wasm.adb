with Ada.Strings.Unbounded;
with Interfaces;

with Lovelace.Compiler.Backend.Leb128;
with Lovelace.Compiler.Backend.Lowering;
with Lovelace.Compiler.Backend.Names;
with Lovelace.Compiler.Backend.Wit;

package body Lovelace.Compiler.Backend.Wasm is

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

   procedure Append_Name (Sequence : in out Byte_Sequence; Name : String);
   --  Length-prefixed UTF-8 name (core:name / externname bytes).

   procedure Append_Section
     (Sequence : in out Byte_Sequence; Section_Id : Interfaces.Unsigned_8; Contents : Byte_Sequence);
   --  Component/core style section: id, size, contents.

   function Core_Func_Alias_Index (The_Model : Model.Component_Model; Core_Function_Index : Positive) return Natural;
   --  0-based alias index among Core_Exported functions.

   function Core_Value_Type_Byte (The_Type : Model.Core_Value_Type) return Interfaces.Unsigned_8;
   --  Core WASM valtype encoding byte for The_Type.

   type Byte_Array is array (Positive range <>) of Interfaces.Unsigned_8;

   procedure Append_Raw (Sequence : in out Byte_Sequence; Bytes : Byte_Array);
   --  Append each byte of Bytes in order.

   procedure Append_Signed_64 (Sequence : in out Byte_Sequence; Value : Interfaces.Integer_64);
   --  Signed LEB128 for an i64 immediate.

   procedure Append_Little_Endian (Sequence : in out Byte_Sequence; Value : Interfaces.Unsigned_64; Count : Positive);
   --  Append the low Count bytes of Value, least significant first (f32 / f64 const immediates).

   Opcode_Of : constant array (Model.Core_Instruction_Kind) of Interfaces.Unsigned_8 :=
     [Model.Call_Function          => 16#10#,
      Model.Call_Import            => 16#10#,
      Model.I32_Constant           => 16#41#,
      Model.I64_Constant           => 16#42#,
      Model.F32_Constant           => 16#43#,
      Model.F64_Constant           => 16#44#,
      Model.Local_Get              => 16#20#,
      Model.Local_Set              => 16#21#,
      Model.I32_Add                => 16#6A#,
      Model.I32_Sub                => 16#6B#,
      Model.I32_Mul                => 16#6C#,
      Model.I32_Div_S              => 16#6D#,
      Model.I32_Div_U              => 16#6E#,
      Model.I32_Rem_S              => 16#6F#,
      Model.I32_Rem_U              => 16#70#,
      Model.I32_And                => 16#71#,
      Model.I32_Or                 => 16#72#,
      Model.I32_Eqz                => 16#45#,
      Model.I32_Eq                 => 16#46#,
      Model.I32_Ne                 => 16#47#,
      Model.I32_Lt_S               => 16#48#,
      Model.I32_Lt_U               => 16#49#,
      Model.I32_Gt_S               => 16#4A#,
      Model.I32_Gt_U               => 16#4B#,
      Model.I32_Le_S               => 16#4C#,
      Model.I32_Le_U               => 16#4D#,
      Model.I32_Ge_S               => 16#4E#,
      Model.I32_Ge_U               => 16#4F#,
      Model.I32_Extend8_S          => 16#C0#,
      Model.I32_Extend16_S         => 16#C1#,
      Model.I32_Store8             => 16#3A#,
      Model.I32_Load8_U            => 16#2D#,
      Model.I32_Load               => 16#28#,
      Model.I32_Store              => 16#36#,
      Model.I32_Wrap_I64           => 16#A7#,
      Model.I64_Add                => 16#7C#,
      Model.I64_Sub                => 16#7D#,
      Model.I64_Mul                => 16#7E#,
      Model.I64_Div_S              => 16#7F#,
      Model.I64_Div_U              => 16#80#,
      Model.I64_Rem_S              => 16#81#,
      Model.I64_Rem_U              => 16#82#,
      Model.I64_And                => 16#83#,
      Model.I64_Xor                => 16#85#,
      Model.I64_Eqz                => 16#50#,
      Model.I64_Eq                 => 16#51#,
      Model.I64_Ne                 => 16#52#,
      Model.I64_Lt_S               => 16#53#,
      Model.I64_Lt_U               => 16#54#,
      Model.I64_Gt_S               => 16#55#,
      Model.I64_Gt_U               => 16#56#,
      Model.I64_Le_S               => 16#57#,
      Model.I64_Le_U               => 16#58#,
      Model.I64_Ge_S               => 16#59#,
      Model.I64_Ge_U               => 16#5A#,
      Model.I64_Clz                => 16#79#,
      Model.I64_Shl                => 16#86#,
      Model.I64_Shr_U              => 16#88#,
      Model.I64_Extend_I32_S       => 16#AC#,
      Model.I64_Extend_I32_U       => 16#AD#,
      Model.I64_Load               => 16#29#,
      Model.I64_Store              => 16#37#,
      Model.F32_Add                => 16#92#,
      Model.F32_Sub                => 16#93#,
      Model.F32_Mul                => 16#94#,
      Model.F32_Div                => 16#95#,
      Model.F32_Eq                 => 16#5B#,
      Model.F32_Ne                 => 16#5C#,
      Model.F32_Lt                 => 16#5D#,
      Model.F32_Gt                 => 16#5E#,
      Model.F32_Le                 => 16#5F#,
      Model.F32_Ge                 => 16#60#,
      Model.F32_Load               => 16#2A#,
      Model.F32_Store              => 16#38#,
      Model.F64_Add                => 16#A0#,
      Model.F64_Sub                => 16#A1#,
      Model.F64_Mul                => 16#A2#,
      Model.F64_Div                => 16#A3#,
      Model.F64_Eq                 => 16#61#,
      Model.F64_Ne                 => 16#62#,
      Model.F64_Lt                 => 16#63#,
      Model.F64_Gt                 => 16#64#,
      Model.F64_Le                 => 16#65#,
      Model.F64_Ge                 => 16#66#,
      Model.F64_Load               => 16#2B#,
      Model.F64_Store              => 16#39#,
      Model.F32_Convert_I32_S      => 16#B2#,
      Model.F32_Convert_I32_U      => 16#B3#,
      Model.F32_Convert_I64_S      => 16#B4#,
      Model.F32_Convert_I64_U      => 16#B5#,
      Model.F64_Convert_I32_S      => 16#B7#,
      Model.F64_Convert_I32_U      => 16#B8#,
      Model.F64_Convert_I64_S      => 16#B9#,
      Model.F64_Convert_I64_U      => 16#BA#,
      Model.I32_Trunc_F32_S        => 16#A8#,
      Model.I32_Trunc_F32_U        => 16#A9#,
      Model.I32_Trunc_F64_S        => 16#AA#,
      Model.I32_Trunc_F64_U        => 16#AB#,
      Model.I64_Trunc_F32_S        => 16#AE#,
      Model.I64_Trunc_F32_U        => 16#AF#,
      Model.I64_Trunc_F64_S        => 16#B0#,
      Model.I64_Trunc_F64_U        => 16#B1#,
      Model.F32_Demote_F64         => 16#B6#,
      Model.F64_Promote_F32        => 16#BB#,
      Model.Unreachable            => 16#00#,
      Model.If_Empty               => 16#04#,
      Model.If_I32                 => 16#04#,
      Model.If_I64                 => 16#04#,
      Model.If_F32                 => 16#04#,
      Model.If_F64                 => 16#04#,
      Model.Else_Op                => 16#05#,
      Model.End_Op                 => 16#0B#,
      Model.Block_Empty            => 16#02#,
      Model.Loop_Empty             => 16#03#,
      Model.Br                     => 16#0C#,
      Model.Br_If                  => 16#0D#,
      Model.Drop                   => 16#1A#,
      Model.Global_Get             => 16#23#,
      Model.Global_Set             => 16#24#,
      Model.Memory_Size            => 16#3F#,
      Model.Memory_Grow            => 16#40#,
      Model.Memory_Fill            => 16#FC#,
      Model.Memory_Copy            => 16#FC#,
      Model.I32_Atomic_Load        => 16#FE#,
      Model.I32_Atomic_Store       => 16#FE#,
      Model.I32_Atomic_Rmw_Cmpxchg => 16#FE#,
      Model.I64_Atomic_Load        => 16#FE#,
      Model.I64_Atomic_Store       => 16#FE#];
   --  Leading opcode byte per instruction kind; immediates are appended separately.

   procedure Append_Operand
     (Sequence : in out Byte_Sequence; The_Model : Model.Component_Model; Item : Model.Core_Instruction);
   --  LEB128 immediate for call, const, local, branch and global instructions (after the opcode byte).

   procedure Append_Memory_Argument
     (Sequence : in out Byte_Sequence; The_Model : Model.Component_Model; Alignment : Natural);
   --  Memarg: alignment hint and offset 0 (u64 LEB when guest memory is wasm64).

   function Core_Global_Contents (The_Model : Model.Component_Model) return Byte_Sequence;
   --  Global section contents for guest globals.

   function Core_Memory_Contents (The_Model : Model.Component_Model) return Byte_Sequence;
   --  Memory section contents for guest wasm64 memory.

   function Core_Name_Contents (The_Model : Model.Component_Model; Function_Base : Natural) return Byte_Sequence;
   --  Custom core name section storing canonical UTF-8 function names.

   procedure Append_Atomic_Memory_Instruction
     (Sequence : in out Byte_Sequence; The_Model : Model.Component_Model; Item : Model.Core_Instruction);
   --  Encode atomic load/store/cmpxchg immediates for Item.

   procedure Append_Block_Type (Sequence : in out Byte_Sequence; Kind : Model.Core_Instruction_Kind);
   --  Encode the blocktype immediate for structured control Kind.

   procedure Append_Bulk_Memory_Instruction (Sequence : in out Byte_Sequence; Kind : Model.Core_Instruction_Kind);
   --  Encode memory.size / grow / fill / copy immediates for Kind.

   procedure Append_Float_Constant (Sequence : in out Byte_Sequence; Item : Model.Core_Instruction);
   --  Encode an f32 or f64 constant payload.

   procedure Append_Instruction
     (Sequence : in out Byte_Sequence; The_Model : Model.Component_Model; Item : Model.Core_Instruction);
   --  Encode one core instruction.

   procedure Append_Load_Store_Instruction
     (Sequence : in out Byte_Sequence; The_Model : Model.Component_Model; Kind : Model.Core_Instruction_Kind);
   --  Encode the memarg for a load or store Kind.

   procedure Append_Locals (Sequence : in out Byte_Sequence; The_Function : Model.Core_Function);
   --  Local declarations vector (grouped by consecutive equal type).

   function Encode_Libc_Module return Byte_Sequence;
   --  Core module importing guest memory and cabi_realloc.

   function Encode_Linker_Module return Byte_Sequence;
   --  Core module that fills the stream trampoline table.

   function Encode_Tables_Module return Byte_Sequence;
   --  Core module exporting a 6-slot funcref table.

   function Encode_Trampoline_Module return Byte_Sequence;
   --  Core module whose exports call_indirect through the shared table.

   function Encode_Component (The_Model : Model.Component_Model) return Byte_Sequence;
   --  Full component binary for The_Model.

   function Encode_Core_Module (The_Model : Model.Component_Model) return Byte_Sequence;
   --  Nested core module binary for The_Model.

   type Component_Bases is record
      Type_Base           : Natural;
      Core_Func_Base      : Natural;
      Lifted_Func_Base    : Natural;
      Instance_Base       : Natural;
      Guest_Core_Instance : Natural;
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
     (Component_Bytes : in out Byte_Sequence; The_Model : Model.Component_Model; Guest_Core_Instance : Natural);
   --  Alias section for every Core_Exported guest function (omitted when there are none).

   procedure Append_Canon_Lifts
     (Component_Bytes : in out Byte_Sequence;
      The_Model       : Model.Component_Model;
      Layout          : Export_Type_Layout;
      Core_Func_Base  : Natural);
   --  Canon lift section, one lift per lifted export.

   procedure Append_Component_Header (Component_Bytes : in out Byte_Sequence);
   --  Component preamble: magic, version and layer.

   procedure Append_Component_Name_Section (Component_Bytes : in out Byte_Sequence; The_Model : Model.Component_Model);
   --  Custom "component-name" section.

   procedure Append_Core_Function_Type (Contents : in out Byte_Sequence; The_Function : Model.Core_Function);
   --  One core functype entry for The_Function.

   procedure Append_Core_Instances
     (Component_Bytes : in out Byte_Sequence; Core_Module : Byte_Sequence; Stdout : Boolean);
   --  Core module(s), their instances and (with stdout) the prelude of types, imports and builtins.

   procedure Append_Dependency_Sections (Component_Bytes : in out Byte_Sequence; The_Model : Model.Component_Model);
   --  One "lovelace-dependency" custom section per dependency.

   procedure Append_Export_Section
     (Component_Bytes : in out Byte_Sequence; The_Model : Model.Component_Model; Bases : Component_Bases);
   --  Component export section for lifted exports.

   procedure Append_Import_Func (Contents : in out Byte_Sequence; Field : String; Type_Index : Natural);
   --  Append a core function import from module "" named Field.

   procedure Append_Lifted_Exports
     (Component_Bytes : in out Byte_Sequence;
      The_Model       : Model.Component_Model;
      Layout          : Export_Type_Layout;
      Bases           : Component_Bases);
   --  Canon lifts, result instances and exports (omitted when there are no exports).

   procedure Append_Result_Instances
     (Component_Bytes : in out Byte_Sequence; The_Model : Model.Component_Model; Lifted_Func_Base : Natural);
   --  Instance bundles ("run") for exports that return a result.

   procedure Append_Stdout_Functypes (Type_Contents : in out Byte_Sequence);
   --  Core functypes of the six stdout imports.

   procedure Append_Stdout_Guest_Instances (Component_Bytes : in out Byte_Sequence; Core_Module : Byte_Sequence);
   --  Guest core module plus the import bundle and guest core instances.

   procedure Append_Stdout_Imports (Component_Bytes : in out Byte_Sequence);
   --  Stdout prelude: wasi:cli/types and wasi:cli/stdout types and imports.

   procedure Append_Stdout_Libc (Component_Bytes : in out Byte_Sequence);
   --  Stdout libc: import guest memory and cabi_realloc, re-export both.

   procedure Append_Stdout_Linker (Component_Bytes : in out Byte_Sequence);
   --  Fill the stream trampoline table with the canon builtins.

   procedure Append_Stdout_Streams (Component_Bytes : in out Byte_Sequence);
   --  Stdout prelude: stream/future types and canon builtins.

   procedure Append_Stdout_Tables (Component_Bytes : in out Byte_Sequence);
   --  Empty funcref table shared by the trampoline and linker modules.

   procedure Append_Stdout_Trampoline (Component_Bytes : in out Byte_Sequence);
   --  Guest-facing stream imports that call_indirect through the shared table.

   procedure Append_Type_Section
     (Component_Bytes : in out Byte_Sequence; Layout : Export_Type_Layout; Type_Base : Natural);
   --  Component type section for the allocated export functypes (omitted when none).

   function Assign_Export_Types (The_Model : Model.Component_Model; Type_Base : Natural) return Export_Type_Layout;
   --  Allocate unit / result type indices for the lifted exports, starting at Type_Base.

   function Component_Bases_For (Stdout : Boolean) return Component_Bases;
   --  Index bases with or without the stdout prelude.

   function Core_Code_Contents (The_Model : Model.Component_Model) return Byte_Sequence;
   --  Core code section contents.

   function Core_Export_Contents (The_Model : Model.Component_Model; Function_Base : Natural) return Byte_Sequence;
   --  Core export section contents.

   function Core_Export_Count (The_Model : Model.Component_Model) return Natural;
   --  Number of Core_Exported functions, plus guest memory when present.

   function Core_Function_Contents (Function_Count : Natural; Function_Base : Natural) return Byte_Sequence;
   --  Core function section contents (type indices).

   function Core_Import_Contents (Function_Base : Natural) return Byte_Sequence;
   --  Core import section contents for the stdout imports.

   function Core_Type_Contents
     (The_Model : Model.Component_Model; Stdout : Boolean; Function_Base : Natural) return Byte_Sequence;
   --  Core type section contents: stdout import functypes then one per function.

   function Result_Export_Count (The_Model : Model.Component_Model) return Natural;
   --  Number of lifted exports that return a result.

   procedure Append_Alias_Section
     (Component_Bytes : in out Byte_Sequence; The_Model : Model.Component_Model; Guest_Core_Instance : Natural)
   is
      Alias_Count : Natural := 0;
      Contents    : Byte_Sequence := Empty_Bytes;
   begin
      for Func_Index in 1 .. Model.Function_Count (The_Model) loop
         declare
            The_Function : constant Model.Core_Function := Get_Function (The_Model, Func_Index);
         begin
            if The_Function.Core_Exported then
               Alias_Count := Alias_Count + 1;
            end if;
         end;
      end loop;

      if Alias_Count > 0 then
         Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Alias_Count));

         for Func_Index in 1 .. Model.Function_Count (The_Model) loop
            declare
               The_Function : constant Model.Core_Function := Get_Function (The_Model, Func_Index);
            begin
               if The_Function.Core_Exported then
                  Append_Raw (Contents, [16#00#, 16#00#, 16#01#]); -- core sort, func, alias core export
                  Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Guest_Core_Instance));
                  Append_Name (Contents, Ada.Strings.Unbounded.To_String (The_Function.Name));
               end if;
            end;
         end loop;

         Append_Section (Component_Bytes, 6, Contents);
      end if;
   end Append_Alias_Section;

   procedure Append_Atomic_Memory_Instruction
     (Sequence : in out Byte_Sequence; The_Model : Model.Component_Model; Item : Model.Core_Instruction) is
   begin
      case Item.Kind is
         when Model.I32_Atomic_Load        =>
            Leb128.Append_Unsigned (Sequence, 16#10#);
            Append_Memory_Argument (Sequence, The_Model, Alignment => 2);

         when Model.I32_Atomic_Store       =>
            Leb128.Append_Unsigned (Sequence, 16#17#);
            Append_Memory_Argument (Sequence, The_Model, Alignment => 2);

         when Model.I32_Atomic_Rmw_Cmpxchg =>
            Leb128.Append_Unsigned (Sequence, 16#48#);
            Append_Memory_Argument (Sequence, The_Model, Alignment => 2);

         when Model.I64_Atomic_Load        =>
            Leb128.Append_Unsigned (Sequence, 16#11#);
            Append_Memory_Argument (Sequence, The_Model, Alignment => 3);

         when Model.I64_Atomic_Store       =>
            Leb128.Append_Unsigned (Sequence, 16#18#);
            Append_Memory_Argument (Sequence, The_Model, Alignment => 3);

         when others                       =>
            null;
      end case;
   end Append_Atomic_Memory_Instruction;

   procedure Append_Block_Type (Sequence : in out Byte_Sequence; Kind : Model.Core_Instruction_Kind) is
   begin
      case Kind is
         when Model.If_Empty | Model.Block_Empty | Model.Loop_Empty =>
            Append (Sequence, 16#40#); -- empty blocktype

         when Model.If_I32                                          =>
            Append (Sequence, 16#7F#); -- blocktype: single i32 result

         when Model.If_F32                                          =>
            Append (Sequence, 16#7D#); -- blocktype: single f32 result

         when Model.If_F64                                          =>
            Append (Sequence, 16#7C#); -- blocktype: single f64 result

         when Model.If_I64                                          =>
            Append (Sequence, 16#7E#); -- blocktype: single i64 result

         when others                                                =>
            null;
      end case;
   end Append_Block_Type;

   procedure Append_Bulk_Memory_Instruction (Sequence : in out Byte_Sequence; Kind : Model.Core_Instruction_Kind) is
   begin
      case Kind is
         when Model.Memory_Size | Model.Memory_Grow =>
            Append (Sequence, 0); -- memory index 0

         when Model.Memory_Fill                     =>
            Leb128.Append_Unsigned (Sequence, 16#0B#);
            Append (Sequence, 0);

         when Model.Memory_Copy                     =>
            Leb128.Append_Unsigned (Sequence, 16#0A#);
            Append (Sequence, 0);
            Append (Sequence, 0);

         when others                                =>
            null;
      end case;
   end Append_Bulk_Memory_Instruction;

   procedure Append_Canon_Lifts
     (Component_Bytes : in out Byte_Sequence;
      The_Model       : Model.Component_Model;
      Layout          : Export_Type_Layout;
      Core_Func_Base  : Natural)
   is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Model.Export_Count (The_Model)));

      for Export_Index in 1 .. Model.Export_Count (The_Model) loop
         declare
            The_Export  : constant Model.Lifted_Export := Get_Export (The_Model, Export_Index);
            Alias_Index : constant Natural := Core_Func_Alias_Index (The_Model, The_Export.Core_Function_Index);
            Type_Index  : constant Natural :=
              Natural (if The_Export.Returns_Result then Layout.Result_Functype_Index else Layout.Unit_Type_Index);
         begin
            Append_Raw (Contents, [16#00#, 16#00#]); -- lift, core func sort
            Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Alias_Index + Core_Func_Base));
            Leb128.Append_Unsigned (Contents, 0); -- empty opts
            Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Type_Index));
         end;
      end loop;

      Append_Section (Component_Bytes, 8, Contents);
   end Append_Canon_Lifts;

   procedure Append_Component_Header (Component_Bytes : in out Byte_Sequence) is
   begin
      Append_Raw (Component_Bytes, [16#00#, 16#61#, 16#73#, 16#6D#, 16#0D#, 16#00#, 16#01#, 16#00#]);
   end Append_Component_Header;

   procedure Append_Component_Name_Section (Component_Bytes : in out Byte_Sequence; The_Model : Model.Component_Model)
   is
      Identity   : constant String :=
        Names.Component_Identity (Model.Module_Name (The_Model), Model.Module_Version (The_Model));
      Payload    : Byte_Sequence := Empty_Bytes;
      Contents   : Byte_Sequence := Empty_Bytes;
      Name_Bytes : Byte_Sequence := Empty_Bytes;
   begin
      --  Custom "component-name" section (same shape wasm-tools emits for
      --  `(component $lovelace:name@version)`): subsection 0 + sized name.
      Append (Payload, 16#00#);
      Append_Name (Name_Bytes, Identity);
      Leb128.Append_Unsigned (Payload, Interfaces.Unsigned_32 (Length (Name_Bytes)));
      Append_Bytes (Payload, Name_Bytes);
      Append_Name (Contents, "component-name");
      Append_Bytes (Contents, Payload);
      Append_Section (Component_Bytes, 0, Contents);
   end Append_Component_Name_Section;

   procedure Append_Core_Function_Type (Contents : in out Byte_Sequence; The_Function : Model.Core_Function) is
   begin
      Append (Contents, 16#60#);
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Model.Length (The_Function.Parameter_Types)));

      for Parameter_Index in 1 .. Model.Length (The_Function.Parameter_Types) loop
         Append (Contents, Core_Value_Type_Byte (Model.Element (The_Function.Parameter_Types, Parameter_Index)));
      end loop;

      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Model.Length (The_Function.Result_Types)));

      for Result_Index in 1 .. Model.Length (The_Function.Result_Types) loop
         Append (Contents, Core_Value_Type_Byte (Model.Element (The_Function.Result_Types, Result_Index)));
      end loop;
   end Append_Core_Function_Type;

   procedure Append_Core_Instances
     (Component_Bytes : in out Byte_Sequence; Core_Module : Byte_Sequence; Stdout : Boolean)
   is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      if Stdout then
         Append_Stdout_Imports (Component_Bytes);
         Append_Stdout_Tables (Component_Bytes);
         Append_Stdout_Trampoline (Component_Bytes);
         Append_Stdout_Guest_Instances (Component_Bytes, Core_Module);
         Append_Stdout_Streams (Component_Bytes);
         Append_Stdout_Linker (Component_Bytes);
         Append_Stdout_Libc (Component_Bytes);
      else
         Append_Section (Component_Bytes, 1, Core_Module);

         --  core instance: instantiate module 0 with no args
         Append_Raw (Contents, [1, 16#00#, 0, 0]);
         Append_Section (Component_Bytes, 2, Contents);
      end if;
   end Append_Core_Instances;

   procedure Append_Dependency_Sections (Component_Bytes : in out Byte_Sequence; The_Model : Model.Component_Model) is
   begin
      for Dependency_Index in 1 .. Model.Dependency_Count (The_Model) loop
         declare
            Dep      : constant Model.Dependency := Model.Get_Dependency (The_Model, Dependency_Index);
            Identity : constant String :=
              Names.Component_Identity
                (Ada.Strings.Unbounded.To_String (Dep.Name), Ada.Strings.Unbounded.To_String (Dep.Version));
            Contents : Byte_Sequence := Empty_Bytes;
         begin
            Append_Name (Contents, "lovelace-dependency");
            for Index in Identity'Range loop
               Append (Contents, Interfaces.Unsigned_8 (Character'Pos (Identity (Index))));
            end loop;
            Append_Section (Component_Bytes, 0, Contents);
         end;
      end loop;
   end Append_Dependency_Sections;

   procedure Append_Export_Section
     (Component_Bytes : in out Byte_Sequence; The_Model : Model.Component_Model; Bases : Component_Bases)
   is
      Contents           : Byte_Sequence := Empty_Bytes;
      Lifted_Func_Cursor : Natural := Bases.Lifted_Func_Base;
      Instance_Cursor    : Natural := Bases.Instance_Base;
   begin
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Model.Export_Count (The_Model)));

      for Export_Index in 1 .. Model.Export_Count (The_Model) loop
         declare
            The_Export : constant Model.Lifted_Export := Get_Export (The_Model, Export_Index);
         begin
            Append (Contents, 16#00#); -- nameattributes plain
            Append_Name (Contents, Ada.Strings.Unbounded.To_String (The_Export.Export_Name));

            if The_Export.Returns_Result then
               Append (Contents, 16#05#); -- sort: instance
               Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Instance_Cursor));
               Instance_Cursor := Instance_Cursor + 1;
            else
               Append (Contents, 16#01#); -- sort: func
               Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Lifted_Func_Cursor));
            end if;

            Append (Contents, 16#00#); -- no externtype
            Lifted_Func_Cursor := Lifted_Func_Cursor + 1;
         end;
      end loop;

      Append_Section (Component_Bytes, 11, Contents);
   end Append_Export_Section;

   procedure Append_Float_Constant (Sequence : in out Byte_Sequence; Item : Model.Core_Instruction) is
   begin
      case Item.Kind is
         when Model.F32_Constant =>
            Append_Little_Endian (Sequence, Interfaces.Unsigned_64 (Item.Value_F32_Bits), 4);

         when Model.F64_Constant =>
            Append_Little_Endian (Sequence, Item.Value_F64_Bits, 8);

         when others             =>
            null;
      end case;
   end Append_Float_Constant;

   procedure Append_Import_Func (Contents : in out Byte_Sequence; Field : String; Type_Index : Natural) is
   begin
      Append_Name (Contents, "");
      Append_Name (Contents, Field);
      Append (Contents, 16#00#);
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Type_Index));
   end Append_Import_Func;

   procedure Append_Instruction
     (Sequence : in out Byte_Sequence; The_Model : Model.Component_Model; Item : Model.Core_Instruction) is
   begin
      Append (Sequence, Opcode_Of (Item.Kind));

      case Item.Kind is
         when Model.Call_Function
            | Model.Call_Import
            | Model.I32_Constant
            | Model.I64_Constant
            | Model.Local_Get
            | Model.Local_Set
            | Model.Br
            | Model.Br_If
            | Model.Global_Get
            | Model.Global_Set
         =>
            Append_Operand (Sequence, The_Model, Item);

         when Model.I32_Store8
            | Model.I32_Load8_U
            | Model.I32_Load
            | Model.I32_Store
            | Model.I64_Load
            | Model.I64_Store
            | Model.F32_Load
            | Model.F32_Store
            | Model.F64_Load
            | Model.F64_Store
         =>
            Append_Load_Store_Instruction (Sequence, The_Model, Item.Kind);

         when Model.Memory_Size | Model.Memory_Grow | Model.Memory_Fill | Model.Memory_Copy
         =>
            Append_Bulk_Memory_Instruction (Sequence, Item.Kind);

         when Model.I32_Atomic_Load
            | Model.I32_Atomic_Store
            | Model.I32_Atomic_Rmw_Cmpxchg
            | Model.I64_Atomic_Load
            | Model.I64_Atomic_Store
         =>
            Append_Atomic_Memory_Instruction (Sequence, The_Model, Item);

         when Model.If_Empty
            | Model.Block_Empty
            | Model.Loop_Empty
            | Model.If_I32
            | Model.If_F32
            | Model.If_F64
            | Model.If_I64
         =>
            Append_Block_Type (Sequence, Item.Kind);

         when Model.F32_Constant | Model.F64_Constant
         =>
            Append_Float_Constant (Sequence, Item);

         when others
         =>
            null;
      end case;
   end Append_Instruction;

   procedure Append_Lifted_Exports
     (Component_Bytes : in out Byte_Sequence;
      The_Model       : Model.Component_Model;
      Layout          : Export_Type_Layout;
      Bases           : Component_Bases) is
   begin
      if Model.Export_Count (The_Model) > 0 then
         Append_Canon_Lifts (Component_Bytes, The_Model, Layout, Bases.Core_Func_Base);
         Append_Result_Instances (Component_Bytes, The_Model, Bases.Lifted_Func_Base);
         Append_Export_Section (Component_Bytes, The_Model, Bases);
      end if;
   end Append_Lifted_Exports;

   procedure Append_Little_Endian (Sequence : in out Byte_Sequence; Value : Interfaces.Unsigned_64; Count : Positive) is
      use type Interfaces.Unsigned_64;

      Remaining : Interfaces.Unsigned_64 := Value;
   begin
      for Unused in 1 .. Count loop
         Append (Sequence, Interfaces.Unsigned_8 (Remaining and 16#FF#));
         Remaining := Interfaces.Shift_Right (Remaining, 8);
      end loop;
   end Append_Little_Endian;

   procedure Append_Load_Store_Instruction
     (Sequence : in out Byte_Sequence; The_Model : Model.Component_Model; Kind : Model.Core_Instruction_Kind) is
   begin
      case Kind is
         when Model.I32_Store8 | Model.I32_Load8_U =>
            Append_Memory_Argument (Sequence, The_Model, Alignment => 0);

         when Model.I32_Load | Model.I32_Store | Model.F32_Load | Model.F32_Store =>
            Append_Memory_Argument (Sequence, The_Model, Alignment => 2);

         when Model.I64_Load | Model.I64_Store | Model.F64_Load | Model.F64_Store =>
            Append_Memory_Argument (Sequence, The_Model, Alignment => 3);

         when others                                                              =>
            null;
      end case;
   end Append_Load_Store_Instruction;

   procedure Append_Locals (Sequence : in out Byte_Sequence; The_Function : Model.Core_Function) is
      use type Model.Core_Value_Type;

      Total       : constant Natural := Model.Length (The_Function.Local_Types);
      Group_Size  : Natural := 0;
      Group_Type  : Model.Core_Value_Type := Model.I32;
      Groups      : Byte_Sequence := Empty_Bytes;
      Group_Count : Natural := 0;

      procedure Flush;
      --  Emit the pending local group, if any.

      procedure Flush is
      begin
         if Group_Size > 0 then
            Leb128.Append_Unsigned (Groups, Interfaces.Unsigned_32 (Group_Size));
            Append (Groups, Core_Value_Type_Byte (Group_Type));
            Group_Count := Group_Count + 1;
            Group_Size := 0;
         end if;
      end Flush;
   begin
      for Index in 1 .. Total loop
         declare
            Local_Type : constant Model.Core_Value_Type := Model.Element (The_Function.Local_Types, Index);
         begin
            if Group_Size > 0 and then Local_Type /= Group_Type then
               Flush;
            end if;

            Group_Type := Local_Type;
            Group_Size := Group_Size + 1;
         end;
      end loop;

      Flush;
      Leb128.Append_Unsigned (Sequence, Interfaces.Unsigned_32 (Group_Count));
      Append_Bytes (Sequence, Groups);
   end Append_Locals;

   procedure Append_Memory_Argument
     (Sequence : in out Byte_Sequence; The_Model : Model.Component_Model; Alignment : Natural) is
   begin
      Leb128.Append_Unsigned (Sequence, Interfaces.Unsigned_32 (Alignment));

      if Has_Guest_Memory (The_Model) then
         Leb128.Append_Unsigned_64 (Sequence, 0);
      else
         Leb128.Append_Unsigned (Sequence, 0);
      end if;
   end Append_Memory_Argument;

   procedure Append_Name (Sequence : in out Byte_Sequence; Name : String) is
   begin
      Leb128.Append_Unsigned (Sequence, Interfaces.Unsigned_32 (Name'Length));

      for Index in Name'Range loop
         Append (Sequence, Interfaces.Unsigned_8 (Character'Pos (Name (Index))));
      end loop;
   end Append_Name;

   procedure Append_Operand
     (Sequence : in out Byte_Sequence; The_Model : Model.Component_Model; Item : Model.Core_Instruction)
   is
      Function_Base : constant Natural :=
        (if Model.Has_Wasi_Stdout (The_Model) then Model.Wasi_Stdout_Import_Count else 0);
   begin
      case Item.Kind is
         when Model.Call_Function                 =>
            Leb128.Append_Unsigned (Sequence, Interfaces.Unsigned_32 (Function_Base + Item.Target_Index - 1));

         when Model.Call_Import                   =>
            Leb128.Append_Unsigned (Sequence, Interfaces.Unsigned_32 (Item.Import_Index));

         when Model.I32_Constant                  =>
            Leb128.Append_Signed (Sequence, Item.Value);

         when Model.I64_Constant                  =>
            Append_Signed_64 (Sequence, Item.Value_I64);

         when Model.Local_Get | Model.Local_Set   =>
            Leb128.Append_Unsigned (Sequence, Interfaces.Unsigned_32 (Item.Local_Index));

         when Model.Global_Get | Model.Global_Set =>
            Leb128.Append_Unsigned (Sequence, Interfaces.Unsigned_32 (Item.Global_Index));

         when Model.Br | Model.Br_If              =>
            Leb128.Append_Unsigned (Sequence, Interfaces.Unsigned_32 (Item.Label_Depth));

         when others                              =>
            null;
      end case;
   end Append_Operand;

   procedure Append_Raw (Sequence : in out Byte_Sequence; Bytes : Byte_Array) is
   begin
      for Byte of Bytes loop
         Append (Sequence, Byte);
      end loop;
   end Append_Raw;

   procedure Append_Result_Instances
     (Component_Bytes : in out Byte_Sequence; The_Model : Model.Component_Model; Lifted_Func_Base : Natural)
   is
      Instance_Count     : constant Natural := Result_Export_Count (The_Model);
      Contents           : Byte_Sequence := Empty_Bytes;
      Lifted_Func_Cursor : Natural := Lifted_Func_Base;
   begin
      if Instance_Count > 0 then
         Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Instance_Count));

         for Export_Index in 1 .. Export_Count (The_Model) loop
            declare
               The_Export : constant Model.Lifted_Export := Get_Export (The_Model, Export_Index);
            begin
               if The_Export.Returns_Result then
                  Append_Raw (Contents, [16#01#, 1, 16#00#]); -- export bundle, one export, plain name
                  Append_Name (Contents, "run");
                  Append (Contents, 16#01#); -- sort: func
                  Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Lifted_Func_Cursor));
               end if;
            end;

            Lifted_Func_Cursor := Lifted_Func_Cursor + 1;
         end loop;

         Append_Section (Component_Bytes, 5, Contents);
      end if;
   end Append_Result_Instances;

   procedure Append_Section
     (Sequence : in out Byte_Sequence; Section_Id : Interfaces.Unsigned_8; Contents : Byte_Sequence) is
   begin
      Append (Sequence, Section_Id);
      Leb128.Append_Unsigned (Sequence, Interfaces.Unsigned_32 (Length (Contents)));
      Append_Bytes (Sequence, Contents);
   end Append_Section;

   procedure Append_Signed_64 (Sequence : in out Byte_Sequence; Value : Interfaces.Integer_64) is
      use type Interfaces.Integer_64;

      Remaining : Interfaces.Integer_64 := Value;
      Low       : Interfaces.Integer_64;
      Done      : Boolean := False;
   begin
      while not Done loop
         Low := Remaining mod 128;
         Remaining := (Remaining - Low) / 128; -- exact, so equals an arithmetic shift right by 7

         if (Remaining = 0 and then Low < 64) or else (Remaining = -1 and then Low >= 64) then
            Done := True;
            Append (Sequence, Interfaces.Unsigned_8 (Low));
         else
            Append (Sequence, Interfaces.Unsigned_8 (Low + 128));
         end if;
      end loop;
   end Append_Signed_64;

   procedure Append_Stdout_Functypes (Type_Contents : in out Byte_Sequence) is
   begin
      Append_Raw (Type_Contents, [16#60#, 0, 1, 16#7E#]); -- stream-new: () -> i64
      Append_Raw (Type_Contents, [16#60#, 3, 16#7F#, 16#7E#, 16#7E#, 1, 16#7E#]); -- stream-write
      Append_Raw (Type_Contents, [16#60#, 1, 16#7F#, 0]); -- stream-drop-writable
      Append_Raw (Type_Contents, [16#60#, 2, 16#7F#, 16#7E#, 1, 16#7F#]); -- future-read
      Append_Raw (Type_Contents, [16#60#, 1, 16#7F#, 0]); -- future-drop-readable
      Append_Raw (Type_Contents, [16#60#, 1, 16#7F#, 1, 16#7F#]); -- write-via-stream
   end Append_Stdout_Functypes;

   procedure Append_Stdout_Guest_Instances (Component_Bytes : in out Byte_Sequence; Core_Module : Byte_Sequence) is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      --  core module 2 (guest).
      Append_Section (Component_Bytes, 1, Core_Module);

      --  trampoline func aliases 0 .. 5, bundle instance 3, guest instance 4.
      Contents := Empty_Bytes;
      Append_Raw (Contents, [6]);
      for Func_Index in 0 .. 5 loop
         Append_Raw (Contents, [16#00#, 16#00#, 16#01#, 2]);
         case Func_Index is
            when 0      =>
               Append_Name (Contents, "stream-new");

            when 1      =>
               Append_Name (Contents, "stream-write");

            when 2      =>
               Append_Name (Contents, "stream-drop-writable");

            when 3      =>
               Append_Name (Contents, "future-read");

            when 4      =>
               Append_Name (Contents, "future-drop-readable");

            when others =>
               Append_Name (Contents, "write-via-stream");
         end case;
      end loop;
      Append_Section (Component_Bytes, 6, Contents);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [2, 16#01#, 6]);
      Append_Name (Contents, "stream-new");
      Append_Raw (Contents, [16#00#, 0]);
      Append_Name (Contents, "stream-write");
      Append_Raw (Contents, [16#00#, 1]);
      Append_Name (Contents, "stream-drop-writable");
      Append_Raw (Contents, [16#00#, 2]);
      Append_Name (Contents, "future-read");
      Append_Raw (Contents, [16#00#, 3]);
      Append_Name (Contents, "future-drop-readable");
      Append_Raw (Contents, [16#00#, 4]);
      Append_Name (Contents, "write-via-stream");
      Append_Raw (Contents, [16#00#, 5]);
      Append_Raw (Contents, [16#00#, 2, 1]); -- instantiate module 2 with one arg
      Append_Name (Contents, "");
      Append_Raw (Contents, [16#12#, 3]);
      Append_Section (Component_Bytes, 2, Contents);

      --  core memory 0 from guest instance 4.
      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#00#, 16#02#, 16#01#, 4]);
      Append_Name (Contents, "memory");
      Append_Section (Component_Bytes, 6, Contents);
   end Append_Stdout_Guest_Instances;

   procedure Append_Stdout_Imports (Component_Bytes : in out Byte_Sequence) is
      Contents : Byte_Sequence;
   begin
      --  type 0: instance type for wasi:cli/types (enum error-code, exported eq type).
      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#42#, 2]);
      Append_Raw (Contents, [16#01#, 16#6D#, 3]);
      Append_Name (Contents, "io");
      Append_Name (Contents, "illegal-byte-sequence");
      Append_Name (Contents, "pipe");
      Append_Raw (Contents, [16#04#, 16#00#]);
      Append_Name (Contents, "error-code");
      Append_Raw (Contents, [16#03#, 16#00#, 16#00#]);
      Append_Section (Component_Bytes, 7, Contents);

      --  import wasi:cli/types (instance 0).
      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#00#]);
      Append_Name (Contents, Model.Wasi_Cli_Types_Import_Name);
      Append_Raw (Contents, [16#05#, 0]);
      Append_Section (Component_Bytes, 10, Contents);

      --  type 1: alias export instance 0 "error-code".
      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#03#, 16#00#, 0]);
      Append_Name (Contents, "error-code");
      Append_Section (Component_Bytes, 6, Contents);

      --  type 2: instance type for wasi:cli/stdout.
      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#42#, 7]);
      Append_Raw (Contents, [16#02#, 16#03#, 16#02#, 1, 1]); -- alias outer 1 type 1 -> local 0
      Append_Raw (Contents, [16#04#, 16#00#]);
      Append_Name (Contents, "error-code");
      Append_Raw (Contents, [16#03#, 16#00#, 16#00#]); -- export type (eq 0) -> local 1
      Append_Raw (Contents, [16#01#, 16#66#, 1, 16#7D#]); -- local 2: stream<u8>
      Append_Raw (Contents, [16#01#, 16#6A#, 0, 1, 1]); -- local 3: result<_, error-code>
      Append_Raw (Contents, [16#01#, 16#65#, 1, 3]); -- local 4: future<local 3>
      Append_Raw (Contents, [16#01#, 16#40#, 1]); -- local 5: func (data: local 2) -> local 4
      Append_Name (Contents, "data");
      Append_Raw (Contents, [2, 16#00#, 4]);
      Append_Raw (Contents, [16#04#, 16#00#]);
      Append_Name (Contents, "write-via-stream");
      Append_Raw (Contents, [16#01#, 5]);
      Append_Section (Component_Bytes, 7, Contents);

      --  import wasi:cli/stdout (instance 1).
      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#00#]);
      Append_Name (Contents, Model.Wasi_Cli_Stdout_Import_Name);
      Append_Raw (Contents, [16#05#, 2]);
      Append_Section (Component_Bytes, 10, Contents);

      --  component func 0 = stdout write-via-stream.
      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#01#, 16#00#, 1]);
      Append_Name (Contents, "write-via-stream");
      Append_Section (Component_Bytes, 6, Contents);
   end Append_Stdout_Imports;

   procedure Append_Stdout_Libc (Component_Bytes : in out Byte_Sequence) is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      --  core module 4 (libc).
      Append_Section (Component_Bytes, 1, Encode_Libc_Module);

      --  bundle guest memory + cabi_realloc, then instantiate libc.
      Append_Raw (Contents, [2, 16#01#, 2]);
      Append_Name (Contents, "memory");
      Append_Raw (Contents, [16#02#, 0]);
      Append_Name (Contents, "cabi_realloc");
      Append_Raw (Contents, [16#00#, 12]);
      Append_Raw (Contents, [16#00#, 4, 1]);
      Append_Name (Contents, "");
      Append_Raw (Contents, [16#12#, 7]);
      Append_Section (Component_Bytes, 2, Contents);
   end Append_Stdout_Libc;

   procedure Append_Stdout_Linker (Component_Bytes : in out Byte_Sequence) is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      Append_Section (Component_Bytes, 1, Encode_Linker_Module);

      --  bundle table + canon funcs 6 .. 11; linker instance 6.
      Append_Raw (Contents, [2, 16#01#, 7]);
      Append_Name (Contents, "table");
      Append_Raw (Contents, [16#01#, 0]);
      Append_Name (Contents, "stream-new");
      Append_Raw (Contents, [16#00#, 6]);
      Append_Name (Contents, "stream-write");
      Append_Raw (Contents, [16#00#, 7]);
      Append_Name (Contents, "stream-drop-writable");
      Append_Raw (Contents, [16#00#, 8]);
      Append_Name (Contents, "future-read");
      Append_Raw (Contents, [16#00#, 9]);
      Append_Name (Contents, "future-drop-readable");
      Append_Raw (Contents, [16#00#, 10]);
      Append_Name (Contents, "write-via-stream");
      Append_Raw (Contents, [16#00#, 11]);
      Append_Raw (Contents, [16#00#, 3, 1]);
      Append_Name (Contents, "");
      Append_Raw (Contents, [16#12#, 5]);
      Append_Section (Component_Bytes, 2, Contents);
   end Append_Stdout_Linker;

   procedure Append_Stdout_Streams (Component_Bytes : in out Byte_Sequence) is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      --  types 3 .. 5: stream<u8>, result<_, error-code>, future<result-error>.
      Append_Raw (Contents, [3, 16#66#, 1, 16#7D#]);
      Append_Raw (Contents, [16#6A#, 0, 1, 1]);
      Append_Raw (Contents, [16#65#, 1, 4]);
      Append_Section (Component_Bytes, 7, Contents);

      --  core funcs 0 .. 5.
      Contents := Empty_Bytes;
      Append_Raw (Contents, [6, 16#0E#, 3]); -- stream.new
      Append_Raw (Contents, [16#10#, 3, 2, 16#06#, 16#03#, 0]); -- stream.write async (memory 0)
      Append_Raw (Contents, [16#14#, 3]); -- stream.drop-writable
      Append_Raw (Contents, [16#16#, 5, 2, 16#06#, 16#03#, 0]); -- future.read async (memory 0)
      Append_Raw (Contents, [16#1A#, 5]); -- future.drop-readable
      Append_Raw (Contents, [16#01#, 16#00#, 0, 0]); -- lower component func 0
      Append_Section (Component_Bytes, 8, Contents);

      --  core func 12 = guest cabi_realloc
      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#00#, 16#00#, 16#01#, 4]);
      Append_Name (Contents, "cabi_realloc");
      Append_Section (Component_Bytes, 6, Contents);
   end Append_Stdout_Streams;

   procedure Append_Stdout_Tables (Component_Bytes : in out Byte_Sequence) is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      Append_Section (Component_Bytes, 1, Encode_Tables_Module);
      Append_Raw (Contents, [1, 16#00#, 0, 0]);
      Append_Section (Component_Bytes, 2, Contents);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#00#, 16#01#, 16#01#, 0]);
      Append_Name (Contents, "table");
      Append_Section (Component_Bytes, 6, Contents);
   end Append_Stdout_Tables;

   procedure Append_Stdout_Trampoline (Component_Bytes : in out Byte_Sequence) is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      Append_Section (Component_Bytes, 1, Encode_Trampoline_Module);

      Append_Raw (Contents, [2, 16#01#, 1]);
      Append_Name (Contents, "table");
      Append_Raw (Contents, [16#01#, 0]);
      Append_Raw (Contents, [16#00#, 1, 1]);
      Append_Name (Contents, "");
      Append_Raw (Contents, [16#12#, 1]);
      Append_Section (Component_Bytes, 2, Contents);
   end Append_Stdout_Trampoline;

   procedure Append_Type_Section
     (Component_Bytes : in out Byte_Sequence; Layout : Export_Type_Layout; Type_Base : Natural)
   is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      if Layout.Next_Type_Index > Type_Base then
         Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Layout.Next_Type_Index - Type_Base));

         for Type_Index in Type_Base .. Layout.Next_Type_Index - 1 loop
            if Layout.Unit_Type_Index = Integer (Type_Index) then
               --  func ()
               Append (Contents, 16#40#);
               Leb128.Append_Unsigned (Contents, 0); -- empty params
               Append (Contents, 16#01#); -- empty resultlist
               Append (Contents, 16#00#);
            elsif Layout.Result_Valtype_Index = Integer (Type_Index) then
               --  (result) with no ok/err payloads
               Append_Raw (Contents, [16#6A#, 16#00#, 16#00#]);
            elsif Layout.Result_Functype_Index = Integer (Type_Index) then
               --  func () -> <Result_Valtype_Index>
               Append (Contents, 16#40#);
               Leb128.Append_Unsigned (Contents, 0);
               Append (Contents, 16#00#); -- one result
               Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Layout.Result_Valtype_Index));
            else
               raise Program_Error with "unassigned export type index in Append_Type_Section";
            end if;
         end loop;

         Append_Section (Component_Bytes, 7, Contents);
      end if;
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
               --  Bare (result) is a defvaltype; functype may only reference it by typeidx.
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
         --  Component type indices 0 .. 5 are the stdout prelude: types instance type,
         --  error-code alias, stdout instance type, stream-u8, result-error, future-result.
         --  Core funcs before guest exports: stream.new/write/drop-writable,
         --  future.read/drop-readable, and the lowered write-via-stream.
         return
           (Type_Base => 6, Core_Func_Base => 13, Lifted_Func_Base => 1, Instance_Base => 2, Guest_Core_Instance => 4);
      end if;

      return (others => 0);
   end Component_Bases_For;

   function Core_Code_Contents (The_Model : Model.Component_Model) return Byte_Sequence is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Model.Function_Count (The_Model)));

      for Func_Index in 1 .. Model.Function_Count (The_Model) loop
         declare
            The_Function : constant Model.Core_Function := Get_Function (The_Model, Func_Index);
            Code_Body    : Byte_Sequence := Empty_Bytes;
            Body_Size    : Byte_Sequence := Empty_Bytes;
         begin
            Append_Locals (Code_Body, The_Function);

            for Instr_Index in 1 .. Model.Length (The_Function.Instructions) loop
               Append_Instruction (Code_Body, The_Model, Model.Element (The_Function.Instructions, Instr_Index));
            end loop;

            Append (Code_Body, 16#0B#); -- end
            Leb128.Append_Unsigned (Body_Size, Interfaces.Unsigned_32 (Length (Code_Body)));
            Append_Bytes (Contents, Body_Size);
            Append_Bytes (Contents, Code_Body);
         end;
      end loop;

      return Contents;
   end Core_Code_Contents;

   function Core_Export_Contents (The_Model : Model.Component_Model; Function_Base : Natural) return Byte_Sequence is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Core_Export_Count (The_Model)));

      for Func_Index in 1 .. Model.Function_Count (The_Model) loop
         declare
            The_Function : constant Model.Core_Function := Get_Function (The_Model, Func_Index);
         begin
            if The_Function.Core_Exported then
               Append_Name (Contents, Ada.Strings.Unbounded.To_String (The_Function.Name));
               Append (Contents, 16#00#); -- func
               Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Function_Base + Func_Index - 1));
            end if;
         end;
      end loop;

      if Has_Guest_Memory (The_Model) then
         Append_Name (Contents, "memory");
         Append (Contents, 16#02#); -- memory
         Append (Contents, 0); -- memory index 0

      end if;

      return Contents;
   end Core_Export_Contents;

   function Core_Export_Count (The_Model : Model.Component_Model) return Natural is
      Total : Natural := 0;
   begin
      for Func_Index in 1 .. Function_Count (The_Model) loop
         declare
            The_Function : constant Model.Core_Function := Get_Function (The_Model, Func_Index);
         begin
            if The_Function.Core_Exported then
               Total := Total + 1;
            end if;
         end;
      end loop;

      if Has_Guest_Memory (The_Model) then
         Total := Total + 1;
      end if;

      return Total;
   end Core_Export_Count;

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

   function Core_Function_Contents (Function_Count : Natural; Function_Base : Natural) return Byte_Sequence is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Function_Count));

      for Func_Index in 1 .. Function_Count loop
         Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Function_Base + Func_Index - 1));
      end loop;

      return Contents;
   end Core_Function_Contents;

   function Core_Global_Contents (The_Model : Model.Component_Model) return Byte_Sequence is
      use type Model.Core_Value_Type;

      Contents : Byte_Sequence := Empty_Bytes;
   begin
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Global_Count (The_Model)));

      for Index in 1 .. Global_Count (The_Model) loop
         declare
            The_Global : constant Model.Core_Global := Get_Global (The_Model, Index);
         begin
            Append (Contents, Core_Value_Type_Byte (The_Global.Value_Type));
            Append (Contents, (if The_Global.Mutable then 16#01# else 16#00#));

            if The_Global.Value_Type = Model.I64 then
               Append (Contents, 16#42#); -- i64.const
               Append_Signed_64 (Contents, The_Global.Initial_I64);
            else
               Append (Contents, 16#41#); -- i32.const
               Leb128.Append_Signed (Contents, The_Global.Initial_I32);
            end if;

            Append (Contents, 16#0B#); -- end
         end;
      end loop;

      return Contents;
   end Core_Global_Contents;

   function Core_Import_Contents (Function_Base : Natural) return Byte_Sequence is
      Contents : Byte_Sequence := Empty_Bytes;
   begin
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Function_Base));
      Append_Import_Func (Contents, "stream-new", Model.Stream_New_Import_Index);
      Append_Import_Func (Contents, "stream-write", Model.Stream_Write_Import_Index);
      Append_Import_Func (Contents, "stream-drop-writable", Model.Stream_Drop_Writable_Import_Index);
      Append_Import_Func (Contents, "future-read", Model.Future_Read_Import_Index);
      Append_Import_Func (Contents, "future-drop-readable", Model.Future_Drop_Readable_Import_Index);
      Append_Import_Func (Contents, "write-via-stream", Model.Write_Via_Stream_Import_Index);
      return Contents;
   end Core_Import_Contents;

   function Core_Memory_Contents (The_Model : Model.Component_Model) return Byte_Sequence is
      Contents      : Byte_Sequence := Empty_Bytes;
      Shared        : constant Boolean := Memory_Is_Shared (The_Model);
      Has_Maximum   : constant Boolean := Memory_Has_Maximum (The_Model) or else Shared;
      Maximum_Pages : constant Interfaces.Unsigned_64 :=
        (if Memory_Has_Maximum (The_Model) then Memory_Maximum_Pages (The_Model) else Memory_Minimum_Pages (The_Model));
   begin
      Leb128.Append_Unsigned (Contents, 1); -- one memory

      if Shared then
         Append (Contents, 16#07#); -- wasm64 shared, min and max
      elsif Has_Maximum then
         Append (Contents, 16#05#); -- wasm64, min and max
      else
         Append (Contents, 16#04#); -- wasm64, min only
      end if;

      Leb128.Append_Unsigned_64 (Contents, Memory_Minimum_Pages (The_Model));

      if Has_Maximum then
         Leb128.Append_Unsigned_64 (Contents, Maximum_Pages);
      end if;

      return Contents;
   end Core_Memory_Contents;

   function Core_Name_Contents (The_Model : Model.Component_Model; Function_Base : Natural) return Byte_Sequence is
      Function_Total : constant Natural := Function_Base + Function_Count (The_Model);
      Names          : Byte_Sequence := Empty_Bytes;
      Contents       : Byte_Sequence := Empty_Bytes;

      function Stdout_Import_Name (Import_Index : Natural) return String;
      --  Canonical name of stdout import Import_Index.

      function Stdout_Import_Name (Import_Index : Natural) return String is
      begin
         case Import_Index is
            when 0      =>
               return "stream-new";

            when 1      =>
               return "stream-write";

            when 2      =>
               return "stream-drop-writable";

            when 3      =>
               return "future-read";

            when 4      =>
               return "future-drop-readable";

            when others =>
               return "write-via-stream";
         end case;
      end Stdout_Import_Name;
   begin
      Leb128.Append_Unsigned (Names, Interfaces.Unsigned_32 (Function_Total));

      for Import_Index in 0 .. Function_Base - 1 loop
         Leb128.Append_Unsigned (Names, Interfaces.Unsigned_32 (Import_Index));
         Append_Name (Names, Stdout_Import_Name (Import_Index));
      end loop;

      for Func_Index in 1 .. Function_Count (The_Model) loop
         declare
            The_Function : constant Model.Core_Function := Get_Function (The_Model, Func_Index);
            Func_Name    : constant String := Ada.Strings.Unbounded.To_String (The_Function.Name);
         begin
            Leb128.Append_Unsigned (Names, Interfaces.Unsigned_32 (Function_Base + Func_Index - 1));
            Append_Name (Names, Func_Name);
         end;
      end loop;

      Append_Name (Contents, "name");
      Append (Contents, 1); -- function names subsection
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Length (Names)));
      Append_Bytes (Contents, Names);
      return Contents;
   end Core_Name_Contents;

   function Core_Type_Contents
     (The_Model : Model.Component_Model; Stdout : Boolean; Function_Base : Natural) return Byte_Sequence
   is
      Function_Count : constant Natural := Model.Function_Count (The_Model);
      Contents       : Byte_Sequence := Empty_Bytes;
   begin
      --  Functypes: imports first (when present), then one per core function.
      Leb128.Append_Unsigned (Contents, Interfaces.Unsigned_32 (Function_Base + Function_Count));

      if Stdout then
         Append_Stdout_Functypes (Contents);
      end if;

      for Func_Index in 1 .. Function_Count loop
         Append_Core_Function_Type (Contents, Get_Function (The_Model, Func_Index));
      end loop;

      return Contents;
   end Core_Type_Contents;

   function Core_Value_Type_Byte (The_Type : Model.Core_Value_Type) return Interfaces.Unsigned_8 is
   begin
      case The_Type is
         when Model.I32 =>
            return 16#7F#;

         when Model.I64 =>
            return 16#7E#;

         when Model.F32 =>
            return 16#7D#;

         when Model.F64 =>
            return 16#7C#;
      end case;
   end Core_Value_Type_Byte;

   function Emit_Wasm
     (The_Module : Lovelace.Lir.Modules.Module; Strategy : Memory.Memory_Strategy := Memory.Arena)
      return Wasm_Emit_Result
   is
      Lowered : constant Lowering.Lower_Result := Lowering.Lower (The_Module, Strategy);
   begin
      case Lowered.Ok is
         when False =>
            return (Ok => False, Error => Lowered.Error);

         when True  =>
            return Emit_Wasm (Lowered.The_Model);
      end case;
   end Emit_Wasm;

   function Emit_Wasm (The_Model : Model.Component_Model) return Wasm_Emit_Result is
   begin
      return
        (Ok         => True,
         Wasm_Bytes => Encode_Component (The_Model),
         Wit_Text   => Ada.Strings.Unbounded.To_Unbounded_String (Wit.To_Wit (The_Model)));
   end Emit_Wasm;

   function Encode_Component (The_Model : Model.Component_Model) return Byte_Sequence is
      Component_Bytes : Byte_Sequence := Empty_Bytes;
      Stdout          : constant Boolean := Model.Has_Wasi_Stdout (The_Model);
      Bases           : constant Component_Bases := Component_Bases_For (Stdout);
      Layout          : constant Export_Type_Layout := Assign_Export_Types (The_Model, Bases.Type_Base);
   begin
      Append_Component_Header (Component_Bytes);
      Append_Core_Instances (Component_Bytes, Encode_Core_Module (The_Model), Stdout);
      Append_Alias_Section (Component_Bytes, The_Model, Bases.Guest_Core_Instance);
      Append_Type_Section (Component_Bytes, Layout, Bases.Type_Base);
      Append_Lifted_Exports (Component_Bytes, The_Model, Layout, Bases);
      Append_Component_Name_Section (Component_Bytes, The_Model);
      Append_Dependency_Sections (Component_Bytes, The_Model);
      return Component_Bytes;
   end Encode_Component;

   function Encode_Core_Module (The_Model : Model.Component_Model) return Byte_Sequence is
      Stdout         : constant Boolean := Model.Has_Wasi_Stdout (The_Model);
      Module_Bytes   : Byte_Sequence := Empty_Bytes;
      Function_Count : constant Natural := Model.Function_Count (The_Model);
      --  Imported functions occupy the first function indices and the first functypes.
      Function_Base  : constant Natural := (if Stdout then Model.Wasi_Stdout_Import_Count else 0);
   begin
      Append_Raw (Module_Bytes, [16#00#, 16#61#, 16#73#, 16#6D#, 16#01#, 16#00#, 16#00#, 16#00#]);

      if Function_Count > 0 then
         Append_Section (Module_Bytes, 1, Core_Type_Contents (The_Model, Stdout, Function_Base));

         if Stdout then
            Append_Section (Module_Bytes, 2, Core_Import_Contents (Function_Base));
         end if;

         Append_Section (Module_Bytes, 3, Core_Function_Contents (Function_Count, Function_Base));
      end if;

      if Has_Guest_Memory (The_Model) then
         Append_Section (Module_Bytes, 5, Core_Memory_Contents (The_Model));

         if Global_Count (The_Model) > 0 then
            Append_Section (Module_Bytes, 6, Core_Global_Contents (The_Model));
         end if;
      end if;

      if Core_Export_Count (The_Model) > 0 then
         Append_Section (Module_Bytes, 7, Core_Export_Contents (The_Model, Function_Base));
      end if;

      if Function_Count > 0 then
         Append_Section (Module_Bytes, 10, Core_Code_Contents (The_Model));
         Append_Section (Module_Bytes, 0, Core_Name_Contents (The_Model, Function_Base));
      end if;

      return Module_Bytes;
   end Encode_Core_Module;

   function Encode_Libc_Module return Byte_Sequence is
      Module_Bytes : Byte_Sequence := Empty_Bytes;
      Contents     : Byte_Sequence;
   begin
      Append_Raw (Module_Bytes, [16#00#, 16#61#, 16#73#, 16#6D#, 16#01#, 16#00#, 16#00#, 16#00#]);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#60#, 4, 16#7E#, 16#7E#, 16#7E#, 16#7E#, 1, 16#7E#]);
      Append_Section (Module_Bytes, 1, Contents);

      --  import memory i64 min 1; import cabi_realloc
      Contents := Empty_Bytes;
      Append_Raw (Contents, [2]);
      Append_Name (Contents, "");
      Append_Name (Contents, "memory");
      Append_Raw (Contents, [16#02#, 16#04#, 1]);
      Append_Import_Func (Contents, "cabi_realloc", 0);
      Append_Section (Module_Bytes, 2, Contents);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 0]);
      Append_Section (Module_Bytes, 3, Contents);

      Contents := Empty_Bytes;
      Leb128.Append_Unsigned (Contents, 2);
      Append_Name (Contents, "memory");
      Append_Raw (Contents, [16#02#, 0]);
      Append_Name (Contents, "cabi_realloc");
      Append_Raw (Contents, [16#00#, 1]);
      Append_Section (Module_Bytes, 7, Contents);

      --  wrapper: local.get 0..3, call imported realloc
      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 12, 0, 16#20#, 0, 16#20#, 1, 16#20#, 2, 16#20#, 3, 16#10#, 0, 16#0B#]);
      Append_Section (Module_Bytes, 10, Contents);

      return Module_Bytes;
   end Encode_Libc_Module;

   function Encode_Linker_Module return Byte_Sequence is
      Module_Bytes : Byte_Sequence := Empty_Bytes;
      Contents     : Byte_Sequence;
   begin
      Append_Raw (Module_Bytes, [16#00#, 16#61#, 16#73#, 16#6D#, 16#01#, 16#00#, 16#00#, 16#00#]);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [5]);
      Append_Raw (Contents, [16#60#, 0, 1, 16#7E#]);
      Append_Raw (Contents, [16#60#, 3, 16#7F#, 16#7E#, 16#7E#, 1, 16#7E#]);
      Append_Raw (Contents, [16#60#, 1, 16#7F#, 0]);
      Append_Raw (Contents, [16#60#, 2, 16#7F#, 16#7E#, 1, 16#7F#]);
      Append_Raw (Contents, [16#60#, 1, 16#7F#, 1, 16#7F#]);
      Append_Section (Module_Bytes, 1, Contents);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [7]);
      Append_Name (Contents, "");
      Append_Name (Contents, "table");
      Append_Raw (Contents, [16#01#, 16#70#, 16#00#, 6]);
      Append_Import_Func (Contents, "stream-new", 0);
      Append_Import_Func (Contents, "stream-write", 1);
      Append_Import_Func (Contents, "stream-drop-writable", 2);
      Append_Import_Func (Contents, "future-read", 3);
      Append_Import_Func (Contents, "future-drop-readable", 2);
      Append_Import_Func (Contents, "write-via-stream", 4);
      Append_Section (Module_Bytes, 2, Contents);

      --  elem table 0 offset 0: funcs 0 .. 5
      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 0, 16#41#, 0, 16#0B#, 6, 0, 1, 2, 3, 4, 5]);
      Append_Section (Module_Bytes, 9, Contents);

      return Module_Bytes;
   end Encode_Linker_Module;

   function Encode_Tables_Module return Byte_Sequence is
      Module_Bytes : Byte_Sequence := Empty_Bytes;
      Contents     : Byte_Sequence;
   begin
      Append_Raw (Module_Bytes, [16#00#, 16#61#, 16#73#, 16#6D#, 16#01#, 16#00#, 16#00#, 16#00#]);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [1, 16#70#, 16#00#, 6]);
      Append_Section (Module_Bytes, 4, Contents);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [1]);
      Append_Name (Contents, "table");
      Append_Raw (Contents, [16#01#, 0]);
      Append_Section (Module_Bytes, 7, Contents);

      return Module_Bytes;
   end Encode_Tables_Module;

   function Encode_Trampoline_Module return Byte_Sequence is
      Module_Bytes : Byte_Sequence := Empty_Bytes;
      Contents     : Byte_Sequence;
   begin
      Append_Raw (Module_Bytes, [16#00#, 16#61#, 16#73#, 16#6D#, 16#01#, 16#00#, 16#00#, 16#00#]);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [5]);
      Append_Raw (Contents, [16#60#, 0, 1, 16#7E#]);
      Append_Raw (Contents, [16#60#, 3, 16#7F#, 16#7E#, 16#7E#, 1, 16#7E#]);
      Append_Raw (Contents, [16#60#, 1, 16#7F#, 0]);
      Append_Raw (Contents, [16#60#, 2, 16#7F#, 16#7E#, 1, 16#7F#]);
      Append_Raw (Contents, [16#60#, 1, 16#7F#, 1, 16#7F#]);
      Append_Section (Module_Bytes, 1, Contents);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [1]);
      Append_Name (Contents, "");
      Append_Name (Contents, "table");
      Append_Raw (Contents, [16#01#, 16#70#, 16#00#, 6]);
      Append_Section (Module_Bytes, 2, Contents);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [6, 0, 1, 2, 3, 2, 4]);
      Append_Section (Module_Bytes, 3, Contents);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [6]);
      Append_Name (Contents, "stream-new");
      Append_Raw (Contents, [16#00#, 0]);
      Append_Name (Contents, "stream-write");
      Append_Raw (Contents, [16#00#, 1]);
      Append_Name (Contents, "stream-drop-writable");
      Append_Raw (Contents, [16#00#, 2]);
      Append_Name (Contents, "future-read");
      Append_Raw (Contents, [16#00#, 3]);
      Append_Name (Contents, "future-drop-readable");
      Append_Raw (Contents, [16#00#, 4]);
      Append_Name (Contents, "write-via-stream");
      Append_Raw (Contents, [16#00#, 5]);
      Append_Section (Module_Bytes, 7, Contents);

      Contents := Empty_Bytes;
      Append_Raw (Contents, [6]);
      Append_Raw (Contents, [7, 0, 16#41#, 0, 16#11#, 0, 0, 16#0B#]);
      Append_Raw (Contents, [13, 0, 16#20#, 0, 16#20#, 1, 16#20#, 2, 16#41#, 1, 16#11#, 1, 0, 16#0B#]);
      Append_Raw (Contents, [9, 0, 16#20#, 0, 16#41#, 2, 16#11#, 2, 0, 16#0B#]);
      Append_Raw (Contents, [11, 0, 16#20#, 0, 16#20#, 1, 16#41#, 3, 16#11#, 3, 0, 16#0B#]);
      Append_Raw (Contents, [9, 0, 16#20#, 0, 16#41#, 4, 16#11#, 2, 0, 16#0B#]);
      Append_Raw (Contents, [9, 0, 16#20#, 0, 16#41#, 5, 16#11#, 4, 0, 16#0B#]);
      Append_Section (Module_Bytes, 10, Contents);

      return Module_Bytes;
   end Encode_Trampoline_Module;

   function Result_Export_Count (The_Model : Model.Component_Model) return Natural is
      Total : Natural := 0;
   begin
      for Export_Index in 1 .. Export_Count (The_Model) loop
         declare
            The_Export : constant Model.Lifted_Export := Get_Export (The_Model, Export_Index);
         begin
            if The_Export.Returns_Result then
               Total := Total + 1;
            end if;
         end;
      end loop;

      return Total;
   end Result_Export_Count;

end Lovelace.Compiler.Backend.Wasm;
