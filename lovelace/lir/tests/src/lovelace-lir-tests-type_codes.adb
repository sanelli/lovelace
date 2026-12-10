with AUnit.Assertions;
with Interfaces;

with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Types;

package body Lovelace.Lir.Tests.Type_Codes is

   use type Interfaces.Unsigned_8;
   use type Interfaces.Unsigned_16;
   use type Types.Value_Type;

   procedure Test_Encoded_Length (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
   begin
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.No_Operation) = 0,
         "noop immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.No_Operation) = 2, "noop encoded");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Constant_I32) = 4,
         "const immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Constant_I32) = 6, "const encoded");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Call) = 4, "call immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Call) = 6, "call encoded");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Local_Get) = 4,
         "local.get immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Local_Get) = 6, "local.get encoded");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Local_Set) = 4,
         "local.set immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Local_Set) = 6, "local.set encoded");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Add_I32) = 0, "add immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Add_I32) = 2, "add encoded");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Mod_I32) = 0, "mod immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Mod_I32) = 2, "mod encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Add_I32) = 5, "add word");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Mod_I32) = 10, "mod word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Eq_I32) = 0, "Eq_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Eq_I32) = 2, "Eq_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Eq_I32) = 11, "Eq_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Ne_I32) = 0, "Ne_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Ne_I32) = 2, "Ne_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Ne_I32) = 12, "Ne_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Lt_S_I32) = 0,
         "Lt_S_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Lt_S_I32) = 2, "Lt_S_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Lt_S_I32) = 13, "Lt_S_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Gt_S_I32) = 0,
         "Gt_S_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Gt_S_I32) = 2, "Gt_S_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Gt_S_I32) = 14, "Gt_S_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Le_S_I32) = 0,
         "Le_S_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Le_S_I32) = 2, "Le_S_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Le_S_I32) = 15, "Le_S_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Ge_S_I32) = 0,
         "Ge_S_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Ge_S_I32) = 2, "Ge_S_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Ge_S_I32) = 16, "Ge_S_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Spaceship_I32) = 0,
         "Spaceship_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Spaceship_I32) = 2,
         "Spaceship_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Spaceship_I32) = 17, "Spaceship_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.And_I32) = 0, "And_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.And_I32) = 2, "And_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.And_I32) = 18, "And_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Or_I32) = 0, "Or_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Or_I32) = 2, "Or_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Or_I32) = 19, "Or_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Eqz_I32) = 0, "Eqz_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Eqz_I32) = 2, "Eqz_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Eqz_I32) = 20, "Eqz_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.And_Then_I32) = 0,
         "And_Then_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.And_Then_I32) = 2,
         "And_Then_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.And_Then_I32) = 21, "And_Then_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Or_Else_I32) = 0,
         "Or_Else_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Or_Else_I32) = 2,
         "Or_Else_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Or_Else_I32) = 22, "Or_Else_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.End_Short_Circuit) = 0,
         "End_Short_Circuit immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.End_Short_Circuit) = 2,
         "End_Short_Circuit encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.End_Short_Circuit) = 23,
         "End_Short_Circuit word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.If_I32) = 0, "If_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.If_I32) = 2, "If_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.If_I32) = 24, "If_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.Else_Branch) = 0,
         "Else_Branch immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.Else_Branch) = 2,
         "Else_Branch encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Else_Branch) = 25, "Else_Branch word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.End_If) = 0, "End_If immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.End_If) = 2, "End_If encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.End_If) = 26, "End_If word");
      AUnit.Assertions.Assert
        (Opcodes.Immediate_Length (Opcodes.If_Result_I32) = 0,
         "If_Result_I32 immediate");
      AUnit.Assertions.Assert
        (Opcodes.Encoded_Length (Opcodes.If_Result_I32) = 2,
         "If_Result_I32 encoded");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.If_Result_I32) = 27, "If_Result_I32 word");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.If_Result_F32) = 28, "If_Result_F32 word");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.If_Result_F64) = 29, "If_Result_F64 word");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.Else_Result) = 30, "Else_Result word");
      AUnit.Assertions.Assert
        (Opcodes.To_Word (Opcodes.End_If_Result) = 31, "End_If_Result word");
   end Test_Encoded_Length;

   procedure Test_Type_Codes (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Expected : Interfaces.Unsigned_8 := 0;
   begin
      for The_Type in Types.Value_Type loop
         declare
            Code   : constant Interfaces.Unsigned_8 :=
              Types.To_Code (The_Type);
            Option : constant Types.Value_Type_Options.Option :=
              Types.From_Code (Code);
         begin
            AUnit.Assertions.Assert (Code = Expected, "code order");
            case Option.Present is
               when False =>
                  AUnit.Assertions.Assert (False, "from code present");

               when True  =>
                  AUnit.Assertions.Assert
                    (Option.Value = The_Type, "round type");
            end case;
            Expected := Expected + 1;
         end;
      end loop;

      declare
         Missing : constant Types.Value_Type_Options.Option :=
           Types.From_Code (16#FF#);
      begin
         AUnit.Assertions.Assert (not Missing.Present, "unknown absent");
      end;
   end Test_Type_Codes;

end Lovelace.Lir.Tests.Type_Codes;
