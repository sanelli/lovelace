with Lovelace.Compiler.Backend.Memory;
with Lovelace.Compiler.Backend.Model;
with Lovelace.Lir.Modules;

--  Emit component WASM binary and companion WIT from a LIR module.

package Lovelace.Compiler.Backend.Wasm is

   --  Lower The_Module and emit component .wasm bytes plus companion WIT.
   --  @param The_Module LIR module to emit.
   --  @param Strategy Allocator synthesized when the module needs memory.
   --  @return Wasm_Bytes and Wit_Text, or a Backend_Error.
   function Emit_Wasm
     (The_Module : Lovelace.Lir.Modules.Module; Strategy : Memory.Memory_Strategy := Memory.Arena)
      return Wasm_Emit_Result;

   --  Emit component .wasm bytes plus companion WIT from an already lowered model.
   --  @param The_Model Lowered component model.
   --  @return Wasm_Bytes and Wit_Text.
   function Emit_Wasm (The_Model : Model.Component_Model) return Wasm_Emit_Result;

end Lovelace.Compiler.Backend.Wasm;
