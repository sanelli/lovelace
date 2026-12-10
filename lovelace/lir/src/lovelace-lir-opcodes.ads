with Interfaces;

with Lovelace.Common.Option;

--  Lovelace 16-bit LIR opcodes (not WASM opcode bytes).

package Lovelace.Lir.Opcodes is

   --  LIR opcode.
   --  @enum No_Operation Instruction that does nothing.
   --  @enum Constant_I32 Push a signed 32-bit integer constant.
   --  @enum Call Call a subroutine by 1-based index in this module.
   --  @enum Local_Get Push the value of a 1-based local (params first, then flattened locals).
   --  @enum Local_Set Pop and store into a 1-based local (params first, then flattened locals).
   --  @enum Add_I32 Pop two i32 values; push sum.
   --  @enum Sub_I32 Pop two i32 values; push difference (left - right).
   --  @enum Mul_I32 Pop two i32 values; push product.
   --  @enum Div_S_I32 Pop two i32 values; push signed quotient toward zero (`i32.div_s`).
   --  @enum Rem_S_I32 Pop two i32 values; push signed remainder toward zero (`i32.rem_s` / Ada `rem`).
   --  @enum Mod_I32 Pop two i32 values; push Ada `mod` (sign follows divisor); backend expands to rem+adjust.
   --  @enum Eq_I32 Pop two i32 values; push 1 if equal, else 0.
   --  @enum Ne_I32 Pop two i32 values; push 1 if not equal, else 0.
   --  @enum Lt_S_I32 Pop two i32 values; push 1 if left < right (signed), else 0.
   --  @enum Gt_S_I32 Pop two i32 values; push 1 if left > right (signed), else 0.
   --  @enum Le_S_I32 Pop two i32 values; push 1 if left <= right (signed), else 0.
   --  @enum Ge_S_I32 Pop two i32 values; push 1 if left >= right (signed), else 0.
   --  @enum Spaceship_I32 Pop two i32 values; push -1, 0, or 1 for left <, =, > right (signed).
   --  @enum And_I32 Pop two i32 values; push bitwise and.
   --  @enum Or_I32 Pop two i32 values; push bitwise or.
   --  @enum Eqz_I32 Pop one i32 value; push 1 if zero, else 0.
   --  @enum And_Then_I32 Short-circuit and: left on stack; following instructions up to End_Short_Circuit are the RHS.
   --  @enum Or_Else_I32 Short-circuit or: left on stack; following instructions up to End_Short_Circuit are the RHS.
   --  @enum End_Short_Circuit End of the RHS delimited by And_Then_I32 or Or_Else_I32.
   --  @enum If_I32 Statement if: condition on stack; then body until Else_Branch or End_If.
   --  @enum Else_Branch Starts the else body of the innermost open If_I32 (`Else` reserved).
   --  @enum End_If Closes the structured if opened by If_I32.
   --  @enum If_Result_I32 Value-producing if: condition on stack; arms leave an i32 result.
   --  @enum If_Result_F32 Value-producing if with f32 result.
   --  @enum If_Result_F64 Value-producing if with f64 result.
   --  @enum Else_Result Starts the else arm of the innermost open If_Result_*.
   --  @enum End_If_Result Closes the structured if opened by If_Result_*.
   type Opcode is
     (No_Operation,
      Constant_I32,
      Call,
      Local_Get,
      Local_Set,
      Add_I32,
      Sub_I32,
      Mul_I32,
      Div_S_I32,
      Rem_S_I32,
      Mod_I32,
      Eq_I32,
      Ne_I32,
      Lt_S_I32,
      Gt_S_I32,
      Le_S_I32,
      Ge_S_I32,
      Spaceship_I32,
      And_I32,
      Or_I32,
      Eqz_I32,
      And_Then_I32,
      Or_Else_I32,
      End_Short_Circuit,
      If_I32,
      Else_Branch,
      End_If,
      If_Result_I32,
      If_Result_F32,
      If_Result_F64,
      Else_Result,
      End_If_Result);
   for Opcode use
     (No_Operation      => 0,
      Constant_I32      => 1,
      Call              => 2,
      Local_Get         => 3,
      Local_Set         => 4,
      Add_I32           => 5,
      Sub_I32           => 6,
      Mul_I32           => 7,
      Div_S_I32         => 8,
      Rem_S_I32         => 9,
      Mod_I32           => 10,
      Eq_I32            => 11,
      Ne_I32            => 12,
      Lt_S_I32          => 13,
      Gt_S_I32          => 14,
      Le_S_I32          => 15,
      Ge_S_I32          => 16,
      Spaceship_I32     => 17,
      And_I32           => 18,
      Or_I32            => 19,
      Eqz_I32           => 20,
      And_Then_I32      => 21,
      Or_Else_I32       => 22,
      End_Short_Circuit => 23,
      If_I32            => 24,
      Else_Branch       => 25,
      End_If            => 26,
      If_Result_I32     => 27,
      If_Result_F32     => 28,
      If_Result_F64     => 29,
      Else_Result       => 30,
      End_If_Result     => 31);
   for Opcode'Size use 16;

   --  Optional Opcode when decoding a raw word.
   package Opcode_Options is new
     Lovelace.Common.Option (Element_Type => Opcode);

   --  Little-endian stream word for Operation.
   --  @param Operation Opcode to encode.
   --  @return Unsigned_16 representation.
   function To_Word (Operation : Opcode) return Interfaces.Unsigned_16;

   --  Opcode for Word, or absent when Word is not a known opcode.
   --  @param Word Encoded opcode word from the stream.
   --  @return Present option with the opcode, or None.
   function From_Word
     (Word : Interfaces.Unsigned_16) return Opcode_Options.Option;

   --  Number of immediate bytes after the opcode word.
   --  @param Operation Opcode whose immediates are counted.
   --  @return Immediate byte count.
   function Immediate_Length (Operation : Opcode) return Natural;

   --  Total encoded size in the stream: 2 plus Immediate_Length.
   --  @param Operation Opcode whose encoded size is required.
   --  @return Byte length in the instruction stream.
   function Encoded_Length (Operation : Opcode) return Natural;

end Lovelace.Lir.Opcodes;
