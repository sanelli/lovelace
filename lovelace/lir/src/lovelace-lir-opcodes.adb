package body Lovelace.Lir.Opcodes is

   use type Interfaces.Unsigned_16;

   function Encoded_Length (Operation : Opcode) return Natural is
   begin
      return 2 + Immediate_Length (Operation);
   end Encoded_Length;

   function From_Word
     (Word : Interfaces.Unsigned_16) return Opcode_Options.Option is
   begin
      for Candidate in Opcode loop
         if To_Word (Candidate) = Word then
            return Opcode_Options.From_Value (Candidate);
         end if;
      end loop;

      return Opcode_Options.None;
   end From_Word;

   function Immediate_Length (Operation : Opcode) return Natural is
   begin
      case Operation is
         when No_Operation
            | Add_I32
            | Sub_I32
            | Mul_I32
            | Div_S_I32
            | Rem_S_I32
            | Mod_I32
            | Eq_I32
            | Ne_I32
            | Lt_S_I32
            | Gt_S_I32
            | Le_S_I32
            | Ge_S_I32
            | Spaceship_I32
            | And_I32
            | Or_I32
            | Eqz_I32
            | And_Then_I32
            | Or_Else_I32
            | End_Short_Circuit
            | If_I32
            | Else_Branch
            | End_If
            | If_Result_I32
            | If_Result_F32
            | If_Result_F64
            | Else_Result
            | End_If_Result                               =>
            return 0;

         when Constant_I32 | Call | Local_Get | Local_Set =>
            return 4;
      end case;
   end Immediate_Length;

   function To_Word (Operation : Opcode) return Interfaces.Unsigned_16 is
   begin
      return Interfaces.Unsigned_16 (Opcode'Enum_Rep (Operation));
   end To_Word;

end Lovelace.Lir.Opcodes;
