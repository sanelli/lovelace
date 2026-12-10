---
name: If then elsif else
overview: "Implement roadmap 1.002 macro step 13 — statement-form if / then / elsif / else with statement bodies, path-sensitive definite assignment, and LIR/Wasm branching — and lock step 16 loop bodies as a single statement."
todos:
  - id: "1"
    content: "1. Create GitHub issue (if/then/elsif/else + step 16 loop-body lock); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-if-then-elsif-else --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-if-then-elsif-else.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Update 1.002 roadmap step 13 + step 16 body wording."
    status: completed
  - id: "5"
    content: "5. Tokens: if + elsif keywords; AUnit; gnatformat."
    status: completed
  - id: "6"
    content: "6. AST: If_Statement + elsif list + optional else; gnatformat."
    status: completed
  - id: "7"
    content: "7. Parser if/elsif/else chain; nesting; AUnit; grammar docs."
    status: completed
  - id: "8"
    content: "8. DA Snapshot/Restore/Intersect API."
    status: completed
  - id: "9"
    content: "9. Semantics: boolean cond + path-sensitive DA join; AUnit; semantics.md."
    status: completed
  - id: "10"
    content: "10. LIR If_I32/Else/End_If opcodes 24-26; AUnit."
    status: completed
  - id: "11"
    content: "11. IR lower if/elsif (nested); docs."
    status: completed
  - id: "12"
    content: "12. Backend map to Wasm if/else/end; AUnit."
    status: completed
  - id: "13"
    content: "13. Samples + docs + TextMate."
    status: completed
  - id: "14"
    content: "14. Mark roadmap step 13 Done."
    status: completed
  - id: "15"
    content: "15. Tests + quality gates: run-tests.ps1; check-encoding.ps1 (mojibake); coverage.ps1 (stmt>=95% decision>=93% fun_call>=95%); metrics.ps1 (CC<=10); crap.ps1 (CRAP<=30)."
    status: completed
  - id: "16"
    content: "16. Push and open PR closing #<n> only if step 15 gates passed."
    status: completed
isProject: false
---

# If / then / elsif / else statements (roadmap 1.002 step 13)

#55 — [if / then / elsif / else statements (roadmap 1.002 step 13)](https://github.com/sanelli/lovelace/issues/55)

Branch: `feature/55-if-then-elsif-else` (from `main` via `gh issue develop`).

Plan file: [`.cursor/plans/055-if-then-elsif-else.plan.md`](055-if-then-elsif-else.plan.md)

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step 13 (extend with `elsif` + statement bodies). Also amend § Macro step 16 **Bodies** so later loop work matches the same body rule.

**Done:** issue #55, linked branch `feature/55-if-then-elsif-else`, this plan file, roadmap step 13/16 wording lock-in.

**How to execute:** one numbered step per invocation (or an explicit consecutive range). Do not skip the envelope (1–3) or the closing tests/PR. After each Ada edit: `alr exec -- gnatformat` on touched files; build/run the relevant test crate before moving on.

## Locked decisions

### Syntax (statement form only — step 14 expressions out of scope)

```
if_statement =
    "if" expression "then" statement
    { "elsif" expression "then" statement }
    [ "else" statement ] ;
```

| Topic | Decision |
| --- | --- |
| Spelling | **`elsif`** (Ada / `#elsif`), not `elif` |
| `else` | **Optional** |
| Arm body | Any **`statement`** (call, assignment, nested `using`/`declare`/`begin`/`end` block, or nested `if`) |
| Semicolons | Each arm body **is** a statement and **must** end with `;` (same as every other statement). That `;` is required even immediately before `elsif` / `else` |
| Terminator | **No `end if`**. The `if` statement ends when the last arm’s statement is consumed; after each arm, peek for `elsif` / `else` to continue the chain |
| Nesting | An `else` / `elsif` binds to the **closest** open `if` / `elsif` (classic dangling-else / continued-if parse) |
| Condition | Must type-check as **`boolean`** via the step 6 type system (same assignability as elsewhere) |
| Keywords | Add **`if`** and **`elsif`** to `Keyword_Subtype`. Reuse existing **`then`** / **`else`** (already used for `and then` / `or else`; statement vs expression contexts are disjoint) |

Examples:

```love
if Flag then
  X := 1;
elsif Other then
  begin
    Y := 2;
  end;
else
  Z := 3;

if A then
  if B then
    X := 1;
  else
    X := 2;
```

### Definite assignment (extend step 6 API — no parallel checker)

Current tracker is straight-line only ([`lovelace-compiler-semantics-definite_assignment.ads`](../../lovelace/compiler/src/lovelace-compiler-semantics-definite_assignment.ads)). Extend with snapshot / restore / intersect:

| Rule | Decision |
| --- | --- |
| Entry to each arm | Arms start from the **same** pre-`if` assigned set (sibling arms do not see each other’s writes) |
| Use inside an arm | Sees pre-`if` + assignments earlier **in that arm** only |
| After the `if` | A name is assigned iff it is assigned on **every completing branch** |
| Completing branches | `then` + each `elsif` + `else` when present. **Missing `else`** = an implicit empty branch that leaves the pre-`if` set unchanged → assignment only in `then`/`elsif` does **not** make the name assigned afterward |
| Nested `if` | Apply the same join recursively; outer join uses the nested statement’s post-state |

Join formula: snapshot `Pre`; for each arm restore `Pre`, analyze, snapshot `Post_k`; if no `else`, treat `Pre` as an extra post; set tracker to **bitwise AND** of all posts.

Document this as the concrete “path-sensitivity” table in [`docs/semantics.md`](../../docs/semantics.md) (roadmap step 13 previously pointed at a table that was only sketched in step 6).

### AST

Extend [`Statement_Kind`](../../lovelace/compiler/src/lovelace-compiler-ast.ads) with `If_Statement`:

- Condition expression
- Then body (`Statement`)
- Ordered list of `elsif` arms (condition + body)
- Optional else body (`Statement` option)

Factories + free; keep CC ≤ 10 with helpers.

### LIR / IR / Wasm

Do **not** reuse short-circuit `And_Then_I32` / `Or_Else_I32` / `End_Short_Circuit` (expression stack protocol).

New nullary LIR opcodes (next free codes after 23):

| Opcode | Role |
| --- | --- |
| `If_I32` (24) | Condition already on stack; following instructions are the then body until `Else` or `End_If` |
| `Else` (25) | Starts the else body (used for missing-then skip and for nested elsif lowering) |
| `End_If` (26) | Closes the structured `if` |

**Elsif lowering:** nest as `if C1 then S1 else (if C2 then S2 else S3 end) end` — IR emits nested `If_I32` / `Else` / `End_If`; no flat multi-way LIR form.

**Optional else:** still emit `Else` + empty else body when needed so Wasm `if`/`else`/`end` matches backend helpers already used for spaceship / short-circuit (`If_Empty` / `If_I32` / `Else_Op` / `End_Op` in [`lovelace-compiler-backend-model.ads`](../../lovelace/compiler/src/lovelace-compiler-backend-model.ads)). Prefer mapping LIR `If_I32`→`If_I32` (condition on stack), LIR `Else`→`Else_Op`, LIR `End_If`→`End_Op`.

Bump LIR codec / text / binary tables; version rules unchanged unless an existing rule requires a bump when adding opcodes.

### Roadmap amendment (step 16 — wording only in this issue)

In § Macro step 16:

- Loop body is a **`statement`** (single statement **or** `using`/`declare`/`begin`/`end` block statement), same rule as `if` arms
- Shapes table uses e.g. `while EXPRESSION STATEMENT` (not only `begin`…`end`)
- DA / condition / `for` semantics unchanged; loop **implementation** stays Not started

### Samples / docs / TextMate

- Grow [`samples/io`](../../samples/io) (or another of the four locked sets) with nested `if`/`elsif`/`else`, block arm, and a DA-relevant pattern that still typechecks/runs
- Docs: grammar, parser, tokenizer, semantics (DA table), ir-generator, lir, codegen, diagnostics as touched
- TextMate Love grammar: statement `if` / `elsif` (distinct from `#if` / `#elsif` directives)

### Out of scope

- Step **14** `if` expressions
- Loops (step **16** implementation) — only the **roadmap wording** for loop bodies changes here
- `end if`

```mermaid
flowchart TD
  tok[Tokenizer if elsif]
  parse[Parse if chain]
  da[DA fork join AND]
  tc[Typecheck boolean cond]
  ir[IR nest If Else End_If]
  be[Backend Wasm if else end]
  tok --> parse --> da
  parse --> tc
  da --> ir --> be
  tc --> ir
```

---

## Implementation todos

### Envelope

1. **Create GitHub issue** — `if` / `then` / `elsif` / `else` statements (roadmap 1.002 step 13) + lock step 16 single-statement loop bodies; body summarizes locked decisions; record `<n>`.
2. **Sync main; branch** — `gh issue develop <n> --name feature/<n>-if-then-elsif-else --checkout --base main`.
3. **Save plan** — `.cursor/plans/<nnn>-if-then-elsif-else.plan.md` with `#<n>`.

### Roadmap lock-in

4. **Update 1.002 roadmap** — step 13 syntax (`elsif`, optional else, statement bodies + `;`, no `end if`, nesting); step 16 bodies may be a single statement; mark step 13 In progress with issue link when work starts.

### Frontend

5. **Tokens** — Keywords `if`, `elsif`; AUnit; [`token-grammar.md`](../../docs/token-grammar.md) / [`tokenizer.md`](../../docs/tokenizer.md).
6. **AST** — `Statement_Kind.If_Statement` + elsif list + optional else; constructors/free; gnatformat.
7. **Parser** — In `Parse_Statement`, lead with `if` … `then` statement, loop `elsif` … `then` statement, optional `else` statement; peek-based chain continuation; nesting tests (else binds innermost); AUnit; [`compilation-unit-grammar.md`](../../docs/compilation-unit-grammar.md) / [`parser.md`](../../docs/parser.md).

### Semantics

8. **DA API** — `Snapshot` / `Restore` / `Intersect` (or equivalent) on `Definite_Assignment.Tracker`; keep straight-line callers working.
9. **Semantics walk** — Analyze `If_Statement`: boolean condition via typecheck API; per-arm analyze from pre-state; join with implicit empty else when absent; AUnit for assign-all-arms / assign-one-arm / use-after-if / use-in-sibling-arm; update [`semantics.md`](../../docs/semantics.md) path-sensitivity table.

### Lowering

10. **LIR opcodes 24–26** — `If_I32` / `Else` / `End_If`; text/binary/codec AUnit; [`lir.md`](../../docs/lir.md).
11. **IR** — `Lower_Statement` for `If_Statement`; nest elsif as else-of-if; [`ir-generator.md`](../../docs/ir-generator.md).
12. **Backend** — Map to existing `If_I32` / `Else_Op` / `End_Op`; WAT/WASM AUnit.

### Close-out

13. **Samples + docs + TextMate** — io (or locked set) smoke; TextMate Love; remaining docs.
14. **Mark step 13 Done** in roadmap (step 16 body wording already locked; step 16 status stays Not started).
15. **Tests + quality gates (N−1)** — `scripts/run-tests.ps1` green, then host quality scripts without `-SkipGates` (exit 0 each):
    1. `pwsh scripts/check-encoding.ps1` — **mojibake / encoding** (ASCII Ada comments: `...`, `->`, `>=`)
    2. `pwsh scripts/coverage.ps1` — statement ≥ 95%, decision ≥ 93%, fun_call ≥ 95%
    3. `pwsh scripts/metrics.ps1` — cyclomatic ≤ 10, essential ≤ 10, nesting ≤ 4
    4. `pwsh scripts/crap.ps1` — CRAP ≤ 30 per joined unit
16. **Push + PR** — Close `#<n>` **only if** step 15 passed.
