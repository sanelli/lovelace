with Ada.Characters.Handling;
with Ada.Streams;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Text_IO;
with GNAT.OS_Lib;
with Interfaces;

with Lovelace.Common.Source;
with Lovelace.Common.Utf_8;
with Lovelace.Lir.Instructions;
with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Subroutines;
with Lovelace.Lir.Types;

package body Lovelace.Lir.Text is

   use type GNAT.OS_Lib.File_Descriptor;
   use type Interfaces.Unsigned_64;
   use type Modules.Module_Flags;
   use type Subroutines.Subroutine_Flags;

   package Source renames Lovelace.Common.Source;

   procedure Append_Body
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Body_Instrs : Instructions.Instruction_Sequence);
   procedure Append_Dependencies (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Module : Modules.Module);
   procedure Append_From_Dependency
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Subroutine : Subroutines.Subroutine);
   procedure Append_Index (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Module : Modules.Module);
   --  Header index: 1-based id, name, params, result (Call targets use the id).
   procedure Append_Line (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Text : String);
   procedure Append_Locals
     (Buffer        : in out Ada.Strings.Unbounded.Unbounded_String;
      The_Signature : Subroutines.Signature;
      Locals        : Types.Parameter_Sequence);
   procedure Append_Module_Header (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Module : Modules.Module);
   procedure Append_Module_Origin (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Module : Modules.Module);
   procedure Append_Native
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Subroutine : Subroutines.Subroutine);
   procedure Append_Position
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Position : Source.Source_Position);
   procedure Append_Quoted (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Text : String);
   procedure Append_Span
     (Buffer      : in out Ada.Strings.Unbounded.Unbounded_String;
      Form_Name   : String;
      Span        : Source.Source_Span;
      Indentation : Natural);
   procedure Append_Subroutine
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Module : Modules.Module; Subroutine_Index : Positive);
   procedure Append_Subroutine_Flags
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Flags_Value : Subroutines.Subroutine_Flags);
   procedure Append_Subroutine_Origin
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Subroutine : Subroutines.Subroutine);
   function Constant_Instruction_Token (Item : Instructions.Instruction) return String;
   --  Text form for Constant_I32 / I64 / F32 / F64 (floats as IEEE bits).
   function Constant_Token (Value : Interfaces.Integer_32) return String;
   function Derived_Token (Operation : Opcodes.Opcode) return String;
   --  Wasm-style `type.op` token derived from the opcode name (Div_U_I32 ->
   --  i32.div_u, I32_Wrap_I64 -> i32.wrap_i64).
   function Hex_Bits (Value : Interfaces.Unsigned_64; Width : Positive) return String;
   --  "0x" followed by exactly Width upper-case hex digits of Value.
   function Hex_Digits (Scalar : Natural) return String;
   function Indent (Level : Natural) return String;
   function Indexed_Operand_Token (Item : Instructions.Instruction) return String;
   --  Text form for Call / Local_Get / Local_Set.
   function Instruction_Token (Item : Instructions.Instruction) return String;
   function Memory_Access_Token (Operation : Opcodes.Opcode) return String;
   --  Text token for i64-addressed load/store opcodes.
   function Memory_Helper_Token (Operation : Opcodes.Opcode) return String;
   --  Text token for Memory_* helper opcodes.
   function Memory_Token (Operation : Opcodes.Opcode) return String;
   --  Text token for Memory_* and i64-addressed load/store opcodes.
   function Result_Clause (Return_Types : Types.Value_Type_Sequence) return String;
   --  `(result unit)` when empty; otherwise `(result t1 t2 ...)`.
   function Stack_Arithmetic_Token (Operation : Opcodes.Opcode) return String;
   function Stack_Boolean_Token (Operation : Opcodes.Opcode) return String;
   function Stack_Compare_Token (Operation : Opcodes.Opcode) return String;
   --  Text token for void / valued structured-if opcodes.
   function Stack_Structured_If_Token (Operation : Opcodes.Opcode) return String;
   function Structure_Control_Token (Item : Instructions.Instruction) return String;
   --  Text form for Block / Begin_Loop / End_* / Br / Br_If / Drop.
   --  Text form for Add/Sub/Mul/Div_S/Rem_S/Mod nullary opcodes.
   function Type_Token (The_Type : Types.Value_Type) return String;
   function Unsigned_Image (Value : Interfaces.Unsigned_32) return String;

   procedure Append_Body
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Body_Instrs : Instructions.Instruction_Sequence) is
   begin
      if Instructions.Length (Body_Instrs) = 0 then
         return;
      end if;

      Append_Line (Buffer, Indent (2) & "(body");
      for Instruction_Index in 1 .. Instructions.Length (Body_Instrs) loop
         declare
            Token : constant String := Instruction_Token (Instructions.Element (Body_Instrs, Instruction_Index));
         begin
            if Instruction_Index < Instructions.Length (Body_Instrs) then
               Append_Line (Buffer, Indent (3) & Token);
            else
               Append_Line (Buffer, Indent (3) & Token & ")");
            end if;
         end;
      end loop;
   end Append_Body;

   procedure Append_Dependencies (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Module : Modules.Module)
   is
   begin
      for Dependency_Index in 1 .. Modules.Dependency_Count (The_Module) loop
         Ada.Strings.Unbounded.Append (Buffer, Indent (1) & "(dependency ");
         Append_Quoted (Buffer, Modules.Dependency_Name (The_Module, Dependency_Index));
         Ada.Strings.Unbounded.Append (Buffer, " (version ");
         Append_Quoted (Buffer, Modules.Dependency_Version (The_Module, Dependency_Index));
         Append_Line (Buffer, "))");
      end loop;
   end Append_Dependencies;

   procedure Append_From_Dependency
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Subroutine : Subroutines.Subroutine)
   is
      From_Dep : constant Subroutines.From_Dependency_Option := Subroutines.From_Dependency (The_Subroutine);
   begin
      case From_Dep.Present is
         when False =>
            null;

         when True  =>
            Ada.Strings.Unbounded.Append (Buffer, Indent (2) & "(from-dependency ");
            Append_Quoted (Buffer, Ada.Strings.Unbounded.To_String (From_Dep.Module_Name));
            Append_Line (Buffer, ")");
      end case;
   end Append_From_Dependency;

   procedure Append_Index (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Module : Modules.Module) is
      Count : constant Natural := Modules.Subroutine_Count (The_Module);
   begin
      if Count = 0 then
         return;
      end if;

      Append_Line (Buffer, Indent (1) & "(index");
      for Subroutine_Index in 1 .. Count loop
         declare
            The_Subroutine  : constant Subroutines.Subroutine := Modules.Get_Subroutine (The_Module, Subroutine_Index);
            The_Signature   : constant Subroutines.Signature := Subroutines.Get_Signature (The_Subroutine);
            Parameter_Count : constant Natural := Types.Length (The_Signature.Parameters);
            Id_Image        : constant String := Unsigned_Image (Interfaces.Unsigned_32 (Subroutine_Index));
         begin
            Ada.Strings.Unbounded.Append (Buffer, Indent (2) & "(" & Id_Image & " ");
            Append_Quoted (Buffer, Ada.Strings.Unbounded.To_String (The_Signature.Name));
            if Parameter_Count > 0 then
               Ada.Strings.Unbounded.Append (Buffer, " (param");
               for Parameter_Index in 1 .. Parameter_Count loop
                  declare
                     The_Parameter : constant Types.Parameter :=
                       Types.Element (The_Signature.Parameters, Parameter_Index);
                  begin
                     Ada.Strings.Unbounded.Append (Buffer, " ");
                     Append_Quoted (Buffer, Ada.Strings.Unbounded.To_String (The_Parameter.Name));
                     Ada.Strings.Unbounded.Append (Buffer, " " & Type_Token (The_Parameter.The_Type));
                  end;
               end loop;
               Ada.Strings.Unbounded.Append (Buffer, ")");
            end if;
            Append_Line (Buffer, " " & Result_Clause (The_Signature.Return_Types) & ")");
         end;
      end loop;
      Append_Line (Buffer, Indent (1) & ")");
   end Append_Index;

   procedure Append_Line (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Text : String) is
   begin
      Ada.Strings.Unbounded.Append (Buffer, Text);
      Ada.Strings.Unbounded.Append (Buffer, ASCII.LF);
   end Append_Line;

   procedure Append_Locals
     (Buffer        : in out Ada.Strings.Unbounded.Unbounded_String;
      The_Signature : Subroutines.Signature;
      Locals        : Types.Parameter_Sequence)
   is
      Parameter_Count : constant Natural := Types.Length (The_Signature.Parameters);
      Local_Count     : constant Natural := Types.Length (Locals);
   begin
      if Parameter_Count + Local_Count = 0 then
         return;
      end if;

      Ada.Strings.Unbounded.Append (Buffer, Indent (2) & "(locals");
      for Parameter_Index in 1 .. Parameter_Count loop
         declare
            The_Parameter : constant Types.Parameter := Types.Element (The_Signature.Parameters, Parameter_Index);
         begin
            Ada.Strings.Unbounded.Append
              (Buffer, " (" & Unsigned_Image (Interfaces.Unsigned_32 (Parameter_Index)) & " ");
            Append_Quoted (Buffer, Ada.Strings.Unbounded.To_String (The_Parameter.Name));
            Ada.Strings.Unbounded.Append (Buffer, " " & Type_Token (The_Parameter.The_Type) & " param)");
         end;
      end loop;
      for Local_Index in 1 .. Local_Count loop
         declare
            The_Local : constant Types.Parameter := Types.Element (Locals, Local_Index);
            Slot      : constant Natural := Parameter_Count + Local_Index;
         begin
            Ada.Strings.Unbounded.Append (Buffer, " (" & Unsigned_Image (Interfaces.Unsigned_32 (Slot)) & " ");
            Append_Quoted (Buffer, Ada.Strings.Unbounded.To_String (The_Local.Name));
            Ada.Strings.Unbounded.Append (Buffer, " " & Type_Token (The_Local.The_Type) & ")");
         end;
      end loop;
      Append_Line (Buffer, ")");
   end Append_Locals;

   procedure Append_Module_Header (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Module : Modules.Module)
   is
   begin
      Append_Line (Buffer, "(module");
      Append_Line (Buffer, Indent (1) & "(lir-version 1 0)");
      Ada.Strings.Unbounded.Append (Buffer, Indent (1) & "(module-version ");
      Append_Quoted (Buffer, Modules.Module_Version (The_Module));
      Append_Line (Buffer, ")");
      Ada.Strings.Unbounded.Append (Buffer, Indent (1) & "(name ");
      Append_Quoted (Buffer, Modules.Name (The_Module));
      Append_Line (Buffer, ")");
      if Modules.Flags (The_Module) /= 0 then
         Append_Line
           (Buffer,
            Indent (1) & "(flags " & Unsigned_Image (Interfaces.Unsigned_32 (Modules.Flags (The_Module))) & ")");
      end if;
   end Append_Module_Header;

   procedure Append_Module_Origin (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Module : Modules.Module)
   is
      Origin_Value : constant Modules.Origin_Option := Modules.Origin (The_Module);
   begin
      case Origin_Value.Present is
         when False =>
            null;

         when True  =>
            Append_Line (Buffer, Indent (1) & "(origin");
            Ada.Strings.Unbounded.Append (Buffer, Indent (2) & "(filename ");
            Append_Quoted (Buffer, Source.To_Utf_8 (Origin_Value.Value.Filename));
            Append_Line (Buffer, ")");
            Append_Span (Buffer, "name-span", Origin_Value.Value.Name_Span, Indentation => 2);
            Append_Span (Buffer, "span", Origin_Value.Value.Span, Indentation => 2);
            Append_Line (Buffer, Indent (1) & ")");
      end case;
   end Append_Module_Origin;

   procedure Append_Native
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Subroutine : Subroutines.Subroutine)
   is
      The_Native : constant Subroutines.Native_Binding_Option := Subroutines.Native (The_Subroutine);
   begin
      case The_Native.Present is
         when False =>
            null;

         when True  =>
            Ada.Strings.Unbounded.Append (Buffer, Indent (2) & "(native ");
            Append_Quoted (Buffer, Ada.Strings.Unbounded.To_String (The_Native.Value.Library));
            Ada.Strings.Unbounded.Append (Buffer, " ");
            Append_Quoted (Buffer, Ada.Strings.Unbounded.To_String (The_Native.Value.Function_Name));
            Append_Line (Buffer, ")");
      end case;
   end Append_Native;

   procedure Append_Position (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Position : Source.Source_Position)
   is
   begin
      Ada.Strings.Unbounded.Append
        (Buffer,
         "(position (byte "
         & Unsigned_Image (Interfaces.Unsigned_32 (Position.Byte_Index))
         & ") (row "
         & Unsigned_Image (Interfaces.Unsigned_32 (Position.Line))
         & ") (column "
         & Unsigned_Image (Interfaces.Unsigned_32 (Position.Column))
         & "))");
   end Append_Position;

   procedure Append_Quoted (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Text : String) is
      Index : Positive := Text'First;
   begin
      Ada.Strings.Unbounded.Append (Buffer, '"');
      while Index <= Text'Last loop
         declare
            Point  : Lovelace.Common.Utf_8.Code_Point;
            Length : Natural;
            Valid  : Boolean;
         begin
            Lovelace.Common.Utf_8.Decode (Text, Index, Point, Length, Valid);
            if not Valid then
               --  Validate already required UTF-8 names.
               raise Program_Error with "invalid UTF-8 in Append_Quoted after Validate";
            end if;
            declare
               Scalar : constant Natural := Wide_Wide_Character'Pos (Point);
            begin
               if Point = Wide_Wide_Character'Val (Character'Pos ('"')) then
                  Ada.Strings.Unbounded.Append (Buffer, "\""");
               elsif Point = Wide_Wide_Character'Val (Character'Pos ('\')) then
                  Ada.Strings.Unbounded.Append (Buffer, "\\");
               elsif Point = Wide_Wide_Character'Val (10) then
                  Ada.Strings.Unbounded.Append (Buffer, "\n");
               elsif Point = Wide_Wide_Character'Val (13) then
                  Ada.Strings.Unbounded.Append (Buffer, "\r");
               elsif Point = Wide_Wide_Character'Val (9) then
                  Ada.Strings.Unbounded.Append (Buffer, "\t");
               elsif Scalar < 32 or else Scalar > 126 then
                  Ada.Strings.Unbounded.Append (Buffer, "\u{");
                  Ada.Strings.Unbounded.Append (Buffer, Hex_Digits (Scalar));
                  Ada.Strings.Unbounded.Append (Buffer, "}");
               else
                  Ada.Strings.Unbounded.Append (Buffer, Text (Index .. Index + Length - 1));
               end if;
            end;
            Index := Index + Length;
         end;
      end loop;
      Ada.Strings.Unbounded.Append (Buffer, '"');
   end Append_Quoted;

   procedure Append_Span
     (Buffer      : in out Ada.Strings.Unbounded.Unbounded_String;
      Form_Name   : String;
      Span        : Source.Source_Span;
      Indentation : Natural) is
   begin
      Ada.Strings.Unbounded.Append (Buffer, Indent (Indentation) & "(" & Form_Name & " ");
      Append_Position (Buffer, Span.First);
      Ada.Strings.Unbounded.Append (Buffer, " ");
      Append_Position (Buffer, Span.Last);
      Append_Line (Buffer, ")");
   end Append_Span;

   procedure Append_Subroutine
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Module : Modules.Module; Subroutine_Index : Positive)
   is
      The_Subroutine : constant Subroutines.Subroutine := Modules.Get_Subroutine (The_Module, Subroutine_Index);
      The_Signature  : constant Subroutines.Signature := Subroutines.Get_Signature (The_Subroutine);
   begin
      Append_Line (Buffer, Indent (1) & "(subroutine");
      Ada.Strings.Unbounded.Append (Buffer, Indent (2) & "(name ");
      Append_Quoted (Buffer, Ada.Strings.Unbounded.To_String (The_Signature.Name));
      Append_Line (Buffer, ")");

      Append_From_Dependency (Buffer, The_Subroutine);
      Append_Subroutine_Origin (Buffer, The_Subroutine);

      Append_Line (Buffer, Indent (2) & Result_Clause (The_Signature.Return_Types));

      Append_Subroutine_Flags (Buffer, Subroutines.Get_Flags (The_Subroutine));
      Append_Native (Buffer, The_Subroutine);
      Append_Locals (Buffer, The_Signature, Subroutines.Get_Locals (The_Subroutine));
      Append_Body (Buffer, Subroutines.Get_Instructions (The_Subroutine));
      Append_Line (Buffer, Indent (1) & ")");
   end Append_Subroutine;

   procedure Append_Subroutine_Flags
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; Flags_Value : Subroutines.Subroutine_Flags) is
   begin
      if Flags_Value = 0 then
         return;
      end if;

      Ada.Strings.Unbounded.Append (Buffer, Indent (2) & "(flags");
      if Subroutines.Has_Export (Flags_Value) then
         Ada.Strings.Unbounded.Append (Buffer, " export");
      end if;
      if Subroutines.Has_Entrypoint (Flags_Value) then
         Ada.Strings.Unbounded.Append (Buffer, " entrypoint");
      end if;
      if Subroutines.Has_Native (Flags_Value) then
         Ada.Strings.Unbounded.Append (Buffer, " native");
      end if;
      if Subroutines.Has_Intrinsic (Flags_Value) then
         Ada.Strings.Unbounded.Append (Buffer, " intrinsic");
      end if;
      Append_Line (Buffer, ")");
   end Append_Subroutine_Flags;

   procedure Append_Subroutine_Origin
     (Buffer : in out Ada.Strings.Unbounded.Unbounded_String; The_Subroutine : Subroutines.Subroutine)
   is
      Origin_Value : constant Subroutines.Origin_Option := Subroutines.Origin (The_Subroutine);
   begin
      case Origin_Value.Present is
         when False =>
            null;

         when True  =>
            Append_Line (Buffer, Indent (2) & "(origin");
            Ada.Strings.Unbounded.Append (Buffer, Indent (3) & "(filename ");
            Append_Quoted (Buffer, Source.To_Utf_8 (Origin_Value.Value.Filename));
            Append_Line (Buffer, ")");
            Append_Span (Buffer, "name-span", Origin_Value.Value.Name_Span, Indentation => 3);
            Append_Span (Buffer, "span", Origin_Value.Value.Span, Indentation => 3);
            Append_Line (Buffer, Indent (2) & ")");
      end case;
   end Append_Subroutine_Origin;

   function Constant_Instruction_Token (Item : Instructions.Instruction) return String is
   begin
      case Item.Operation is
         when Opcodes.Constant_I64 =>
            return
              "(i64.const "
              & Ada.Strings.Fixed.Trim (Interfaces.Integer_64'Image (Item.Immediate_I64), Ada.Strings.Left)
              & ")";

         when Opcodes.Constant_F32 =>
            return "(f32.const (bits " & Hex_Bits (Interfaces.Unsigned_64 (Item.Immediate_F32), 8) & "))";

         when Opcodes.Constant_F64 =>
            return "(f64.const (bits " & Hex_Bits (Item.Immediate_F64, 16) & "))";

         when Opcodes.Constant_I32 =>
            return Constant_Token (Item.Immediate_I32);

         when others               =>
            return "(noop)";
      end case;
   end Constant_Instruction_Token;

   function Constant_Token (Value : Interfaces.Integer_32) return String is
      Image : constant String := Interfaces.Integer_32'Image (Value);
   begin
      if Image'Length > 0 and then Image (Image'First) = ' ' then
         return "(i32.const " & Image (Image'First + 1 .. Image'Last) & ")";
      end if;
      return "(i32.const " & Image & ")";
   end Constant_Token;

   function Derived_Token (Operation : Opcodes.Opcode) return String is
      use type Opcodes.Opcode;
      Image : constant String := Ada.Characters.Handling.To_Lower (Opcodes.Opcode'Image (Operation));
   begin
      if Operation = Opcodes.Unreachable then
         return "(unreachable)";
      end if;
      if Operation in Opcodes.I32_Extend8_S .. Opcodes.F32_Demote_F64 then
         return "(" & Image (Image'First .. Image'First + 2) & "." & Image (Image'First + 4 .. Image'Last) & ")";
      end if;
      return "(" & Image (Image'Last - 2 .. Image'Last) & "." & Image (Image'First .. Image'Last - 4) & ")";
   end Derived_Token;

   function Hex_Bits (Value : Interfaces.Unsigned_64; Width : Positive) return String is
      Hex     : constant String := "0123456789ABCDEF";
      Result  : String (1 .. Width);
      Scratch : Interfaces.Unsigned_64 := Value;
   begin
      for Position in reverse Result'Range loop
         Result (Position) := Hex (Natural (Scratch mod 16) + 1);
         Scratch := Scratch / 16;
      end loop;
      return "0x" & Result;
   end Hex_Bits;

   function Hex_Digits (Scalar : Natural) return String is
      Hex           : constant String := "0123456789ABCDEF";
      Digits_Needed : Natural := 1;
      Value         : Natural := Scalar;
      Scratch       : Natural := Scalar;
   begin
      while Scratch >= 16 loop
         Digits_Needed := Digits_Needed + 1;
         Scratch := Scratch / 16;
      end loop;
      Digits_Needed := Natural'Max (4, Digits_Needed);
      declare
         Result : String (1 .. Digits_Needed);
      begin
         for Position in reverse Result'Range loop
            Result (Position) := Hex (Value mod 16 + 1);
            Value := Value / 16;
         end loop;
         return Result;
      end;
   end Hex_Digits;

   function Indent (Level : Natural) return String is
      Spaces : constant String (1 .. Level * 2) := (others => ' ');
   begin
      return Spaces;
   end Indent;

   function Indexed_Operand_Token (Item : Instructions.Instruction) return String is
   begin
      case Item.Operation is
         when Opcodes.Call      =>
            return "(call " & Unsigned_Image (Item.Target_Index) & ")";

         when Opcodes.Local_Get =>
            return "(local.get " & Unsigned_Image (Item.Local_Index) & ")";

         when Opcodes.Local_Set =>
            return "(local.set " & Unsigned_Image (Item.Local_Index) & ")";

         when others            =>
            return "(noop)";
      end case;
   end Indexed_Operand_Token;

   function Instruction_Token (Item : Instructions.Instruction) return String is
   begin
      case Item.Operation is
         when Opcodes.No_Operation                                                                      =>
            return "(noop)";

         when Opcodes.Constant_I32 | Opcodes.Constant_I64 | Opcodes.Constant_F32 | Opcodes.Constant_F64 =>
            return Constant_Instruction_Token (Item);

         when Opcodes.Call | Opcodes.Local_Get | Opcodes.Local_Set                                      =>
            return Indexed_Operand_Token (Item);

         when Opcodes.Add_I32
            | Opcodes.Sub_I32
            | Opcodes.Mul_I32
            | Opcodes.Div_S_I32
            | Opcodes.Rem_S_I32
            | Opcodes.Mod_I32                                                                           =>
            return Stack_Arithmetic_Token (Item.Operation);

         when Opcodes.Eq_I32
            | Opcodes.Ne_I32
            | Opcodes.Lt_S_I32
            | Opcodes.Gt_S_I32
            | Opcodes.Le_S_I32
            | Opcodes.Ge_S_I32
            | Opcodes.Spaceship_I32
            | Opcodes.And_I32                                                                           =>
            return Stack_Compare_Token (Item.Operation);

         when Opcodes.Or_I32
            | Opcodes.Eqz_I32
            | Opcodes.And_Then_I32
            | Opcodes.Or_Else_I32
            | Opcodes.End_Short_Circuit
            | Opcodes.If_I32
            | Opcodes.Else_Branch
            | Opcodes.End_If
            | Opcodes.If_Result_I32
            | Opcodes.If_Result_F32
            | Opcodes.If_Result_F64
            | Opcodes.Else_Result
            | Opcodes.End_If_Result                                                                     =>
            return Stack_Boolean_Token (Item.Operation);

         when Opcodes.Div_U_I32 .. Opcodes.Eqz_I64                                                      =>
            return Derived_Token (Item.Operation);

         when Opcodes.Block
            | Opcodes.Begin_Loop
            | Opcodes.End_Block
            | Opcodes.End_Loop
            | Opcodes.Br
            | Opcodes.Br_If
            | Opcodes.Drop                                                                              =>
            return Structure_Control_Token (Item);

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
            | Opcodes.F64_Store                                                                         =>
            return Memory_Token (Item.Operation);
      end case;
   end Instruction_Token;

   function Memory_Access_Token (Operation : Opcodes.Opcode) return String is
   begin
      case Operation is
         when Opcodes.I32_Load8_U =>
            return "(i32.load8_u)";

         when Opcodes.I32_Store8  =>
            return "(i32.store8)";

         when Opcodes.I32_Load    =>
            return "(i32.load)";

         when Opcodes.I32_Store   =>
            return "(i32.store)";

         when Opcodes.I64_Load    =>
            return "(i64.load)";

         when Opcodes.I64_Store   =>
            return "(i64.store)";

         when Opcodes.F32_Load    =>
            return "(f32.load)";

         when Opcodes.F32_Store   =>
            return "(f32.store)";

         when Opcodes.F64_Load    =>
            return "(f64.load)";

         when Opcodes.F64_Store   =>
            return "(f64.store)";

         when others              =>
            return "(noop)";
      end case;
   end Memory_Access_Token;

   function Memory_Helper_Token (Operation : Opcodes.Opcode) return String is
   begin
      case Operation is
         when Opcodes.Memory_Allocate   =>
            return "(memory.allocate)";

         when Opcodes.Memory_Deallocate =>
            return "(memory.deallocate)";

         when Opcodes.Memory_Save       =>
            return "(memory.save)";

         when Opcodes.Memory_Restore    =>
            return "(memory.restore)";

         when Opcodes.Memory_Reset      =>
            return "(memory.reset)";

         when Opcodes.Memory_Fill       =>
            return "(memory.fill)";

         when others                    =>
            return "(noop)";
      end case;
   end Memory_Helper_Token;

   function Memory_Token (Operation : Opcodes.Opcode) return String is
   begin
      case Operation is
         when Opcodes.Memory_Allocate
            | Opcodes.Memory_Deallocate
            | Opcodes.Memory_Save
            | Opcodes.Memory_Restore
            | Opcodes.Memory_Reset
            | Opcodes.Memory_Fill                                                             =>
            return Memory_Helper_Token (Operation);

         when Opcodes.I32_Load8_U
            | Opcodes.I32_Store8
            | Opcodes.I32_Load
            | Opcodes.I32_Store
            | Opcodes.I64_Load
            | Opcodes.I64_Store
            | Opcodes.F32_Load
            | Opcodes.F32_Store
            | Opcodes.F64_Load
            | Opcodes.F64_Store                                                              =>
            return Memory_Access_Token (Operation);

         when others                                                                          =>
            return "(noop)";
      end case;
   end Memory_Token;

   function Print (The_Module : Modules.Module) return Write_Result is
      Rendered : constant To_Text_Result := To_Text (The_Module);
   begin
      case Rendered.Ok is
         when False =>
            return (Ok => False, Error => Rendered.Error);

         when True  =>
            Ada.Text_IO.Put (Ada.Strings.Unbounded.To_String (Rendered.Value));
            return (Ok => True);
      end case;
   end Print;

   function Result_Clause (Return_Types : Types.Value_Type_Sequence) return String is
      Buffer : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Ada.Strings.Unbounded.Append (Buffer, "(result");
      if Types.Length (Return_Types) = 0 then
         Ada.Strings.Unbounded.Append (Buffer, " unit");
      else
         for Index in 1 .. Types.Length (Return_Types) loop
            Ada.Strings.Unbounded.Append (Buffer, " " & Type_Token (Types.Element (Return_Types, Index)));
         end loop;
      end if;
      Ada.Strings.Unbounded.Append (Buffer, ")");
      return Ada.Strings.Unbounded.To_String (Buffer);
   end Result_Clause;

   function Stack_Arithmetic_Token (Operation : Opcodes.Opcode) return String is
   begin
      case Operation is
         when Opcodes.Add_I32   =>
            return "(i32.add)";

         when Opcodes.Sub_I32   =>
            return "(i32.sub)";

         when Opcodes.Mul_I32   =>
            return "(i32.mul)";

         when Opcodes.Div_S_I32 =>
            return "(i32.div_s)";

         when Opcodes.Rem_S_I32 =>
            return "(i32.rem_s)";

         when Opcodes.Mod_I32   =>
            return "(i32.mod)";

         when others            =>
            return "(noop)";
      end case;
   end Stack_Arithmetic_Token;

   function Stack_Boolean_Token (Operation : Opcodes.Opcode) return String is
   begin
      case Operation is
         when Opcodes.Or_I32            =>
            return "(i32.or)";

         when Opcodes.Eqz_I32           =>
            return "(i32.eqz)";

         when Opcodes.And_Then_I32      =>
            return "(i32.and_then)";

         when Opcodes.Or_Else_I32       =>
            return "(i32.or_else)";

         when Opcodes.End_Short_Circuit =>
            return "(end_short_circuit)";

         when Opcodes.If_I32
            | Opcodes.Else_Branch
            | Opcodes.End_If
            | Opcodes.If_Result_I32
            | Opcodes.If_Result_F32
            | Opcodes.If_Result_F64
            | Opcodes.Else_Result
            | Opcodes.End_If_Result     =>
            return Stack_Structured_If_Token (Operation);

         when others                    =>
            return "(noop)";
      end case;
   end Stack_Boolean_Token;

   function Stack_Compare_Token (Operation : Opcodes.Opcode) return String is
   begin
      case Operation is
         when Opcodes.Eq_I32        =>
            return "(i32.eq)";

         when Opcodes.Ne_I32        =>
            return "(i32.ne)";

         when Opcodes.Lt_S_I32      =>
            return "(i32.lt_s)";

         when Opcodes.Gt_S_I32      =>
            return "(i32.gt_s)";

         when Opcodes.Le_S_I32      =>
            return "(i32.le_s)";

         when Opcodes.Ge_S_I32      =>
            return "(i32.ge_s)";

         when Opcodes.Spaceship_I32 =>
            return "(i32.spaceship)";

         when Opcodes.And_I32       =>
            return "(i32.and)";

         when others                =>
            return "(noop)";
      end case;
   end Stack_Compare_Token;

   function Stack_Structured_If_Token (Operation : Opcodes.Opcode) return String is
   begin
      case Operation is
         when Opcodes.If_I32        =>
            return "(i32.if)";

         when Opcodes.Else_Branch   =>
            return "(else)";

         when Opcodes.End_If        =>
            return "(end_if)";

         when Opcodes.If_Result_I32 =>
            return "(i32.if_result)";

         when Opcodes.If_Result_F32 =>
            return "(f32.if_result)";

         when Opcodes.If_Result_F64 =>
            return "(f64.if_result)";

         when Opcodes.Else_Result   =>
            return "(else_result)";

         when Opcodes.End_If_Result =>
            return "(end_if_result)";

         when others                =>
            return "(noop)";
      end case;
   end Stack_Structured_If_Token;

   function Structure_Control_Token (Item : Instructions.Instruction) return String is
   begin
      case Item.Operation is
         when Opcodes.Block      =>
            return "(block)";

         when Opcodes.Begin_Loop =>
            return "(loop)";

         when Opcodes.End_Block  =>
            return "(end_block)";

         when Opcodes.End_Loop   =>
            return "(end_loop)";

         when Opcodes.Br         =>
            return "(br " & Unsigned_Image (Item.Label_Depth) & ")";

         when Opcodes.Br_If      =>
            return "(br_if " & Unsigned_Image (Item.Label_Depth) & ")";

         when Opcodes.Drop       =>
            return "(drop)";

         when others             =>
            return "(noop)";
      end case;
   end Structure_Control_Token;

   function To_Text (The_Module : Modules.Module) return To_Text_Result is
      Validation : constant Errors.Validation_Results.Result := Modules.Validate (The_Module);
   begin
      case Validation.Ok is
         when False =>
            return (Ok => False, Error => Validation.Error);

         when True  =>
            null;
      end case;

      declare
         Buffer : Ada.Strings.Unbounded.Unbounded_String;
      begin
         Append_Module_Header (Buffer, The_Module);
         Append_Module_Origin (Buffer, The_Module);
         Append_Dependencies (Buffer, The_Module);
         Append_Index (Buffer, The_Module);

         for Subroutine_Index in 1 .. Modules.Subroutine_Count (The_Module) loop
            Append_Subroutine (Buffer, The_Module, Subroutine_Index);
         end loop;

         Append_Line (Buffer, ")");
         return (Ok => True, Value => Buffer);
      end;
   end To_Text;

   --  Fixed-width TLIR type tokens (trim trailing spaces on use).
   Type_Tokens : constant array (Types.Value_Type) of String (1 .. 4) :=
     [Types.Unit => "unit",
      Types.I8   => "i8  ",
      Types.I16  => "i16 ",
      Types.I32  => "i32 ",
      Types.I64  => "i64 ",
      Types.U8   => "u8  ",
      Types.U16  => "u16 ",
      Types.U32  => "u32 ",
      Types.U64  => "u64 ",
      Types.F32  => "f32 ",
      Types.F64  => "f64 "];

   function Type_Token (The_Type : Types.Value_Type) return String is
   begin
      return Ada.Strings.Fixed.Trim (Type_Tokens (The_Type), Ada.Strings.Right);
   end Type_Token;

   function Unsigned_Image (Value : Interfaces.Unsigned_32) return String is
      Image : constant String := Interfaces.Unsigned_32'Image (Value);
   begin
      --  Unsigned_32'Image always has a leading space.
      return Ada.Strings.Fixed.Trim (Image, Ada.Strings.Left);
   end Unsigned_Image;

   function Write (The_Module : Modules.Module; Path : String) return Write_Result is
      Rendered : constant To_Text_Result := To_Text (The_Module);
   begin
      case Rendered.Ok is
         when False =>
            return (Ok => False, Error => Rendered.Error);

         when True  =>
            declare
               Descriptor : constant GNAT.OS_Lib.File_Descriptor := GNAT.OS_Lib.Create_File (Path, GNAT.OS_Lib.Binary);
               Text       : constant String := Ada.Strings.Unbounded.To_String (Rendered.Value);
            begin
               if Descriptor = GNAT.OS_Lib.Invalid_FD then
                  return (Ok => False, Error => Errors.Io_Failure);
               end if;

               if Text'Length > 0 then
                  declare
                     Buffer  : Ada.Streams.Stream_Element_Array (1 .. Ada.Streams.Stream_Element_Offset (Text'Length));
                     Written : Integer;
                  begin
                     for Index in Text'Range loop
                        Buffer (Ada.Streams.Stream_Element_Offset (Index - Text'First + 1)) :=
                          Ada.Streams.Stream_Element (Character'Pos (Text (Index)));
                     end loop;
                     Written := GNAT.OS_Lib.Write (Descriptor, Buffer'Address, Buffer'Length);
                     if Written /= Integer (Buffer'Length) then
                        GNAT.OS_Lib.Close (Descriptor);
                        return (Ok => False, Error => Errors.Io_Failure);
                     end if;
                  end;
               end if;

               GNAT.OS_Lib.Close (Descriptor);
               return (Ok => True);
            end;
      end case;
   end Write;

end Lovelace.Lir.Text;
