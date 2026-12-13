with Ada.Strings;
with Ada.Strings.Fixed;

with Lovelace.Compiler.Semantics.Typecheck;
with Lovelace.Compiler.Types;
with Lovelace.Lir.Instructions;
with Lovelace.Lir.Types;

package body Lovelace.Compiler.Ir_Generator.Numeric is

   package Opcodes renames Lovelace.Lir.Opcodes;
   package Subroutines renames Lovelace.Lir.Subroutines;
   package Typecheck renames Lovelace.Compiler.Semantics.Typecheck;
   package Types renames Lovelace.Compiler.Types;

   use type Interfaces.Integer_64;
   use type Interfaces.Unsigned_64;
   use type Lovelace_Types.Type_Class;
   use type Types.Integer_Size;
   use type Types.Float_Size;
   use type Types.Signedness;
   use type Ast.Binary_Operator;
   use type Opcodes.Opcode;

   type Operator_Row is array (Ast.Binary_Operator) of Opcodes.Opcode;

   --  Arithmetic / comparison / spaceship opcode per family (No_Operation: not a numeric operator for it).
   Binary_Opcode : constant array (Op_Class) of Operator_Row :=
     [Signed_32   =>
        [Ast.Add           => Opcodes.Add_I32,
         Ast.Subtract      => Opcodes.Sub_I32,
         Ast.Multiply      => Opcodes.Mul_I32,
         Ast.Divide        => Opcodes.Div_S_I32,
         Ast.Modulo        => Opcodes.Mod_I32,
         Ast.Remainder     => Opcodes.Rem_S_I32,
         Ast.Equal         => Opcodes.Eq_I32,
         Ast.Not_Equal     => Opcodes.Ne_I32,
         Ast.Less          => Opcodes.Lt_S_I32,
         Ast.Less_Equal    => Opcodes.Le_S_I32,
         Ast.Greater       => Opcodes.Gt_S_I32,
         Ast.Greater_Equal => Opcodes.Ge_S_I32,
         Ast.Spaceship     => Opcodes.Spaceship_I32,
         others            => Opcodes.No_Operation],
      Unsigned_32 =>
        [Ast.Add           => Opcodes.Add_I32,
         Ast.Subtract      => Opcodes.Sub_I32,
         Ast.Multiply      => Opcodes.Mul_I32,
         Ast.Divide        => Opcodes.Div_U_I32,
         Ast.Modulo        => Opcodes.Rem_U_I32,
         Ast.Remainder     => Opcodes.Rem_U_I32,
         Ast.Equal         => Opcodes.Eq_I32,
         Ast.Not_Equal     => Opcodes.Ne_I32,
         Ast.Less          => Opcodes.Lt_U_I32,
         Ast.Less_Equal    => Opcodes.Le_U_I32,
         Ast.Greater       => Opcodes.Gt_U_I32,
         Ast.Greater_Equal => Opcodes.Ge_U_I32,
         Ast.Spaceship     => Opcodes.Spaceship_I32,
         others            => Opcodes.No_Operation],
      Signed_64   =>
        [Ast.Add           => Opcodes.Add_I64,
         Ast.Subtract      => Opcodes.Sub_I64,
         Ast.Multiply      => Opcodes.Mul_I64,
         Ast.Divide        => Opcodes.Div_S_I64,
         Ast.Modulo        => Opcodes.Mod_I64,
         Ast.Remainder     => Opcodes.Rem_S_I64,
         Ast.Equal         => Opcodes.Eq_I64,
         Ast.Not_Equal     => Opcodes.Ne_I64,
         Ast.Less          => Opcodes.Lt_S_I64,
         Ast.Less_Equal    => Opcodes.Le_S_I64,
         Ast.Greater       => Opcodes.Gt_S_I64,
         Ast.Greater_Equal => Opcodes.Ge_S_I64,
         Ast.Spaceship     => Opcodes.Spaceship_I64,
         others            => Opcodes.No_Operation],
      Unsigned_64 =>
        [Ast.Add           => Opcodes.Add_I64,
         Ast.Subtract      => Opcodes.Sub_I64,
         Ast.Multiply      => Opcodes.Mul_I64,
         Ast.Divide        => Opcodes.Div_U_I64,
         Ast.Modulo        => Opcodes.Rem_U_I64,
         Ast.Remainder     => Opcodes.Rem_U_I64,
         Ast.Equal         => Opcodes.Eq_I64,
         Ast.Not_Equal     => Opcodes.Ne_I64,
         Ast.Less          => Opcodes.Lt_U_I64,
         Ast.Less_Equal    => Opcodes.Le_U_I64,
         Ast.Greater       => Opcodes.Gt_U_I64,
         Ast.Greater_Equal => Opcodes.Ge_U_I64,
         Ast.Spaceship     => Opcodes.Spaceship_I64,
         others            => Opcodes.No_Operation],
      Float_32    =>
        [Ast.Add           => Opcodes.Add_F32,
         Ast.Subtract      => Opcodes.Sub_F32,
         Ast.Multiply      => Opcodes.Mul_F32,
         Ast.Divide        => Opcodes.Div_F32,
         Ast.Equal         => Opcodes.Eq_F32,
         Ast.Not_Equal     => Opcodes.Ne_F32,
         Ast.Less          => Opcodes.Lt_F32,
         Ast.Less_Equal    => Opcodes.Le_F32,
         Ast.Greater       => Opcodes.Gt_F32,
         Ast.Greater_Equal => Opcodes.Ge_F32,
         Ast.Spaceship     => Opcodes.Spaceship_F32,
         others            => Opcodes.No_Operation],
      Float_64    =>
        [Ast.Add           => Opcodes.Add_F64,
         Ast.Subtract      => Opcodes.Sub_F64,
         Ast.Multiply      => Opcodes.Mul_F64,
         Ast.Divide        => Opcodes.Div_F64,
         Ast.Equal         => Opcodes.Eq_F64,
         Ast.Not_Equal     => Opcodes.Ne_F64,
         Ast.Less          => Opcodes.Lt_F64,
         Ast.Less_Equal    => Opcodes.Le_F64,
         Ast.Greater       => Opcodes.Gt_F64,
         Ast.Greater_Equal => Opcodes.Ge_F64,
         Ast.Spaceship     => Opcodes.Spaceship_F64,
         others            => Opcodes.No_Operation]];

   type Convert_Row is array (Types.Float_Size) of Opcodes.Opcode;

   --  Integer -> float convert per integer family and float width (Signed/Unsigned_32 also cover 8/16-bit).
   Convert_Opcode : constant array (Op_Class range Signed_32 .. Unsigned_64) of Convert_Row :=
     [Signed_32   => [Types.Bits_32 => Opcodes.F32_Convert_I32_S, Types.Bits_64 => Opcodes.F64_Convert_I32_S],
      Unsigned_32 => [Types.Bits_32 => Opcodes.F32_Convert_I32_U, Types.Bits_64 => Opcodes.F64_Convert_I32_U],
      Signed_64   => [Types.Bits_32 => Opcodes.F32_Convert_I64_S, Types.Bits_64 => Opcodes.F64_Convert_I64_S],
      Unsigned_64 => [Types.Bits_32 => Opcodes.F32_Convert_I64_U, Types.Bits_64 => Opcodes.F64_Convert_I64_U]];

   --  Float -> integer truncation per integer family and float width.
   Trunc_Opcode : constant array (Op_Class range Signed_32 .. Unsigned_64) of Convert_Row :=
     [Signed_32   => [Types.Bits_32 => Opcodes.I32_Trunc_F32_S, Types.Bits_64 => Opcodes.I32_Trunc_F64_S],
      Unsigned_32 => [Types.Bits_32 => Opcodes.I32_Trunc_F32_U, Types.Bits_64 => Opcodes.I32_Trunc_F64_U],
      Signed_64   => [Types.Bits_32 => Opcodes.I64_Trunc_F32_S, Types.Bits_64 => Opcodes.I64_Trunc_F64_S],
      Unsigned_64 => [Types.Bits_32 => Opcodes.I64_Trunc_F32_U, Types.Bits_64 => Opcodes.I64_Trunc_F64_U]];

   Bit_Count : constant array (Types.Integer_Size) of Natural :=
     [Types.Bits_8 => 8, Types.Bits_16 => 16, Types.Bits_32 => 32, Types.Bits_64 => 64];

   procedure Append_Integer_Range_Cast
     (Lir_Subroutine : in out Subroutines.Subroutine;
      Source         : Lovelace_Types.Lovelace_Type;
      Target         : Lovelace_Types.Lovelace_Type);
   --  Integer -> integer: range check (trap when out of Target's range), then resize the storage.

   procedure Append_Narrow
     (Lir_Subroutine : in out Subroutines.Subroutine; The_Type : Lovelace_Types.Lovelace_Type);
   --  Re-normalize an i32-stored 8/16-bit result (sign-extend or mask); no-op for other types.

   procedure Append_Op (Lir_Subroutine : in out Subroutines.Subroutine; Operation : Opcodes.Opcode);
   --  Append one immediate-free instruction.

   procedure Append_Range_Trap
     (Lir_Subroutine : in out Subroutines.Subroutine;
      Source         : Lovelace_Types.Lovelace_Type;
      Low_Bound      : Interfaces.Integer_64;
      High_Bound     : Interfaces.Integer_64;
      Check_Low      : Boolean;
      Check_High     : Boolean);
   --  Spill the Source value to a hidden local, trap unless Low_Bound <= value <= High_Bound, reload it.

   function Integer_Of (Signed : Boolean; Size : Types.Integer_Size) return Lovelace_Types.Lovelace_Type;
   --  Concrete integer type with the given signedness and width.

   function Is_Signed (The_Type : Lovelace_Types.Lovelace_Type) return Boolean
   is (The_Type.Expression.The_Signedness = Types.Signed);

   function Is_Wide (The_Type : Lovelace_Types.Lovelace_Type) return Boolean
   is (The_Type.Expression.Integer_Bit_Size = Types.Bits_64);

   function Max_Of (The_Type : Lovelace_Types.Lovelace_Type) return Interfaces.Unsigned_64;
   --  Largest value of a concrete integer type.

   function Min_Of (The_Type : Lovelace_Types.Lovelace_Type) return Interfaces.Integer_64;
   --  Smallest value of a concrete integer type.

   procedure Append_Binary
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operand_Type   : Lovelace_Types.Lovelace_Type;
      Operator       : Ast.Binary_Operator)
   is
      Operation : constant Opcodes.Opcode := Binary_Opcode (Class_Of (Operand_Type)) (Operator);
   begin
      if Operation = Opcodes.No_Operation then
         return;
      end if;

      Append_Op (Lir_Subroutine, Operation);
      if Operator in Ast.Add .. Ast.Remainder then
         Append_Narrow (Lir_Subroutine, Operand_Type);
      end if;
   end Append_Binary;

   procedure Append_Cast
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Source         : Lovelace_Types.Lovelace_Type;
      Target         : Lovelace_Types.Lovelace_Type)
   is
      Source_Float : constant Boolean := Source.Class = Lovelace_Types.Float_Class;
      Target_Float : constant Boolean := Target.Class = Lovelace_Types.Float_Class;
   begin
      if Typecheck.Is_Same_Concrete_Type (Source, Target) then
         return;
      end if;

      if Source_Float and then Target_Float then
         Append_Op
           (Lir_Subroutine,
            (if Target.Expression.Float_Bit_Size = Types.Bits_32
             then Opcodes.F32_Demote_F64
             else Opcodes.F64_Promote_F32));
      elsif Target_Float then
         Append_Op (Lir_Subroutine, Convert_Opcode (Class_Of (Source)) (Target.Expression.Float_Bit_Size));
      elsif Source_Float then
         --  Truncate into the 32/64-bit storage family, then range-check 8/16-bit targets as integer<32>.
         Append_Op (Lir_Subroutine, Trunc_Opcode (Class_Of (Target)) (Source.Expression.Float_Bit_Size));
         if Target.Expression.Integer_Bit_Size in Types.Bits_8 | Types.Bits_16 then
            Append_Integer_Range_Cast (Lir_Subroutine, Integer_Of (Is_Signed (Target), Types.Bits_32), Target);
         end if;
      else
         Append_Integer_Range_Cast (Lir_Subroutine, Source, Target);
      end if;
   end Append_Cast;

   procedure Append_Integer_Constant
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Target         : Lovelace_Types.Lovelace_Type;
      Value          : Interfaces.Integer_64) is
   begin
      if Class_Of (Target) in Signed_64 | Unsigned_64 then
         Subroutines.Append_Instruction
           (Lir_Subroutine, (Operation => Opcodes.Constant_I64, Immediate_I64 => Value));
      else
         Subroutines.Append_Instruction
           (Lir_Subroutine, (Operation => Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32 (Value)));
      end if;
   end Append_Integer_Constant;

   procedure Append_Integer_Range_Cast
     (Lir_Subroutine : in out Subroutines.Subroutine;
      Source         : Lovelace_Types.Lovelace_Type;
      Target         : Lovelace_Types.Lovelace_Type)
   is
      Check_Low  : constant Boolean := Min_Of (Source) < Min_Of (Target);
      Check_High : constant Boolean := Max_Of (Source) > Max_Of (Target);
   begin
      if Check_Low or else Check_High then
         --  A needed high bound is below Max_Of (Source) <= 2**64 - 1, so it fits the signed immediate.
         Append_Range_Trap
           (Lir_Subroutine,
            Source,
            Min_Of (Target),
            (if Check_High then Interfaces.Integer_64 (Max_Of (Target)) else 0),
            Check_Low,
            Check_High);
      end if;

      if Is_Wide (Source) and then not Is_Wide (Target) then
         Append_Op (Lir_Subroutine, Opcodes.I32_Wrap_I64);
      elsif Is_Wide (Target) and then not Is_Wide (Source) then
         Append_Op
           (Lir_Subroutine, (if Is_Signed (Source) then Opcodes.I64_Extend_I32_S else Opcodes.I64_Extend_I32_U));
      end if;

      Append_Narrow (Lir_Subroutine, Target);
   end Append_Integer_Range_Cast;

   procedure Append_Less_Equal
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine; Operand_Type : Lovelace_Types.Lovelace_Type) is
   begin
      Append_Op (Lir_Subroutine, Binary_Opcode (Class_Of (Operand_Type)) (Ast.Less_Equal));
   end Append_Less_Equal;

   procedure Append_Narrow
     (Lir_Subroutine : in out Subroutines.Subroutine; The_Type : Lovelace_Types.Lovelace_Type) is
   begin
      if The_Type.Class /= Lovelace_Types.Integer_Class
        or else The_Type.Expression.Integer_Bit_Size not in Types.Bits_8 | Types.Bits_16
      then
         return;
      end if;

      if Is_Signed (The_Type) then
         Append_Op
           (Lir_Subroutine,
            (if The_Type.Expression.Integer_Bit_Size = Types.Bits_8
             then Opcodes.I32_Extend8_S
             else Opcodes.I32_Extend16_S));
      else
         Append_Integer_Constant (Lir_Subroutine, The_Type, Interfaces.Integer_64 (Max_Of (The_Type)));
         Append_Op (Lir_Subroutine, Opcodes.And_I32);
      end if;
   end Append_Narrow;

   procedure Append_Negate_Prefix
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine; Operand_Type : Lovelace_Types.Lovelace_Type) is
   begin
      if Class_Of (Operand_Type) not in Float_32 | Float_64 then
         Append_Integer_Constant (Lir_Subroutine, Operand_Type, 0);
      end if;
   end Append_Negate_Prefix;

   procedure Append_Negate_Suffix
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine; Operand_Type : Lovelace_Types.Lovelace_Type) is
   begin
      --  Floats multiply by -1.0 so that -(+0.0) is -0.0.
      case Class_Of (Operand_Type) is
         when Float_32 =>
            Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Opcodes.Constant_F32, Immediate_F32 => 16#BF80_0000#));
            Append_Op (Lir_Subroutine, Opcodes.Mul_F32);

         when Float_64 =>
            Subroutines.Append_Instruction
              (Lir_Subroutine, (Operation => Opcodes.Constant_F64, Immediate_F64 => 16#BFF0_0000_0000_0000#));
            Append_Op (Lir_Subroutine, Opcodes.Mul_F64);

         when others   =>
            Append_Binary (Lir_Subroutine, Operand_Type, Ast.Subtract);
      end case;
   end Append_Negate_Suffix;

   procedure Append_Op (Lir_Subroutine : in out Subroutines.Subroutine; Operation : Opcodes.Opcode) is
      Item : Lovelace.Lir.Instructions.Instruction (Operation);
   begin
      Subroutines.Append_Instruction (Lir_Subroutine, Item);
   end Append_Op;

   procedure Append_Operand_Bias
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operand_Type   : Lovelace_Types.Lovelace_Type;
      Operator       : Ast.Binary_Operator) is
   begin
      if Operator /= Ast.Spaceship then
         return;
      end if;

      case Class_Of (Operand_Type) is
         when Unsigned_32 =>
            Append_Integer_Constant (Lir_Subroutine, Operand_Type, Interfaces.Integer_64 (Interfaces.Integer_32'First));
            Append_Op (Lir_Subroutine, Opcodes.Add_I32);

         when Unsigned_64 =>
            Append_Integer_Constant (Lir_Subroutine, Operand_Type, Interfaces.Integer_64'First);
            Append_Op (Lir_Subroutine, Opcodes.Add_I64);

         when others      =>
            null;
      end case;
   end Append_Operand_Bias;

   procedure Append_Range_Trap
     (Lir_Subroutine : in out Subroutines.Subroutine;
      Source         : Lovelace_Types.Lovelace_Type;
      Low_Bound      : Interfaces.Integer_64;
      High_Bound     : Interfaces.Integer_64;
      Check_Low      : Boolean;
      Check_High     : Boolean)
   is
      Slot       : constant Positive := Next_Local_Slot (Lir_Subroutine);
      Slot_Image : constant String := Ada.Strings.Fixed.Trim (Positive'Image (Slot), Ada.Strings.Left);
      Slot_Ref   : constant Interfaces.Unsigned_32 := Interfaces.Unsigned_32 (Slot);
      Row        : constant Operator_Row := Binary_Opcode (Class_Of (Source));
   begin
      --  The dotted name cannot collide with a source identifier.
      Subroutines.Append_Local
        (Lir_Subroutine,
         "cast.tmp." & Slot_Image,
         (if Is_Wide (Source) then Lovelace.Lir.Types.I64 else Lovelace.Lir.Types.I32));
      Subroutines.Append_Instruction (Lir_Subroutine, (Operation => Opcodes.Local_Set, Local_Index => Slot_Ref));

      if Check_Low then
         Subroutines.Append_Instruction (Lir_Subroutine, (Operation => Opcodes.Local_Get, Local_Index => Slot_Ref));
         Append_Integer_Constant (Lir_Subroutine, Source, Low_Bound);
         Append_Op (Lir_Subroutine, Row (Ast.Less));
      end if;

      if Check_High then
         Subroutines.Append_Instruction (Lir_Subroutine, (Operation => Opcodes.Local_Get, Local_Index => Slot_Ref));
         Append_Integer_Constant (Lir_Subroutine, Source, High_Bound);
         Append_Op (Lir_Subroutine, Row (Ast.Greater));
      end if;

      if Check_Low and then Check_High then
         Append_Op (Lir_Subroutine, Opcodes.Or_I32);
      end if;

      Append_Op (Lir_Subroutine, Opcodes.If_I32);
      Append_Op (Lir_Subroutine, Opcodes.Unreachable);
      Append_Op (Lir_Subroutine, Opcodes.End_If);
      Subroutines.Append_Instruction (Lir_Subroutine, (Operation => Opcodes.Local_Get, Local_Index => Slot_Ref));
   end Append_Range_Trap;

   function Class_Of (The_Type : Lovelace_Types.Lovelace_Type) return Op_Class is
   begin
      case The_Type.Class is
         when Lovelace_Types.Integer_Class =>
            if Is_Wide (The_Type) then
               return (if Is_Signed (The_Type) then Signed_64 else Unsigned_64);
            end if;
            return (if Is_Signed (The_Type) then Signed_32 else Unsigned_32);

         when Lovelace_Types.Float_Class   =>
            return (if The_Type.Expression.Float_Bit_Size = Types.Bits_32 then Float_32 else Float_64);

         when others                       =>
            return Signed_32;
      end case;
   end Class_Of;

   function Integer_Of (Signed : Boolean; Size : Types.Integer_Size) return Lovelace_Types.Lovelace_Type is
      Signatures : constant array (Boolean) of Types.Signedness :=
        [False => Types.Unsigned, True => Types.Signed];
   begin
      return
        Lovelace_Types.From_Expression
          (Types.Integer_Type (Signatures (Signed), Size));
   end Integer_Of;

   function Max_Of (The_Type : Lovelace_Types.Lovelace_Type) return Interfaces.Unsigned_64 is
      Bits : constant Natural := Bit_Count (The_Type.Expression.Integer_Bit_Size);
   begin
      if Is_Signed (The_Type) then
         return Interfaces.Shift_Left (1, Bits - 1) - 1;
      end if;
      return Interfaces.Shift_Right (Interfaces.Unsigned_64'Last, 64 - Bits);
   end Max_Of;

   function Min_Of (The_Type : Lovelace_Types.Lovelace_Type) return Interfaces.Integer_64 is
      Bits : constant Natural := Bit_Count (The_Type.Expression.Integer_Bit_Size);
   begin
      if not Is_Signed (The_Type) then
         return 0;
      end if;
      return -Interfaces.Integer_64 (Interfaces.Shift_Left (Interfaces.Unsigned_64'(1), Bits - 1) - 1) - 1;
   end Min_Of;

   function Next_Local_Slot (Lir_Subroutine : Lovelace.Lir.Subroutines.Subroutine) return Positive is
      function Sequence_Length
        (Sequence : Lovelace.Lir.Types.Parameter_Sequence) return Natural
        renames Lovelace.Lir.Types.Length;
      function Get_Signature
        (Item : Subroutines.Subroutine) return Subroutines.Signature
        renames Subroutines.Get_Signature;
      function Get_Locals
        (Item : Subroutines.Subroutine) return Lovelace.Lir.Types.Parameter_Sequence
        renames Subroutines.Get_Locals;

      The_Signature : constant Subroutines.Signature := Get_Signature (Lir_Subroutine);
      The_Locals    : constant Lovelace.Lir.Types.Parameter_Sequence := Get_Locals (Lir_Subroutine);
   begin
      return Sequence_Length (The_Signature.Parameters) + Sequence_Length (The_Locals) + 1;
   end Next_Local_Slot;

   function Resolve
     (The_Type : Lovelace_Types.Lovelace_Type; Context : Lovelace_Types.Lovelace_Type)
      return Lovelace_Types.Lovelace_Type is
   begin
      if The_Type.Class /= Lovelace_Types.Integer_Literal_Class then
         return The_Type;
      end if;

      if Context.Class = Lovelace_Types.Integer_Class then
         return Context;
      end if;
      return Integer_Of (True, Types.Bits_32);
   end Resolve;

   function Result_If_Opcode
     (Arm_Type : Lovelace_Types.Lovelace_Type; Operation : out Lovelace.Lir.Opcodes.Opcode) return Boolean
   is
      By_Class : constant array (Op_Class) of Opcodes.Opcode :=
        [Signed_32 | Unsigned_32 => Opcodes.If_Result_I32,
         Signed_64 | Unsigned_64 => Opcodes.If_Result_I64,
         Float_32                => Opcodes.If_Result_F32,
         Float_64                => Opcodes.If_Result_F64];
   begin
      Operation := Opcodes.No_Operation;
      if Arm_Type.Class in Lovelace_Types.Unknown_Class | Lovelace_Types.Unit_Class then
         return False;
      end if;

      Operation := By_Class (Class_Of (Arm_Type));
      return True;
   end Result_If_Opcode;

end Lovelace.Compiler.Ir_Generator.Numeric;
