---
name: loop-statements
overview: "Implement roadmap 1.002 macro step 19 — all five statement-form loops (while/for/do-while/repeat-until/forever) with shared DA rules and LIR Block/Loop/Br/Br_If opcodes 108–113."
todos:
  - id: "1"
    content: "1. Create GitHub issue (roadmap 1.002 step 19 loop statements); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-loop-statements --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-loop-statements.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Update 1.002 step 19: lock DA table, for runtime, LIR 108-113, Loop_Statement AST; mark In progress."
    status: completed
  - id: "5"
    content: "5. Tokens: while/for/do/repeat/until/forever/with/step; AUnit; gnatformat."
    status: completed
  - id: "6"
    content: "6. AST: Loop_Kind + Loop_Statement; migrate case splits; gnatformat."
    status: completed
  - id: "7"
    content: "7. Parser: five loop forms; AUnit; grammar docs."
    status: completed
  - id: "8"
    content: "8. Semantics + DA per locked table; AUnit; semantics.md."
    status: completed
  - id: "9"
    content: "9. LIR opcodes Block/Begin_Loop/End_*/Br/Br_If (108-113); AUnit codecs."
    status: completed
  - id: "10"
    content: "10. IR lower five forms + for temps; AUnit."
    status: completed
  - id: "11"
    content: "11. Backend Wasm block/loop/br/br_if; AUnit."
    status: completed
  - id: "12"
    content: "12. Docs + TextMate + sample; 2.001 cross-ref tidy."
    status: completed
  - id: "13"
    content: "13. Mark roadmap step 19 Done."
    status: completed
  - id: "14"
    content: "14. Quality gates: run-tests; coverage; metrics; crap; check-encoding last."
    status: completed
  - id: "15"
    content: "15. Push and open PR closing #<n> only if gates passed."
    status: completed
isProject: false
---
# Loop statements (roadmap 1.002 step 19)

Issue: [#65](https://github.com/sanelli/lovelace/issues/65). Branch: `feature/65-loop-statements` from `main` via `gh issue develop`.

Plan file: [`.cursor/plans/065-loop-statements.plan.md`](065-loop-statements.plan.md).

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step **19**.

**How to execute:** one numbered step per invocation (or an explicit consecutive range). After each Ada edit: `alr exec -- gnatformat` on touched files only; no dotted `Peek().Field` / dotted callees (gnatcov). Build/run the relevant test crate before moving on.

---

## Locked decisions

### Syntax (statement form only — expression / value-yielding loops → step 20)

```text
while_statement        = "while" , expression , "do" , statement ;
for_statement          = "for" , identifier , "between" , additive_expression , "and" , additive_expression ,
                         [ "with" , "step" , additive_expression ] , statement ;
(* additive band so `and` separator is unambiguous, same as comparison `between`) *)
do_while_statement     = "do" , statement , "while" , expression , ";" ;
repeat_until_statement = "repeat" , statement , "until" , expression , ";" ;
forever_statement      = "forever" , statement ;
```

| Topic | Decision |
| --- | --- |
| Body | Any **`statement`** (same rule as step 13 `if` arms); body ends with `;` |
| Keywords | Add **`while`**, **`for`**, **`do`**, **`repeat`**, **`until`**, **`forever`**, **`with`**, **`step`** to `Keyword_Subtype`. Reuse existing **`between`** / **`and`** |
| `do` | Introduces `do`/`while` **or** appears after `while` cond; first token disambiguates |
| `for` INDEX | Existing **integral** variable in scope (not a fresh binder); no `declare` sugar |
| Default step | Omitted `with step` → literal **`+1`** of INDEX's concrete integral type |
| Zero STEP | No new static diagnostic (runtime may non-terminate if STEP is 0 and INDEX stays in range) |
| Conditions | `while` / `do`/`while` / `repeat`/`until` → **`boolean`** (`until` continues while **false**) |
| Out of scope | `break`/`continue`/`exit`; loop **expressions**; bare `:=`; exotic 2.001 forms |

**`for` runtime shape (locked)**

```text
FROM, TO [, STEP] evaluated once into temps; STEP defaults to +1
INDEX := FROM
loop:
  if STEP >= 0 and INDEX > TO then exit
  if STEP <  0 and INDEX < TO then exit
  body
  INDEX := INDEX + STEP
```

Inclusive ends; `FROM >= TO` with positive step → zero body iterations (INDEX still set to FROM before the test).

### AST

One new statement kind **`Loop_Statement`** with discriminant:

```text
type Loop_Kind is (While_Loop, For_Loop, Do_While_Loop, Repeat_Until_Loop, Forever_Loop);
```

- Shared field: `Body : Statement`
- `While_Loop` / `Do_While_Loop` / `Repeat_Until_Loop`: `Condition : Expression`
- `For_Loop`: `Index` (name + span + filename), `From`, `To`, optional `Step` expression
- `Forever_Loop`: body only

Extend `Statement_Kind` with `Loop_Statement`. Migrate `unit_graph` / unused / any statement visitors.

### Definite assignment (reuse Snapshot / Restore / Intersect — no new tracker)

| Form | Condition / bounds | Body entry | After statement |
| --- | --- | --- | --- |
| `while` | Pre-loop | Pre-loop | **Pre-loop** (body assigns do not escape; zero-trip path) |
| `for` | Bounds/step at pre-loop; body sees **INDEX marked assigned** (init) | Pre-loop + INDEX assigned | **Pre-loop** (INDEX / body assigns do not escape — matches "not DA by the loop" when empty range possible) |
| `do`/`while` | After body | Pre-loop | **After body** (body runs ≥1) |
| `repeat`/`until` | After body | Pre-loop | **After body** |
| `forever` | — | Pre-loop | **Pre-loop** (no normal exit; fall-through DA unchanged) |

No back-edge fixpoint credit: a name assigned only in the body is **not** assigned at the next condition/`while` test. Within one body iteration, straight-line DA still applies.

Document the table in [semantics.md](../../docs/semantics.md).

### Types

- Loop conditions: assignable to **`boolean`** (same as `if`)
- `for` INDEX / FROM / TO / STEP: concrete **integral** same signedness+width as INDEX (`Type_Mismatch` / `LV00027`); no implicit casts
- Default `+1` constant typed as INDEX's type

### LIR opcodes (words **108–113**; append after `Eqz_I64` = 107)

| Opcode | Word | Immediates | Meaning |
| --- | --- | --- | --- |
| `Block` | 108 | 0 | Open void `block` (break target) |
| `Begin_Loop` | 109 | 0 | Open void `loop` (continue target; Ada `Loop` is reserved) |
| `End_Block` | 110 | 0 | Close innermost `Block` |
| `End_Loop` | 111 | 0 | Close innermost `Loop` |
| `Br` | 112 | u32 depth | Unconditional branch |
| `Br_If` | 113 | u32 depth | Pop i32; branch if ≠ 0 |

Depth is Wasm-relative (0 = innermost structured op). Wire binary/text codecs, validation, AUnit round-trips; backend model + Wasm emit (`block`/`loop`/`end`/`br`/`br_if`).

### IR lowering (statement → Block/Loop/Br/Br_If)

```mermaid
flowchart TD
  whileForm["while E do S"] --> whileLir["Block / Begin_Loop / E / eqz / br_if 1 / S / br 0 / End_Loop / End_Block"]
  doWhile["do S while E"] --> doLir["Block / Begin_Loop / S / E / br_if 0 / End_Loop / End_Block"]
  repeatUntil["repeat S until E"] --> repLir["Block / Begin_Loop / S / E / eqz / br_if 0 / End_Loop / End_Block"]
  forever["forever S"] --> forLir["Begin_Loop / S / br 0 / End_Loop"]
  forForm["for INDEX between ..."] --> forExpand["temps + INDEX:=FROM + while-shaped range test + INDEX+=STEP"]
```

- `for` uses **synthetic LIR locals** for FROM/TO/STEP (append during lowering); compare STEP to 0 with existing relational opcodes matching INDEX width/signedness
- No new Lovelace AST for temps

### Diagnostics

No new `LV` codes for this step; reuse `Unexpected_Token`, `Use_Before_Assignment` (`LV00026`), `Type_Mismatch` (`LV00027`), unresolved name (`LV00017` / existing).

### Docs / samples / TextMate

- Grammar: extend `statement` with the five productions in [compilation-unit-grammar.md](../../docs/compilation-unit-grammar.md); parser.md / semantics.md / ir-generator.md / codegen notes
- TextMate: add new keywords to [Lovelace.tmLanguage.json](../../ide/textmate/Lovelace.tmbundle/Syntaxes/Lovelace.tmLanguage.json); fixture line(s) in `surface.love`
- Sample: add a small `while` and/or `for` in [Io.love](../../samples/io/Io.love) only if stdout expectation stays stable or is updated intentionally
- Sync [2.001-roadmap-more-language-features.md](../../docs/roadmap/2.001-roadmap-more-language-features.md) step references (loops now **19**, not legacy "16") when touching docs

---

## Touch points

- Tokens: [`lovelace-compiler-tokens.ads`](../../lovelace/compiler/src/lovelace-compiler-tokens.ads) + tokenizer keyword table / tests
- AST: [`lovelace-compiler-ast.ads`](../../lovelace/compiler/src/lovelace-compiler-ast.ads) / `.adb`
- Parser: [`Parse_Any_Statement`](../../lovelace/compiler/src/lovelace-compiler-parser.adb) dispatch on `while`/`for`/`do`/`repeat`/`forever`
- Semantics: [`Analyze_Statement`](../../lovelace/compiler/src/lovelace-compiler-semantics.adb) + DA table above
- LIR: [`lovelace-lir-opcodes.ads`](../../lovelace/lir/src/lovelace-lir-opcodes.ads), binary/text, validation
- IR: [`lovelace-compiler-ir_generator.adb`](../../lovelace/compiler/src/lovelace-compiler-ir_generator.adb)
- Backend: [`lovelace-compiler-backend-model.ads`](../../lovelace/compiler/src/lovelace-compiler-backend-model.ads), wasm/lowering
- Unit graph / unused: recurse into loop bodies like `If_Statement`

---

## Implementation todos

### Envelope

1. **Create GitHub issue** — roadmap 1.002 step 19 loop statements; record `<n>`. ✅ #65
2. **Sync main; branch** — `gh issue develop 65 --name feature/65-loop-statements --checkout --base main`. ✅
3. **Save plan** — `.cursor/plans/065-loop-statements.plan.md` with `#65`. ✅

### Roadmap lock-in

4. **Update 1.002 step 19** — paste locked DA table, `for` runtime shape, LIR opcode words 108–113, AST `Loop_Statement`; mark **In progress** with `#65`. Confirm `while … do` wording stays.

### Frontend

5. **Tokens** — eight keywords; AUnit lexeme tests; gnatformat.
6. **AST** — `Loop_Kind` / `Loop_Statement` + makers/accessors; migrate statement case splits; gnatformat.
7. **Parser** — five forms + `Parse_Any_Statement` hooks; AUnit (each form, nested body block, `for` with/without step); grammar docs draft.
8. **Semantics + DA** — analyze per locked table; boolean / integral checks; AUnit (zero-trip vs ≥1-trip DA; `for` INDEX); [semantics.md](../../docs/semantics.md).

### LIR / IR / backend

9. **LIR opcodes 108–113** — codecs, text tokens, validation, AUnit binary/text round-trip.
10. **IR lower** — five forms + `for` temps/range; AUnit expected opcode sequences.
11. **Backend** — model + Wasm `block`/`loop`/`end`/`br`/`br_if`; AUnit/wat smoke as existing if-tests do.

### Docs / samples / close-out

12. **Docs + TextMate + sample** — grammar/parser/ir-generator/codegen; TextMate keywords + fixture; Io only if needed; 2.001 cross-ref tidy.
13. **Mark roadmap step 19 Done**.
14. **Quality gates** — `run-tests.ps1`; then coverage → metrics → crap → **check-encoding last** (gnatcov: bind before `.Span`/`.Filename`).
15. **Push + PR** closing `#65` only if gates passed.
