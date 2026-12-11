with Interfaces;

with Lovelace.Compiler.Ast;
with Lovelace.Compiler.Semantics.Lovelace_Types;
with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Subroutines;

--  Width-, signedness- and float-aware LIR emission for numeric expressions.
--  Storage: 8/16/32-bit integers (and booleans / bare literals) use i32, 64-bit integers use i64,
--  float<32> uses f32 and float<64> uses f64. 8/16-bit values are kept sign- or zero-extended in i32.
private package Lovelace.Compiler.Ir_Generator.Numeric is

   package Lovelace_Types renames Lovelace.Compiler.Semantics.Lovelace_Types;

   --  LIR opcode family of a numeric operand.
   --  @enum Signed_32 Signed 8/16/32-bit integer, bare literal, or boolean (i32 storage).
   --  @enum Unsigned_32 Unsigned 8/16/32-bit integer (i32 storage, unsigned div/rem/compare).
   --  @enum Signed_64 Signed 64-bit integer (i64 storage).
   --  @enum Unsigned_64 Unsigned 64-bit integer (i64 storage, unsigned div/rem/compare).
   --  @enum Float_32 float<32> (f32 storage).
   --  @enum Float_64 float<64> (f64 storage).
   type Op_Class is (Signed_32, Unsigned_32, Signed_64, Unsigned_64, Float_32, Float_64);

   --  Opcode family of The_Type.
   --  @param The_Type Resolved operand type (non-numeric types map to Signed_32).
   --  @return Op_Class used to pick LIR opcodes.
   function Class_Of (The_Type : Lovelace_Types.Lovelace_Type) return Op_Class;

   --  Bind an integer literal type to Context.
   --  @param The_Type Expression type (possibly Integer_Literal_Class).
   --  @param Context Expected type from the surrounding construct (Unknown_Type when none).
   --  @return Context when The_Type is a literal and Context is an integer type; signed integer<32> for other
   --  literals; The_Type unchanged otherwise.
   function Resolve
     (The_Type : Lovelace_Types.Lovelace_Type; Context : Lovelace_Types.Lovelace_Type)
      return Lovelace_Types.Lovelace_Type;

   --  Emit an integer constant in the storage of Target (Constant_I64 for 64-bit, else Constant_I32).
   --  @param Lir_Subroutine Subroutine receiving the instruction.
   --  @param Target Resolved integer type selecting the storage.
   --  @param Value Constant value (must fit the storage).
   procedure Append_Integer_Constant
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Target         : Lovelace_Types.Lovelace_Type;
      Value          : Interfaces.Integer_64);

   --  Emit the LIR opcode of an arithmetic / comparison / spaceship Operator on Operand_Type values, then
   --  re-narrow 8/16-bit arithmetic results. Unsigned spaceship expects operands biased by Append_Operand_Bias.
   --  @param Lir_Subroutine Subroutine receiving the instructions.
   --  @param Operand_Type Resolved type of both operands.
   --  @param Operator Binary operator (boolean operators emit nothing).
   procedure Append_Binary
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operand_Type   : Lovelace_Types.Lovelace_Type;
      Operator       : Ast.Binary_Operator);

   --  After pushing one operand of Operator: add the sign bias that maps unsigned order onto signed order
   --  (unsigned spaceship only; no-op otherwise).
   --  @param Lir_Subroutine Subroutine receiving the instructions.
   --  @param Operand_Type Resolved operand type.
   --  @param Operator Binary operator being lowered.
   procedure Append_Operand_Bias
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Operand_Type   : Lovelace_Types.Lovelace_Type;
      Operator       : Ast.Binary_Operator);

   --  Emit the opcode for `Low <= Value` / `Value <= High` on Operand_Type values.
   --  @param Lir_Subroutine Subroutine receiving the instruction.
   --  @param Operand_Type Resolved operand type.
   procedure Append_Less_Equal
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine; Operand_Type : Lovelace_Types.Lovelace_Type);

   --  Before pushing the operand of unary minus: push integer zero (nothing for floats).
   --  @param Lir_Subroutine Subroutine receiving the instruction.
   --  @param Operand_Type Resolved operand type.
   procedure Append_Negate_Prefix
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine; Operand_Type : Lovelace_Types.Lovelace_Type);

   --  After pushing the operand of unary minus: subtract and re-narrow (integers) or multiply by -1.0 (floats).
   --  @param Lir_Subroutine Subroutine receiving the instructions.
   --  @param Operand_Type Resolved operand type.
   procedure Append_Negate_Suffix
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine; Operand_Type : Lovelace_Types.Lovelace_Type);

   --  Valued-if opening opcode for an arm type.
   --  @param Arm_Type Resolved join type of the arms.
   --  @param Operation If_Result_I32 / I64 / F32 / F64 on success.
   --  @return False when Arm_Type has no valued-if opcode (unit / unknown).
   function Result_If_Opcode
     (Arm_Type : Lovelace_Types.Lovelace_Type; Operation : out Lovelace.Lir.Opcodes.Opcode) return Boolean;

   --  Convert the Source value on the stack to Target (`cast<Target>(...)`).
   --  Integer -> integer: convert plus range check; float -> integer: truncate toward zero plus range check;
   --  out of range traps with Unreachable. Integer -> float rounds to nearest, ties away from zero.
   --  float<64> -> float<32> is an IEEE demote. Same concrete type is a no-op.
   --  @param Lir_Subroutine Subroutine receiving the instructions (and hidden scratch locals).
   --  @param Source Resolved concrete numeric type of the operand.
   --  @param Target Concrete numeric cast target.
   procedure Append_Cast
     (Lir_Subroutine : in out Lovelace.Lir.Subroutines.Subroutine;
      Source         : Lovelace_Types.Lovelace_Type;
      Target         : Lovelace_Types.Lovelace_Type);

   --  1-based LIR slot the next Append_Local on Lir_Subroutine will occupy (parameters come first).
   --  @param Lir_Subroutine Subroutine being lowered.
   --  @return Parameter count plus local count plus one.
   function Next_Local_Slot (Lir_Subroutine : Lovelace.Lir.Subroutines.Subroutine) return Positive;

end Lovelace.Compiler.Ir_Generator.Numeric;
