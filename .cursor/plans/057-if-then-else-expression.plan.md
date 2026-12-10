---
name: If then else expression
overview: "Implement roadmap 1.002 macro step 14 — value-yielding if / then / elsif / else expressions with lowest precedence, short-circuit evaluation, arm type join via the step 6 type system, and LIR/Wasm valued if."
todos:
  - id: "1"
    content: "1. Create GitHub issue (if/then/else expressions); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-if-then-else-expression --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-if-then-else-expression.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Update 1.002 roadmap step 14 with locked syntax / DA / join / LIR."
    status: completed
  - id: "5"
    content: "5. AST: If_Expression + elsif expr list + required else; AUnit; gnatformat."
    status: completed
  - id: "6"
    content: "6. Parser: expression = if_expression | disjunction; required else; AUnit; grammar docs."
    status: completed
  - id: "7"
    content: "7. Typecheck Check_Join + Analyze_Expression for if; AUnit; semantics.md."
    status: completed
  - id: "8"
    content: "8. DA per-arm from Pre; post-expr assigned set unchanged; AUnit."
    status: completed
  - id: "9"
    content: "9. LIR If_Result_I32/F32/F64 + Else_Result + End_If_Result (27–31); AUnit."
    status: completed
  - id: "10"
    content: "10. IR lower if-expr (nest elsif); short-circuit valued if; docs."
    status: completed
  - id: "11"
    content: "11. Backend map to Wasm if (result T)/else/end; AUnit."
    status: completed
  - id: "12"
    content: "12. Samples + docs + TextMate."
    status: completed
  - id: "13"
    content: "13. Mark roadmap step 14 Done."
    status: completed
  - id: "14"
    content: "14. Tests + quality gates: run-tests.ps1; check-encoding.ps1; coverage.ps1 (thresholds + zero dotted-name instrument warnings); metrics.ps1; crap.ps1."
    status: completed
  - id: "15"
    content: "15. Push and open PR closing #<n> only if step 14 gates passed."
    status: completed
isProject: false
---

# If / then / else expressions (roadmap 1.002 step 14)

#57 — [if / then / else expressions (roadmap 1.002 step 14)](https://github.com/sanelli/lovelace/issues/57)

Branch: `feature/57-if-then-else-expression` (from `main` via `gh issue develop`).

Plan file: [`.cursor/plans/057-if-then-else-expression.plan.md`](057-if-then-else-expression.plan.md)

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step 14.

**Done:** issue #57, linked branch `feature/57-if-then-else-expression`, this plan file; steps 5–15 complete (roadmap step 14 Done; quality gates passed).

**How to execute:** one numbered step per invocation (or an explicit consecutive range). Do not skip the envelope (2–3 already done for plan/issue; still do branch checkout) or the closing tests/PR. After each Ada edit: `alr exec -- gnatformat` on touched files; build/run the relevant test crate before moving on.

## Locked decisions

### Syntax (expression form — distinct from step 13 statements)

```
expression            = if_expression | disjunction_expression ;
if_expression         =
    "if" expression "then" expression
    { "elsif" expression "then" expression }
    "else" expression ;
```

| Topic | Decision |
| --- | --- |
| Spelling | Same keywords as statements: **`if` / `then` / `elsif` / `else`** (no `elif`; no `end if`) |
| `else` | **Required** (expression must yield a value on every path) |
| `elsif` | **Allowed** (zero or more), same nesting/binding idea as statements |
| Arms / conditions | Full **`expression`** (so nested `if` exprs and operator-rich arms parse without forcing the whole conditional into primaries) |
| Precedence | **Lowest** — `if_expression` is an alternative at the `expression` layer, **looser than** `or` / `or else`. Operand use inside a tighter operator needs parentheses: `Flag or (if C then true else false)` |
| Associativity / nesting | `else` / `elsif` arms are full expressions, so `if C then 1 else if D then 2 else 3` is a nested if-expr in the outer else arm (no special dangling-else rule beyond recursive `expression`) |
| Statement vs expression | No ambiguity at statement start: `Parse_Statement` still owns leading `if` for **statement** form. Expression form is only entered from `Parse_Expression` (assignment RHS, call actuals, conditions, arms, …) |
| Evaluation | **Short-circuit:** conditions are evaluated in order until one is true; **only that arm’s** value expression runs. Untaken arms and later conditions are not evaluated (side effects in those subtrees do not run) |

Examples:

```love
X := if Flag then 1 else 2;
Y := if A then 1 elsif B then 2 else 3;
Z := if C then X + 1 else Y * 2;
Print (if Ready then 42 else 0);
Flag := Flag or (if X > 0 then true else false);
```

Not in this step: statement bodies as expression arms; value-yielding blocks/loops inside arms → step **18**.

### Type join (step 6 API — no parallel checker)

Add **`Typecheck.Check_Join`** (name TBC only if an existing helper already fits; prefer this name) that returns the joined `Lovelace_Type` or a type-error outcome. Reuse assignability / literal range-fit; **do not** invent implicit numeric casts (step **15**).

| Arms | Join result |
| --- | --- |
| Same concrete type (boolean, same integer width/signedness, same float width) | That type |
| `Integer_Literal` + concrete integer | Concrete integer if the literal **fits** that width/signedness; else `Type_Mismatch` (`LV00027`) |
| Two `Integer_Literal`s | `Integer_Literal` (keep literal class until a later context pins a target) |
| One arm `Unknown` | Other arm’s type (cascade suppression), same spirit as assignability |
| Otherwise (boolean↔numeric, distinct widths, float↔integer, …) | `Type_Mismatch` (`LV00027`) |

All value arms participate: join((then ⨝ elsif₁ ⨝ … ⨝ elsifₖ) ⨝ else). Conditions must each be assignable to **`boolean`** (same as statement `if`).

No new diagnostic code unless join genuinely needs a distinct message; default to **`LV00027`**.

### Definite assignment

Expressions do not assign. Reuse `Snapshot` / `Restore` (Intersect not required for post-state).

| Rule | Decision |
| --- | --- |
| Pre-state | Snapshot assigned set before the if-expression |
| Each condition | Analyze under **Pre** (restore before each if needed) |
| Each value arm | Restore **Pre**, then `Analyze_Expression` (uses see only Pre; sibling arms isolated) |
| After the if-expression | **Restore Pre** — assigned set unchanged |
| vs statement `if` | Statement form still joins assignments across arms; expression form never introduces assignments in this slice |

Document in [`docs/semantics.md`](../../docs/semantics.md); remove if-expressions from “Out of scope”.

### AST

Extend [`Expression_Kind`](../../lovelace/compiler/src/lovelace-compiler-ast.ads) with **`If_Expression`**:

- Condition expression
- Then expression
- Ordered list of elsif arms (condition + expression) — mirror statement `Elsif_Sequence` or a dedicated expr-arm sequence
- Else expression (**required**, not optional)

Factories + free; keep CC ≤ 10 with helpers. Do **not** overload `Statement_Kind.If_Statement`.

### LIR / IR / Wasm

Statement `If_I32` / `Else_Branch` / `End_If` stay **void** (blocktype empty). Expression form needs **value-producing** structured control (same Wasm shape as short-circuit’s valued `if`).

New nullary LIR opcodes (next free after 26):

| Opcode | Code | Role |
| --- | --- | --- |
| `If_Result_I32` | 27 | Cond on stack; then-arm leaves an **i32** result |
| `If_Result_F32` | 28 | Same for **f32** |
| `If_Result_F64` | 29 | Same for **f64** |
| `Else_Result` | 30 | Starts else arm of the innermost open result-`if` |
| `End_If_Result` | 31 | Closes result-`if` |

**Elsif lowering:** nest like statements — `if C1 then E1 else (if C2 then E2 else E3)` — each level a valued if.

**Backend:** map opening opcode → existing model valued `if` with the matching result type (`If_I32` / F32 / F64 helpers as available; extend model if only `If_I32` + `If_Empty` exist today); `Else_Result` → `Else_Op`; `End_If_Result` → `End_Op`. Do **not** route expression if through void `If_Empty`.

**Result width selection:** IR picks `If_Result_*` from the joined arm type’s LIR/Wasm representation (boolean and current integer slice → i32; float width → f32/f64). Integer&lt;64&gt; remains out of expression ops for this slice as today; if a join somehow yielded an unsupported LIR width, fail closed in IR with a clear diagnostic rather than emitting the wrong opcode.

Bump LIR text/binary/codec tables; version rules unchanged unless an existing rule requires a bump when adding opcodes.

```mermaid
flowchart TD
  parse[Parse if_expression lowest]
  join[Check_Join arm types]
  da[DA per arm from Pre]
  ir[IR nest If_Result]
  be["Backend Wasm if result T"]
  parse --> join
  parse --> da
  join --> ir --> be
  da --> ir
```

### Samples / docs / TextMate

- Grow [`samples/io`](../../samples/io) with assignment RHS, call actual, nested/`elsif`, and parenthesized use under `or`/`and`
- Docs: [`compilation-unit-grammar.md`](../../docs/compilation-unit-grammar.md), [`parser.md`](../../docs/parser.md) (precedence table: if-expr **below** disjunction), [`semantics.md`](../../docs/semantics.md), [`ir-generator.md`](../../docs/ir-generator.md), [`lir.md`](../../docs/lir.md) / text / binary, [`codegen.md`](../../docs/codegen.md), [`samples.md`](../../docs/samples.md) as touched
- TextMate: keywords already present; only adjust if expression-`if` needs a distinct pattern (likely no keyword change)
- **No** new sample folder

### Out of scope

- Changing statement `if` (step 13) — remains optional `else`, statement arms, void LIR `If_I32`
- Loops (step 16), functions / bare `:=` (17), value-yielding blocks (18)
- Implicit casts / full numeric matrix (15)
- `end if`

---

## Implementation todos

### Envelope

1. **Create GitHub issue** — done (#57).
2. **Sync main; branch** — `gh issue develop 57 --name feature/57-if-then-else-expression --checkout --base main`.
3. **Save plan** — done (this file).

### Roadmap lock-in

4. **Update 1.002 roadmap** — step 14 syntax (required else, elsif, lowest precedence, short-circuit), type join, DA, LIR value opcodes; mark In progress with #57 when work starts.

### Frontend

5. **AST** — `Expression_Kind.If_Expression` + elsif expr arms + required else; constructors/free; AUnit; gnatformat.
6. **Parser** — `Parse_Expression` = peek `if` → `Parse_If_Expression` else `Parse_Disjunction_Expression`; conditions/arms via `Parse_Expression`; reject missing `else`; AUnit for nesting, `elsif`, paren-under-`or`; [`compilation-unit-grammar.md`](../../docs/compilation-unit-grammar.md) / [`parser.md`](../../docs/parser.md).

### Semantics

7. **Typecheck join** — `Check_Join` on arm types; boolean conditions; wire `Analyze_Expression` for `If_Expression`; AUnit (compatible arms, literal+concrete, mismatch, Unknown cascade); [`semantics.md`](../../docs/semantics.md).
8. **DA** — per condition/arm from Pre; restore Pre afterward; AUnit for use-in-one-arm / unassigned-in-arm; document vs statement join.

### Lowering

9. **LIR opcodes 27–31** — `If_Result_I32` / `F32` / `F64` / `Else_Result` / `End_If_Result`; text/binary/codec AUnit; [`lir.md`](../../docs/lir.md).
10. **IR** — lower `If_Expression`; nest elsif; select result opcode from joined type; [`ir-generator.md`](../../docs/ir-generator.md).
11. **Backend** — valued Wasm `if`/`else`/`end`; WAT/WASM AUnit.

### Close-out

12. **Samples + docs + TextMate** — `samples/io` smoke; remaining docs.
13. **Mark step 14 Done** in roadmap.
14. **Tests + quality gates (N−1)** — `scripts/run-tests.ps1` green, then host quality scripts without `-SkipGates` (exit 0 each):
    1. `pwsh scripts/check-encoding.ps1` — mojibake / encoding
    2. `pwsh scripts/coverage.ps1` — statement ≥ 95%, decision ≥ 93%, fun_call ≥ 95%; **zero** `cannot instrument calls within dotted names` warnings
    3. `pwsh scripts/metrics.ps1` — cyclomatic ≤ 10, essential ≤ 10, nesting ≤ 4
    4. `pwsh scripts/crap.ps1` — CRAP ≤ 30 per joined unit
15. **Push + PR** — Close `#57` **only if** step 14 passed.
