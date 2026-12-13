---
name: value-yielding-blocks-loops
overview: "Implement roadmap 1.002 macro step 20 — value-yielding blocks and step-19 loops with bare := result assignment (single and multi), Tuple_Class, hidden result temps, and warnings for statement-context dropped results and forever+result."
todos:
  - id: "1"
    content: "1. Create GitHub issue (roadmap 1.002 step 20 value-yielding blocks/loops); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-value-yielding-blocks-loops --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-value-yielding-blocks-loops.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Update 1.002 step 20: lock tuple/LV/warnings (incl. unused dropped results); mark In progress."
    status: completed
  - id: "5"
    content: "5. Error codes LV00038–LV00041 + reporting / --no-warnings; AUnit."
    status: completed
  - id: "6"
    content: "6. AST: Result_Assignment, Block_Expression, Loop_Expression; AUnit; gnatformat."
    status: completed
  - id: "7"
    content: "7. Types: Tuple_Class + Check_Assignable/Check_Join; AUnit."
    status: completed
  - id: "8"
    content: "8. Parser: result assignment + block/loop expressions; AUnit; grammar docs."
    status: completed
  - id: "9"
    content: "9. Semantics + DA + Unused_Result / Forever_With_Result; AUnit; semantics.md."
    status: completed
  - id: "10"
    content: "10. IR: result temps, stores, expression loads / statement drop; AUnit."
    status: completed
  - id: "11"
    content: "11. Backend confirm / gap-fill AUnit."
    status: completed
  - id: "12"
    content: "12. Docs + TextMate + sample; 2.001 cross-ref tidy."
    status: completed
  - id: "13"
    content: "13. Mark roadmap step 20 Done."
    status: completed
  - id: "14"
    content: "14. Quality gates: run-tests; coverage; metrics; crap; check-encoding last."
    status: completed
  - id: "15"
    content: "15. Push and open PR closing #<n> only if gates passed."
    status: completed
isProject: false
---
# Value-yielding blocks and loops (roadmap 1.002 step 20)

Issue: [#67](https://github.com/sanelli/lovelace/issues/67). Branch: `feature/67-value-yielding-blocks-loops` from `main` via `gh issue develop`.

Plan file: [`.cursor/plans/067-value-yielding-blocks-loops.plan.md`](067-value-yielding-blocks-loops.plan.md).

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step **20**.

**How to execute:** one numbered step per invocation (or an explicit consecutive range). After each Ada edit: `gnatformat` on touched files only; no dotted `Peek().Field` / dotted callees (gnatcov). Prefer `case Ok is` over `if not Ok` for new failure branches (coverage). Build/run the relevant test crate before moving on.

---

## Locked decisions

### Syntax

```text
result_assignment_statement =
    ":=" , expression , { "," , expression } , ";" ;
(* n ≥ 1 RHS; no LHS — writes hidden result temporary/ies *)

block_expression = block ;   (* same using/declare/begin/end as today; no trailing ";" *)

(* step 19 loop productions reused as expressions when ≥1 result_assignment appears in the construct *)
while_expression        = "while" , expression , "do" , statement ;
for_expression          = "for" , identifier , "between" , additive_expression , "and" , additive_expression ,
                          [ "with" , "step" , additive_expression ] , statement ;
do_while_expression     = "do" , statement , "while" , expression , ";" ;
repeat_until_expression = "repeat" , statement , "until" , expression , ";" ;
forever_expression      = "forever" , statement ;

expression = if_expression | block_expression | loop_expression | disjunction_expression ;
(* loop_expression = while_expression | for_expression | do_while_expression | repeat_until_expression | forever_expression *)
```

| Topic | Decision |
| --- | --- |
| Statement vs expression | **Context-driven** (same as `if`): `Parse_Statement` owns leading `using`/`declare`/`begin` / loop keywords as **statements**; `Parse_Expression` owns the same lead-ins as **expressions**. No trailing-`;` disambiguator for blocks beyond today’s `block_statement = block , ";"` |
| Bare `:=` | Legal **only** inside a nested block or loop body (statement or expression form). Illegal at procedure / program body top level → **`Illegal_Result_Assignment`** (`LV00038`, error) |
| Single / multi | `:= E;` and `:= E₁, …, Eₙ;` (**n ≥ 2**) both in this step |
| Ordinary assignment | Unchanged: ≥1 identifier LHS (`Starts_Assignment`). Leading `:=` → `Starts_Result_Assignment` |
| Out of scope | Functions / `returns` (step **21**); program `returns` (step **28**); `break`/`continue`; exotic 2.001 block forms |

Examples:

```love
X := begin declare T : integer; begin T := 1; := T + 1; end;
A, B := begin := 1, 2; end;
Y := while F do begin := Y + 1; F := false; end;
begin := 42; end;   { statement: typed, value dropped → warning }
forever begin := 1; end;   { forever+result warning; as statement also unused-result }
```

### AST

- New **`Statement_Kind.Result_Assignment`**: `Values : Expression_Sequence` only (n ≥ 1). Do **not** overload `Assignment` with empty `Targets`.
- New **`Expression_Kind.Block_Expression`**: holds `Block` (same `Block_Data` as nested statements).
- New **`Expression_Kind.Loop_Expression`**: holds the same `Loop_Data` payload as `Loop_Statement` (reuse `Loop_Kind` + fields).
- Migrate statement/expression visitors (`unit_graph`, unused, semantics, IR) for the new kinds.

### Types (`Lovelace_Type` tuple)

Extend [lovelace-compiler-semantics-lovelace_types.ads](../../lovelace/compiler/src/lovelace-compiler-semantics-lovelace_types.ads):

- Add **`Tuple_Class`** with an ordered **`Component_Sequence`** of `Lovelace_Type` (length **n ≥ 2**). **n = 1** stays a plain scalar/boolean/float/`Integer_Literal` (no 1-tuple wrapper).
- **`Check_Assignable`**: tuple↔tuple component-wise same arity; scalar rules unchanged; arity mismatch → not assignable.
- **`Check_Join`**: extend for joining two tuples of equal arity component-wise (reuse per-component join); unequal arity → fail.
- Across bare `:=` sites in one construct: require equal arity; join each site’s RHS type-row with `Check_Join` / assignability into a running result type (scalar or tuple). Mismatch → **`Type_Mismatch`** (`LV00027`) for type; **`Result_Arity_Mismatch`** (`LV00039`, error) for arity.

**Consuming a tuple RHS in multi-assignment (locked in this step):**

- Existing sugar: `A, B := E1, E2` (n RHS expressions) unchanged.
- New: `A, B := <expr>;` where `<expr>` has **`Tuple_Class`** with **n = 2** components — unpack component-wise left-to-right (same DA/unused order as sequential pairs). Reject if LHS arity ≠ tuple arity — prefer **`Assignment_Arity_Mismatch`** (`LV00037`).

### Hidden result temporaries

- At entry to a value-yielding block/loop (expression **or** statement that contains ≥1 `Result_Assignment`): allocate **n** synthetic IR locals (`result.1` …); **default-init** (`0` / `false` / typed zeros) before the body.
- Each `:= E₁, …, Eₙ;` stores into those slots (left-to-right).
- **Expression** form: after the construct completes normally, `Local_Get` the slot(s) as the expression value (tuple → n stack values lowered like multi-assign RHS unpack at the consumer).
- **Statement** form: same stores; **do not** load results afterward (values dropped).

No new LIR opcodes — reuse `Local_*`, existing loop/block structure from step 19, and existing valued-`if` patterns only where needed.

### Definite assignment / unused (named locals)

- Nested declares/assignments inside value-yielding blocks/loops use the **same** step-6 environment / DA / unused tracker as today (Snapshot/Restore/Intersect for loops per step 19 table; nested blocks always-run).
- Result slots are compiler temps — **not** named locals; do not feed `Unused.Note_Store` as ordinary variables.

**DA escape rules:**

- **Block expression / statement:** assignments to names in outer scopes **escape** after `end` (block always runs), same as today’s nested `Nested_Block` statement.
- **Loop expression / statement:** keep step **19** escape table (`while`/`for`/`forever` → after = pre-loop; `do`/`while`/`repeat` → after = after body).

### Warnings

| Condition | Code | Severity |
| --- | --- | --- |
| Block or loop used as a **statement** contains ≥1 `Result_Assignment` (values dropped) | **`Unused_Result`** (`LV00040`) | Warning |
| **`forever`** (statement **or** expression) contains ≥1 `Result_Assignment` | **`Forever_With_Result`** (`LV00041`) | Warning |
| Both apply | Emit **both** | — |

Rationale: dropped statement-context results are unused by definition; `forever` never completes so a result assignment never yields to a consumer. Wire into `--no-warnings` / severity tables like `Unused_Assignment` (`LV00029`).

### IR / backend

```mermaid
flowchart TD
  parse["Parse Result_Assignment / Block_Expr / Loop_Expr"] --> sem["Semantics: join arity/types; DA; warnings"]
  sem --> ir["IR: alloc+init result temps; lower body; store on := ; load if expression"]
  ir --> wasm["Existing locals + step-19 structured control; no new opcodes"]
```

- Multi-value expression results: **n temps**, consumer unpack for multi-assign or later call/return (step 21).
- Statement-context with bare `:=`: still lower stores (side effects / DA preserved); omit final loads.

### Diagnostics summary

| Code | Role |
| --- | --- |
| `LV00027` | Component / site type mismatch |
| `LV00037` | Multi-assign LHS count ≠ RHS count / tuple arity |
| `LV00038` | Illegal bare `:=` outside block/loop construct |
| `LV00039` | Disagreeing bare-`:=` arities within one construct |
| `LV00040` | Warning: statement-context result dropped |
| `LV00041` | Warning: `forever` contains result assignment |

### Docs / TextMate / samples / 2.001

- Grammar: [docs/compilation-unit-grammar.md](../../docs/compilation-unit-grammar.md) — `result_assignment_statement`, `block_expression`, loop expressions under `expression`.
- Docs: [docs/semantics.md](../../docs/semantics.md), [docs/parser.md](../../docs/parser.md), [docs/ir-generator.md](../../docs/ir-generator.md); [docs/samples.md](../../docs/samples.md).
- TextMate: fixture lines in [ide/textmate/fixtures/love/surface.love](../../ide/textmate/fixtures/love/surface.love) for bare `:=` and a block/loop expression.
- Sample: small value-yielding block (and optionally loop) in [samples/io/Io.love](../../samples/io/Io.love) only if stdout expectations stay intentional.
- [docs/roadmap/2.001-roadmap-more-language-features.md](../../docs/roadmap/2.001-roadmap-more-language-features.md): confirm expression blocks are not re-invented (already points at step 20).

---

## Touch points

- AST: [`lovelace-compiler-ast.ads`](../../lovelace/compiler/src/lovelace-compiler-ast.ads) / `.adb`
- Parser: [`lovelace-compiler-parser.adb`](../../lovelace/compiler/src/lovelace-compiler-parser.adb) — `Starts_Result_Assignment`, expression lead-ins for `begin`/`declare`/`using`/loops
- Types: [`lovelace-compiler-semantics-lovelace_types.ads`](../../lovelace/compiler/src/lovelace-compiler-semantics-lovelace_types.ads), [`lovelace-compiler-semantics-typecheck.ads`](../../lovelace/compiler/src/lovelace-compiler-semantics-typecheck.ads)
- Semantics / unused / DA: [`lovelace-compiler-semantics.adb`](../../lovelace/compiler/src/lovelace-compiler-semantics.adb), error_codes + reporting mapping
- IR: [`lovelace-compiler-ir_generator.adb`](../../lovelace/compiler/src/lovelace-compiler-ir_generator.adb)
- Tests: parser / semantics / ir_generator / diagnostics AUnit; integration if sample changes
- Docs + TextMate as above

---

## Execution steps

1. Create GitHub issue (roadmap 1.002 step 20 value-yielding blocks/loops); record `<n>`.
2. Sync main; `gh issue develop <n> --name feature/<n>-value-yielding-blocks-loops --checkout --base main`.
3. Save plan as `.cursor/plans/<nnn>-value-yielding-blocks-loops.plan.md` with `#<n>`.
4. Update 1.002 step 20: lock tuple/`LV`/warnings (incl. statement-context unused result); mark **In progress**.
5. Error codes `LV00038`–`LV00041` + reporting / `--no-warnings` wiring; AUnit labels.
6. AST: `Result_Assignment`, `Block_Expression`, `Loop_Expression`; migrate case splits; AUnit; gnatformat.
7. Types: `Tuple_Class` + component sequence; extend `Check_Assignable` / `Check_Join`; AUnit.
8. Parser: result assignment; block/loop expressions; multi-assign tuple unpack parse already via expression RHS; AUnit; grammar docs.
9. Semantics + DA + warnings (`Unused_Result`, `Forever_With_Result`); illegal bare `:=`; site join/arity; AUnit; semantics.md.
10. IR: result temps, init, stores, expression loads / statement drop; multi-assign unpack from tuple expr; AUnit.
11. Backend: confirm existing local + structured lowering suffices; AUnit only if gaps.
12. Docs + TextMate + sample; 2.001 cross-ref tidy.
13. Mark roadmap step 20 Done.
14. Quality gates: `run-tests`; `coverage`; `metrics`; `crap`; `check-encoding` last.
15. Push and open PR closing `#<n>` only if gates passed. **Done.**
