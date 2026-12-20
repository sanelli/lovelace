with Lovelace.Compiler.Backend.Model;

--  Synthesize the Print_Integer_Stdout intrinsic core body (decimal + stdout write).

package Lovelace.Compiler.Backend.Native_Print is

   --  Build locals + instructions for `@intrinsic` `std.io.print(integer)`.
   --  Param 0 is the i32 value. Scratch comes from the arena helpers at Helper_Base.
   --  @param Helper_Base 1-based index of the first synthesized memory helper.
   --  @param Locals Local types after the single i32 parameter.
   --  @param Instructions Synthesized core body (no trailing function end).
   procedure Synthesize
     (Helper_Base : Positive; Locals : out Model.Core_Local_Sequence; Instructions : out Model.Instruction_Sequence);

end Lovelace.Compiler.Backend.Native_Print;
