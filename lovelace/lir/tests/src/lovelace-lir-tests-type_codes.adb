with AUnit.Assertions;
with Interfaces;

with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Types;

package body Lovelace.Lir.Tests.Type_Codes is

   use type Interfaces.Unsigned_8;
   use type Interfaces.Unsigned_16;
   use type Opcodes.Opcode;
   use type Types.Value_Type;

   procedure Test_Encoded_Length (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
   begin
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.No_Operation) = 0, "noop immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.No_Operation) = 2, "noop encoded");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Constant_I32) = 4, "const immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Constant_I32) = 6, "const encoded");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Call) = 4, "call immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Call) = 6, "call encoded");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Local_Get) = 4, "local.get immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Local_Get) = 6, "local.get encoded");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Local_Set) = 4, "local.set immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Local_Set) = 6, "local.set encoded");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Add_I32) = 0, "add immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Add_I32) = 2, "add encoded");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Mod_I32) = 0, "mod immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Mod_I32) = 2, "mod encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Add_I32) = 5, "add word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Mod_I32) = 10, "mod word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Eq_I32) = 0, "Eq_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Eq_I32) = 2, "Eq_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Eq_I32) = 11, "Eq_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Ne_I32) = 0, "Ne_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Ne_I32) = 2, "Ne_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Ne_I32) = 12, "Ne_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Lt_S_I32) = 0, "Lt_S_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Lt_S_I32) = 2, "Lt_S_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Lt_S_I32) = 13, "Lt_S_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Gt_S_I32) = 0, "Gt_S_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Gt_S_I32) = 2, "Gt_S_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Gt_S_I32) = 14, "Gt_S_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Le_S_I32) = 0, "Le_S_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Le_S_I32) = 2, "Le_S_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Le_S_I32) = 15, "Le_S_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Ge_S_I32) = 0, "Ge_S_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Ge_S_I32) = 2, "Ge_S_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Ge_S_I32) = 16, "Ge_S_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Spaceship_I32) = 0, "Spaceship_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Spaceship_I32) = 2, "Spaceship_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Spaceship_I32) = 17, "Spaceship_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.And_I32) = 0, "And_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.And_I32) = 2, "And_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.And_I32) = 18, "And_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Or_I32) = 0, "Or_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Or_I32) = 2, "Or_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Or_I32) = 19, "Or_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Eqz_I32) = 0, "Eqz_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Eqz_I32) = 2, "Eqz_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Eqz_I32) = 20, "Eqz_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.And_Then_I32) = 0, "And_Then_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.And_Then_I32) = 2, "And_Then_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.And_Then_I32) = 21, "And_Then_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Or_Else_I32) = 0, "Or_Else_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Or_Else_I32) = 2, "Or_Else_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Or_Else_I32) = 22, "Or_Else_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.End_Short_Circuit) = 0, "End_Short_Circuit immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.End_Short_Circuit) = 2, "End_Short_Circuit encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.End_Short_Circuit) = 23, "End_Short_Circuit word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.If_I32) = 0, "If_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.If_I32) = 2, "If_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.If_I32) = 24, "If_I32 word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Else_Branch) = 0, "Else_Branch immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Else_Branch) = 2, "Else_Branch encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Else_Branch) = 25, "Else_Branch word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.End_If) = 0, "End_If immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.End_If) = 2, "End_If encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.End_If) = 26, "End_If word");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.If_Result_I32) = 0, "If_Result_I32 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.If_Result_I32) = 2, "If_Result_I32 encoded");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.If_Result_I32) = 27, "If_Result_I32 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.If_Result_F32) = 28, "If_Result_F32 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.If_Result_F64) = 29, "If_Result_F64 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Else_Result) = 30, "Else_Result word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.End_If_Result) = 31, "End_If_Result word");
   end Test_Encoded_Length;

   procedure Test_Numeric_Opcode_Words (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
   begin
      for Operation in Opcodes.Opcode loop
         AUnit.Assertions.Assert
           (Natural (Opcodes.To_Word (Operation)) = Opcodes.Opcode'Pos (Operation),
            "contiguous word " & Opcodes.Opcode'Image (Operation));
         AUnit.Assertions.Assert
           (Opcodes.From_Word (Opcodes.To_Word (Operation)).Present, "from word " & Opcodes.Opcode'Image (Operation));
      end loop;
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Constant_I64) = 32, "Constant_I64 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Div_U_I32) = 35, "Div_U_I32 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Add_I64) = 41, "Add_I64 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Spaceship_I64) = 59, "Spaceship_I64 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Add_F32) = 60, "Add_F32 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Spaceship_F64) = 81, "Spaceship_F64 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.If_Result_I64) = 82, "If_Result_I64 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.I32_Extend8_S) = 83, "I32_Extend8_S word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.F32_Demote_F64) = 105, "F32_Demote_F64 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Unreachable) = 106, "Unreachable word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Eqz_I64) = 107, "Eqz_I64 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Block) = 108, "Block word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Begin_Loop) = 109, "Begin_Loop word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.End_Block) = 110, "End_Block word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.End_Loop) = 111, "End_Loop word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Br) = 112, "Br word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Br_If) = 113, "Br_If word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Drop) = 114, "Drop word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Memory_Allocate) = 115, "Memory_Allocate word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Memory_Deallocate) = 116, "Memory_Deallocate word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Memory_Save) = 117, "Memory_Save word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Memory_Restore) = 118, "Memory_Restore word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Memory_Reset) = 119, "Memory_Reset word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.Memory_Fill) = 120, "Memory_Fill word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.I32_Load8_U) = 121, "I32_Load8_U word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.I32_Store8) = 122, "I32_Store8 word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.I32_Load) = 123, "I32_Load word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.I32_Store) = 124, "I32_Store word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.I64_Load) = 125, "I64_Load word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.I64_Store) = 126, "I64_Store word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.F32_Load) = 127, "F32_Load word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.F32_Store) = 128, "F32_Store word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.F64_Load) = 129, "F64_Load word");
      AUnit.Assertions.Assert (Opcodes.To_Word (Opcodes.F64_Store) = 130, "F64_Store word");
      AUnit.Assertions.Assert (not Opcodes.From_Word (131).Present, "word past the set");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Constant_I64) = 8, "i64 immediate");
      AUnit.Assertions.Assert (Opcodes.Encoded_Length (Opcodes.Constant_I64) = 10, "i64 encoded");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Constant_F32) = 4, "f32 immediate");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Constant_F64) = 8, "f64 immediate");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Br) = 4, "Br immediate");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Br_If) = 4, "Br_If immediate");
      AUnit.Assertions.Assert (Opcodes.Immediate_Length (Opcodes.Drop) = 0, "Drop immediate");
      for Operation in Opcodes.Memory_Allocate .. Opcodes.F64_Store loop
         AUnit.Assertions.Assert
           (Opcodes.Immediate_Length (Operation) = 0, "memory immediate " & Opcodes.Opcode'Image (Operation));
      end loop;
      for Operation in Opcodes.Div_U_I32 .. Opcodes.Eqz_I64 loop
         AUnit.Assertions.Assert
           (Opcodes.Immediate_Length (Operation) = 0, "nullary " & Opcodes.Opcode'Image (Operation));
      end loop;
      for Operation in Opcodes.Block .. Opcodes.Drop loop
         if Operation = Opcodes.Br or else Operation = Opcodes.Br_If then
            null;
         else
            AUnit.Assertions.Assert
              (Opcodes.Immediate_Length (Operation) = 0, "nullary control " & Opcodes.Opcode'Image (Operation));
         end if;
      end loop;
   end Test_Numeric_Opcode_Words;

   procedure Test_Type_Codes (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Expected : Interfaces.Unsigned_8 := 0;
   begin
      for The_Type in Types.Value_Type loop
         declare
            Code   : constant Interfaces.Unsigned_8 := Types.To_Code (The_Type);
            Option : constant Types.Value_Type_Options.Option := Types.From_Code (Code);
         begin
            AUnit.Assertions.Assert (Code = Expected, "code order");
            case Option.Present is
               when False =>
                  AUnit.Assertions.Assert (False, "from code present");

               when True  =>
                  AUnit.Assertions.Assert (Option.Value = The_Type, "round type");
            end case;
            Expected := Expected + 1;
         end;
      end loop;

      declare
         Missing : constant Types.Value_Type_Options.Option := Types.From_Code (16#FF#);
      begin
         AUnit.Assertions.Assert (not Missing.Present, "unknown absent");
      end;
   end Test_Type_Codes;

end Lovelace.Lir.Tests.Type_Codes;
