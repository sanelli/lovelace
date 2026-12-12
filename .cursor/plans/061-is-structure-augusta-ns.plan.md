---
name: is structure and Augusta ns trim
overview: "Implement roadmap 1.002 macro steps 16–17 — Ada-like `is` introducers (program/module/procedure + cheap function header), program-local subroutines with declare isolation / export rejection / hard no-shadowing, then the small Augusta namespace trim (`augusta.std.*` → `std.*`) in the same rewrite pass."
todos:
  - id: "1"
    content: "1. Create GitHub issue (steps 16–17: is structure + Augusta ns trim); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-is-structure-augusta-ns --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-is-structure-augusta-ns.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Update 1.002 roadmap steps 16–17: lock LV00036, function single-returns parse, no-shadow LV00011, std.* names; mark In progress."
    status: completed
  - id: "5"
    content: "5. Keywords is / function / returns; tokenizer AUnit; token docs; TextMate."
    status: completed
  - id: "6"
    content: "6. AST: subroutine Statement body; function expression body + Return_Type; multi-subroutine programs."
    status: completed
  - id: "7"
    content: "7. Parser: program/module NAME is; reject old ; headers; AUnit."
    status: completed
  - id: "8"
    content: "8. Parser: procedure is STATEMENT; program-local section; export -> LV00036; AUnit."
    status: completed
  - id: "9"
    content: "9. Parser: function returns TYPE is EXPRESSION; intrinsic/native headers; AUnit (no samples)."
    status: completed
  - id: "10"
    content: "10. No-shadowing: keep parser Scope Name_Clash; extend AUnit for program-local / nested declare."
    status: completed
  - id: "11"
    content: "11. Semantics: statement bodies; function expr vs Return_Type; declare isolation; docs."
    status: completed
  - id: "12"
    content: "12. IR/backend: lower statement bodies; no function call ABI yet; AUnit."
    status: completed
  - id: "13"
    content: "13. Step 17: rename Augusta modules augusta.std.* → std.*; intrinsic keys; reject old names."
    status: completed
  - id: "14"
    content: "14. Docs + TextMate + rewrite all .love/test strings (is forms + std.*); sample with program-local proc."
    status: completed
  - id: "15"
    content: "15. Mark roadmap steps 16 and 17 Done."
    status: pending
  - id: "16"
    content: "16. Quality gates: run-tests.ps1; coverage; metrics; crap; check-encoding last."
    status: pending
  - id: "17"
    content: "17. Push and open PR closing #61 only if gates passed."
    status: pending
isProject: false
---
# `is` structure + Augusta namespace trim (roadmap 1.002 steps 16–17)

#61 — [is structure + Augusta namespace trim (roadmap 1.002 steps 16–17)](https://github.com/sanelli/lovelace/issues/61)

Branch: `feature/61-is-structure-augusta-ns` (from `main` via `gh issue develop`).

Plan file: [`.cursor/plans/061-is-structure-augusta-ns.plan.md`](061-is-structure-augusta-ns.plan.md)

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) §§ Macro steps **16** and **17**.

**Done:** issue #61, linked branch `feature/61-is-structure-augusta-ns`, this plan file; roadmap steps 16–17 locked and marked In progress; steps 1–14 (through Augusta `std.*` trim + mass `is` / docs rewrite).

**How to execute:** one numbered step per invocation (or an explicit consecutive range). After each Ada edit: `alr exec -- gnatformat` on touched files; build/run the relevant test crate before moving on.

Step **17** is intentionally in this same issue/PR: it is a small rename/clean-break that overlaps the mass `.love` / test / docs rewrite already required by step 16.

---

## Step 16 — Locked decisions

### Target shapes (clean break — old forms deleted)

```text
{ using_declaration }
program NAME is
  { program_local_subroutine }   -- optional; not exportable
  [ declare { variable_declaration } ]
  begin
    { statement }
  end.

module NAME is
  { module_declaration }
end.

[ export ] procedure NAME ( … ) is STATEMENT ;

[ export ] function NAME ( … ) returns TYPE is EXPRESSION ;   -- single returns only in this step

-- @intrinsic / @native: signature only — NO `is` / body (same as today)
[ export ] @intrinsic procedure NAME ( … ) ;
[ export ] @native("…","…") procedure NAME ( … ) ;
[ export ] @intrinsic function NAME ( … ) returns TYPE ;
[ export ] @native("…","…") function NAME ( … ) returns TYPE ;
```

| Topic | Decision |
| --- | --- |
| Keyword | **`is`** reserved (tokenizer). Also land **`function`** and **`returns`** keywords so the function header is in the same clean-break grammar change |
| Ordinary procedure body | **Any `statement`** after **`is`** (call, assignment, `if`, or nested `using`/`declare`/`begin`/`end` block statement). Trailing `;` terminates the procedure declaration |
| Ordinary function body (this step) | Parse + AST + typecheck **`returns TYPE is EXPRESSION;`** (single return type only). Multi-`returns (T1,…)` and call-as-expression / ABI → step **21**. Value-yielding block bodies → step **20**/**21**. No function call samples until 21 (calls are still statement-only) |
| `@intrinsic` / `@native` | **Signature only** — **must not** have `is BODY`. Form ends at `);` / `returns TYPE;` like today. Empty AST body; reject `is` / statement / expression after these headers (parse error). Same rule for both procedures and functions |
| Program body | Optional unnamed section of program-local procedures → optional `declare` → mandatory `begin`…`end.` File-leading `using` stay before `program` |
| Program-local subroutines | Visible only inside that program. **`export` → error `Export_On_Program_Local` (`LV00036`)**. They **must not** see program `declare` locals (separate subroutine scopes; keep locals only on the entrypoint body block) |
| Module | `module NAME is … end.` — reject `module NAME;` |
| Nested scopes | Nested block **includes parent** (inward); **no shadowing** — see below |
| Clean break | Delete acceptance of `program NAME;` / `module NAME;` / ordinary `procedure …;` + mandatory `begin`…`end` body. Update all `.love`, Augusta, TextMate, samples, tests, docs |

### No shadowing (hard error — user lock)

Shadowing a name from an enclosing scope is **illegal**. Emit **`Name_Clash` (`LV00011`)** — do not allow innermost-wins for language bindings.

Applies to (reuse existing parser scope stack in [`lovelace-compiler-parser.adb`](../../lovelace/compiler/src/lovelace-compiler-parser.adb)):

- Nested `declare` locals vs enclosing locals / parameters / usings / unit name / subroutine names
- Nested block `using` vs enclosing bindings
- Program-local procedure parameters and their nested bodies vs names already bound in that procedure
- Sibling scopes may reuse names after pop (unchanged)

**Do not** weaken this. Keep language enforcement in the **parser** scope stack (`Scope_Is_Bound` → `Name_Clash`). Semantics `Environment` may keep innermost-wins lookup for its own tests, but **must not** be the place that “allows” shadowing of Lovelace source names.

AUnit must cover: nested `declare X` when outer has `X`; nested `using M` when outer bound `M`; program-local procedure that redeclares a name already in its parameter list / own nested block shadow.

### Procedure body AST / lowering

Today [`Create_Subroutine`](../../lovelace/compiler/src/lovelace-compiler-ast.ads) takes `The_Body : Block`. Change to store a **`Statement` body** for ordinary procedures (intrinsic/native stay empty).

- IR / semantics: walk `Get_Body_Statement`; if `Nested_Block`, reuse existing block local-flattening; otherwise treat as a single-statement body (no extra locals).
- Program entrypoint remains a synthetic subroutine whose body is the program’s outer `begin`…`end` block wrapped as a nested-block statement **or** keep a dedicated program `Block` field — prefer **one representation**: entrypoint body = the outer block as a `Nested_Block` statement (or keep `Block` only for the program outer block if cheaper; do not invent a second parallel scope model).

Concrete choice: **Subroutine body = `Statement`**. Program parse builds the outer block, then wraps it as the entrypoint’s single `Nested_Block` statement so IR flattening stays one path.

### Program-local section + declare isolation

```mermaid
flowchart TD
  usings[File_leading_usings]
  prog["program NAME is"]
  locals[Program_local_procedures]
  decl[Optional_program_declare]
  body[begin_statements_end]
  usings --> prog --> locals --> decl --> body
```

- Parser: after `program NAME is`, while next token is `procedure` / `export` / `@…`, parse program-local procedures into the unit’s subroutine list; then optional `declare` + `begin`…`end.` for the entrypoint body only.
- `export` on a program-local → **`LV00036`** at parse (do not reuse `LV00018` Not_Exported).
- Semantics: each program-local is `Analyze_Subroutine` with its own params/body; program declare locals live only on the entrypoint block — isolation is automatic if they are never bound into a shared unit scope.
- Program-locals are **not** exportable and not visible to other compilation units (same as non-exported module procs for cross-unit; within the program they are resolvable for qualified calls if the language requires `ProgramName.Proc` — match current qualified-call rules; if today’s program has no nested procs, lock: calls use `ProgramName.LocalProc(...)` with the program unit name as the module segment).

### Function parse (cheap header in this step)

- Keywords: `function`, `returns`
- Ordinary: `[export] function NAME ( … ) returns type_name is expression ;`
- `@intrinsic` / `@native`: `[export] [@intrinsic|@native(…)] function NAME ( … ) returns type_name ;` — **no `is`**, no expression body (same as intrinsic/native procedures)
- AST: set `Return_Type`; store expression body only for ordinary functions. Intrinsic/native keep empty body.
- Semantics: typecheck expression assignable to `Return_Type` (ordinary only); DA as expression use of params.
- **Out of this step:** expression-position calls, multi-value `returns (…)`, samples that call functions, multi-return ABI.

### Diagnostics (step 16)

| Code | Name | Use |
| --- | --- | --- |
| `LV00011` | Name_Clash | Shadowing / duplicate bindings (existing; extend coverage for program-locals) |
| `LV00036` | Export_On_Program_Local | `export` on a program-local subroutine |
| Existing parse errors | Unexpected_Token / etc. | Old `program NAME;` / `module NAME;` / `procedure …;` without `is` |

Wire `error_codes`, reporting map, [`docs/diagnostics.md`](../../docs/diagnostics.md), AUnit label test.

---

## Step 17 — Augusta namespaces without `augusta.` prefix

**Goal:** Drop the leading **`augusta.`** segment from Augusta **module names** (`augusta.std.io` → **`std.io`**, future `augusta.std.random` → **`std.random`**, …). **Clean break** — no dual-accept of old `augusta.std.*` names.

### Locked

| Topic | Decision |
| --- | --- |
| Module name | Every Augusta unit’s `module … is` name loses the `augusta.` prefix |
| On-disk root | Stay under [`augusta/lovelace/`](../../augusta/lovelace/) (same search root / `AUGUSTA_HOME`) |
| Filename | Rename to match the new module name so [`LV00009`](../../docs/diagnostics.md) still holds: `augusta.std.io.love` → **`std.io.love`**. Do **not** invent nested `augusta/std/io.love` layout |
| Usings / calls | `using std.io;` / `std.io.print(...)` everywhere (samples, tests, docs, TextMate fixtures) |
| Intrinsics | Closed `@intrinsic` table keys use the new module name (`std.io` + `print` + …) — update Intrinsics / IR / codegen docs |
| Docs | [`augusta.md`](../../docs/augusta.md), [`cli.md`](../../docs/cli.md) search examples, [`codegen.md`](../../docs/codegen.md), [`ir-generator.md`](../../docs/ir-generator.md), roadmap intro wording already anticipates this |
| Clean break | Reject / fail resolution for `using augusta.std.io;` and old qualified calls — no alias shim |

Do this rename in the **same mass rewrite** as the step 16 `… is` forms so every `.love` / embedded test string is touched once.

---

## Mass source rewrite (steps 16 + 17 together)

Every embedded test string and on-disk `.love` must use:

1. New `… is` headers / procedure bodies
2. `std.io` (not `augusta.std.io`) for Augusta

High-density touch list:

- Samples under `samples/` (four locked sets)
- Augusta: rename [`augusta/lovelace/augusta.std.io.love`](../../augusta/lovelace/augusta.std.io.love) → `std.io.love` with `module std.io is`
- TextMate fixtures (`ide/textmate/fixtures/love/`)
- Compiler tests: `lovelace-compiler-tests-parser/semantics/ir_generator/unit_graph/backend.adb`
- Integration / main tests: `lovelace-main-tests-compile_run.adb` and integration wiring that references Augusta basenames
- Intrinsic table + any hard-coded `"augusta.std.io"` strings in Ada

Reject old forms with AUnit: old `program/module/procedure` without `is`; old `augusta.std.io` using/call/module name (at least one each).

Grow one of the four sample sets with a program-local procedure (no export; cannot touch program declare).

---

## Out of scope

- Multi-assignment (step **18**)
- Loop statements (step **19**) — body rule already locked as single statement
- Value-yielding blocks/loops (step **20**)
- Full functions productization / call expressions / multi-returns (step **21**)
- Module-level variable storage (reserved; do not invent conflicting rules)
- Nested-directory Augusta layout (`augusta/std/io.love`) — not part of this trim

---

## Implementation todos

### Envelope

1. **Create GitHub issue** — done (#61).
2. **Sync main; branch** — done (`feature/61-is-structure-augusta-ns`).
3. **Save plan** — done (this file).

### Roadmap lock-in

4. **Update 1.002 roadmap** — step 16: lock `LV00036`, single-`returns` function parse, procedure body = statement, no-shadowing → `LV00011`, `@intrinsic`/`@native` signature-only; step 17: lock `std.*` names + `std.io.love` basename under `augusta/lovelace/`; mark both In progress with #61.

### Frontend (step 16)

5. **Tokens** — Keywords `is`, `function`, `returns`; AUnit; [`token-grammar.md`](../../docs/token-grammar.md) / [`tokenizer.md`](../../docs/tokenizer.md); TextMate control-keyword regex.
6. **AST** — Subroutine body as `Statement` (empty for intrinsic/native); optional expression-body path for functions + non-unit `Return_Type`; program units may carry multiple subroutines + entrypoint; gnatformat.
7. **Parser — units** — `program NAME is` …; `module NAME is` … `end.`; reject old `;` headers; AUnit.
8. **Parser — procedures** — ordinary `procedure … is STATEMENT ;`; `@intrinsic`/`@native` signature-only (no `is`); program-local section before declare/begin; `export` on program-local → `LV00036`; AUnit (incl. reject intrinsic/native with `is BODY`).
9. **Parser — functions** — ordinary `function … returns TYPE is EXPRESSION ;`; `@intrinsic`/`@native` signature-only `returns TYPE ;` (no `is`); AUnit parse shapes; keep out of samples.
10. **No-shadowing** — Reuse parser `Scope_*`; extend tests for program-local nested shadow and confirm existing nested-declare shadow still `LV00011`; docs emphasize hard error.

### Semantics / IR / backend (step 16)

11. **Semantics** — Analyze statement-shaped procedure bodies; analyze function expression bodies vs `Return_Type`; ensure program-local ↔ program-declare isolation; AUnit; [`semantics.md`](../../docs/semantics.md) scopes section.
12. **IR + backend** — Lower statement bodies (nested block vs single statement); entrypoint unchanged aside from wrapper; no valued call ABI for functions yet; AUnit as needed.

### Step 17 + shared rewrite

13. **Augusta namespace trim** — Rename module/file to `std.io`; update intrinsic keys; scrub `augusta.std.*` from Ada tests, samples, fixtures, docs; AUnit that old names fail.
14. **Docs + TextMate + rewrite** — Grammar/parser/diagnostics/augusta/cli/codegen/ir-generator; TextMate Love grammar + fixtures; all `.love` / test strings to `… is` **and** `std.*`; sample with program-local proc.

### Close-out

15. **Mark roadmap steps 16 and 17 Done** when complete.
16. **Tests + quality gates (N−1)** — `scripts/run-tests.ps1` green, then host quality scripts without `-SkipGates` (exit 0 each), **encoding last**:
    1. `pwsh scripts/coverage.ps1` — stmt ≥95%, decision ≥93%, fun_call ≥95%; zero gnatcov dotted-name instrument warnings
    2. `pwsh scripts/metrics.ps1` — CC/essential ≤10, nesting ≤4
    3. `pwsh scripts/crap.ps1` — CRAP ≤30
    4. `pwsh scripts/check-encoding.ps1` — mojibake / encoding (**last**, after code/gate fixes)
17. **Push + PR** closing #61 only if gates passed.
