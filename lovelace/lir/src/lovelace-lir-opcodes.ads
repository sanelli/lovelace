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
   --  @enum Constant_I64 Push a signed 64-bit integer constant (8-byte immediate).
   --  @enum Constant_F32 Push an f32 constant (4-byte IEEE-754 bit pattern immediate).
   --  @enum Constant_F64 Push an f64 constant (8-byte IEEE-754 bit pattern immediate).
   --  @enum Div_U_I32 Pop two i32 values; push unsigned quotient (`i32.div_u`).
   --  @enum Rem_U_I32 Pop two i32 values; push unsigned remainder (`i32.rem_u`).
   --  @enum Lt_U_I32 Pop two i32 values; push i32 1 if left < right (unsigned), else 0.
   --  @enum Gt_U_I32 Pop two i32 values; push i32 1 if left > right (unsigned), else 0.
   --  @enum Le_U_I32 Pop two i32 values; push i32 1 if left <= right (unsigned), else 0.
   --  @enum Ge_U_I32 Pop two i32 values; push i32 1 if left >= right (unsigned), else 0.
   --  @enum Add_I64 Pop two i64 values; push sum.
   --  @enum Sub_I64 Pop two i64 values; push difference (left - right).
   --  @enum Mul_I64 Pop two i64 values; push product.
   --  @enum Div_S_I64 Pop two i64 values; push quotient (signed) toward zero.
   --  @enum Rem_S_I64 Pop two i64 values; push remainder (signed).
   --  @enum Mod_I64 Pop two i64 values; push Ada `mod` (sign follows divisor); backend expands to rem+adjust.
   --  @enum Div_U_I64 Pop two i64 values; push quotient (unsigned).
   --  @enum Rem_U_I64 Pop two i64 values; push remainder (unsigned).
   --  @enum Eq_I64 Pop two i64 values; push i32 1 if equal, else 0.
   --  @enum Ne_I64 Pop two i64 values; push i32 1 if not equal, else 0.
   --  @enum Lt_S_I64 Pop two i64 values; push i32 1 if left < right (signed), else 0.
   --  @enum Gt_S_I64 Pop two i64 values; push i32 1 if left > right (signed), else 0.
   --  @enum Le_S_I64 Pop two i64 values; push i32 1 if left <= right (signed), else 0.
   --  @enum Ge_S_I64 Pop two i64 values; push i32 1 if left >= right (signed), else 0.
   --  @enum Lt_U_I64 Pop two i64 values; push i32 1 if left < right (unsigned), else 0.
   --  @enum Gt_U_I64 Pop two i64 values; push i32 1 if left > right (unsigned), else 0.
   --  @enum Le_U_I64 Pop two i64 values; push i32 1 if left <= right (unsigned), else 0.
   --  @enum Ge_U_I64 Pop two i64 values; push i32 1 if left >= right (unsigned), else 0.
   --  @enum Spaceship_I64 Pop two i64 values; push i32 -1, 0, or 1 for left <, =, > right (signed).
   --  @enum Add_F32 Pop two f32 values; push sum.
   --  @enum Sub_F32 Pop two f32 values; push difference (left - right).
   --  @enum Mul_F32 Pop two f32 values; push product.
   --  @enum Div_F32 Pop two f32 values; push quotient.
   --  @enum Eq_F32 Pop two f32 values; push i32 1 if equal, else 0.
   --  @enum Ne_F32 Pop two f32 values; push i32 1 if not equal, else 0.
   --  @enum Lt_F32 Pop two f32 values; push i32 1 if left < right, else 0.
   --  @enum Gt_F32 Pop two f32 values; push i32 1 if left > right, else 0.
   --  @enum Le_F32 Pop two f32 values; push i32 1 if left <= right, else 0.
   --  @enum Ge_F32 Pop two f32 values; push i32 1 if left >= right, else 0.
   --  @enum Spaceship_F32 Pop two f32 values; push i32 -1, 0, or 1 for left <, =, > right.
   --  @enum Add_F64 Pop two f64 values; push sum.
   --  @enum Sub_F64 Pop two f64 values; push difference (left - right).
   --  @enum Mul_F64 Pop two f64 values; push product.
   --  @enum Div_F64 Pop two f64 values; push quotient.
   --  @enum Eq_F64 Pop two f64 values; push i32 1 if equal, else 0.
   --  @enum Ne_F64 Pop two f64 values; push i32 1 if not equal, else 0.
   --  @enum Lt_F64 Pop two f64 values; push i32 1 if left < right, else 0.
   --  @enum Gt_F64 Pop two f64 values; push i32 1 if left > right, else 0.
   --  @enum Le_F64 Pop two f64 values; push i32 1 if left <= right, else 0.
   --  @enum Ge_F64 Pop two f64 values; push i32 1 if left >= right, else 0.
   --  @enum Spaceship_F64 Pop two f64 values; push i32 -1, 0, or 1 for left <, =, > right.
   --  @enum If_Result_I64 Value-producing if with i64 result.
   --  @enum I32_Extend8_S Sign-extend the low 8 bits of an i32 (`i32.extend8_s`).
   --  @enum I32_Extend16_S Sign-extend the low 16 bits of an i32 (`i32.extend16_s`).
   --  @enum I32_Wrap_I64 Pop i64; push its low 32 bits as i32 (`i32.wrap_i64`).
   --  @enum I64_Extend_I32_S Pop i32; push sign-extended i64.
   --  @enum I64_Extend_I32_U Pop i32; push zero-extended i64.
   --  @enum F32_Convert_I32_S Pop i32; push f32 from the signed integer (round to nearest, ties to even).
   --  @enum F32_Convert_I32_U Pop i32; push f32 from the unsigned integer (round to nearest, ties to even).
   --  @enum F64_Convert_I32_S Pop i32; push f64 from the signed integer (round to nearest, ties to even).
   --  @enum F64_Convert_I32_U Pop i32; push f64 from the unsigned integer (round to nearest, ties to even).
   --  @enum F32_Convert_I64_S Pop i64; push f32 from the signed integer (round to nearest, ties to even).
   --  @enum F32_Convert_I64_U Pop i64; push f32 from the unsigned integer (round to nearest, ties to even).
   --  @enum F64_Convert_I64_S Pop i64; push f64 from the signed integer (round to nearest, ties to even).
   --  @enum F64_Convert_I64_U Pop i64; push f64 from the unsigned integer (round to nearest, ties to even).
   --  @enum I32_Trunc_F32_S Pop f32; push signed i32 truncated toward zero (traps on NaN or out of range).
   --  @enum I32_Trunc_F32_U Pop f32; push unsigned i32 truncated toward zero (traps on NaN or out of range).
   --  @enum I32_Trunc_F64_S Pop f64; push signed i32 truncated toward zero (traps on NaN or out of range).
   --  @enum I32_Trunc_F64_U Pop f64; push unsigned i32 truncated toward zero (traps on NaN or out of range).
   --  @enum I64_Trunc_F32_S Pop f32; push signed i64 truncated toward zero (traps on NaN or out of range).
   --  @enum I64_Trunc_F32_U Pop f32; push unsigned i64 truncated toward zero (traps on NaN or out of range).
   --  @enum I64_Trunc_F64_S Pop f64; push signed i64 truncated toward zero (traps on NaN or out of range).
   --  @enum I64_Trunc_F64_U Pop f64; push unsigned i64 truncated toward zero (traps on NaN or out of range).
   --  @enum F64_Promote_F32 Pop f32; push the same value as f64.
   --  @enum F32_Demote_F64 Pop f64; push nearest f32 (overflow gives +/-Inf).
   --  @enum Unreachable Trap unconditionally (`unreachable`).
   --  @enum Eqz_I64 Pop one i64 value; push i32 1 if zero, else 0.
   --  @enum Block Open void `block` (break / `br` target).
   --  @enum Begin_Loop Open void `loop` (continue / `br` target; `Loop` is reserved).
   --  @enum End_Block Close the innermost `Block`.
   --  @enum End_Loop Close the innermost `Begin_Loop`.
   --  @enum Br Unconditional branch; u32 relative label depth immediate.
   --  @enum Br_If Pop i32; branch if nonzero; u32 relative label depth immediate.
   --  @enum Drop Pop one stack value and discard it.
   --  @enum Memory_Allocate Pop size:i64 and align:i32; push an allocated i64 pointer.
   --  @enum Memory_Deallocate Pop ptr:i64 and size:i64; reclaim that block when it is the arena top.
   --  @enum Memory_Save Push an i64 region mark for the current thread.
   --  @enum Memory_Restore Pop mark:i64 and rewind the current thread to that mark.
   --  @enum Memory_Reset Rewind the current thread to its region base.
   --  @enum Memory_Fill Pop ptr:i64, value:i32, and size:i64; fill that span with the low byte of value.
   --  @enum I32_Load8_U Pop ptr:i64; push the unsigned byte at that address as i32.
   --  @enum I32_Store8 Pop ptr:i64 and value:i32; store the low byte of value at that address.
   --  @enum I32_Load Pop ptr:i64; push the i32 at that address.
   --  @enum I32_Store Pop ptr:i64 and value:i32; store value at that address.
   --  @enum I64_Load Pop ptr:i64; push the i64 at that address.
   --  @enum I64_Store Pop ptr:i64 and value:i64; store value at that address.
   --  @enum F32_Load Pop ptr:i64; push the f32 at that address.
   --  @enum F32_Store Pop ptr:i64 and value:f32; store value at that address.
   --  @enum F64_Load Pop ptr:i64; push the f64 at that address.
   --  @enum F64_Store Pop ptr:i64 and value:f64; store value at that address.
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
      End_If_Result,
      Constant_I64,
      Constant_F32,
      Constant_F64,
      Div_U_I32,
      Rem_U_I32,
      Lt_U_I32,
      Gt_U_I32,
      Le_U_I32,
      Ge_U_I32,
      Add_I64,
      Sub_I64,
      Mul_I64,
      Div_S_I64,
      Rem_S_I64,
      Mod_I64,
      Div_U_I64,
      Rem_U_I64,
      Eq_I64,
      Ne_I64,
      Lt_S_I64,
      Gt_S_I64,
      Le_S_I64,
      Ge_S_I64,
      Lt_U_I64,
      Gt_U_I64,
      Le_U_I64,
      Ge_U_I64,
      Spaceship_I64,
      Add_F32,
      Sub_F32,
      Mul_F32,
      Div_F32,
      Eq_F32,
      Ne_F32,
      Lt_F32,
      Gt_F32,
      Le_F32,
      Ge_F32,
      Spaceship_F32,
      Add_F64,
      Sub_F64,
      Mul_F64,
      Div_F64,
      Eq_F64,
      Ne_F64,
      Lt_F64,
      Gt_F64,
      Le_F64,
      Ge_F64,
      Spaceship_F64,
      If_Result_I64,
      I32_Extend8_S,
      I32_Extend16_S,
      I32_Wrap_I64,
      I64_Extend_I32_S,
      I64_Extend_I32_U,
      F32_Convert_I32_S,
      F32_Convert_I32_U,
      F64_Convert_I32_S,
      F64_Convert_I32_U,
      F32_Convert_I64_S,
      F32_Convert_I64_U,
      F64_Convert_I64_S,
      F64_Convert_I64_U,
      I32_Trunc_F32_S,
      I32_Trunc_F32_U,
      I32_Trunc_F64_S,
      I32_Trunc_F64_U,
      I64_Trunc_F32_S,
      I64_Trunc_F32_U,
      I64_Trunc_F64_S,
      I64_Trunc_F64_U,
      F64_Promote_F32,
      F32_Demote_F64,
      Unreachable,
      Eqz_I64,
      Block,
      Begin_Loop,
      End_Block,
      End_Loop,
      Br,
      Br_If,
      Drop,
      Memory_Allocate,
      Memory_Deallocate,
      Memory_Save,
      Memory_Restore,
      Memory_Reset,
      Memory_Fill,
      I32_Load8_U,
      I32_Store8,
      I32_Load,
      I32_Store,
      I64_Load,
      I64_Store,
      F32_Load,
      F32_Store,
      F64_Load,
      F64_Store);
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
      End_If_Result     => 31,
      Constant_I64      => 32,
      Constant_F32      => 33,
      Constant_F64      => 34,
      Div_U_I32         => 35,
      Rem_U_I32         => 36,
      Lt_U_I32          => 37,
      Gt_U_I32          => 38,
      Le_U_I32          => 39,
      Ge_U_I32          => 40,
      Add_I64           => 41,
      Sub_I64           => 42,
      Mul_I64           => 43,
      Div_S_I64         => 44,
      Rem_S_I64         => 45,
      Mod_I64           => 46,
      Div_U_I64         => 47,
      Rem_U_I64         => 48,
      Eq_I64            => 49,
      Ne_I64            => 50,
      Lt_S_I64          => 51,
      Gt_S_I64          => 52,
      Le_S_I64          => 53,
      Ge_S_I64          => 54,
      Lt_U_I64          => 55,
      Gt_U_I64          => 56,
      Le_U_I64          => 57,
      Ge_U_I64          => 58,
      Spaceship_I64     => 59,
      Add_F32           => 60,
      Sub_F32           => 61,
      Mul_F32           => 62,
      Div_F32           => 63,
      Eq_F32            => 64,
      Ne_F32            => 65,
      Lt_F32            => 66,
      Gt_F32            => 67,
      Le_F32            => 68,
      Ge_F32            => 69,
      Spaceship_F32     => 70,
      Add_F64           => 71,
      Sub_F64           => 72,
      Mul_F64           => 73,
      Div_F64           => 74,
      Eq_F64            => 75,
      Ne_F64            => 76,
      Lt_F64            => 77,
      Gt_F64            => 78,
      Le_F64            => 79,
      Ge_F64            => 80,
      Spaceship_F64     => 81,
      If_Result_I64     => 82,
      I32_Extend8_S     => 83,
      I32_Extend16_S    => 84,
      I32_Wrap_I64      => 85,
      I64_Extend_I32_S  => 86,
      I64_Extend_I32_U  => 87,
      F32_Convert_I32_S => 88,
      F32_Convert_I32_U => 89,
      F64_Convert_I32_S => 90,
      F64_Convert_I32_U => 91,
      F32_Convert_I64_S => 92,
      F32_Convert_I64_U => 93,
      F64_Convert_I64_S => 94,
      F64_Convert_I64_U => 95,
      I32_Trunc_F32_S   => 96,
      I32_Trunc_F32_U   => 97,
      I32_Trunc_F64_S   => 98,
      I32_Trunc_F64_U   => 99,
      I64_Trunc_F32_S   => 100,
      I64_Trunc_F32_U   => 101,
      I64_Trunc_F64_S   => 102,
      I64_Trunc_F64_U   => 103,
      F64_Promote_F32   => 104,
      F32_Demote_F64    => 105,
      Unreachable       => 106,
      Eqz_I64           => 107,
      Block             => 108,
      Begin_Loop        => 109,
      End_Block         => 110,
      End_Loop          => 111,
      Br                => 112,
      Br_If             => 113,
      Drop              => 114,
      Memory_Allocate   => 115,
      Memory_Deallocate => 116,
      Memory_Save       => 117,
      Memory_Restore    => 118,
      Memory_Reset      => 119,
      Memory_Fill       => 120,
      I32_Load8_U       => 121,
      I32_Store8        => 122,
      I32_Load          => 123,
      I32_Store         => 124,
      I64_Load          => 125,
      I64_Store         => 126,
      F32_Load          => 127,
      F32_Store         => 128,
      F64_Load          => 129,
      F64_Store         => 130);
   for Opcode'Size use 16;

   --  Optional Opcode when decoding a raw word.
   package Opcode_Options is new Lovelace.Common.Option (Element_Type => Opcode);

   --  Little-endian stream word for Operation.
   --  @param Operation Opcode to encode.
   --  @return Unsigned_16 representation.
   function To_Word (Operation : Opcode) return Interfaces.Unsigned_16;

   --  Opcode for Word, or absent when Word is not a known opcode.
   --  @param Word Encoded opcode word from the stream.
   --  @return Present option with the opcode, or None.
   function From_Word (Word : Interfaces.Unsigned_16) return Opcode_Options.Option;

   --  Number of immediate bytes after the opcode word.
   --  @param Operation Opcode whose immediates are counted.
   --  @return Immediate byte count.
   function Immediate_Length (Operation : Opcode) return Natural;

   --  Total encoded size in the stream: 2 plus Immediate_Length.
   --  @param Operation Opcode whose encoded size is required.
   --  @return Byte length in the instruction stream.
   function Encoded_Length (Operation : Opcode) return Natural;

end Lovelace.Lir.Opcodes;
