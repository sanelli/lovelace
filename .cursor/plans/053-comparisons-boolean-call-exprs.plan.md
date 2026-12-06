---
name: Comparisons boolean callexprs
overview: "Implement roadmap 1.002 macro steps 10–12 — integer comparisons (between, <=>), Ada-style boolean ops (eager and/or, short-circuit and then/or else), and call-actual expression verification."
todos:
  - id: "1"
    content: "1. Create GitHub issue (comparisons / boolean ops / call actuals — roadmap 1.002 steps 10–12); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-comparisons-boolean-call-exprs --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-comparisons-boolean-call-exprs.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Tokens: <= >= <> <=> and between; AUnit; gnatformat."
    status: completed
  - id: "5"
    content: "5. AST: relational/spaceship Binary_Operator + Between_Expression; gnatformat."
    status: completed
  - id: "6"
    content: "6. Parser comparison layer + between form; reject chains; AUnit; gnatformat."
    status: completed
  - id: "7"
    content: "7. Typecheck comparisons/between/spaceship (integer slice); AUnit; gnatformat."
    status: completed
  - id: "8"
    content: "8. LIR compare/spaceship opcodes + IR lower + Wasm; AUnit; gnatformat."
    status: completed
  - id: "9"
    content: "9. Tokens: or not then else; and then / or else; AUnit; gnatformat."
    status: completed
  - id: "10"
    content: "10. AST/parser boolean layers + unary not; AUnit; gnatformat."
    status: completed
  - id: "11"
    content: "11. Typecheck boolean ops + boolean =/<>; AUnit; gnatformat."
    status: completed
  - id: "12"
    content: "12. LIR and/or/not/short-circuit + IR + Wasm I32_And/Or; AUnit; gnatformat."
    status: completed
  - id: "13"
    content: "13. Call-actual expression tests + ir-generator/grammar docs."
    status: completed
  - id: "14"
    content: "14. Samples + docs + TextMate + lock roadmap steps 10–12."
    status: completed
  - id: "15"
    content: "15. Run scripts/run-tests.ps1."
    status: completed
  - id: "16"
    content: "16. Push and open PR closing #<n>."
    status: completed
isProject: false
---

# Comparisons, boolean ops, call actuals (roadmap 1.002 steps 10–12)

#53 — [Comparisons, boolean operators, and call-actual expressions (roadmap 1.002 steps 10–12)](https://github.com/sanelli/lovelace/issues/53)

Branch: `feature/53-comparisons-boolean-call-exprs` (from `main` via `gh issue develop`).

Plan file: [`.cursor/plans/053-comparisons-boolean-call-exprs.plan.md`](053-comparisons-boolean-call-exprs.plan.md)

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) §§ Macro steps 10–12.

**Done:** issue #53, linked branch `feature/53-comparisons-boolean-call-exprs`, this plan file.

**How to execute:** one numbered step per invocation (or an explicit consecutive range). Do not skip the envelope (1–3) or the closing tests/PR. After each Ada edit: `alr exec -- gnatformat` on touched files; build/run the relevant test crate before moving on.

## Locked decisions

### Scope vs roadmap wording

| Topic | Decision |
| --- | --- |
| Comparison operands (this issue) | Same numeric slice as step 9: **`integer` / `integer<32>`** and integer literals. **Float** relational / `between` / `<=>` deferred to step **15** (with float arithmetic). Grammar and docs name the float forms now; typecheck rejects float operands until 15 |
| Boolean `=` / `<>` | Land in step **11** once boolean operators exist (roadmap: both 10 and 11 available) |
| `and` / `or` | **Eager** — both operands always evaluated (Ada). Combine with Wasm `i32.and` / `i32.or` on 0/1 values |
| `and then` / `or else` | **Short-circuit** — skip right when left decides. LIR opcodes expanded in backend (same pattern as `Mod_I32`) |
| `not` | Unary; Wasm `i32.eqz` |
| No C-style `&&` / `\|\|` / `!` | Words only |

### Precedence (high → low; parentheses override)

| Level | Operators | Associativity |
| --- | --- | --- |
| Primary | literals, names, `( … )` | — |
| Unary | `+` `-` `not` | right |
| Multiplicative | `*` `/` `mod` `rem` | left |
| Additive | `+` `-` | left |
| Comparison | `<` `>` `<=` `>=` `=` `<>` `<=>` ; `between` | **non-associative** (chained `a < b < c` rejected) |
| Conjunction | `and` / `and then` | left |
| Disjunction | `or` / `or else` | left |

`between` binds at the comparison level: `X between Y and Z` means `(Y <= X) and (X <= Z)` with the middle `and` part of the **between form**, not boolean `and`.

### Semantics / types

| Form | Result type | Operand rules |
| --- | --- | --- |
| `<` `>` `<=` `>=` `=` `<>` (numeric) | `boolean` | Same concrete integer type both sides (via Typecheck API; no casts) |
| `X between Y and Z` | `boolean` | All three same integer type |
| `X <=> Y` | **`signed integer<8>`** | Same integer type both sides; values **-1** / **0** / **+1** |
| `=` `<>` (boolean) | `boolean` | Both `boolean`; no boolean ↔ numeric |
| `and` / `or` / `and then` / `or else` | `boolean` | Both boolean |
| `not` | `boolean` | Operand boolean |

### LIR / Wasm

| Language | LIR | Backend |
| --- | --- | --- |
| Relational i32 | Nullary `Eq_I32` `Ne_I32` `Lt_S_I32` `Gt_S_I32` `Le_S_I32` `Ge_S_I32` (opcodes **11–16**) | Existing `I32_Eq` / `Ne` / `Lt_S` / `Gt_S` / `Le_S` / `Ge_S` |
| Spaceship | `Spaceship_I32` (**17**) | Expand to nested `if` + constants -1/0/1 (reuse `If_Empty` / `Else_Op` / `End_Op`) |
| Eager `and`/`or` | `And_I32` / `Or_I32` (**18–19**) | Add `I32_And` / `I32_Or` to [backend-model](../../lovelace/compiler/src/lovelace-compiler-backend-model.ads) + WAT/WASM emit |
| `not` | `Eqz_I32` (**20**) | Existing `I32_Eqz` |
| Short-circuit | `And_Then_I32` / `Or_Else_I32` (**21–22**) | Expand with `if`/`else` so right-hand LIR is only evaluated when needed — IR emits left, opcode, then right as a **delimited** expansion (see implementation note below) |

**Short-circuit lowering note:** IR cannot emit a single stack opcode with a skipped RHS. Pattern: store short-circuit as normal binary AST; IR emits left to LIR; appends `And_Then_I32` / `Or_Else_I32`; appends right instructions; appends `End_Short_Circuit` (**23**) delimiter. Backend scans and rewrites the delimited region into Wasm `if`. Keep CC ≤ 10 with helpers.

`between` lowers as two compares + eager `And_I32` (no new opcode).

### Call actuals (step 12)

Parser already uses `Parse_Expression` for arguments; IR already calls `Lower_Expression`; semantics already typechecks actuals vs formals. Step 12 is **close the gap**: refresh [docs/ir-generator.md](../../docs/ir-generator.md) (remove stale “integer-literal-only / boolean literal-only” wording), add AUnit/integration coverage for variables and operator expressions as args (incl. boolean from comparisons), and confirm no remaining `Invalid_Arguments` IR path for those cases.

### Samples / docs

Extend [samples/io](../../samples/io) (or a small focused sample if io grows too noisy) with comparison + boolean expressions and calls that pass expression actuals. Update grammar, tokenizer, semantics, lir, codegen, TextMate TLIR/Love as touched. Lock roadmap steps 10–12 **Done** with issue link.

---

## Implementation todos

### Envelope

1. **Create GitHub issue** — title covering comparisons + boolean ops + call-actual expressions (roadmap 1.002 steps 10–12); body summarizes locked decisions above; record `<n>`.
2. **Sync main; branch** — `gh issue develop <n> --name feature/<n>-comparisons-boolean-call-exprs --checkout --base main`.
3. **Save plan** — `.cursor/plans/<nnn>-comparisons-boolean-call-exprs.plan.md` with `#<n>`.

### Step 10 — Comparisons

4. **Tokens** — Punctuation: `<=` `>=` `<>` `<=>` (longest-match before `<` `>` `=`). Keywords: `between` (and prepare `and` for the between connector — land `and` keyword here). Tokenizer AUnit + [token-grammar.md](../../docs/token-grammar.md).
5. **AST** — Extend `Binary_Operator` with relational + `Spaceship`; add `Between_Expression` (Value / Low / High children) or equivalent ternary form; constructors + free.
6. **Parser** — Insert comparison layer above additive; `Parse_Expression` starts at disjunction stub that currently = comparison until step 11 fills boolean layers. `between` form; reject chained comparisons. Parser AUnit.
7. **Typecheck** — `Check_Comparison` / `Check_Between` / `Check_Spaceship` in [semantics-typecheck](../../lovelace/compiler/src/lovelace-compiler-semantics-typecheck.ads); wire in [semantics.adb](../../lovelace/compiler/src/lovelace-compiler-semantics.adb). Reject float/boolean for relational (boolean `=` later). Semantics AUnit.
8. **LIR + IR + Wasm** — Opcodes 11–17 (+ text/binary names); IR lower relational / between / spaceship; backend map + spaceship expand; LIR + IR + backend AUnit.

### Step 11 — Boolean operators

9. **Tokens** — Keywords: `or`, `not`, `then`, `else` (`and` already from step 10). Multi-word: `and`+`then`, `or`+`else`.
10. **AST / parser** — Unary `not`; binary `And` `Or` `And_Then` `Or_Else`; parse layers conjunction/disjunction; `not` in unary. Precedence tests.
11. **Typecheck** — Boolean in/out for logical ops; enable `=` / `<>` on `boolean`.
12. **LIR + IR + Wasm** — Opcodes 18–23; eager and/or/not; short-circuit delimited expand; add `I32_And`/`I32_Or` to model/WAT/WASM; AUnit.

### Step 12 — Call actuals

13. **Verify + tests** — AUnit: call with arithmetic, comparison, and boolean expression actuals; variables as args; mismatch still `Type_Mismatch` from semantics. Update [ir-generator.md](../../docs/ir-generator.md) call-lowering section; [compilation-unit-grammar.md](../../docs/compilation-unit-grammar.md) expression / argument productions.

### Close-out

14. **Samples + docs + TextMate + roadmap** — Smoke sample updates; docs/lir/codegen/parser/semantics; TextMate Love + TLIR fixtures; mark steps 10–12 Done in roadmap.
15. **`scripts/run-tests.ps1`** — Full suite green; respect encoding / CC≤10 / coverage gates before PR.
16. **Push + PR** — Close `#<n>`.

```mermaid
flowchart TD
  parse[Parser precedence layers]
  sem[Semantics Typecheck API]
  ir[IR Lower_Expression]
  lir[LIR opcodes 11-23]
  be[Backend Wasm expand]
  parse --> sem --> ir --> lir --> be
```
