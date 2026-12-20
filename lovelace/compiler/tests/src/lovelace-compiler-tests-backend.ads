with AUnit.Test_Fixtures;

--  AUnit fixtures for Lovelace.Compiler.Backend.Wit and Backend.Wat.

package Lovelace.Compiler.Tests.Backend is

   --  Fixture for backend WIT / WAT emit tests.
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   --  Hand-built LIR allocate / overlap / zero-size / zero-fill / save-restore / grow traps
   --  unless the arena runtime behaves as locked. Runs under wasmtime when it is on PATH.
   --  @param The_Test Unused fixture.
   procedure Test_Arena_Allocate_Runtime (The_Test : in out Fixture);

   --  LIR Call indices stay on user subroutines when arena helpers are appended.
   --  @param The_Test Unused fixture.
   procedure Test_Arena_Call_Preserved (The_Test : in out Fixture);

   --  A memory opcode forces wasm64 guest memory, reserved helpers, overflow-safe page math,
   --  the atomic grow lock, $tid, and the thread-arena table.
   --  @param The_Test Unused fixture.
   procedure Test_Arena_Helpers_Emit (The_Test : in out Fixture);

   --  arena-large WAT contains per-thread i64 large-cursor state and occupied-span routing.
   --  @param The_Test Unused fixture.
   procedure Test_Arena_Large_Emit (The_Test : in out Fixture);

   --  arena-large large alloc, small alloc, and save/restore reuse the spilled large cursor.
   --  @param The_Test Unused fixture.
   procedure Test_Arena_Large_Runtime (The_Test : in out Fixture);

   --  A module with no memory opcodes and no stdout emit has no linear memory.
   --  @param The_Test Unused fixture.
   procedure Test_Arena_Unused_Emit (The_Test : in out Fixture);

   --  i32 arithmetic opcodes lower to Wasm ops; Mod_I32 expands with scratch locals.
   --  @param The_Test Unused fixture.
   procedure Test_Arithmetic_Body (The_Test : in out Fixture);

   --  Or_I32 / Eqz_I32 lower to i32.or / i32.eqz; And_Then_I32 / Or_Else_I32 / End_Short_Circuit lower to
   --  `if (result i32)` blocks; unbalanced delimiters fail.
   --  @param The_Test Unused fixture.
   procedure Test_Boolean_Body (The_Test : in out Fixture);

   --  Compare opcodes and And_I32 lower to i32.eq/ne/lt_s/gt_s/le_s/ge_s/and without scratch locals.
   --  @param The_Test Unused fixture.
   procedure Test_Comparison_Body (The_Test : in out Fixture);

   --  Constant_I32 + Call lower to i32.const and call in WAT.
   --  @param The_Test Unused fixture.
   procedure Test_Const_And_Call_Body (The_Test : in out Fixture);

   --  WAT `$id` digit-prefix and non-idchar escaping.
   --  @param The_Test Unused fixture.
   procedure Test_Dollar_Name_Edges (The_Test : in out Fixture);

   --  Two Entrypoint_Flag subroutines fail LIR Validate (duplicate entrypoint).
   --  @param The_Test Unused fixture.
   procedure Test_Duplicate_Entrypoint (The_Test : in out Fixture);

   --  Two lowered functions that share a name get `$name_N` WAT ids.
   --  @param The_Test Unused fixture.
   procedure Test_Duplicate_Func_Names (The_Test : in out Fixture);

   --  Empty module still emits a component shell (no core functions).
   --  @param The_Test Unused fixture.
   procedure Test_Empty_Module_Emit (The_Test : in out Fixture);

   --  Entrypoint: WIT has run; WAT has $_start, i32.const 0, and export "run".
   --  @param The_Test Unused fixture.
   procedure Test_Entrypoint (The_Test : in out Fixture);

   --  Entrypoint plus Export_Flag on the same subroutine: both run and named export.
   --  @param The_Test Unused fixture.
   procedure Test_Entrypoint_And_Export (The_Test : in out Fixture);

   --  Export-only Unit subroutine: WIT has named export, no run; WAT exports the name.
   --  @param The_Test Unused fixture.
   procedure Test_Export_Only (The_Test : in out Fixture);

   --  Export_Flag with parameters: core functype only; no WIT kebab export.
   --  @param The_Test Unused fixture.
   procedure Test_Export_With_Parameters (The_Test : in out Fixture);

   --  i64 / unsigned / f32 arithmetic, If_Result_I64, Unreachable, and ties-away int->float converts
   --  lower to the matching Wasm ops; F64_Convert_I32_S stays a direct (exact) convert.
   --  @param The_Test Unused fixture.
   procedure Test_Full_Numeric_Body (The_Test : in out Fixture);

   --  Guest wasm64 memory, i64 globals, atomics, grow/size/fill/copy, and i64-addressed load/store emit.
   --  @param The_Test Unused fixture.
   procedure Test_Guest_Memory_Emit (The_Test : in out Fixture);

   --  Shared guest wasm64 memory declares a maximum and the shared flag.
   --  @param The_Test Unused fixture.
   procedure Test_Guest_Shared_Memory_Emit (The_Test : in out Fixture);

   --  If_I32 / Else_Branch / End_If lower to void Wasm `if` / `else` / `end`; unbalanced delimiters fail.
   --  @param The_Test Unused fixture.
   procedure Test_If_Body (The_Test : in out Fixture);

   --  If_Result_* / Else_Result / End_If_Result lower to valued Wasm `if (result T)`; unbalanced fail.
   --  @param The_Test Unused fixture.
   procedure Test_If_Result_Body (The_Test : in out Fixture);

   --  @intrinsic with no table match yields Internal_Error.
   --  @param The_Test Unused fixture.
   procedure Test_Intrinsic_Table_Miss (The_Test : in out Fixture);

   --  Empty module name fails Validate and yields Invalid_Module.
   --  @param The_Test Unused fixture.
   procedure Test_Invalid_Module (The_Test : in out Fixture);

   --  Export names with leading/trailing/consecutive non-alnum kebab to "export" / collapsed dashes.
   --  @param The_Test Unused fixture.
   procedure Test_Kebab_Export_Dash_Collapse (The_Test : in out Fixture);

   --  Local_Get / Local_Set (1-based LIR) lower to 0-based local.get / local.set in WAT.
   --  @param The_Test Unused fixture.
   procedure Test_Local_Get_Set_Body (The_Test : in out Fixture);

   --  Block / Begin_Loop / Br / Br_If lower to Wasm `block` / `loop` / `br` / `br_if`; unbalanced fail.
   --  @param The_Test Unused fixture.
   procedure Test_Loop_Body (The_Test : in out Fixture);

   --  Module dependency is copied into the lowered model / WAT identity.
   --  @param The_Test Unused fixture.
   procedure Test_Module_Dependency (The_Test : in out Fixture);

   --  Multi-result functype and Drop lower to (result ...) / drop in WAT and Wasm.
   --  @param The_Test Unused fixture.
   procedure Test_Multi_Results_And_Drop (The_Test : in out Fixture);

   --  Backend.Names: empty / dotted / digit / non-ASCII segments and dash trim fallbacks.
   --  @param The_Test Unused fixture.
   procedure Test_Names_Sanitize_Edges (The_Test : in out Fixture);

   --  @native stub (Set_Native_Binding) lowers to an empty body.
   --  @param The_Test Unused fixture.
   procedure Test_Native_Empty_Body (The_Test : in out Fixture);

   --  native-print-integer uses wasm64 arena scratch, i64 Canonical ABI pointers, and still prints.
   --  @param The_Test Unused fixture.
   procedure Test_Native_Print_Integer (The_Test : in out Fixture);

   --  Intrinsic print with non-I32 parameter fails Match (table miss / signature path).
   --  @param The_Test Unused fixture.
   procedure Test_Native_Print_Signature_Mismatch (The_Test : in out Fixture);

   --  Noop body still emits a valid empty-ish function in WAT.
   --  @param The_Test Unused fixture.
   procedure Test_Noop_Body (The_Test : in out Fixture);

   --  Spaceship_I32 expands to nested if/else yielding -1, 0, or 1 with scratch locals.
   --  @param The_Test Unused fixture.
   procedure Test_Spaceship_Body (The_Test : in out Fixture);

   --  Two export-only subroutines, no entrypoint: two WIT/WAT exports; no _start or run.
   --  @param The_Test Unused fixture.
   procedure Test_Two_Exports (The_Test : in out Fixture);

   --  LIR locals widen into WAT `(local ...)` after parameters.
   --  @param The_Test Unused fixture.
   procedure Test_Typed_Locals (The_Test : in out Fixture);

   --  Non-exported Unit procedure parameters widen into core WAT/WASM functypes.
   --  @param The_Test Unused fixture.
   procedure Test_Typed_Parameters (The_Test : in out Fixture);

   --  Entrypoint with parameters yields Unsupported_Type.
   --  @param The_Test Unused fixture.
   procedure Test_Unsupported_Type (The_Test : in out Fixture);

   --  Unit local type fails Map_Locals with Unsupported_Type.
   --  @param The_Test Unused fixture.
   procedure Test_Unsupported_Unit_Local (The_Test : in out Fixture);

   --  Unit parameter type fails Map_Parameters with Unsupported_Type.
   --  @param The_Test Unused fixture.
   procedure Test_Unsupported_Unit_Parameter (The_Test : in out Fixture);

   --  Emit_Wasm component preamble is magic asm, version 0x0d, layer 1.
   --  @param The_Test Unused fixture.
   procedure Test_Wasm_Component_Preamble (The_Test : in out Fixture);

   --  Emit_Wasm and Emit_Wat produce identical companion WIT for the same module.
   --  @param The_Test Unused fixture.
   procedure Test_Wasm_Wit_Equality (The_Test : in out Fixture);

   --  LIR I64 / F32 / F64 load/store lower to the matching Wasm ops and enable guest memory.
   --  @param The_Test Unused fixture.
   procedure Test_Wide_Load_Store_Body (The_Test : in out Fixture);

   --  Call with Target_Index 0 fails LIR Validate (Invalid_Module before lowering).
   --  @param The_Test Unused fixture.
   procedure Test_Zero_Call_Target (The_Test : in out Fixture);

   --  Local_Get / Local_Set with Local_Index 0 fail LIR Validate (Invalid_Module).
   --  @param The_Test Unused fixture.
   procedure Test_Zero_Local_Index (The_Test : in out Fixture);

end Lovelace.Compiler.Tests.Backend;
