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
