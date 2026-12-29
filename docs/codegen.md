# Compiler backends (LIR → WASM / WAT / WIT)

Crate `lovelace_compiler` lowers a validated LIR module into a WebAssembly **component** and a companion WIT file. Two emitters share one lowering and one WIT printer:

| API | Primary artifact | Companion |
| --- | --- | --- |
| `Lovelace.Compiler.Backend.Wasm.Emit_Wasm` | `.wasm` component bytes | `.wit` text |
| `Lovelace.Compiler.Backend.Wat.Emit_Wat` | `.wat` component text | `.wit` text (identical for the same LIR input) |

Neither emitter calls Tokenize, Parse, or Ir_Generator. Input is a `Lovelace.Lir.Modules.Module`. `Lower` / `Emit_Wasm` / `Emit_Wat` take an optional `Memory.Memory_Strategy` (default `Arena`). CLI compile passes `--memory-strategy` through.

## Pipeline

```text
Ast.Module  →  Ir_Generator.Generate  →  Lir.Modules.Module
                                              ↓
                                    Backend.Lowering.Lower
                                              ↓
                                    Backend.Model.Component_Model
                                         ↙         ↘
                              Backend.Wasm      Backend.Wat
                                   +                +
                              Backend.Wit      Backend.Wit
```

LIR ownership and codecs: [lir.md](lir.md). Frontend lowering into LIR: [ir-generator.md](ir-generator.md). End-to-end compiles: [cli.md](cli.md). Diagnostics: [diagnostics.md](diagnostics.md).

## Ada packages

| Package | Role |
| --- | --- |
| `Lovelace.Compiler.Backend` | Shared `Backend_Error`, `Byte_Sequence`, emit result shapes |
| `Lovelace.Compiler.Backend.Model` | In-memory component sketch after lowering |
| `Lovelace.Compiler.Backend.Lowering` | `Lower` (Validate, Unit return, core param widening, `_start` / exports, memory strategy) |
| `Lovelace.Compiler.Backend.Memory` | Synthesized wasm64 arena runtime, reserved `std.memory.native.$…` helpers, `cabi_realloc` |
| `Lovelace.Compiler.Backend.Wit` | Companion WIT printer |
| `Lovelace.Compiler.Backend.Leb128` | Unsigned / signed LEB128 for binary emit |
| `Lovelace.Compiler.Backend.Wasm` | Component binary encoder |
| `Lovelace.Compiler.Backend.Wat` | Component text encoder |

## Artifact target

Default output is a **component** ([Binary.md](https://github.com/WebAssembly/component-model/blob/main/design/mvp/Binary.md)):

| | Bytes 0–3 | Bytes 4–7 |
| --- | --- | --- |
| Core module | `\0asm` | `01 00 00 00` |
| Component (this slice) | `\0asm` | `0d 00 01 00` (version `0x0d`, layer 1) |

One LIR module maps to one component. Each LIR subroutine maps to one core function (same UTF-8 name).

## Entrypoint: `_start` and `wasi:cli/run` (Option 1)

If any subroutine has `Entrypoint_Flag`:

1. Emit a synthetic core function named **`_start`** that `call`s the entrypoint, then `i32.const 0` (Canonical ABI success for empty `result`).
2. Canon-lift `_start` to a component function with type `func() -> result`.
3. Wrap that function in a component **instance** that exports it as `"run"`, and export the instance as **`wasi:cli/run@0.3.0`** (the name `wasmtime run` looks up).

If there is no entrypoint, no `_start` and no `wasi:cli/run` export are produced.

### Print integer intrinsic (`@intrinsic` → `Print_Integer_Stdout`)

When a LIR subroutine has `Intrinsic_Flag` and matches `std.io.print(integer)→Unit`, lowering **replaces** the empty body with a synthesized core function that:

1. Saves the calling thread’s arena (`std.memory.native.$save`).
2. Allocates a 16-byte digit buffer and an 8-byte `future.read` slot (`std.memory.native.$allocate`, alignment 8).
3. Formats the `i32` parameter as decimal ASCII into the digit buffer (optional `-`, no trailing newline; special-cases `Integer_32'First`).
4. Creates a `stream<u8>`, calls imported `wasi:cli/stdout@0.3.0` `write-via-stream`, writes the bytes from the allocated `i64` pointer, drops the writable end, and awaits the completion future (trap on failure / `BLOCKED`).
5. Deallocates the two slots, then restores the arena mark so the call’s allocations are reclaimed even when `cabi_realloc` ran during the write.

Emission then attaches the WASI 0.3 import graph (`wasi:cli/types@0.3.0` + `wasi:cli/stdout@0.3.0`), guest-owned wasm64 memory, and canon builtins (`stream.new` / async `stream.write` / `stream.drop-writable` / async `future.read` / `future.drop-readable` / `canon lower` of `write-via-stream`). `$libc` imports that guest memory and the guest `cabi_realloc`. Canonical ABI pointers and lengths are `i64`. Without that intrinsic and without memory opcodes, emission stays export-only (no stdout imports / memory). `@native` FFI bindings lower to an empty noop core body in this slice (no shared-library invoke yet).

Scratch pointers, stream write ptr/len, and the `future.read` result pointer are `i64`. Stream/future handles stay `i32`.

## Guest memory and arena runtime

The backend emits **wasm64** linear memory (`i64` addresses) whenever a module needs memory: any memory opcode, or the stdout print intrinsic. Modules with neither stay without memory. There is one linear memory, index **0**.

**Locked regions (roadmap 1.002 step 25):** that memory has two regions. The **scoped bump** holds sized scalar arrays and compiler scratch; `Save` / `Restore` reclaim it at block exit. The **process heap** holds user `allocate` / `deallocate`, records, interned string-literal backing arrays, and module-level sized arrays; a freelist really frees. Heap objects survive scoped Restore. Block exit runs record destructors LIFO, then scoped Restore. `--memory-strategy arena|arena-large` selects only the scoped-bump strategy. Until steps **27**–**28** land, the emitted runtime still implements the scoped bump below; the heap freelist is the locked contract for later allocate / records / literals.

Layout:

```text
[0, 1024)         reserved Canonical ABI / cabi scratch
[1024, 17408)     thread-arena table (256 records of 64 bytes)
17408             Heap_Base; first allocatable address
...               per-thread upward bump
committed end     pages * 65536 (i64)
```

Initial memory is unshared `(memory i64 1)`. Address `0` is reserved. A successful allocation never returns `0`. OOM, grow failure, overflow, and a bad alignment **trap**. `size = 0` still returns a unique aligned pointer at or above `17408`. Every successful allocate zero-fills the charged span.

`$tid` is an `i32` global, `0` in this slice. Allocate / deallocate / save / restore / reset / fill / print / `cabi_realloc` use `arena[$tid]`. Grow serializes on an `i32` atomic lock. Committed size is refreshed from `memory.size` after grow, using overflow-safe `i64` page math. Accounting globals are `$heap_base`, `$tid`, `$heap_offset`, `$end_pages`, and `$live_bytes`. `arena-large` also emits `$large_cursor`, `$large_watermark`, and `$large_high`.

| CLI name | Runtime |
| --- | --- |
| `arena` (default) | One upward bump per thread for the **scoped** region. Allocations of any size stay in that arena |
| `arena-large` | Occupied span `<= 65536` uses the small bump. Larger spans use that thread’s downward tail. Save/restore snapshots both cursors |

The strategy is a backend choice. LIR opcodes stay identical.

LIR memory opcodes lower to `call` of the reserved helpers:

| Helper | LIR / binary name | WAT label |
| --- | --- | --- |
| Allocate | `std.memory.native.$allocate` | `$std_2ememory_2enative_2e$allocate` |
| Deallocate | `std.memory.native.$deallocate` | `$std_2ememory_2enative_2e$deallocate` |
| Save | `std.memory.native.$save` | `$std_2ememory_2enative_2e$save` |
| Restore | `std.memory.native.$restore` | `$std_2ememory_2enative_2e$restore` |
| Reset | `std.memory.native.$reset` | `$std_2ememory_2enative_2e$reset` |
| Fill | `std.memory.native.$fill` | `$std_2ememory_2enative_2e$fill` |

WAT sanitizes `.` to `_2e` and keeps `$`. The helpers are core functions. They are not WIT / Canonical ABI exports. The current helpers implement the **scoped bump**. Heap allocate / deallocate for user `allocate`, records, interned literals, and module-level sized arrays may reuse `Memory_Allocate` / `Memory_Deallocate` with a distinct runtime helper pair when steps **27**–**28** land; extra helper names stay an implementation detail of those steps.

`cabi_realloc` is `(param i64 i64 i64 i64) (result i64)`: `old_ptr`, `old_size`, `align`, `new_size`. It allocates `new_size` from the calling thread’s arena, copies `min(old_size, new_size)` bytes when `old_ptr` is nonzero, and returns the new pointer. Arena deallocate of the old block is optional because arena deallocate is a no-op unless that block is still the LIFO top.

### Array layout and bound checks

Compiler-managed sized **scalar** arrays use the scoped bump above. Guest layout of one array:

```text
ptr+0   u32 length
ptr+4   4 bytes padding (payload 8-aligned)
ptr+8   payload: length * slot_size
slot_size = 4  for boolean, float<32>, and integer widths <= 32
slot_size = 8  for integer<64>, unsigned integer<64>, float<64>
allocate size = 8 + length * slot_size, align 8
```

IR emits Save / Allocate / Restore around blocks that declare sized scalar arrays. Heap objects allocated in the same block survive Restore. Default codegen keeps the IR bound-check traps (`INDEX >= length`). `--no-array-bound-checks` is an IR choice (see [cli.md](cli.md)); the backend still emits whatever LIR it is given. `std.arrays.length` is ordinary LIR (`i32.load` of the length field), not a backend-synthesized intrinsic.

After any call that can `memory.grow`, hosts must re-acquire typed-array views.

Forward notes: later `optional` target allocate reports failure without a Lovelace address `0`. [3.004](roadmap/3.004-roadmap-native-libraries.md) may mark the same memory `shared`. Later GC uses a second wasm64 memory and `std.memory.native.$gcallocate` / `$gc…`.

## Exports

`Export_Flag` on LIR means **Lovelace visibility** (for `using` / cross-module calls). **WIT/component export** is emitted only when that subroutine also has **zero parameters** and **Unit** return: it is canon-lifted under a **kebab-case** form of its LIR name (ASCII letters/digits lowercased; other bytes become `-`). Parameterized or valued `Export_Flag` subroutines lower to core functypes only (no `Core_Exported`, no WIT line) so Augusta-style `print(integer)` and valued helpers can exist without Canonical ABI export yet.

A nullary subroutine may be both entrypoint and export: then both `wasi:cli/run@0.3.0` and the named export appear. LIR names are always `Module.Proc`; core and component export strings use the kebab form (`Module.Proc` → `module-proc`). WAT `$` labels sanitize non-id bytes on the core function name (``.`` → `_2e`, or kebab `-` kept); when several LIR functions share a name (overloads), the label appends `_<1-based-index>` (e.g. `$Overload_2eSink_1`). Binary `call` remains by function index.

Component Model `externname`s must be kebab-case. Pure non-ASCII names (e.g. emoji) sanitize to `export` after dash collapse.

## Types (this slice)

### Parameter-passing ABI

Lovelace locks the call ABI independently of WIT export:

| Formal kind | LIR / core | Passing |
| --- | --- | --- |
| Signed/unsigned integer, float, `boolean` | value type; small integers widen to `i32` | **By value** |
| `array<T>` | LIR `I64` / core `i64` pointer to the array storage | **By reference** |
| `immutable` formal | same types as the underlying formal | same ABI; the callee must not mutate the binding or immutable contents (checked in semantics) |

`I64` is therefore either a 64-bit integer value or an array pointer, depending on the source type. No new core opcodes are required for this split.

| LIR signature | Supported |
| --- | --- |
| `Unit` return (empty `Return_Types`), no parameters | Yes → core `[] -> []`, WIT/component `func()` when nullary `Export_Flag` |
| `Unit` return, numeric or `i64` pointer parameters, **not** entrypoint (including `Export_Flag`) | Yes → core functype with widened params (see below); WIT kebab export only if nullary `Export_Flag` |
| Non-empty `Return_Types` (scalar or multi) | Yes → core `(result …)` / multi-value functype (types widened like parameters); component/WIT lift of valued exports is not in this slice (nullary valued exports stay core-only) |
| Entrypoint wrapper `_start` | Yes → core `[] -> [i32]`, component `func() -> result` inside `wasi:cli/run` |
| Entrypoint with parameters | No → `Unsupported_Type` |

### LIR → core WASM → WIT (when exported later)

Small integers widen to core `i32` / `i64`. WIT column is the Canonical ABI / WIT type for a future export of that parameter; this slice does not emit parameterful WIT exports yet.

| LIR | Core WASM | WIT (future export) |
| --- | --- | --- |
| `I8` | `i32` | `s8` |
| `I16` | `i32` | `s16` |
| `I32` | `i32` | `s32` |
| `I64` | `i64` | `s64` (also the core type of an array pointer) |
| `U8` | `i32` | `u8` |
| `U16` | `i32` | `u16` |
| `U32` | `i32` | `u32` |
| `U64` | `i64` | `u64` |
| `F32` | `f32` | `f32` |
| `F64` | `f64` | `f64` |

Example core WAT for a module procedure with parameters (exported or not; no WIT line when parameterized):

```wat
(func $Whatever (param i32 f32 f32)
)
```

LIR **locals** (flat list after parameters) lower to Wasm core locals after params. Nested declare scopes from source are already flattened in LIR; the backend maps each LIR local to a core local slot via `Map_Locals` / `Local_Types` (same type encoding as parameters). Example:

```wat
(func $Main (local i32 i64)
)
```

LIR `Local_Get` / `Local_Set` use **1-based** indices (parameters occupy the first slots, then flattened locals). The backend emits Wasm **`local.get` / `local.set` with 0-based indices** (`Local_Index - 1`).

In the component type section, bare `(result)` is a separate `defvaltype`; the `run` functype references it by type index (inline `0x6a` is not a valid `valtype`).

## Instructions (this slice)

| LIR | Lowering |
| --- | --- |
| Empty body | Empty core body + `end` |
| `No_Operation` | Skipped (not emitted) |
| `Constant_I32` / `I64` / `F32` / `F64` | `i32.const` / `i64.const` / `f32.const` / `f64.const` (floats carry their IEEE bit pattern) |
| `Call` | `call` to the 1-based core function with the same index |
| `Local_Get` | `local.get` (0-based Wasm index = LIR index − 1) |
| `Local_Set` | `local.set` (0-based Wasm index = LIR index − 1) |
| Arithmetic / compare (see [Numeric ops](#numeric-ops)) | One core op each, except `Mod_*` and `Spaceship_*` |
| `Mod_I32` / `Mod_I64` | Ada `mod`: `rem_s` plus sign adjust so the result follows the divisor (two scratch locals of that type). Divisor `0` traps. Signed `INT_MIN rem -1` traps before the Ada adjust |
| `Spaceship_I32` / `I64` / `F32` / `F64` | `(a > b) - (a < b)` with `gt` / `lt` + `i32.sub` (two scratch locals of the operand type). Locked: float unordered / NaN **traps** (`unreachable`). `-0.0` and `+0.0` compare equal. The current emitter still yields `0` on unordered until that lowering is updated |
| Converts (see [Numeric ops](#numeric-ops)) | One core op each, except integer → float converts that can round |
| `F32_Convert_*` / `F64_Convert_I64_*` | Ties-away expand (below; three scratch `i64` locals) |
| `Unreachable` | `unreachable` (range-check traps from `cast<>`) |
| `Intrinsic_Flag` + `Print_Integer_Stdout` | Synthesized decimal format + WASI 0.3 stdout write; scratch from arena save / allocate / deallocate / restore |
| `Native_Flag` (`@native`) | Empty noop core body (FFI not wired yet) |
| `If_I32` / `Else_Branch` / `End_If` | Void Wasm `if` / `else` / `end` (`If_Empty`); unbalanced delimiters → `Invalid_Module` |
| `If_Result_I32` / `I64` / `F32` / `F64` / `Else_Result` / `End_If_Result` | Valued Wasm `if (result T)` / `else` / `end` (`If_I32` / `If_I64` / `If_F32` / `If_F64`); shares if-depth with void `if`; unbalanced delimiters → `Invalid_Module` |
| `And_Then_I32` / `Or_Else_I32` / `End_Short_Circuit` | `if (result i32)` blocks (`If_I32`); unbalanced delimiters → `Invalid_Module` |
| `Block` / `Begin_Loop` / `End_Block` / `End_Loop` | Void Wasm `block` / `loop` / `end` (`Block_Empty` / `Loop_Empty`); End must match open kind; unbalanced → `Invalid_Module` |
| `Br` / `Br_If` | Wasm `br` / `br_if` with relative label depth; depth past open Block/Begin_Loop stack → `Invalid_Module` |
| `Drop` | Wasm `drop` (one value) |
| `Memory_Allocate` / `Deallocate` / `Save` / `Restore` / `Reset` / `Fill` | `call` of the matching `std.memory.native.$…` helper |
| `I32_Load8_U` / `I32_Store8` / `I32_Load` / `I32_Store` / `I64_Load` / `I64_Store` / `F32_Load` / `F32_Store` / `F64_Load` / `F64_Store` | Same-named Wasm load/store with an `i64` address |

Scratch locals are appended after the LIR locals, once per core type that some expanded op in the body needs, and shared by every expansion of that type.

### Numeric ops

Direct one-to-one lowerings (`Model` kind spelled as the Wasm mnemonic):

| LIR group | Core Wasm |
| --- | --- |
| `Add` / `Sub` / `Mul` / `Div_S` / `Rem_S` `_I32` / `_I64` | `i32.*` / `i64.*` (`div_s` / `rem_s` truncate toward zero; division by zero traps; signed `INT_MIN / -1` and `INT_MIN rem -1` trap) |
| `Div_U` / `Rem_U` `_I32` / `_I64` | `i32.div_u` / `rem_u`, `i64.div_u` / `rem_u` (division by zero traps) |
| `Eq` / `Ne` / `Lt_S` / `Gt_S` / `Le_S` / `Ge_S` `_I32` / `_I64` | `i32.eq` … `i32.ge_s`, `i64.eq` … `i64.ge_s` |
| `Lt_U` / `Gt_U` / `Le_U` / `Ge_U` `_I32` / `_I64` | `*.lt_u` … `*.ge_u` |
| `Eqz_I32` / `Eqz_I64` | `i32.eqz` / `i64.eqz` |
| `Add` / `Sub` / `Mul` / `Div` / `Eq` / `Ne` / `Lt` / `Gt` / `Le` / `Ge` `_F32` / `_F64` | `f32.*` / `f64.*` |
| `I32_Extend8_S` / `I32_Extend16_S` | same-named (8/16-bit re-narrow) |
| `I32_Wrap_I64`, `I64_Extend_I32_S` / `_U` | same-named |
| `I32_Trunc_*` / `I64_Trunc_*` (from `F32` / `F64`, signed / unsigned) | `*.trunc_f*_s` / `_u` (trap on NaN / out of range) |
| `F64_Convert_I32_S` / `_U` | `f64.convert_i32_s` / `_u` (every `i32` is exact in `f64`) |
| `F32_Demote_F64` / `F64_Promote_F32` | `f32.demote_f64` / `f64.promote_f32` |

**Ties-away integer → float.** Wasm converts round to nearest **even**; Lovelace rounds ties **away from zero**. Each convert that can round is expanded with `i64` scratch (value, magnitude, shift):

1. Widen `i32` sources with `i64.extend_i32_s` / `_u`.
2. Signed: magnitude := |value| (`i64.sub` from 0 when negative; `Integer_64'First` wraps to 2⁶³, read as unsigned).
3. If `i64.clz` shows at most 24 (`f32`) / 53 (`f64`) significant bits, `f*.convert_i64_u` is exact.
4. Otherwise, with shift := significant bits − precision: shift right by shift − 1, add 1, shift right by 1 (round half up on the magnitude), `f*.convert_i64_u`, then multiply by `2^shift` (exact).
5. Signed: multiply by ±1.0 to restore the sign.

## Companion WIT

Shared printer (`Backend.Wit.To_Wit`). Example for module `Hello` with entrypoint + export `Helper`:

```wit
package lovelace:hello@0.0.1;

world module {
  export helper: func();
  export wasi:cli/run@0.3.0;
}
```

Rules:

- Package identity: `lovelace:<segments>@<module-version>`. The LIR module name is split on `.`; each segment is sanitized (ASCII letters/digits lowercased; other bytes → `-`; empty → `module`). The first segment is the package name; further segments are the interface path. **WAT/WASM** use `/` between segments (`lovelace:std/io@1.0.0`, component name `$lovelace:…@…`, plus `@custom "lovelace-dependency"` for each LIR dependency). **WIT** `package` lines cannot contain `/`, so multi-segment names use `-` instead (`package lovelace:std-io@1.0.0;`). Single-segment names match in all three (`lovelace:assignment@0.0.1`).
- `export wasi:cli/run@0.3.0;` only when an entrypoint exists.
- One `export <kebab-name>: func();` per nullary `Export_Flag` subroutine (same sanitization; empty → `export`).
- WAT `$` ids: ASCII letters/digits/`_`/`-` kept; other bytes → `_HH` so emoji unit names stay valid in text.
- `import wasi:cli/stdout@0.3.0;` when a `Print_Integer_Stdout` intrinsic is present (component binary also imports `wasi:cli/types@0.3.0` for `error-code`).
- `Emit_Wasm` and `Emit_Wat` produce the same WIT string for the same LIR module.

## Running with Wasmtime

Artifacts are components. With an entrypoint, `wasmtime run` finds `wasi:cli/run@0.3.0`.

Modules that emit no memory still run with the async flags:

```text
wasmtime run -Sp3 -W component-model-async=y Hello.wasm
wasmtime run -Sp3 -W component-model-async=y Hello.wat
```

Stdout programs and any other wasm64-memory artifact need component-model memory64 on wasmtime 51.0.2. `wasm-tools` 1.264.0 validates those files with `--features cm64`:

```text
wasm-tools validate --features cm64 .output/bin/Io.wasm
wasm-tools validate --features cm64 .output/bin/Io.wat
wasmtime run -Sp3 -W component-model-async=y -W memory64=y -W component-model-memory64=y .output/bin/Io.wasm
wasmtime run -Sp3 -W component-model-async=y -W memory64=y -W component-model-memory64=y .output/bin/Io.wat
```

If a wasmtime build disables the threads proposal, also pass `-W threads=y` so the atomic grow-lock ops validate. This slice keeps memory unshared. Later [3.004](roadmap/3.004-roadmap-native-libraries.md) shared memory needs `-W shared-memory=y`; experimental `wasi-threads` is `-S threads=y`. Later GC uses a second memory (`-W multi-memory`).

Named Lovelace exports can still be invoked explicitly:

```text
wasmtime run -Sp3 -W component-model=y --invoke 'hello()' Hello.wasm
```

## Errors

```ada
type Backend_Error_Code is (Internal_Error, Unsupported_Type, Invalid_Module);
```

| Code | Meaning |
| --- | --- |
| `Internal_Error` | Compiler bug (listed first) |
| `Unsupported_Type` | Signature this slice cannot lower |
| `Invalid_Module` | `Modules.Validate` failed |

Each failure carries a UTF-8 `Detail` string.

## Out of scope

- Full WASI `command` world imports beyond stdout + `wasi:cli/run@0.3.0`
- Browser / core-module-only default format
- Alexandria doc embedding in artifacts
- Linking LIR `Dependencies`
- Value-yielding blocks / loops (roadmap step **20**); statement loops and `if` are lowered in this slice

## Tests

Nested crate `lovelace_compiler_tests` covers export-only, entrypoint, both flags, two exports, noop bodies, const+call bodies, i64 / unsigned / float ops, valued `if (result i64)`, `unreachable`, the ties-away convert expand, typed core parameters, print-integer intrinsic stdout synthesis, wasm64 arena emit, `cabi_realloc`, unsupported types, invalid modules, component preamble bytes, and Wasm/Wat WIT equality. Run with `alr -C lovelace/compiler/tests run`.

End-to-end CLI checks live in `lovelace/lovelace/integration_tests`: compile samples, `wasm-tools validate --features cm64` every `.wasm`/`.wat`, and run entrypoint programs with the wasmtime memory64 flags above.
