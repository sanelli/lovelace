with Lovelace.Compiler.Backend.Memory;
with Lovelace.Compiler.Backend.Model;
with Lovelace.Lir.Modules;

--  Emit component WAT text and companion WIT from a LIR module.

package Lovelace.Compiler.Backend.Wat is

   --  Lower The_Module and emit component WAT plus companion WIT.
   --  @param The_Module LIR module to emit.
   --  @param Strategy Allocator synthesized when the module needs memory.
   --  @return Wat_Text and Wit_Text, or a Backend_Error.
   function Emit_Wat
     (The_Module : Lovelace.Lir.Modules.Module; Strategy : Memory.Memory_Strategy := Memory.Arena)
      return Wat_Emit_Result;

   --  Emit component WAT plus companion WIT from an already lowered model.
   --  @param The_Model Lowered component model.
   --  @return Wat_Text and Wit_Text.
   function Emit_Wat (The_Model : Model.Component_Model) return Wat_Emit_Result;

end Lovelace.Compiler.Backend.Wat;
