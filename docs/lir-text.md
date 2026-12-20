# LIR text format (`.tlir`)

Version **1.0** textual companion to the [binary LIR](lir-binary.md). Owned by crate `lovelace_lir` (`Lovelace.Lir.Text`). Overview: [lir.md](lir.md).

UTF-8, LF newlines. The writer (`To_Text` / `Write` / `Print`) is the source of truth for layout; there is no text reader yet.

## Grammar (writer shape)

Root form is `(module …)`.

Inside the module, in order:

1. `(lir-version 1 0)`
2. `(module-version "…")` once (default `"0.0.1"`)
3. `(name "…")` once
4. Optional `(flags <decimal-u32>)` — omit when the module flag word is `0` (v1 has no named module bits yet)
5. Optional `(origin …)` when a module origin is present (see below)
6. Zero or more `(dependency "Name" (version "…"))` in insertion order (the version defaults to `"0.0.1"`)
7. Optional `(index …)` when there is at least one subroutine (see below)
8. Zero or more `(subroutine …)` in insertion order

### Index form

Lists every subroutine’s **1-based id** (same as `call <index>`), source name, parameters, and result. Names may repeat for overloads.

```text
(index
  (1 "Demo.Sink" (param "V" i32) (result unit))
  (2 "Demo.Sink" (param "Flag" i32) (result unit))
  (3 "Demo.Run" (result unit))
)
```

Omit `(param …)` when there are zero parameters. Omit the whole `(index …)` when `subroutine_count` is 0.

Inside a subroutine, in order:

1. `(name "Module.Proc")` — always qualified `MODULE.NAME`
2. Optional `(from-dependency "Module")` when the subroutine was flattened from a non-root unit
3. Optional `(origin …)` when a subroutine origin is present
4. **Required** `(result …)` — always present; `(result unit)` for procedures (empty `Return_Types`); `(result t)` for a single result; `(result t1 t2 …)` for multi-value
5. Optional `(flags …)` — space-separated flag names in this order when set: `export`, `entrypoint`, `native`, `intrinsic`. Omit the whole form when no bits are set
6. Optional `(native "library" "function")` when a `@native` FFI binding is present (same strings as the LIR binding; emit together with `native` in `(flags …)`). `@intrinsic` sets `intrinsic` in `(flags …)` only — no `(native …)` form
7. Optional `(locals …)` — unified parameter + local list in **`local.get` / `local.set` order** (params first). Each entry is `(<1-based-slot> "name" <type>)` or `(<slot> "name" <type> param)` when the slot is a parameter. Omit when there are neither parameters nor locals
8. Optional `(body …)` — omit when the instruction sequence is empty (native and intrinsic bodies are always empty)

There is **no** separate `(param …)` form on the subroutine body; the module `(index …)` header still uses compact `(param …)` for the call signature.

### Origin forms

Module origin (after `(flags …)` when present, else after `(name …)`):

```text
(origin
  (filename "/absolute/path/to/unit.love")
  (name-span (position (byte <b>) (row <r>) (column <c>)) (position (byte <b>) (row <r>) (column <c>)))
  (span (position (byte <b>) (row <r>) (column <c>)) (position (byte <b>) (row <r>) (column <c>))))
```

Subroutine origin (after `(name …)`): same shape as the module origin — `(filename …)`, `(name-span …)`, and `(span …)` for the whole procedure declaration. Empty `(filename "")` means no filename was attached. Omit the whole `(origin …)` when the in-memory origin is absent.

CLI compiles absolutize the root `.love` path before tokenize / IR; dependency paths from module resolution are already absolute. Origin `(filename …)` therefore carries a full path for both the root module and imported units.

`(lir-version 1 0)` labels the text layout; `(module-version …)` defaults to `"0.0.1"`.

Type tokens (canonical lowercase):

`unit` `i8` `i16` `i32` `i64` `u8` `u16` `u32` `u64` `f32` `f64`

(`i128`, `u128`, and `f16` are not in this closed set yet.)

Exactly one `(result …)` form per signature: `unit` when the result list is empty, otherwise one or more non-`unit` type tokens. **Never** invent a `void` token.

Instruction forms (lowercase; one parenthesized instruction per line in the canonical writer):

| Form | Meaning |
| --- | --- |
| `(noop)` | `No_Operation` |
| `(i32.const <decimal>)` | `Constant_I32` (signed decimal, no leading `+`) |
| `(call <index>)` | `Call` (1-based subroutine index, decimal) |
| `(local.get <index>)` | `Local_Get` (1-based; params first, then flattened locals) |
| `(local.set <index>)` | `Local_Set` (1-based; params first, then flattened locals) |
| `(i32.add)` / `(i32.sub)` / `(i32.mul)` | `Add_I32` / `Sub_I32` / `Mul_I32` |
| `(i32.div_s)` / `(i32.rem_s)` | `Div_S_I32` / `Rem_S_I32` (toward zero) |
| `(i32.mod)` | `Mod_I32` (Ada `mod`; sign follows divisor) |
| `(i32.eq)` | `Eq_I32` |
| `(i32.ne)` | `Ne_I32` |
| `(i32.lt_s)` | `Lt_S_I32` |
| `(i32.gt_s)` | `Gt_S_I32` |
| `(i32.le_s)` | `Le_S_I32` |
| `(i32.ge_s)` | `Ge_S_I32` |
| `(i32.spaceship)` | `Spaceship_I32` |
| `(i32.and)` | `And_I32` |
| `(i32.or)` | `Or_I32` |
| `(i32.eqz)` | `Eqz_I32` |
| `(i32.and_then)` | `And_Then_I32` |
| `(i32.or_else)` | `Or_Else_I32` |
| `(end_short_circuit)` | `End_Short_Circuit` |
| `(i32.if)` | `If_I32` |
| `(else)` | `Else_Branch` |
| `(end_if)` | `End_If` |
| `(i32.if_result)` | `If_Result_I32` |
| `(f32.if_result)` | `If_Result_F32` |
| `(f64.if_result)` | `If_Result_F64` |
| `(else_result)` | `Else_Result` |
| `(end_if_result)` | `End_If_Result` |
| `(i64.const <decimal>)` | `Constant_I64` (signed decimal) |
| `(f32.const (bits 0x<8 hex>))` | `Constant_F32` (IEEE bit pattern, upper-case hex) |
| `(f64.const (bits 0x<16 hex>))` | `Constant_F64` (IEEE bit pattern, upper-case hex) |
| `(i32.div_u)` | `Div_U_I32` |
| `(i32.rem_u)` | `Rem_U_I32` |
| `(i32.lt_u)` | `Lt_U_I32` |
| `(i32.gt_u)` | `Gt_U_I32` |
| `(i32.le_u)` | `Le_U_I32` |
| `(i32.ge_u)` | `Ge_U_I32` |
| `(i64.add)` | `Add_I64` |
| `(i64.sub)` | `Sub_I64` |
| `(i64.mul)` | `Mul_I64` |
| `(i64.div_s)` | `Div_S_I64` |
| `(i64.rem_s)` | `Rem_S_I64` |
| `(i64.mod)` | `Mod_I64` |
| `(i64.div_u)` | `Div_U_I64` |
| `(i64.rem_u)` | `Rem_U_I64` |
| `(i64.eq)` | `Eq_I64` |
| `(i64.ne)` | `Ne_I64` |
| `(i64.lt_s)` | `Lt_S_I64` |
| `(i64.gt_s)` | `Gt_S_I64` |
| `(i64.le_s)` | `Le_S_I64` |
| `(i64.ge_s)` | `Ge_S_I64` |
| `(i64.lt_u)` | `Lt_U_I64` |
| `(i64.gt_u)` | `Gt_U_I64` |
| `(i64.le_u)` | `Le_U_I64` |
| `(i64.ge_u)` | `Ge_U_I64` |
| `(i64.spaceship)` | `Spaceship_I64` |
| `(f32.add)` | `Add_F32` |
| `(f32.sub)` | `Sub_F32` |
| `(f32.mul)` | `Mul_F32` |
| `(f32.div)` | `Div_F32` |
| `(f32.eq)` | `Eq_F32` |
| `(f32.ne)` | `Ne_F32` |
| `(f32.lt)` | `Lt_F32` |
| `(f32.gt)` | `Gt_F32` |
| `(f32.le)` | `Le_F32` |
| `(f32.ge)` | `Ge_F32` |
| `(f32.spaceship)` | `Spaceship_F32` |
| `(f64.add)` | `Add_F64` |
| `(f64.sub)` | `Sub_F64` |
| `(f64.mul)` | `Mul_F64` |
| `(f64.div)` | `Div_F64` |
| `(f64.eq)` | `Eq_F64` |
| `(f64.ne)` | `Ne_F64` |
| `(f64.lt)` | `Lt_F64` |
| `(f64.gt)` | `Gt_F64` |
| `(f64.le)` | `Le_F64` |
| `(f64.ge)` | `Ge_F64` |
| `(f64.spaceship)` | `Spaceship_F64` |
| `(i64.if_result)` | `If_Result_I64` |
| `(i32.extend8_s)` | `I32_Extend8_S` |
| `(i32.extend16_s)` | `I32_Extend16_S` |
| `(i32.wrap_i64)` | `I32_Wrap_I64` |
| `(i64.extend_i32_s)` | `I64_Extend_I32_S` |
| `(i64.extend_i32_u)` | `I64_Extend_I32_U` |
| `(f32.convert_i32_s)` | `F32_Convert_I32_S` |
| `(f32.convert_i32_u)` | `F32_Convert_I32_U` |
| `(f64.convert_i32_s)` | `F64_Convert_I32_S` |
| `(f64.convert_i32_u)` | `F64_Convert_I32_U` |
| `(f32.convert_i64_s)` | `F32_Convert_I64_S` |
| `(f32.convert_i64_u)` | `F32_Convert_I64_U` |
| `(f64.convert_i64_s)` | `F64_Convert_I64_S` |
| `(f64.convert_i64_u)` | `F64_Convert_I64_U` |
| `(i32.trunc_f32_s)` | `I32_Trunc_F32_S` |
| `(i32.trunc_f32_u)` | `I32_Trunc_F32_U` |
| `(i32.trunc_f64_s)` | `I32_Trunc_F64_S` |
| `(i32.trunc_f64_u)` | `I32_Trunc_F64_U` |
| `(i64.trunc_f32_s)` | `I64_Trunc_F32_S` |
| `(i64.trunc_f32_u)` | `I64_Trunc_F32_U` |
| `(i64.trunc_f64_s)` | `I64_Trunc_F64_S` |
| `(i64.trunc_f64_u)` | `I64_Trunc_F64_U` |
| `(f64.promote_f32)` | `F64_Promote_F32` |
| `(f32.demote_f64)` | `F32_Demote_F64` |
| `(unreachable)` | `Unreachable` |
| `(i64.eqz)` | `Eqz_I64` |
| `(block)` | `Block` |
| `(loop)` | `Begin_Loop` |
| `(end_block)` | `End_Block` |
| `(end_loop)` | `End_Loop` |
| `(br N)` | `Br` (decimal u32 depth) |
| `(br_if N)` | `Br_If` (decimal u32 depth) |
| `(drop)` | `Drop` |
| `(memory.allocate)` | `Memory_Allocate` (`size:i64`, `align:i32` → `ptr:i64`) |
| `(memory.deallocate)` | `Memory_Deallocate` (`ptr:i64`, `size:i64`) |
| `(memory.save)` | `Memory_Save` (`→ mark:i64`) |
| `(memory.restore)` | `Memory_Restore` (`mark:i64`) |
| `(memory.reset)` | `Memory_Reset` |
| `(memory.fill)` | `Memory_Fill` (`ptr:i64`, `value:i32`, `size:i64`) |
| `(i32.load8_u)` | `I32_Load8_U` (`ptr:i64` → `value:i32`) |
| `(i32.store8)` | `I32_Store8` (`ptr:i64`, `value:i32`) |
| `(i32.load)` | `I32_Load` (`ptr:i64` → `value:i32`) |
| `(i32.store)` | `I32_Store` (`ptr:i64`, `value:i32`) |
| `(i64.load)` | `I64_Load` (`ptr:i64` → `value:i64`) |
| `(i64.store)` | `I64_Store` (`ptr:i64`, `value:i64`) |
| `(f32.load)` | `F32_Load` (`ptr:i64` → `value:f32`) |
| `(f32.store)` | `F32_Store` (`ptr:i64`, `value:f32`) |
| `(f64.load)` | `F64_Load` (`ptr:i64` → `value:f64`) |
| `(f64.store)` | `F64_Store` (`ptr:i64`, `value:f64`) |

Memory addresses and sizes are `i64`. Align stays `i32`. `i32` load/store values stay `i32`; `i64` / `f32` / `f64` load/store use that value type. The synthesized runtime helpers are named `std.memory.native.$allocate` / `$deallocate` / `$save` / `$restore` / `$reset` / `$fill`. Those names appear in LIR subroutine records and in the Wasm name section; they are not TLIR instruction heads.

## Quoted strings

Names use double quotes. Escapes:

| Escape | Meaning |
| --- | --- |
| `\\` | backslash |
| `\"` | quote |
| `\n` | LF |
| `\r` | CR |
| `\t` | tab |
| `\u{HHHH}` | other C0 controls (hex digits) |

Other Unicode scalars (including emoji) are raw UTF-8 inside the quotes.

## Example

```text
(module
  (lir-version 1 0)
  (module-version "0.0.1")
  (name "example")
  (dependency "other" (version "0.0.1"))
  (index
    (1 "example.Main" (param "x" i32 "y" f64) (result i32))
    (2 "example.Init" (result unit)))
  (subroutine
    (name "example.Main")
    (result i32)
    (flags export entrypoint)
    (locals (1 "x" i32 param) (2 "y" f64 param))
    (body
      (noop))
  )
  (subroutine
    (name "example.Init")
    (result unit)
  )
)
```

Empty module (no dependencies, no subroutines, zero flags):

```text
(module
  (lir-version 1 0)
  (module-version "0.0.1")
  (name "example")
)
```

## Ada API

```ada
function To_Text (The_Module : Modules.Module) return To_Text_Result;
function Write (The_Module : Modules.Module; Path : String) return Write_Result;
function Print (The_Module : Modules.Module) return Write_Result;
```

`To_Text` runs `Validate` first and returns UTF-8 text or an `Error_Code`. `Write` writes those bytes to `Path` (convention `.tlir`). `Print` writes `To_Text` to standard output on success; on validation failure it does not print.
