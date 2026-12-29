# Compiler IR Generator

`Lovelace.Compiler.Ir_Generator` lowers a frontend AST module into a LIR module. It lives in crate `lovelace_compiler`, which depends on `lovelace_lir`. Frontend AST and types stay separate from LIR; only this package (and tests) reference `Lovelace.Lir.*`.

The CLI (`lovelace compile`) calls Tokenize → Parse → **Semantics** → `Generate` → `Lir.Binary.Write`, then the backends; see [cli.md](cli.md). Semantics (environment, definite assignment, typecheck, call-target / overload resolve, unused warnings) runs **before** IR and owns `LV00014` / `LV00017` / `LV00018` / `LV00026`–`LV00029` / `LV00031`–`LV00033` / `LV00043`–`LV00046` / `LV00048` — rules: [semantics.md](semantics.md). IR assumes a resolved, well-typed AST and only lowers.

Public Ada APIs stay on the package specs (GNATdoc); see [gnatdoc.md](gnatdoc.md). AST input comes from [parser.md](parser.md). LIR shapes and codecs: [lir.md](lir.md). Source locations: [source-locations.md](source-locations.md).

## Module path and unit graph

Multi-unit loading (roadmap [1.001](roadmap/1.001-roadmap-print-integer-wasi.md) step 5) uses:

| Package | Role |
| --- | --- |
| `Lovelace.Compiler.Module_Path` | Dotted name → mixed slash/dot `.love` candidates; search roots; Augusta slot |
| `Lovelace.Compiler.Unit_Graph` | Transitive using closure (`Load`); cycles / unknown / ambiguous diagnostics |

Path candidates for `a.b.c`: `a/b/c.love`, `a/b.c.love`, `a.b/c.love`, `a.b.c.love` (stable mask order). Search roots and Augusta env vars are documented in [cli.md](cli.md). The unit graph collects **all** usings in the AST (unit-leading **and** nested block usings).

## Pipeline

```text
UTF-8 .love  →  Tokenize  →  Parse  →  Semantics  →  Generate  →  Lir.Modules.Module
                                                                              ↓
                                                                    Backend (WASM / WAT / WIT)
```

Callers parse and run semantics first. `Generate` does not call `Tokenize` or `Parse`. Codegen from LIR: [codegen.md](codegen.md).

## API

| Package | Role |
| --- | --- |
| `Lovelace.Compiler.Ir_Generator` | `Generate`, `Generate_Result`, `Ir_Generator_Error` |

```ada
function Generate
  (The_Module : Ast.Module; Bound_Checks : Boolean := True) return Generate_Result;
function Generate
  (Units : Unit_Graph.Compilation_Set; Bound_Checks : Boolean := True) return Generate_Result;
```

`Bound_Checks` defaults to True. When True, each array access emits an unsigned `INDEX >= length` compare and traps (`Unreachable`) on failure. CLI `--no-array-bound-checks` passes False. The flag does not skip `SIZE` range traps or allocate OOM traps.

The single-module overload wraps `The_Module` as a one-element compilation set. The multi-unit overload flattens root-first units into **one** LIR module (dependency procedures mangled as `Module.Proc`).

`Generate_Result` is a LIR module **or** an error, not both:

| `Ok` | Payload |
| --- | --- |
| `True` | `The_Module` — generated LIR module |
| `False` | `Error` — code, span, UTF-8 detail |

Handle both discriminants. Do not read `The_Module` when `Ok` is `False`.

After building, `Generate` calls `Lovelace.Lir.Modules.Validate`. A validation failure is reported as `Internal_Error`.

## Mapping (this slice)

| Frontend (`Ast` / `Types`) | LIR (`Modules` / `Subroutines` / `Types`) |
| --- | --- |
| Module name (including dotted names) | `Modules.Create` then append subroutines |
| Module name span, unit span, filename | `Modules.Set_Origin` (`Module_Origin`); when `Loaded_Unit.Source_Path` is set, origin filename is that path absolutized (else the AST filename) |
| `Unit_Kind` | not stored in LIR (frontend only) |
| `Full_Name` | not stored in LIR (frontend only; LIR keeps the unqualified procedure name) |
| Module flags | flags `0` |
| All usings in the unit (unit-leading + nested; unique module names) | `Append_Dependency` for each used module name |
| Each subroutine | `Subroutines.Create` + body instructions + `Append_Subroutine` |
| Subroutine name | `Signature.Name` as `Module.Proc` (always qualified) |
| Subroutine name span, declaration span, filename | `Subroutines.Set_Origin` (`Subroutine_Origin`); same absolutized `Source_Path` preference as the module origin |
| Return type `Unit` | `Lir.Types.Unit` |
| Parameters (name + type) | named LIR parameters (same order). Scalar formals keep their value types; `array<T>` formals are `I64` pointers. `immutable` does not change the LIR type |
| `Integer` / `Float` / `Boolean` type expressions | LIR `I8`…`I64` / `U8`…`U64` / `F32` / `F64` / `I32` for boolean (see table below) |
| `Export_Flag` / `Entrypoint_Flag` / `Native_Flag` / `Intrinsic_Flag` | same-named LIR flag bits |
| `@native("lib", "fn")` binding | LIR `Set_Native_Binding` (empty instruction body; no statement lower; no closed-set check) |
| `@intrinsic` | LIR `Set_Intrinsic` after closed-table match (empty body; no statement lower) |
| Empty statement body | empty instruction sequence (no `noop`) |
| Procedure `is STATEMENT` (call / assignment / `if` / loop / nested block) | Lower that one statement (nested block reuses the block local-flattening path) |
| Ordinary function `returns T1 { , Tn } is E1 { , Em }` | Signature `Return_Types` mapped (empty ≡ unit); lower each body expression left-to-right onto the stack (no `Return` opcode — fall off end) |
| Call expression `MODULE.SUBROUTINE(…)` | Same as statement call: push actuals + `Call`; results stay on the stack |
| Statement call of a valued function | `Call`, then `Drop` × return arity (results discarded) |
| Program entrypoint | Outer `begin`…`end` wrapped as a `Nested_Block` statement (same flattening path) |
| Block locals (including nested `declare`) | Flattened into LIR `Append_Local` in DFS / preorder (nested scopes disappear). Sized array locals are `I64` pointers |
| `array<T>[SIZE]` in a block | Sized **scalar** arrays: `Memory_Save` at block entry; evaluate `SIZE` once per declaration group; range-trap; scoped allocate (`8 + length * slot_size`, align 8); store `u32` length at offset 0; `Memory_Restore` at block exit. Heap objects in the same block survive Restore |
| `VARIABLE[INDEX]` read / indexed `:=` | Pointer, index, optional bound check (`INDEX >= length` unsigned → `Unreachable`), then element address `ptr + 8 + index * slot_size` and typed load/store |
| Assignment `LHS₁, … := RHS₁, …` | For each pair in order: evaluate RHS then `Local_Set` (1-based; params first, then flattened locals). Indexed targets store the element |
| Assignment `LHS₁, …, LHSₙ := E` (n ≥ 2, one RHS) | Lower `E` (tuple / yielding expr leaves n stack values); `Local_Set` targets **last → first** (stack LIFO) |
| Bare `:= E₁, …, Eₙ;` | Store into active construct’s synthetic `result.<i>.<slot>` locals (init to typed zeros at construct entry) |
| Block / loop **expression** with ≥1 bare `:=` | Alloc/init result temps; lower body; `Local_Get` each result slot (expression value) |
| Block / loop **statement** with ≥1 bare `:=` | Same stores; **no** final `Local_Get` (values dropped; semantics may warn) |
| Identifier expression | `Local_Get` (same 1-based index map) |

Value-yielding constructs reuse ordinary `Local_*` plus step-19 structured control — **no new LIR opcodes**; the Wasm/WAT backends need no yielding-specific changes.
| Boolean literal expression | `Constant_I32` 1 / 0 |
| Integer literal expression | Bound to its context type (see [Numeric lowering](#numeric-lowering)): `Constant_I64` for 64-bit, else `Constant_I32` |
| Unary `+` | Operand only (noop) |
| Unary `-` | Integers: zero constant, operand, typed `Sub_*` (then re-narrow 8/16-bit). Floats: operand, `Constant_F32` / `F64` −1.0, `Mul_F32` / `F64` (so `-(+0.0)` is `-0.0`) |
| Unary `not` | Operand, then `Eqz_I32` |
| Binary `+` `-` `*` `/` `mod` `rem` | Left, right, then the typed opcode for the operand family (see [Numeric lowering](#numeric-lowering)); 8/16-bit results re-narrow |
| Relational `<` `>` `<=` `>=` `=` `<>` | Left, right, then the typed compare (`Lt_S_I32` / `Lt_U_I32` / `Lt_S_I64` / `Lt_F32` / …) |
| `<=>` | Left, right, then `Spaceship_I32` / `I64` / `F32` / `F64` (backend expands to −1/0/+1). Unsigned operands are each biased by adding the signed minimum first, so the signed spaceship gives unsigned order. Locked: float unordered / NaN **traps**. `-0.0 <=> +0.0` is `0`. Current backend still yields `0` on unordered until that lowering is updated |
| `X between Y and Z` | `Y`, `X`, typed `Le_*`; `X`, `Z`, typed `Le_*`; `And_I32` |
| `cast<T>(E)` | `E`, then the conversion sequence in [Casts](#casts) |
| Eager `and` / `or` | Left, right, then `And_I32` / `Or_I32` |
| Short-circuit `and then` / `or else` | Left; `And_Then_I32` / `Or_Else_I32`; right; `End_Short_Circuit` (backend expands to Wasm `if`) |
| `if` / `elsif` / `else` statement | Condition; `If_I32`; then statement; optional `Else_Branch` + elsif nest / else; `End_If`. Each `elsif` becomes a nested `if` in the else arm |
| `if` / `elsif` / `else` expression | Condition; `If_Result_*` from the joined arm storage (boolean / 8–32-bit integer → `If_Result_I32`; 64-bit integer → `If_Result_I64`; float width → `F32` / `F64`); then expression; `Else_Result` + elsif nest / else; `End_If_Result`. Each `elsif` nests as else-of-if; literal arms bind to the join type. Unit / unknown join → `Internal_Error` |
| `while E do S` | `Block`; `Begin_Loop`; `E`; `Eqz_I32`; `Br_If` 1; `S`; `Br` 0; `End_Loop`; `End_Block` |
| `do S while E;` | `Block`; `Begin_Loop`; `S`; `E`; `Br_If` 0; `End_Loop`; `End_Block` |
| `repeat S until E;` | `Block`; `Begin_Loop`; `S`; `E`; `Eqz_I32`; `Br_If` 0; `End_Loop`; `End_Block` |
| `forever S` | `Begin_Loop`; `S`; `Br` 0; `End_Loop` |
| `for INDEX between …` | Evaluate FROM / TO / STEP (default `+1`) into synthetic `for.from.*` / `for.to.*` / `for.step.*` locals; `INDEX := FROM`; then while-shaped continue test `(STEP >= 0 and INDEX <= TO) or (STEP < 0 and INDEX >= TO)` with `Eqz` / `Br_If` 1; body; if the next increment would pass `TO` or wrap, exit without wrapping; otherwise `INDEX := INDEX + STEP`; `Br` 0; close loop/block. The loop **must** terminate when `TO` is `Integer_32'Last`. Current lowering still assigns wrapping `INDEX := INDEX + STEP` until that path is updated |
| Group `( … )` | Recurse into operand |
| Same-unit / cross-module `MODULE.SUBROUTINE(…)` | Lower each actual expression, then `Call` (1-based subroutine index); overload already selected by semantics |
| Procedure LIR name | Always `Module.Proc` (root and dependencies). Overloads **share** the name; distinction is the index (see LIR/TLIR `(index)` / binary preamble). Non-root units also set `from-dependency` |

### Numeric lowering

`Lovelace.Compiler.Ir_Generator.Numeric` (private child) picks opcodes from the operand's **storage family**. Semantics already guarantees both operands share one concrete type (roadmap 1.002 step 15).

| Family | Source types | Storage | `+ - * /` | `mod` / `rem` | Compares |
| --- | --- | --- | --- | --- | --- |
| Signed 32 | `integer<8>` / `<16>` / `<32>`, boolean, bare literal | `i32` | `Add_I32` / `Sub_I32` / `Mul_I32` / `Div_S_I32` | `Mod_I32` / `Rem_S_I32` | `*_S_I32`, `Eq_I32` / `Ne_I32` |
| Unsigned 32 | `unsigned integer<8>` / `<16>` / `<32>` | `i32` | … / `Div_U_I32` | `Rem_U_I32` (both) | `*_U_I32` |
| Signed 64 | `integer<64>` | `i64` | `Add_I64` / … / `Div_S_I64` | `Mod_I64` / `Rem_S_I64` | `*_S_I64` |
| Unsigned 64 | `unsigned integer<64>` | `i64` | … / `Div_U_I64` | `Rem_U_I64` (both) | `*_U_I64` |
| Float 32 | `float` / `float<32>` | `f32` | `Add_F32` / `Sub_F32` / `Mul_F32` / `Div_F32` | — | `*_F32` |
| Float 64 | `float<64>` | `f64` | `*_F64` | — | `*_F64` |

- **Literal context.** A bare integer literal takes the concrete type of its peer operand, else the expected type of the surrounding construct (assignment target, formal parameter, valued-if join), else signed `integer<32>`.
- **Full-width ops, narrow after.** 8/16-bit values live in `i32` and are kept normalized. After `+ - * / mod rem` and integer negation, signed 8/16-bit results re-narrow with `I32_Extend8_S` / `I32_Extend16_S`; unsigned ones mask with `Constant_I32 255` / `65535` + `And_I32`. `+` `-` `*` and unary `-` wrap. `/` `rem` `mod` by zero trap. Signed `INT_MIN / -1` and `INT_MIN rem -1` trap.

### Casts

`cast<T>(E)` lowers `E` at its own type (a bare literal operand is `integer<32>`), then converts. Same concrete type is a no-op.

| Source → target | LIR |
| --- | --- |
| integer → integer | Range trap if the target cannot hold every source value; then `I32_Wrap_I64` (64 → narrower), `I64_Extend_I32_S` / `_U` (narrower → 64, by source signedness), and the 8/16-bit re-narrow |
| float → integer | `I32_Trunc_*` / `I64_Trunc_*` (truncate toward zero; Wasm traps on NaN / out of the 32/64-bit range); 8/16-bit targets then range-check as an `integer<32>` / `unsigned integer<32>` source |
| integer → float | `F32_Convert_*` / `F64_Convert_*` by source family. Language rounding is nearest, **ties away from zero**; the backend expands converts that can round (see [codegen.md](codegen.md)) |
| `float<64>` → `float<32>` | `F32_Demote_F64` (IEEE; out of range becomes ±Inf, no trap) |
| `float<32>` → `float<64>` | `F64_Promote_F32` (exact) |

**Range trap.** The value is spilled into a hidden local named `cast.tmp.<slot>` (the dot keeps it disjoint from source identifiers), then `Local_Get` + bound + `Lt_*` / `Gt_*` (only the bounds the source can exceed, joined with `Or_I32`), `If_I32`, `Unreachable`, `End_If`, and the value is reloaded. Out-of-range casts therefore trap at run time; foldable ones are already rejected by semantics.

### Intrinsics (this slice)

Closed table (`Lovelace.Compiler.Intrinsics`):

| Match | Kind | IR body |
| --- | --- | --- |
| `std.io.print(integer) → Unit` | `Print_Integer_Stdout` | Empty body + `Intrinsic_Flag`; backend synthesizes WASI stdout (see [codegen.md](codegen.md)) |
| `std.arrays.length(array<T>) → unsigned integer<32>` | `Arrays_Length` | Closed-table bypass: the Augusta declaration writes `array<integer>`, and resolve matches every legal element type `T` until generics. Ordinary LIR body: `Local_Get` of the `i64` pointer + `I32_Load` of the length field. `Intrinsic_Flag` is omitted so Validate accepts the non-empty body |

Unknown `@intrinsic` → `Unknown_Intrinsic` (`LV00025`). `@native` stores library/function metadata only (FFI invoke later).

### Call lowering (this slice)

Call-target resolve (module in scope via `using`, subroutine exists, `Export_Flag` for cross-module) and actual-vs-formal typing are **semantics**, not IR. Failures there → `Call_Without_Using` (`LV00017`), `Not_Exported` (`LV00018`), `Unresolved_Call` (`LV00014`) when no overload matches, or `Immutable_Actual_To_Mutable` (`LV00048`) when the only type match would pass an immutable actual to a mutable formal.

IR re-looks up the callee with the same type-plus-`immutable` ranking as semantics, then lowers **every** actual with the same `Lower_Expression` path used for assignment RHS (literals, locals, arithmetic, comparisons, boolean ops, `between`, groups). After all actuals are on the stack it emits `Call` at the resolved flat index. There is no separate IR argument-type gate.

### Parameter-passing ABI

| Lovelace formal | LIR | Passing |
| --- | --- | --- |
| Signed/unsigned integer, float, `boolean` | value type (`I8`…`I64` / `U8`…`U64` / `F32` / `F64` / `I32`) | **By value** |
| `array<T>` | `I64` pointer to the array storage | **By reference** |
| `immutable` formal | same LIR type as the underlying formal | same ABI; immutability is a semantics check |

No new LIR opcodes. Format version stays **1.0**. The backend lowers those LIR types to core Wasm as in [codegen.md](codegen.md).

### Type map

| Frontend | LIR |
| --- | --- |
| `boolean` | `I32` (language `false` ↔ 0; `true` ↔ nonzero; literals emit 0 / 1) |
| `integer` / `signed integer` / `integer<32>` | `I32` |
| `integer<8>` / `signed integer<8>` | `I8` |
| `integer<16>` | `I16` |
| `integer<64>` | `I64` |
| `unsigned integer` / `unsigned integer<32>` | `U32` |
| `unsigned integer<8>` | `U8` |
| `unsigned integer<16>` | `U16` |
| `unsigned integer<64>` | `U64` |
| `float` / `float<32>` | `F32` |
| `float<64>` | `F64` |
| `array<T>` (any legal scalar `T`) | `I64` (wasm64 pointer) |

Empty Lovelace modules (`module Name is end.`) lower to LIR modules with **zero** subroutines. Using names (all usings in the unit) become LIR `Dependencies` (backend still ignores them).

Origins use [`Lovelace.Common.Source`](source-locations.md). They are copied onto LIR modules and subroutines and **persisted** in `.lir` / `.tlir` (format version numbers remain **1.0**; see [lir.md](lir.md)).

## Errors

| Code | LV | Meaning |
| --- | --- | --- |
| `Internal_Error` | `LV00001` | Compiler bug (e.g. LIR `Validate` failed after lowering, or a call that semantics should have resolved) |
| `Unknown_Native_Binding` | — | `@native` metadata missing when expected |
| `Unknown_Intrinsic` | `LV00025` | `@intrinsic` signature is not in the closed intrinsic table |

Call resolve diagnostics (`LV00014` / `LV00017` / `LV00018`) and name/type/DA/unused codes are **not** produced by IR — see [diagnostics.md](diagnostics.md) (Semantics stage).

## Out of scope

- Emitting `No_Operation` for empty bodies
- Float `mod` / `rem` (rejected by semantics)
- Analysis and optimization (beyond what semantics already did)

WASM / WAT / WIT emission from LIR (including native intrinsic synthesis) is implemented separately; see [codegen.md](codegen.md).
