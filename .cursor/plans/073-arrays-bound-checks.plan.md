---
name: arrays-bound-checks
overview: "Implement roadmap 1.002 macro step 23: sized array locals, unsized array parameters, indexing with bound checks, compiler-managed wasm64 layout on the step 22 arena, and synthesized std.arrays.length."
todos:
  - id: "1"
    content: "1. Create GitHub issue (roadmap 1.002 step 23 arrays + bound checks); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-arrays-bound-checks --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-arrays-bound-checks.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Envelope: lock step 23 TBC items (std.arrays.length, no empty-[] sugar, scalar elements only, SIZE / index / DA / layout / diagnostics, temporary LV90001 for unsized locals); forward-note on 2.002 that unsized locals retire LV90001; mark step 23 In progress."
    status: completed
  - id: "5"
    content: "5. Tokenizer: keyword array and punctuation [ ]; AUnit; token docs."
    status: completed
  - id: "6"
    content: "6. Types + AST: Array_Kind / Array_Class, sized locals, index expressions, indexed assignment targets; AUnit; gnatformat."
    status: completed
  - id: "7"
    content: "7. Parser: array types, VARIABLE[INDEX], indexed assignment look-ahead; AUnit; grammar docs."
    status: completed
  - id: "8"
    content: "8. Diagnostics LV00042-LV00044, temporary LV90001, + reporting / --no-warnings; AUnit."
    status: completed
  - id: "9"
    content: "9. Semantics: array typecheck, DA, assignability, indexing, whole-array ban, length call; AUnit; docs/semantics.md."
    status: completed
  - id: "10"
    content: "10. LIR opcodes 125-130 (i64 / f32 / f64 load/store); binary/text codecs; validate; AUnit; lir docs."
    status: completed
  - id: "11"
    content: "11. Backend: emit the new load/store ops (add float load/store to the model); AUnit."
    status: completed
  - id: "12"
    content: "12. IR: array locals as i64, Save/Allocate/Restore, indexing + optional bound checks, synthesized std.arrays.length body; AUnit."
    status: completed
  - id: "13"
    content: "13. CLI --no-array-bound-checks through compile / Generate; stamp + stale rebuild; help + tests."
    status: completed
  - id: "14"
    content: "14. Augusta std.arrays + closed intrinsic table; light IO sample growth."
    status: completed
  - id: "15"
    content: "15. Docs (grammar, parser, semantics, diagnostics including temporary LV90001, IR, LIR, codegen, CLI, augusta, samples) + TextMate .love / .tlir fixtures."
    status: completed
  - id: "16"
    content: "16. Envelope: mark roadmap 1.002 step 23 Done."
    status: completed
  - id: "17"
    content: "17. Quality gates: run-tests; coverage (statement >= 97%, decision >= 95%, fun_call >= 97%, uncovered calls <= 55, no gnatcov dotted-name warnings); metrics (CC/essential <= 10, nesting <= 4); crap (<= 15, average <= 3); check-encoding last."
    status: completed
  - id: "18"
    content: "18. Push and open PR closing #<n> only if gates passed."
    status: completed
isProject: false
---

# Arrays with bound checks (roadmap 1.002 step 23)

Issue: `#73` (created in step 1). Branch: `feature/73-arrays-bound-checks` from `main` via `gh issue develop`.

Plan file after issue: `.cursor/plans/073-arrays-bound-checks.plan.md`.

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step **23**.

Prerequisite: step **22** done (LIR memory opcodes **115–124**, wasm64 arena, `Memory_Save` / `Memory_Restore`). Functions and value-yielding blocks already exist (steps **20–21**). `PrintString`, string-literal actuals, and non-assignable parameters stay in steps **24**, **25**, and **33**. Returning arrays, nested arrays, and unsized / heap locals stay in [2.002](../../docs/roadmap/2.002-roadmap-arrays-type-records.md) / [2.003](../../docs/roadmap/2.003-roadmap-allocation-pointers.md).

**How to execute:** one numbered step per invocation (or an explicit consecutive range). After each Ada edit: `gnatformat` on touched files only; no dotted `Peek().Field` / dotted callees (gnatcov). Prefer `case Ok is` over `if not Ok` for new failure branches (coverage). Build/run the relevant test crate before moving on.

---

## Goal

Land the language surface needed for `std.io` digit buffers and general data: sized `array<T>[SIZE]` locals (including nested blocks), unsized `array<T>` parameters, `VARIABLE[INDEX]` reads and indexed stores, synthesized length, and run-time bound checks. Arrays live in the step **22** wasm64 arena. Guest layout is `u32` length plus payload. Call ABI passes an **`i64` pointer** only.

---

## Locked decisions

These close the TBC rows on 1.002 step **23**. Record them on the roadmap in envelope step **4**.

### Types and spelling

- Keyword **`array`**. Punctuation **`[`** `]**`.
- Element type **`T`** is any current scalar: all signed/unsigned `integer` / `integer<8|16|32|64>`, `float` / `float<32|64>`, and `boolean`. Nested `array<array<T>>` is illegal in this step.
- Local / nested `declare`: **`array<T>[SIZE]`** only. Unsized local `array<T>` is a **temporary** error (`LV90001`) until later roadmaps allow unsized locals that the user allocates at runtime.
- Parameter: **`array<T>`** only. Sized parameter `array<T>[N]` is an error. Empty-`[]` sugar (`array<T>[]`) is **not** accepted.
- `SIZE` is a full **integral** expression (any integer width or integer literal). It is **not** required to be a compile-time constant. It may use parameters and other in-scope, definitely-assigned values, including `std.arrays.length` of an earlier array in the same `declare`.
- Foldable `SIZE` that is negative or greater than `2^32-1` is a compile-time diagnostic. Non-constant `SIZE` is checked at allocation time and **traps** on the same range failure.
- `SIZE = 0` is legal (empty array; no valid index).
- One `variable_declaration` group (`A, B : array<T>[SIZE];`) evaluates `SIZE` once and allocates one array per name.

### Assignability and uses

- A sized local `array<T>[…]` is assignable to formal / context `array<T>` of the **same** `T`. Distinct element types are not assignable. No array ↔ scalar / boolean / unit casts.
- Whole-array assignment `ARRAY := EXPR` is **invalid**. Indexed assignment `ARRAY[INDEX] := EXPR` is **valid**, including on parameters (step **33** will still allow entry mutation).
- An array identifier is legal as a call actual and as the argument of `std.arrays.length`. It is not legal in arithmetic, comparison, `if` conditions, function / program results, or bare result `:=`.
- Functions still **cannot** return arrays (`LV00027`). Multi-value returns stay scalar.
- Array `=` / `<>` stay illegal.

### Indexing

- Form: **`VARIABLE[INDEX]`** only (identifier base). No nested `A[I][J]` in this step.
- Valid indices: **`0 .. length-1`**. Empty array has no valid index.
- `INDEX` type: **`unsigned integer<8>` / `<16>` / `<32>`**, or an integer literal whose value is in `0 .. 2^32-1`. Signed integers, `unsigned integer<64>`, floats, and booleans are `Type_Mismatch` (`LV00027`). No automatic casts.
- Indexing is an expression and a `:=` LHS, including inside multi-assignment (`A[I], X := …`).
- Evaluation order for a store: array pointer, `INDEX`, bound check, RHS, store. A failed bound check does not evaluate the RHS.

### Length

- Surface: Augusta module **`std.arrays`**, `export @intrinsic function length(values : array<T>) returns unsigned integer<32>` — compiler-matched for **every** legal element type `T` (no generics yet). Callers write `std.arrays.length(A)` after `using std.arrays;`.
- Length `N` means indices **`0 .. N-1`**. Result type is **`unsigned integer<32>`**, matching the `u32` length field.
- Closed `@intrinsic` table gains this family on **all flavors**. Unknown `@intrinsic` stays `LV00025`.
- IR emits an ordinary LIR body: load `u32` length from the `i64` pointer at offset 0. The backend does **not** synthesize a separate length intrinsic (LIR would otherwise see only `i64`, which collides with `integer<64>`).
- Do **not** add `A.length` property syntax or a `length` keyword in this step.

### Definite assignment and defaults

- A sized array local is **definitely assigned at block entry** after allocation (like a parameter). Scalar locals stay unassigned until `:=`.
- Allocation zero-fills, so every element starts as `0` / `false`. Reading `A[I]` does not require a prior store to that index.
- Indexed store is a **use** of the array (and a write of that element). Passing the array or calling `length` is a use. Unused-array rules reuse `LV00028` / `LV00029`.
- Parameters remain assignable as whole scalars until step **33**. Whole-array assignment stays illegal for both locals and parameters.

### Layout, ABI, lifetime

```text
ptr+0   u32 length
ptr+4   4 bytes padding (payload 8-aligned)
ptr+8   payload: length * slot_size
slot_size = 4  for boolean, float<32>, and integer widths <= 32
slot_size = 8  for integer<64>, unsigned integer<64>, float<64>
allocate size = 8 + length * slot_size, align 8
```

- Local / param storage in LIR is **`i64`**. Wasm64 pointer. Successful allocate never returns `0`.
- Narrow integer / boolean loads: `i32.load` from the 4-byte slot, then the same widen/narrow the backend already uses for `i8` / `i16` / `u8` / `u16` locals. Stores write the 32-bit slot. 64-bit integers use `i64.load` / `i64.store`. Floats use `f32` / `f64` load/store (add those LIR + backend ops).
- Every `using` / `declare` / `begin` / `end` block that declares at least one array: `Memory_Save` at block entry; evaluate `SIZE` and `Memory_Allocate` in declaration order; store length; `Memory_Restore` at block exit (including after a value-yielding `end`). Nested blocks reclaim inner arrays; they do not keep them alive after `end`.
- Program and procedure outermost bodies use the same block shape. Loop / `if` bodies reclaim arrays only when the body is a nested block.
- Reclaim with **Save / Restore**, not LIFO `Memory_Deallocate`.
- Compiler-managed allocate still **traps** on OOM. No `null`.

### Bound checks

- Default: every generated array access loads length and traps (`Unreachable`) when `INDEX >= length` (unsigned). Empty array always traps on access.
- CLI **`lovelace compile --no-array-bound-checks`** omits those checks. The flag takes no value. Help + [docs/cli.md](../../docs/cli.md).
- Bound-check mode is an **IR** choice. Persist it next to artifacts (same idea as the memory-strategy stamp). A mode change regenerates `.lir` and outputs. `--force` still rebuilds everything.
- `--no-array-bound-checks` does not skip `SIZE` range traps or allocate OOM traps.

### Diagnostics

Reuse `LV00027` for type errors (index type, `SIZE` type, element mismatch, array in a scalar context, returning an array). Add stable codes:

- **`LV00042` `Illegal_Array_Declaration`**: sized parameter, nested array element, empty-`[]` form.
- **`LV00043` `Whole_Array_Assignment`**: `ARRAY := EXPR`.
- **`LV00044` `Invalid_Array_Length`**: foldable `SIZE` negative or `> 2^32-1`.

Add a **temporary** high code that later array-allocation work can retire without leaving a hole in the stable `LV000xx` sequence:

- **`LV90001` `Unsized_Array_Local`**: local / nested `declare` of unsized `array<T>` (no `[SIZE]`). Document it as temporary: later [2.002](../../docs/roadmap/2.002-roadmap-arrays-type-records.md) / [2.003](../../docs/roadmap/2.003-roadmap-allocation-pointers.md) will allow unsized array locals that the user allocates at runtime, then remove this code.

Parse unsized `array<T>` in `declare`; reject it in semantics with `LV90001` so the later feature can accept the same spelling. No new warning codes.

### Out of scope

- `PrintString` and rewriting `std.io.print` (step **24**)
- String literals (step **25**)
- Non-assignable scalar parameters (step **33**)
- Returning arrays, records, unsized / heap locals, user `allocate` (2.002 / 2.003). Until then, unsized locals fail with temporary `LV90001`, not a stable `LV000xx` code.
- Array equality, slices, comprehensions, init lists (2.012)
- New `samples/` folder

---

## Current baseline

Today [`type_name`](../../docs/compilation-unit-grammar.md) is only integer / float / boolean. [`Assignment_Target`](../../lovelace/compiler/src/lovelace-compiler-ast.ads) is a name only. [`Starts_Assignment`](../../lovelace/compiler/src/lovelace-compiler-parser.adb) looks at `:=` or `,` after an identifier. LIR load/store stops at `I32_*` (words **121–124**). [`Map_Value_Type`](../../lovelace/compiler/src/lovelace-compiler-ir_generator.adb) has no array case. The closed intrinsic table only matches `std.io.print(integer)`. [docs/cli.md](../../docs/cli.md) already notes that `--no-array-bound-checks` is not implemented.

```mermaid
flowchart TD
  source[".love array declare / index / length"] --> parse["Parse array types and VARIABLE[INDEX]"]
  parse --> sem["Typecheck DA assignability"]
  sem --> ir["IR: Save Allocate index length Restore"]
  ir --> lir["LIR i64 pointer + load/store + optional bound trap"]
  lir --> wasm["wasm64 arena memory 0"]
```

---

## Implementation notes

### Frontend types / AST

- Extend [`Lovelace.Compiler.Types.Type_Expression`](../../lovelace/compiler/src/lovelace-compiler-types.ads) with `Array_Kind` and a heap element type. Keep scalar constructors unchanged.
- Extend [`Lovelace_Type`](../../lovelace/compiler/src/lovelace-compiler-semantics-lovelace_types.ads) with `Array_Class`. `From_Expression`, `Image`, equality, and assignability learn arrays. `Check_Join` of two arrays requires the same element type.
- AST: optional `SIZE` expression on locals; `Index_Expression`; assignment target may carry an index expression. Keep GNATdoc on every new spec item.

### Parser

- Tokenize `array`, `[`, `]`. Update [`docs/token-grammar.md`](../../docs/token-grammar.md) / [`docs/tokenizer.md`](../../docs/tokenizer.md).
- `Parse_Type_Name` accepts `array<T>` and `array<T>[SIZE]`. Parameter positions reject `[…]`. Unsized locals parse, then semantics emit temporary `LV90001`.
- Primary: identifier `[` expression `]` → index expression. Assignment look-ahead treats `id [` as an assignment start.
- Recursive descent only; one token at a time.

### Semantics

- Walk `SIZE` at declare analysis; require integral; fold constants for `LV00044`. Unsized local → temporary `LV90001`.
- Index read/write: resolve `VARIABLE`, require array type, check `INDEX`, result type = element type. Indexed `:=` uses element assignability.
- Array locals: mark assigned at block entry. DA of `SIZE` uses names assigned **before** that declaration (parameters, outer locals, earlier arrays in the same `declare`).
- Call resolve: sized local actual matches unsized `array<T>` formal. `std.arrays.length` accepts any array actual.
- Whole-array `:=` → `LV00043` even when the RHS is an array of the same type.

### IR / LIR / backend

- New LIR opcodes after **124** (format version stays **1.0**): `I64_Load` / `I64_Store`, `F32_Load` / `F32_Store`, `F64_Load` / `F64_Store`. Words **125–130**. Text names follow the existing dotted style. Codecs + Validate + AUnit.
- Backend model already has `I64_Load` / `I64_Store`. Add `F32_Load` / `F32_Store` / `F64_Load` / `F64_Store` and emit them in Wasm/WAT.
- `Generate` gains a `Bound_Checks` flag (default True). CLI passes `--no-array-bound-checks` through. Tests that call `Generate` keep the default unless the case is flag-specific.
- Lowering a block with arrays emits Save / allocate / restore. Indexing computes `ptr + 8 + index * slot_size` in `i64`. Bound check (when enabled) unsigned-compares zero-extended index with loaded `u32` length.
- `Map_Value_Type` maps every array type to `I64`.
- Synthesize the `std.arrays.length` body in IR when the closed table matches.

### CLI / Augusta / samples

- Add [`augusta/lovelace/std.arrays.love`](../../augusta/lovelace/std.arrays.love) with the `@intrinsic` `length` declaration (same on all flavors). Document it in [docs/augusta.md](../../docs/augusta.md).
- Grow [`samples/io/Io.love`](../../samples/io/Io.love) only: a small `array<integer>[…]` buffer, indexed store/load, `std.arrays.length`, and existing `std.io.print` of an element. Keep stdout exact where integration tests assert it. No new sample folder. Update [docs/samples.md](../../docs/samples.md).

### Docs / TextMate

Update in the same work: grammar, parser, tokenizer, semantics, diagnostics, IR, LIR (opcodes + array locals as `i64`), codegen (layout, bound checks), CLI, augusta, samples. [docs/diagnostics.md](../../docs/diagnostics.md) lists stable `LV00042`–`LV00044` and marks **`LV90001` as temporary** (removed when unsized locals that the user allocates at runtime land). Forward-note the same retirement on [2.002](../../docs/roadmap/2.002-roadmap-arrays-type-records.md). TextMate: `array`, `[`, `]`, and new TLIR opcodes; refresh [`ide/textmate/fixtures/love/surface.love`](../../ide/textmate/fixtures/love/surface.love) and [`ide/textmate/fixtures/tlir/surface.tlir`](../../ide/textmate/fixtures/tlir/surface.tlir).

---

## Tests

- Tokenizer / parser: valid locals, params, indexing, indexed multi-assign; reject sized param, `array<T>[]`, missing `]`. Unsized local parses.
- Semantics: DA of array locals and `SIZE`; unsized local → `LV90001`; illegal index types; whole-array assignment; returning arrays; `length` typing; unused array.
- IR / backend: layout offsets; Save/Restore around nested blocks; bound-check trap vs `--no-array-bound-checks`; `SIZE = 0`; `SIZE` from a parameter; length load; float and 64-bit element access; wasmtime run of a tiny array program when wasmtime is on `PATH`.
- CLI: flag accepted; help text; stamp / stale rebuild when the flag flips.
- Integration: grown IO sample still validates and runs.

---

## Execution steps

1. Create GitHub issue (roadmap 1.002 step 23 arrays + bound checks); record `<n>`. **Done:** `#73`.
2. Sync main; `gh issue develop <n> --name feature/<n>-arrays-bound-checks --checkout --base main`. **Done.**
3. Save plan as `.cursor/plans/073-arrays-bound-checks.plan.md` with `#73`. **Done.**
4. Envelope: lock step 23 TBC items (`std.arrays.length`, no empty-`[]` sugar, scalar elements only, `SIZE` / index / DA / layout / diagnostics, temporary `LV90001` for unsized locals); forward-note on 2.002 that unsized locals retire `LV90001`; mark step 23 **In progress**. **Done.**
5. Tokenizer: keyword `array` and punctuation `[` `]`; AUnit; token docs. **Done.**
6. Types + AST: `Array_Kind` / `Array_Class`, sized locals, index expressions, indexed assignment targets; AUnit; gnatformat. **Done.**
7. Parser: array types, `VARIABLE[INDEX]`, indexed assignment look-ahead; AUnit; grammar docs. **Done.**
8. Diagnostics `LV00042`–`LV00044` and temporary `LV90001` + reporting / `--no-warnings`; AUnit. **Done.**
9. Semantics: array typecheck, DA, assignability, indexing, whole-array ban, `length` call; AUnit; [docs/semantics.md](../../docs/semantics.md). **Done.**
10. LIR opcodes 125–130 (`i64` / `f32` / `f64` load/store); binary/text codecs; validate; AUnit; lir docs. **Done.**
11. Backend: emit the new load/store ops (add float load/store to the model); AUnit. **Done.**
12. IR: array locals as `i64`, Save/Allocate/Restore, indexing + optional bound checks, synthesized `std.arrays.length` body; AUnit. **Done.**
13. CLI `--no-array-bound-checks` through compile / Generate; stamp + stale rebuild; help + tests. **Done.**
14. Augusta `std.arrays` + closed intrinsic table; light IO sample growth. **Done.**
15. Docs (grammar, parser, semantics, diagnostics including temporary `LV90001`, IR, LIR, codegen, CLI, augusta, samples) + TextMate `.love` / `.tlir` fixtures. **Done.**
16. Envelope: mark roadmap 1.002 step 23 **Done**. **Done.**
17. Quality gates: `run-tests`; `coverage` (statement ≥ 97%, decision ≥ 95%, fun_call ≥ 97%, uncovered calls ≤ 55, no gnatcov dotted-name warnings); `metrics` (CC/essential ≤ 10, nesting ≤ 4); `crap` (≤ 15, average ≤ 3); `check-encoding` last. **Done.**
18. Push and open PR closing `#73` only if gates passed. **Done.**
