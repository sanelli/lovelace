# Lovelace Intermediate Representation (LIR)

Crate `lovelace_lir` (`lovelace/lir/`) owns the in-memory LIR types, builders, validation, and the versioned **binary** (`.lir`) and **textual** (`.tlir`) formats. It is a **static** library and depends only on `lovelace_common`. It does not emit WASM, WIT, or WAT — those live in the compiler backends ([codegen.md](codegen.md)).

Public Ada APIs stay on the package specs (GNATdoc); see [gnatdoc.md](gnatdoc.md). Format layouts:

| Format | Doc |
| --- | --- |
| Binary `.lir` | [lir-binary.md](lir-binary.md) |
| Textual `.tlir` | [lir-text.md](lir-text.md) |

This slice has **no `.tlir` parser**. Text support is write and print only (`To_Text`, `Write`, `Print`). Analysis and optimization passes are not in the crate until asked.

## Machine model

LIR is a **stack machine** with sequential (linear) byte memory, in the spirit of WASM core.

- The operand stack is **implicit** at run time; it is not stored in the module.
- Opcodes are **Lovelace** 16-bit codes (little-endian `u16` in the stream), **not** WASM opcode bytes. The compiler backend lowers LIR to WASM / WAT / WIT ([codegen.md](codegen.md)).
- An instruction is an opcode word plus zero or more immediate bytes. Use `Immediate_Length` / `Encoded_Length` for the stream size of each opcode.

## Value types (closed set)

| Ada `Value_Type` | Token / role |
| --- | --- |
| `Unit` | `unit` — no stack value |
| `I8` `I16` `I32` `I64` | `i8` … `i64` — signed integers |
| `U8` `U16` `U32` `U64` | `u8` … `u64` — unsigned integers |
| `F32` `F64` | `f32` `f64` — floating point |

**There is no `void` type.** Procedures are subroutines whose **result-type list is empty** (text form still writes `(result unit)`).

Every subroutine has an ordered **`Return_Types`** sequence: empty ≡ procedure (no stack results); length 1 pushes one value; length ≥ 2 is multi-value. Elements must not be `unit` (Validate → `Invalid_Return_Types`).

No references or aggregates are in the closed set until specified. `I128`, `U128`, and `F16` are **not** in this closed set yet (deferred). Mapping scalars (and `unit`) to WASM is a backend concern.

Binary codes are `0` … `10` in enumeration order (`To_Code` / `From_Code`). See [lir-binary.md](lir-binary.md).

## Modules and subroutines

A **module** has:

- a UTF-8 **name**
- a `u32` **flags** bitset (not string tags; no named bits in this slice)
- zero or more **dependencies** (other module names, not file paths)
- zero or more **subroutines**
- an optional **origin** (`Module_Origin`: name span, unit span, optional shared filename from `Lovelace.Common.Source`), persisted in `.lir` / `.tlir` (version numbers stay **1.0**)

A **subroutine** has:

- a **signature**: UTF-8 name, ordered **result types** (empty ≡ unit/procedure), zero or more **named** parameters (each UTF-8 name + `Value_Type`)
- zero or more **locals** (flat ordered list: UTF-8 name + `Value_Type`; nested declare scopes are frontend-only)
- **flags** (`export` = bit 0, `entrypoint` = bit 1, `native` = bit 2, `intrinsic` = bit 3)
- an instruction body (may be empty; **must** be empty when `native` or `intrinsic`)
- an optional **origin** (`Subroutine_Origin`: name span, whole-declaration span, optional shared filename), persisted in `.lir` / `.tlir` (version numbers stay **1.0**)
- an optional **native FFI binding** (`Library` + `Function_Name` UTF-8 strings), present **iff** `Native_Flag`, persisted after the origin (`native_present` + two strings). `@intrinsic` uses `Intrinsic_Flag` only (no binding strings)

Locals are empty for `@native` / `@intrinsic`. `Validate` rejects empty local names, invalid UTF-8, duplicate local names within a subroutine, and local names that clash with a parameter name.

Each dependency records the depended-on module's **version** (`Append_Dependency (Name, Version)`; default `0.0.1`) next to its name in `.lir` / `.tlir`, and the module's own `module-version` becomes the WIT package version ([codegen.md](codegen.md)). The compiler resolves versions from `@version`, `.loveversion`, or `--module-version` ([cli.md](cli.md)).

Origins support diagnostics and frontend lowering. Codecs round-trip them when present (`origin_present = 0` / omit text form when absent). `Validate` does not require origins. Text form emits optional `(flags …)` with named bits (`export`, `entrypoint`, `native`, `intrinsic`) when any are set, and parenthesized instructions; see [lir-text.md](lir-text.md). Shared position types live in [`Lovelace.Common.Source`](source-locations.md); the compiler copies them via the [IR Generator](ir-generator.md). The format **version fields remain 1.0**; layout includes origin fields, optional native binding, named parameters, 1-based local indices, module-version, and from-dependency tags in the binary local list. The CLI writes `.lir` under the compile output `obj/` folder ([cli.md](cli.md)); pass `--generate-tlir` to also write `obj/<Unit>.tlir`. User diagnostics use `LV#####` codes ([diagnostics.md](diagnostics.md)).

`Validate` rejects native/entrypoint together, intrinsic/entrypoint together, intrinsic+native together, `Native_Flag` without a binding (or the reverse), native/intrinsic with a non-empty instruction body, and empty library/function strings (`Invalid_Native_Binding` / `Empty_Name`).

Opcodes in this slice (words are contiguous `0`–`130`; `32`+ added for full numeric arithmetic and `cast<>`, `108`–`113` for structured loops, `114` `Drop`, `115`–`130` memory allocate / load / store in format **1.0**):

| Opcode | Word | Text | Immediates |
| --- | ---: | --- | --- |
| `No_Operation` | `0` | `(noop)` | none |
| `Constant_I32` | `1` | `(i32.const <n>)` | little-endian `i32` (4 bytes) |
| `Call` | `2` | `(call <index>)` | little-endian `u32` **1-based** subroutine index (4 bytes) |
| `Local_Get` | `3` | `(local.get <index>)` | little-endian `u32` **1-based** local index (params first, then flattened locals) |
| `Local_Set` | `4` | `(local.set <index>)` | little-endian `u32` **1-based** local index (params first, then flattened locals) |
| `Add_I32` | `5` | `(i32.add)` | none |
| `Sub_I32` | `6` | `(i32.sub)` | none |
| `Mul_I32` | `7` | `(i32.mul)` | none |
| `Div_S_I32` | `8` | `(i32.div_s)` | none |
| `Rem_S_I32` | `9` | `(i32.rem_s)` | none |
| `Mod_I32` | `10` | `(i32.mod)` | none (backend expands to rem + sign adjust) |
| `Eq_I32` | `11` | `(i32.eq)` | none (push 1 if equal else 0) |
| `Ne_I32` | `12` | `(i32.ne)` | none (push 1 if not equal else 0) |
| `Lt_S_I32` | `13` | `(i32.lt_s)` | none (signed `<`, push 1/0) |
| `Gt_S_I32` | `14` | `(i32.gt_s)` | none (signed `>`, push 1/0) |
| `Le_S_I32` | `15` | `(i32.le_s)` | none (signed `<=`, push 1/0) |
| `Ge_S_I32` | `16` | `(i32.ge_s)` | none (signed `>=`, push 1/0) |
| `Spaceship_I32` | `17` | `(i32.spaceship)` | none (signed compare, push -1/0/1) |
| `And_I32` | `18` | `(i32.and)` | none (bitwise and) |
| `Or_I32` | `19` | `(i32.or)` | none (bitwise or) |
| `Eqz_I32` | `20` | `(i32.eqz)` | none (pop one, push 1 if zero else 0) |
| `And_Then_I32` | `21` | `(i32.and_then)` | none (short-circuit `and`: left on stack; RHS instructions follow until `End_Short_Circuit`) |
| `Or_Else_I32` | `22` | `(i32.or_else)` | none (short-circuit `or`: left on stack; RHS instructions follow until `End_Short_Circuit`) |
| `End_Short_Circuit` | `23` | `(end_short_circuit)` | none (ends the RHS opened by `And_Then_I32` / `Or_Else_I32`) |
| `If_I32` | `24` | `(i32.if)` | none (statement `if`: condition on stack; then body until `Else_Branch` / `End_If`) |
| `Else_Branch` | `25` | `(else)` | none (starts the else body of the innermost open `If_I32`) |
| `End_If` | `26` | `(end_if)` | none (closes the structured `if` opened by `If_I32`) |
| `If_Result_I32` | `27` | `(i32.if_result)` | none (value-producing `if`: condition on stack; arms leave an **i32** result) |
| `If_Result_F32` | `28` | `(f32.if_result)` | none (same with **f32** result) |
| `If_Result_F64` | `29` | `(f64.if_result)` | none (same with **f64** result) |
| `Else_Result` | `30` | `(else_result)` | none (starts the else arm of the innermost open `If_Result_*`) |
| `End_If_Result` | `31` | `(end_if_result)` | none (closes the structured if opened by `If_Result_*`) |
| `Constant_I64` | `32` | `(i64.const <decimal>)` | little-endian `i64` (8 bytes) |
| `Constant_F32` | `33` | `(f32.const (bits 0x<8 hex>))` | little-endian IEEE-754 binary32 bits (4 bytes) |
| `Constant_F64` | `34` | `(f64.const (bits 0x<16 hex>))` | little-endian IEEE-754 binary64 bits (8 bytes) |
| `Div_U_I32` | `35` | `(i32.div_u)` | none |
| `Rem_U_I32` | `36` | `(i32.rem_u)` | none |
| `Lt_U_I32` | `37` | `(i32.lt_u)` | none |
| `Gt_U_I32` | `38` | `(i32.gt_u)` | none |
| `Le_U_I32` | `39` | `(i32.le_u)` | none |
| `Ge_U_I32` | `40` | `(i32.ge_u)` | none |
| `Add_I64` | `41` | `(i64.add)` | none |
| `Sub_I64` | `42` | `(i64.sub)` | none |
| `Mul_I64` | `43` | `(i64.mul)` | none |
| `Div_S_I64` | `44` | `(i64.div_s)` | none |
| `Rem_S_I64` | `45` | `(i64.rem_s)` | none |
| `Mod_I64` | `46` | `(i64.mod)` | none (backend expands to rem + sign adjust) |
| `Div_U_I64` | `47` | `(i64.div_u)` | none |
| `Rem_U_I64` | `48` | `(i64.rem_u)` | none |
| `Eq_I64` | `49` | `(i64.eq)` | none |
| `Ne_I64` | `50` | `(i64.ne)` | none |
| `Lt_S_I64` | `51` | `(i64.lt_s)` | none |
| `Gt_S_I64` | `52` | `(i64.gt_s)` | none |
| `Le_S_I64` | `53` | `(i64.le_s)` | none |
| `Ge_S_I64` | `54` | `(i64.ge_s)` | none |
| `Lt_U_I64` | `55` | `(i64.lt_u)` | none |
| `Gt_U_I64` | `56` | `(i64.gt_u)` | none |
| `Le_U_I64` | `57` | `(i64.le_u)` | none |
| `Ge_U_I64` | `58` | `(i64.ge_u)` | none |
| `Spaceship_I64` | `59` | `(i64.spaceship)` | none (signed compare, push i32 -1/0/1) |
| `Add_F32` | `60` | `(f32.add)` | none |
| `Sub_F32` | `61` | `(f32.sub)` | none |
| `Mul_F32` | `62` | `(f32.mul)` | none |
| `Div_F32` | `63` | `(f32.div)` | none |
| `Eq_F32` | `64` | `(f32.eq)` | none |
| `Ne_F32` | `65` | `(f32.ne)` | none |
| `Lt_F32` | `66` | `(f32.lt)` | none |
| `Gt_F32` | `67` | `(f32.gt)` | none |
| `Le_F32` | `68` | `(f32.le)` | none |
| `Ge_F32` | `69` | `(f32.ge)` | none |
| `Spaceship_F32` | `70` | `(f32.spaceship)` | none (push i32 -1/0/1; locked: unordered / NaN traps; current backend still yields 0) |
| `Add_F64` | `71` | `(f64.add)` | none |
| `Sub_F64` | `72` | `(f64.sub)` | none |
| `Mul_F64` | `73` | `(f64.mul)` | none |
| `Div_F64` | `74` | `(f64.div)` | none |
| `Eq_F64` | `75` | `(f64.eq)` | none |
| `Ne_F64` | `76` | `(f64.ne)` | none |
| `Lt_F64` | `77` | `(f64.lt)` | none |
| `Gt_F64` | `78` | `(f64.gt)` | none |
| `Le_F64` | `79` | `(f64.le)` | none |
| `Ge_F64` | `80` | `(f64.ge)` | none |
| `Spaceship_F64` | `81` | `(f64.spaceship)` | none (push i32 -1/0/1; locked: unordered / NaN traps; current backend still yields 0) |
| `If_Result_I64` | `82` | `(i64.if_result)` | none (value-producing `if` with **i64** result) |
| `I32_Extend8_S` | `83` | `(i32.extend8_s)` | none (narrow after signed `integer<8>` arithmetic) |
| `I32_Extend16_S` | `84` | `(i32.extend16_s)` | none (narrow after signed `integer<16>` arithmetic) |
| `I32_Wrap_I64` | `85` | `(i32.wrap_i64)` | none |
| `I64_Extend_I32_S` | `86` | `(i64.extend_i32_s)` | none |
| `I64_Extend_I32_U` | `87` | `(i64.extend_i32_u)` | none |
| `F32_Convert_I32_S` | `88` | `(f32.convert_i32_s)` | none (Wasm round-to-nearest, ties to even) |
| `F32_Convert_I32_U` | `89` | `(f32.convert_i32_u)` | none (Wasm round-to-nearest, ties to even) |
| `F64_Convert_I32_S` | `90` | `(f64.convert_i32_s)` | none (Wasm round-to-nearest, ties to even) |
| `F64_Convert_I32_U` | `91` | `(f64.convert_i32_u)` | none (Wasm round-to-nearest, ties to even) |
| `F32_Convert_I64_S` | `92` | `(f32.convert_i64_s)` | none (Wasm round-to-nearest, ties to even) |
| `F32_Convert_I64_U` | `93` | `(f32.convert_i64_u)` | none (Wasm round-to-nearest, ties to even) |
| `F64_Convert_I64_S` | `94` | `(f64.convert_i64_s)` | none (Wasm round-to-nearest, ties to even) |
| `F64_Convert_I64_U` | `95` | `(f64.convert_i64_u)` | none (Wasm round-to-nearest, ties to even) |
| `I32_Trunc_F32_S` | `96` | `(i32.trunc_f32_s)` | none (toward zero; traps on NaN / out of storage range) |
| `I32_Trunc_F32_U` | `97` | `(i32.trunc_f32_u)` | none (toward zero; traps on NaN / out of storage range) |
| `I32_Trunc_F64_S` | `98` | `(i32.trunc_f64_s)` | none (toward zero; traps on NaN / out of storage range) |
| `I32_Trunc_F64_U` | `99` | `(i32.trunc_f64_u)` | none (toward zero; traps on NaN / out of storage range) |
| `I64_Trunc_F32_S` | `100` | `(i64.trunc_f32_s)` | none (toward zero; traps on NaN / out of storage range) |
| `I64_Trunc_F32_U` | `101` | `(i64.trunc_f32_u)` | none (toward zero; traps on NaN / out of storage range) |
| `I64_Trunc_F64_S` | `102` | `(i64.trunc_f64_s)` | none (toward zero; traps on NaN / out of storage range) |
| `I64_Trunc_F64_U` | `103` | `(i64.trunc_f64_u)` | none (toward zero; traps on NaN / out of storage range) |
| `F64_Promote_F32` | `104` | `(f64.promote_f32)` | none |
| `F32_Demote_F64` | `105` | `(f32.demote_f64)` | none (overflow → ±Inf, no trap) |
| `Unreachable` | `106` | `(unreachable)` | none (trap; failed `cast<>` range check) |
| `Eqz_I64` | `107` | `(i64.eqz)` | none |
| `Block` | `108` | `(block)` | none (open void `block` / break target) |
| `Begin_Loop` | `109` | `(loop)` | none (open void `loop` / continue target; Ada `Loop` is reserved) |
| `End_Block` | `110` | `(end_block)` | none |
| `End_Loop` | `111` | `(end_loop)` | none |
| `Br` | `112` | `(br N)` | u32 relative label depth (0 = innermost) |
| `Br_If` | `113` | `(br_if N)` | u32 relative label depth; pops i32 and branches if ≠ 0 |
| `Drop` | `114` | `(drop)` | none (pop and discard one stack value) |
| `Memory_Allocate` | `115` | `(memory.allocate)` | none (`size:i64`, `align:i32` → `ptr:i64`) |
| `Memory_Deallocate` | `116` | `(memory.deallocate)` | none (`ptr:i64`, `size:i64`) |
| `Memory_Save` | `117` | `(memory.save)` | none (`→ mark:i64`) |
| `Memory_Restore` | `118` | `(memory.restore)` | none (`mark:i64`) |
| `Memory_Reset` | `119` | `(memory.reset)` | none |
| `Memory_Fill` | `120` | `(memory.fill)` | none (`ptr:i64`, `value:i32`, `size:i64`) |
| `I32_Load8_U` | `121` | `(i32.load8_u)` | none (`ptr:i64` → `value:i32`) |
| `I32_Store8` | `122` | `(i32.store8)` | none (`ptr:i64`, `value:i32`) |
| `I32_Load` | `123` | `(i32.load)` | none (`ptr:i64` → `value:i32`) |
| `I32_Store` | `124` | `(i32.store)` | none (`ptr:i64`, `value:i32`) |
| `I64_Load` | `125` | `(i64.load)` | none (`ptr:i64` → `value:i64`) |
| `I64_Store` | `126` | `(i64.store)` | none (`ptr:i64`, `value:i64`) |
| `F32_Load` | `127` | `(f32.load)` | none (`ptr:i64` → `value:f32`) |
| `F32_Store` | `128` | `(f32.store)` | none (`ptr:i64`, `value:f32`) |
| `F64_Load` | `129` | `(f64.load)` | none (`ptr:i64` → `value:f64`) |
| `F64_Store` | `130` | `(f64.store)` | none (`ptr:i64`, `value:f64`) |

Memory addresses and sizes are **`i64`**. Align stays **`i32`**. `i32` load/store values stay `i32`; `i64` / `f32` / `f64` load/store use that value type. Only the address is 64-bit. The backend synthesizes the runtime helpers `std.memory.native.$allocate` / `$deallocate` / `$save` / `$restore` / `$reset` / `$fill` and lowers these opcodes to `call` of those helpers ([codegen.md](codegen.md)). The `$` subroutine part is a Lovelace system variable, so source cannot declare or call those names; module `std.memory.native` is reserved. LIR and the Wasm name section store those canonical UTF-8 names. `Validate` adds no extra checks for these opcodes beyond an otherwise valid module. The IR generator emits these opcodes from `.love` array locals, indexing, and `std.arrays.length`. Array locals and parameters are stored as `i64` pointers. Layout: `u32` length at offset 0, 4 bytes padding, payload at offset 8.

`Validate` rejects `Call` when `Target_Index` is `0` or greater than `Subroutine_Count` (`Invalid_Call_Target`). `Local_Get` / `Local_Set` reject `Local_Index` `0` or past `Param_Count + Local_Count` (`Invalid_Local_Index`). `Return_Types` that contain `Unit` → `Invalid_Return_Types` (empty sequence is the procedure encoding). See native rules above. The backend lowers these to 0-based Wasm `local.get` / `local.set` ([codegen.md](codegen.md)); `Drop` → Wasm `drop`.

## Ada packages

| Package | Role |
| --- | --- |
| `Lovelace.Lir` | Crate root |
| `Lovelace.Lir.Types` | `Value_Type`, sequences, `To_Code` / `From_Code` |
| `Lovelace.Lir.Opcodes` | `Opcode`, `To_Word` / `From_Word`, lengths |
| `Lovelace.Lir.Instructions` | Discriminated `Instruction`, sequences |
| `Lovelace.Lir.Subroutines` | `Signature`, flags, body builders, optional origin |
| `Lovelace.Lir.Modules` | Module builders, optional origin, and `Validate` |
| `Lovelace.Lir.Errors` | Shared `Error_Code` and validation `Result` |
| `Lovelace.Lir.Binary` | Encode / Decode / Read / Write `.lir` |
| `Lovelace.Lir.Text` | `To_Text` / `Write` / `Print` `.tlir` |

Builders allow temporarily invalid modules (for example two entrypoints while appending). **Encode**, **Write**, **To_Text**, and **Print** call `Validate` first and fail on:

- empty module, dependency, subroutine, parameter, or local name
- invalid UTF-8 in any name (including parameter and local names)
- duplicate dependency, parameter, or local names (parameters and locals unique within a subroutine; locals also must not reuse a parameter name). **Subroutine names may repeat** (overloads); `Call` targets are by 1-based index, and `.lir` / `.tlir` carry an index of id + name + params + result for reference
- self-dependency (a depend name equals the module name)
- more than one `Entrypoint` flag
- `Call` with `Target_Index` outside `1 .. Subroutine_Count`
- `Local_Get` / `Local_Set` with `Local_Index` outside `1 .. Param_Count + Local_Count`

Decode applies the same checks plus format errors (bad magic, truncated input, unknown type code, and so on). Handle both success and failure on every `Result`-shaped return (see the Result rule).

## Tests

Nested crate `lovelace_lir_tests` (`lovelace/lir/tests`) covers types, binary round-trips and decode failures, text goldens, validation, and optional origins. Run with `alr -C lovelace/lir/tests run`.
