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
         when Constant_I64 | Constant_F64 =>
            return 8;

         when Constant_I32
            | Constant_F32
            | Call
            | Local_Get
            | Local_Set
            | Br
            | Br_If                       =>
            return 4;

         when others                      =>
            return 0;
      end case;
   end Immediate_Length;

   function To_Word (Operation : Opcode) return Interfaces.Unsigned_16 is
   begin
      return Interfaces.Unsigned_16 (Opcode'Enum_Rep (Operation));
   end To_Word;

end Lovelace.Lir.Opcodes;
