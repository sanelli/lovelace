---
name: multi-assignment
overview: "Implement roadmap 1.002 macro step 18 — parallel LHS/RHS lists on `:=` as sugar for sequential single assignments, with LV00037 on arity mismatch."
todos:
  - id: "1"
    content: "1. Create GitHub issue (roadmap 1.002 step 18 multi-assignment); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-multi-assignment --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-multi-assignment.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Update 1.002 roadmap step 18: lock LV00037, parallel AST lists, sequential pairs; mark In progress."
    status: completed
  - id: "5"
    content: "5. AST: Assignment Targets + Values sequences; migrate call sites; gnatformat."
    status: completed
  - id: "6"
    content: "6. Parser: multi LHS/RHS; LV00037 on arity mismatch; AUnit."
    status: completed
  - id: "7"
    content: "7. Diagnostics: wire LV00037 (error_codes, reporting, docs, AUnit label)."
    status: completed
  - id: "8"
    content: "8. Semantics: analyze pairs in order; AUnit; semantics.md."
    status: completed
  - id: "9"
    content: "9. IR: lower pairs in order; AUnit."
    status: completed
  - id: "10"
    content: "10. Docs + TextMate + Io sample multi-assign (integration stdout if needed)."
    status: completed
  - id: "11"
    content: "11. Mark roadmap step 18 Done."
    status: completed
  - id: "12"
    content: "12. Quality gates: run-tests.ps1; coverage; metrics; crap; check-encoding last."
    status: completed
  - id: "13"
    content: "13. Push and open PR closing #<n> only if gates passed."
    status: completed
isProject: false
---
# Multi-assignment (roadmap 1.002 step 18)

Issue: [#63](https://github.com/sanelli/lovelace/issues/63). Branch: `feature/63-multi-assignment` from `main` via `gh issue develop` (PR #62 / step 16–17 already merged).

Plan file: [`.cursor/plans/063-multi-assignment.plan.md`](063-multi-assignment.plan.md).

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step **18**.

**How to execute:** one numbered step per invocation (or an explicit consecutive range). After each Ada edit: `alr exec -- gnatformat` on touched files; build/run the relevant test crate before moving on.

---

## Locked decisions (step 18)

```text
LHS₁, LHS₂, … , LHSₙ := RHS₁, RHS₂, … , RHSₙ ;
```

| Topic | Decision |
| --- | --- |
| Arity | **n ≥ 1**; n = 1 is today’s form. Empty LHS (bare `:= E;`) stays illegal — that is step **20** |
| Semantics | Exactly `LHS₁ := RHS₁; … ; LHSₙ := RHSₙ;` **in order** (each RHS analyzed/lowered against its LHS before the next pair). Not “evaluate all RHS then store” |
| Arity mismatch | Parse error **`Assignment_Arity_Mismatch` (`LV00037`)** when LHS count ≠ RHS count |
| LHS shape | Identifier locals/parameters only (indexed arrays → step **23**). Duplicate LHS names **allowed** (sequential sugar) |
| AST | One `Assignment` statement with parallel **Targets** (name + span + filename) and **Values** (`Expression_Sequence`); lengths equal and ≥ 1 after a successful parse |
| Out of scope | Tuple types; multi-value function returns (step **21**); bare result `:= E;` (step **20**) |

```mermaid
flowchart LR
  parse["Parse LHS list := RHS list"]
  arity{"counts equal?"}
  ast["Assignment Targets + Values"]
  sem["For i: typecheck RHSi vs LHSi; DA mark"]
  ir["For i: lower RHSi; Local_Set"]
  parse --> arity
  arity -->|no| lv37["LV00037"]
  arity -->|yes| ast --> sem --> ir
```

### Touch points

- Parser: [`Parse_Assignment_Statement`](../../lovelace/compiler/src/lovelace-compiler-parser.adb) — today one ident + `:=` + expr; collect comma-separated idents until `:=`, then comma-separated expressions until `;`
- AST: [`Assignment_Statement`](../../lovelace/compiler/src/lovelace-compiler-ast.ads) — replace single `Target_Name` / `Value` with target sequence + `Expression_Sequence`
- Semantics: [`Analyze_Assignment`](../../lovelace/compiler/src/lovelace-compiler-semantics.adb) — loop pairs; reuse `Check_Assignable` / DA / unused store notes
- IR: [`Lower_Statement` Assignment arm](../../lovelace/compiler/src/lovelace-compiler-ir_generator.adb) — loop pairs; same `Local_Set` path
- Diagnostics: wire `LV00037` through error_codes / reporting / [`docs/diagnostics.md`](../../docs/diagnostics.md)
- Grammar / docs / TextMate examples; grow [`samples/io/Io.love`](../../samples/io/Io.love) with one multi-assign (update integration expected stdout if the printed value changes)

---

## Implementation todos

### Envelope

1. **Create GitHub issue** — title/body for roadmap 1.002 step 18 multi-assignment; record `<n>`. ✅ #63
2. **Sync main; branch** — `gh issue develop 63 --name feature/63-multi-assignment --checkout --base main`. ✅
3. **Save plan** — `.cursor/plans/063-multi-assignment.plan.md` with `#63`. ✅

### Roadmap lock-in

4. **Update 1.002 roadmap step 18** — lock `LV00037` / `Assignment_Arity_Mismatch`, AST parallel lists, sequential pair semantics, duplicate-LHS allowed; mark **In progress** with `#63`.

### Frontend

5. **AST** — `Assignment_Statement` with target list + value list; constructors/accessors; migrate all `Target_Name` / single-`Value` call sites (parser tests, IR tests, semantics); gnatformat.
6. **Parser** — multi LHS / multi RHS; arity mismatch → `LV00037`; n = 1 unchanged; reject bare `:=`; AUnit (match, mismatch, n = 1).
7. **Diagnostics** — `LV00037` in error_codes, reporting map, diagnostics.md, AUnit label test.

### Semantics / IR

8. **Semantics** — analyze pairs in order (type + DA + unused); AUnit for multi-assign types/DA and arity already caught at parse; update [`semantics.md`](../../docs/semantics.md).
9. **IR + backend** — lower pairs in order (no new opcodes); AUnit that `A, B := 1, 2` emits two const + two `Local_Set` sequences.

### Docs / samples

10. **Docs + TextMate + sample** — [`compilation-unit-grammar.md`](../../docs/compilation-unit-grammar.md) `assignment_statement`; parser.md; samples.md; TextMate fixture if useful; Io multi-assign + integration stdout if needed.

### Close-out

11. **Mark roadmap step 18 Done**.
12. **Tests + quality gates (N−1)** — `scripts/run-tests.ps1` green, then host quality scripts without `-SkipGates` (exit 0 each), **encoding last**:
    1. `pwsh scripts/coverage.ps1` — stmt ≥95%, decision ≥93%, fun_call ≥95%; zero gnatcov dotted-name instrument warnings
    2. `pwsh scripts/metrics.ps1` — CC/essential ≤10, nesting ≤4
    3. `pwsh scripts/crap.ps1` — CRAP ≤30
    4. `pwsh scripts/check-encoding.ps1` — mojibake / encoding (**last**, after code/gate fixes)
13. **Push + PR** closing `#63` only if gates passed.
