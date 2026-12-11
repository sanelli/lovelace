---
name: Full numeric arithmetic and casts
overview: "Implement roadmap 1.002 macro step 15 — full integer/float arithmetic on every width already in the grammar, same-concrete-type operands, and explicit-only casts spelled cast<TYPE>(EXPRESSION), with legality in the step 6 Typecheck API and LIR/Wasm lowering including range traps."
todos:
  - id: "1"
    content: "1. Create GitHub issue (full numeric + casts); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-full-numeric-casts --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-full-numeric-casts.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Update 1.002 roadmap step 15: lock cast<TYPE>(EXPR) + comparison expansion; mark In progress with #<n>."
    status: completed
  - id: "5"
    content: "5. Keyword cast + AST Cast_Expression; tokenizer/parser AUnit; gnatformat."
    status: pending
  - id: "6"
    content: "6. Parser cast<TYPE>(EXPR) at unary/primary precedence; grammar/semantics precedence docs; TextMate cast."
    status: pending
  - id: "7"
    content: "7. Typecheck: same-concrete arithmetic/compare/between/spaceship for all widths+floats; allow Bits_64 literal fit; AUnit."
    status: pending
  - id: "8"
    content: "8. Typecheck.Check_Cast (full matrix); Analyze_Expression for cast; illegal/out-of-range foldable; AUnit; semantics.md."
    status: pending
  - id: "9"
    content: "9. LIR: i64/f32/f64 arith+cmp, unsigned div/rem/cmp, constants, converts, wrap/extend, If_Result_I64; format 1.0; AUnit."
    status: pending
  - id: "10"
    content: "10. IR lower full-width ops + cast<> (range trap / Inf / int→float ties away / float→int trunc toward zero); docs."
    status: pending
  - id: "11"
    content: "11. Backend Wasm/WAT for new ops + cast sequences; AUnit."
    status: pending
  - id: "12"
    content: "12. Samples/io + docs polish (semantics/grammar/lir/codegen/ir-generator/parser/token-grammar)."
    status: pending
  - id: "13"
    content: "13. Mark roadmap step 15 Done."
    status: pending
  - id: "14"
    content: "14. Tests + quality gates: run-tests.ps1; check-encoding; coverage; metrics; crap."
    status: pending
  - id: "15"
    content: "15. Push and open PR closing #<n> only if step 14 gates passed."
    status: pending
isProject: false
---

# Full numeric arithmetic + explicit casts (roadmap 1.002 step 15)

#59 — [Full numeric arithmetic + explicit cast matrix (roadmap 1.002 step 15)](https://github.com/sanelli/lovelace/issues/59)

Branch: `feature/59-full-numeric-casts` (from `main` via `gh issue develop`).

Plan file: [`.cursor/plans/059-full-numeric-casts.plan.md`](059-full-numeric-casts.plan.md)

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step 15.

**Done:** issue #59, linked branch `feature/59-full-numeric-casts`, this plan file; roadmap step 15 locked (`cast<TYPE>(EXPRESSION)`) and marked In progress. (Cast spelling revised from earlier `EXPR as TYPE` draft.)

**How to execute:** one numbered step per invocation (or an explicit consecutive range). Do not skip the envelope or the closing tests/PR. After each Ada edit: `alr exec -- gnatformat` on touched files; build/run the relevant test crate before moving on.

## Locked decisions

### Cast syntax

```
unary_expression   = ( "+" | "-" | "not" ) , unary_expression
                   | cast_expression
                   | primary_expression ;
cast_expression    = "cast" , "<" , type_name , ">" , "(" , expression , ")" ;
```

(Parse `cast` as a **unary/primary** alternative — not below multiplicative.)

| Topic | Decision |
| --- | --- |
| Spelling | **`cast<TYPE>(EXPRESSION)`**. Example: `cast<unsigned integer<8>>(Value rem 10)` |
| Keyword | **`cast`** is a reserved keyword (tokenizer `Cast_Keyword`) |
| `TYPE` | Full existing `type_name` production — legality is semantic, not syntactic |
| Precedence | **High — same band as unary** `+` / `-` / `not` (tighter than `*` `/` `mod` / `rem`). `cast<T>(x) * 2` = `(cast<T>(x)) * 2`; `-cast<T>(x)` negates the cast result; cast a negated value with `cast<T>(-x)`. Operand inside `(…)` is a full `expression`. Document in [`semantics.md`](../../docs/semantics.md) and the grammar/parser precedence tables |
| Nesting | `cast<T>(cast<U>(X))` allowed; no postfix `as` form |
| vs call / grouping | Not `T(EXPR)` and not `(T) EXPR` — unambiguous (`cast` keyword + angle brackets) |
| Forbidden targets (1.002) | boolean ↔ numeric; numeric ↔ unit; anything involving types not yet in the matrix → `Type_Mismatch` (`LV00027`) |

Examples:

```love
Digit := cast<unsigned integer<8>>(Value rem 10);
Wide  := cast<integer<64>>(Narrow);
F     := cast<float<32>>(N);
N2    := cast<integer>(F);
```

### Arithmetic (extends step 9)

| Topic | Decision |
| --- | --- |
| Integer ops | Unary `+` `-`; binary `+` `-` `*` `/` `mod` `rem` on **every** signed/unsigned `integer` / `integer<8\|16\|32\|64>` |
| Float ops | Unary `+` `-`; binary `+` `-` `*` `/` on `float` / `float<32>` / `float<64>` |
| `mod` / `rem` on floats | **Rejected** (`LV00027`) |
| `/` · `rem` · `mod` | Same as step 9: `/` and `rem` toward zero; `mod` sign follows divisor; div/mod/rem by zero → run-time trap |
| Operand typing | Both sides **same concrete numeric type** after literal resolution. Distinct width/signedness/float-width → must cast first. **No** C-style promotions |
| Result type | That concrete type (or `Unknown` cascade). Two `Integer_Literal`s → stay `Integer_Literal_Class`. Literal + concrete integer → concrete if literal range-fits; else fail. Integer literal + float → **fail** (needs `cast<float…>(…)`) |
| Overflow of arithmetic | Wasm-style wrap at the **storage width** (see lowering); language-level narrow widths (8/16) re-narrow after each op so subsequent compares see in-range values |

### Comparisons / `between` / `<=>` (step 10 gap)

Step 10 already locked relational ops on integral **and** floating-point types, but [`Check_Comparison`](../../lovelace/compiler/src/lovelace-compiler-semantics-typecheck.adb) / `Check_Integer_Pair` still gate on signed i32 only. **This step expands them** with the same same-concrete-type rule as arithmetic (no automatic casts).

| Op | Result |
| --- | --- |
| `<` `>` `<=` `>=` `=` `<>` | `boolean` |
| `between` | `boolean` (all three same numeric type) |
| `<=>` | `signed integer<8>` (−1 / 0 / +1) |

Boolean `=` / `<>` unchanged (still no boolean ↔ numeric).

### Assignability / literals

| Topic | Decision |
| --- | --- |
| Unsuffixed integer literal → concrete integer | Range-fit assignability for **all** widths including **`integer<64>` / `unsigned integer<64>`** (remove the current Bits_64 refusal). Values still come from today’s `Integer_32` literal class / suffixed concrete integers |
| Suffixed literals | Already concrete `Integer_Class` when they fit — keep |
| Float literals | Already `Float_Class` with width — usable as float arithmetic operands |
| Still not a cast | Literal range-fit into a declared type is assignability, **not** a `cast<>` between two named types |

### Cast matrix (behavior — already in roadmap; implement in `Typecheck.Check_Cast`)

**Principles:** never silent loss; boolean ↔ numeric forbidden; no bit-reinterpret / unchecked; out-of-range → **run-time trap** unless both sides are literal-foldable → **compile-time** `LV00027`.

| From → to | Behavior |
| --- | --- |
| Integer → integer, same signedness, any widths | Preserve mathematical value when it fits; else run-time failure |
| Integer → integer, signed ↔ unsigned, any widths | Must fit target range (negatives → unsigned fail; above signed max fail) — **no** wrap / bit-reinterpret |
| `float<32>` → `float<64>` | IEEE widen |
| `float<64>` → `float<32>` | IEEE convert; overflow → **±Inf** (not a trap) |
| Integer → float | Round to nearest, ties **away from zero**; large magnitudes may lose precision |
| Float → integer | **Truncate toward zero** (discard fractional part); must fit integer range or run-time failure |

Same-type `cast<T>(EXPR)` where `EXPR` already has type `T` is a **no-op** (legal) and emits a **warning** (stable `LV…` TBC; respects `--warning-as-errors` / `--no-warnings`).

`Check_Cast (Source, Target) → Type_Result` lives in [`Lovelace.Compiler.Semantics.Typecheck`](../../lovelace/compiler/src/lovelace-compiler-semantics-typecheck.ads). Callers must not re-encode the matrix in IR.

### AST

Extend [`Expression_Kind`](../../lovelace/compiler/src/lovelace-compiler-ast.ads) with **`Cast_Expression`**:

- Operand expression
- Target `Type_Expression` / `type_name` (same representation as declarations)

Factories + free; keep CC ≤ 10 with helpers.

### Definite assignment

`cast<>` does not assign. Analyze the operand expression; assigned set unchanged. No new DA rules.

### LIR / storage mapping

Wasm core only has i32 / i64 / f32 / f64. Lock this mapping:

| Lovelace type | Storage / op class |
| --- | --- |
| signed/unsigned `integer<8\|16\|32>` (and bare `integer`) | **i32** |
| signed/unsigned `integer<64>` | **i64** |
| `float` / `float<32>` | **f32** |
| `float<64>` | **f64** |

After each arithmetic op on a declared width **&lt; storage width** (8/16), emit a **narrow** (mask + sign- or zero-extend) so values stay in the language range before compares/casts.

**New LIR opcodes** (next free after 31; keep format version **1.0**):

| Group | Opcodes (illustrative names) |
| --- | --- |
| Constants | `Constant_I64`, `Constant_F32`, `Constant_F64` |
| i64 arith | `Add_I64` `Sub_I64` `Mul_I64` `Div_S_I64` `Rem_S_I64` `Mod_I64` `Div_U_I64` `Rem_U_I64` |
| i32 unsigned div/rem | `Div_U_I32` `Rem_U_I32` (unsigned `mod` = `rem`) |
| i64 compare / spaceship | signed + unsigned cmp ops as needed; `Spaceship_I64` |
| i32 unsigned compare | `Lt_U_I32` `Gt_U_I32` `Le_U_I32` `Ge_U_I32` (eq/ne already width-agnostic on i32 bits) |
| f32 / f64 arith + cmp + spaceship | `Add_F32`…`Div_F32`, `Add_F64`…`Div_F64`, eq/ne/lt/gt/le/ge, `Spaceship_F32` / `Spaceship_F64` |
| Narrow / extend | `Wrap_I32_To_I8` / `I16` (+ unsigned variants or immediate width), `Extend_S/U_*`, `Wrap_I64_To_I32`, etc. — prefer a small closed set with immediates over an explosion of enums if codec allows |
| Converts / casts | Enough to cover the matrix: int↔int widen/narrow, int↔float, float↔float; range-check sequences may be multi-op (compare + `If` + trap) rather than one mega-opcode |
| Valued if | `If_Result_I64` (boolean/≤32 stay on `If_Result_I32`; floats already have F32/F64) |

Exact enum spellings/codes are fixed when landing step 9-style in the LIR crate; document in [`lir.md`](../../docs/lir.md). `Mod_I64` expands like `Mod_I32` (rem + sign adjust).

**Trap:** emit Wasm `unreachable` (or existing abort path) when a run-time cast range check fails.

**Integer → float** (ties away from zero): not Wasm’s default. Lower with an explicit sequence or a tiny synthesized helper; cover `±n.5` in AUnit. Compile-time foldable casts use the same rule in the host.

**Float → integer** (truncate toward zero): map to Wasm trunc toward zero (`trunc_*_s/u` or equivalent); range-check before/after as needed; cover fractional inputs (e.g. `3.9 → 3`, `-3.9 → -3`) in AUnit.

```mermaid
flowchart TD
  parse["Parse cast TYPE EXPR"]
  check["Typecheck.Check_Cast"]
  fold{"Literal-foldable OOR?"}
  ir["IR convert / range-check"]
  trap["Wasm unreachable"]
  ok["Value of target type"]
  parse --> check
  check --> fold
  fold -->|yes| diag["LV00027 at compile time"]
  fold -->|no| ir
  ir --> ok
  ir --> trap
```

### Samples / docs / TextMate

- Grow [`samples/io`](../../samples/io) only: mixed widths, float arith, `cast<>` narrowing for a digit-like path, and a comparison on non-i32 — **no** new sample folder
- Docs: [`semantics.md`](../../docs/semantics.md), [`compilation-unit-grammar.md`](../../docs/compilation-unit-grammar.md), [`parser.md`](../../docs/parser.md), [`token-grammar.md`](../../docs/token-grammar.md), [`tokenizer.md`](../../docs/tokenizer.md), [`ir-generator.md`](../../docs/ir-generator.md), [`lir.md`](../../docs/lir.md) / text / binary as touched, [`codegen.md`](../../docs/codegen.md), [`samples.md`](../../docs/samples.md), [`diagnostics.md`](../../docs/diagnostics.md) if messages change
- TextMate: add `cast` as a keyword in the `.love` grammar; fixtures if needed
- Roadmap step 15: cast spelling locked as **`cast<TYPE>(EXPRESSION)`**; comparison expansion; mark Done when closed

### Out of scope

- Steps **16+** in the renumbered 1.002 roadmap (`is` structure, namespace trim, multi-assign, loops, value blocks, functions, memory, arrays, `PrintString`, …)
- Implicit / automatic casts
- Saturating casts; unchecked bit-pattern reinterpret; boolean ↔ numeric
- Soft-float / exotic hosts → [2.004](../../docs/roadmap/2.004-roadmap-floats-integer-types.md)
- Widening unsuffixed integer **lexeme** storage beyond `Integer_32` (suffixed / in-range literals into i64 are enough)

---

## Implementation todos

### Envelope

1. **Create GitHub issue** — done (#59).
2. **Sync main; branch** — done (`feature/59-full-numeric-casts`).
3. **Save plan** — done (this file).

### Roadmap lock-in

4. **Update 1.002 roadmap** — done: cast spelling `cast<TYPE>(EXPRESSION)`, keyword `cast`, comparison/`between`/`<=>` expansion; status In progress with #59. (Roadmap also renumbered steps 16–30 separately.)

### Frontend

5. **Keyword + AST** — `Cast_Keyword`; `Expression_Kind.Cast_Expression` (operand + target type); constructors/free; tokenizer + AST AUnit; gnatformat.
6. **Parser** — `cast < type_name > ( expression )` at **unary/primary** precedence (not looser than unary); AUnit for `cast<T>(x) * 2`, `-cast<T>(x)`, `cast<T>(-x)`; update grammar / parser / semantics precedence docs; TextMate `cast`.

### Semantics

7. **Full-width arithmetic + comparisons** — replace `Is_Arithmetic_Operand` / `Default_Arithmetic_Type` / `Check_Integer_Pair` with same-concrete numeric typing (integers all widths/signedness + floats; reject float `mod`/`rem`); expand `Check_Unary_Arithmetic`, `Check_Binary_Arithmetic`, `Check_Comparison`, `Check_Between`, `Check_Spaceship`, `Check_Equality` (numeric arm); allow Bits_64 literal range-fit in `Literal_Fits_Integer`; AUnit per width class + mismatch cases; [`semantics.md`](../../docs/semantics.md).
8. **`Check_Cast`** — implement the locked matrix; wire `Analyze_Expression` for `Cast_Expression`; foldable out-of-range → `LV00027`; illegal pairs → `LV00027`; same-type cast → warning (noop); AUnit (widen/narrow/sign-change/float/int trunc toward zero, boolean rejected, same-type warn); docs.

### Lowering

9. **LIR opcodes** — constants, i64/f32/f64 arith+cmp, unsigned div/rem/cmp, narrow/extend, converts, `If_Result_I64`; text/binary/codec AUnit; [`lir.md`](../../docs/lir.md).
10. **IR** — select op class from concrete type; emit narrow-after-op for 8/16; lower `cast<>` to convert + range-check/trap (Inf for f64→f32 OOR; int→float ties away from zero; float→int trunc toward zero); [`ir-generator.md`](../../docs/ir-generator.md).
11. **Backend** — Wasm/WAT for new model ops and cast sequences (`unreachable` on failed range check); AUnit.

### Close-out

12. **Samples + docs** — `samples/io` smoke; remaining docs listed above.
13. **Mark step 15 Done** in roadmap.
14. **Tests + quality gates (N−1)** — `scripts/run-tests.ps1` green, then host quality scripts without `-SkipGates` (exit 0 each):
    1. `pwsh scripts/check-encoding.ps1`
    2. `pwsh scripts/coverage.ps1` — statement ≥ 95%, decision ≥ 93%, fun_call ≥ 95%; **zero** `cannot instrument calls within dotted names` warnings
    3. `pwsh scripts/metrics.ps1` — cyclomatic ≤ 10, essential ≤ 10, nesting ≤ 4
    4. `pwsh scripts/crap.ps1` — CRAP ≤ 30 per joined unit
15. **Push + PR** — Close `#59` **only if** step 14 passed.
