---
name: non-assignable-parameters
overview: "Implement roadmap 1.002 macro step 24: subroutine parameters are not assignable as a whole; mutable array parameters may still store entries; immutable parameters forbid mutation including X[Y] := Z; lock pass-by-value / pass-by-pointer ABI; immutable is legal only on later record methods."
todos:
  - id: "1"
    content: "1. Create GitHub issue (roadmap 1.002 step 24 non-assignable parameters + passing ABI); record <n>."
    status: completed
  - id: "2"
    content: "2. Keep uncommitted roadmap edits; do not revert or checkout latest main. Create linked feature/<n>-non-assignable-parameters from the current local tree."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-non-assignable-parameters.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Envelope: lock step 24 TBC items (LV00045-LV00048, overload identity and ranking, immutable actuals, for-INDEX, ABI docs); mark step 24 In progress."
    status: completed
  - id: "5"
    content: "5. Tokenizer: keyword immutable; AUnit; token docs."
    status: completed
  - id: "6"
    content: "6. AST + environment: Immutable flag on Parameter and Entity; AUnit; gnatformat."
    status: completed
  - id: "7"
    content: "7. Parser: NAME : immutable TYPE; parse immutable on subroutine headers then reject non-methods with LV00047; AUnit; grammar docs."
    status: completed
  - id: "8"
    content: "8. Diagnostics LV00045-LV00048 + reporting; AUnit."
    status: completed
  - id: "9"
    content: "9. Semantics: reject parameter :=, immutable indexed store, immutable actual to mutable formal, for-INDEX on a parameter; overload by type+immutable with exact-match ranking; AUnit; docs/semantics.md."
    status: completed
  - id: "10"
    content: "10. IR / ABI: confirm scalars by value and arrays by i64 pointer; immutable does not change LIR types; AUnit."
    status: completed
  - id: "11"
    content: "11. Docs (grammar, parser, semantics, diagnostics, IR, codegen ABI) + TextMate keyword immutable + fixtures."
    status: completed
  - id: "12"
    content: "12. Light sample growth in the four locked sample sets; no new sample folder."
    status: completed
  - id: "13"
    content: "13. Envelope: mark roadmap 1.002 step 24 Done."
    status: completed
  - id: "14"
    content: "14. Quality gates: run-tests; coverage (statement >= 97%, decision >= 95%, fun_call >= 97%, uncovered calls <= 55, no gnatcov dotted-name warnings); metrics (CC/essential <= 10, nesting <= 4); crap (<= 15, average <= 3); check-encoding last."
    status: completed
  - id: "15"
    content: "15. Push and open PR closing #75 only if gates passed."
    status: completed
isProject: false
---

# Non-assignable parameters + passing ABI (roadmap 1.002 step 24)

Issue: `#75` (created in step 1). Branch: `feature/75-non-assignable-parameters` from current local `main` via `gh issue develop` (roadmap rewrite kept uncommitted in the working tree; no pull of latest `origin/main`).

Plan file: `.cursor/plans/075-non-assignable-parameters.plan.md`.

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step **24**.

Prerequisite: step **23** done (arrays, unsized `array<T>` parameters, indexed store). Step **25** (`[shortcoming]`) locks remaining 1.002 language-definition gaps after this step. Program / module structure and module variables land in step **26**. Unsized locals, records, `TString`, and Lovelace `Print` stay in later steps **27–31**. Pointer `in` / `out` / `inout` stay in [2.003](../../docs/roadmap/2.003-roadmap-allocation-pointers.md). Remaining `const` bindings stay in [2.014](../../docs/roadmap/2.014-roadmap-const-immutable.md).

**Forward note:** after this step, 1.002 step **25** locks every finding in `docs/roadmap/1.002-language-definition-shortcomings.md`. Step **26** reworks program / module structure and adds module-level variables. Both are later issues, not this plan.

**Working-tree constraint (mandatory):** later 1.002 roadmap edits on this branch must stay with the feature work. Do **not** revert those files.

**How to execute:** one numbered step per invocation (or an explicit consecutive range). After each Ada edit: `gnatformat` on touched files only; no dotted `Peek().Field` / dotted callees (gnatcov). Prefer `case Ok is` over `if not Ok` for new failure branches (coverage). Build/run the relevant test crate before moving on.

---

## Goal

Stop whole-parameter assignment. Keep indexed stores on **mutable** array parameters. Add **`immutable` parameters** so a callee cannot mutate the referenced value. Lock the call ABI: numeric / boolean formals pass **by value**; every other type passes **by reference** (`i64` pointer). `immutable` is legal only on record methods; this step rejects it on every current subroutine because records do not exist yet.

---

## Locked decisions

These close the TBC rows on 1.002 step **24** (stable `LV…` codes, overload, actuals, `for` INDEX, ABI docs). Record them on the roadmap in envelope step **4**.

### Assignability

- `P := EXPR` is invalid for a subroutine parameter. Same for every name in a multi-assignment LHS and for tuple unpack onto a parameter.
- `for P between …` is also a write of `P`. If `P` is a parameter → same diagnostic as `P :=`.
- Mutable array parameter: `A[I] := EXPR` stays legal. Whole-array `A := EXPR` stays `LV00043` even when `A` is a parameter (the array rule is the more specific one).
- If `X` is an **`immutable` array** parameter, **`X[Y] := Z;` is invalid**. Reading `X[Y]` stays legal.
- Parameters stay definitely assigned on entry. Rejecting a store does not change DA of the parameter. The RHS of a rejected store is still analysed and counted as a read of names it uses.
- Locals stay assignable in this step. This default matches later 2.003 `in`. 2.003 `out` / `inout` may later override it. Do **not** add mode keywords in this step.

### Immutable parameters

- Keyword **`immutable`**.
- Spelling (locked): **`NAME : immutable TYPE`**. Also `A, B : immutable TYPE` in one parameter group.
- `immutable` may qualify any current formal type: scalars, `boolean`, `float`, and `array<T>`.
- Same ABI as the underlying type. Immutability is a **semantic** check, not a distinct LIR type.
- The callee may read the parameter. It must not assign the binding, and must not store into an immutable array.
- Record formals and `this` do not exist yet. Environment / typecheck still carry an `Is_Immutable` bit so step **28** can mark record fields and immutable `this` without a second model.
- An **immutable actual** cannot be passed to a formal that is **not** `immutable`. In this step an immutable actual is a name (optionally parenthesized) whose environment entity is immutable. Later: an immutable field, or `this` in an immutable method. Passing that name to an `immutable` formal stays legal.
- Passing a **mutable** local / mutable parameter to an `immutable` formal is legal (the callee promises not to mutate).
- `X[Y]` of an immutable array yields a **scalar copy**. That copy is not an immutable actual and may be passed to a mutable integer formal. The same holds for a call result, a literal, and any other non-name expression.
- `std.arrays.length` may take an immutable array actual: it only reads.
- Overload identity is the ordered parameter **types including `immutable`**. `Sink(A : array<integer>)` and `Sink(A : immutable array<integer>)` are distinct. Return type stays out of the key. Identical name + identical types **and** identical immutable flags stay parser `Name_Clash` (`LV00011`).
- Overload ranking (locked, so a mutable actual is not always ambiguous when both overloads exist):
  - A mutable actual may match both a mutable formal and an immutable formal of the same type. Prefer the **exact** mutable formal.
  - An immutable actual matches **only** an immutable formal of the same type.
  - If the only type-matching overload has a mutable formal and the actual is immutable → **`LV00048`**, not `LV00014`.
  - If both overloads exist and the actual is immutable → the immutable formal matches.
  - If both overloads exist and the actual is mutable → the mutable formal matches (not `LV00033`).
  - Literals and other non-name expressions count as mutable actuals for ranking.

### `immutable` on subroutines

- Only a **record method** may be marked `immutable`.
- Later method spelling (step **28**): **`[export] immutable procedure` / `[export] immutable function`**. The keyword sits between `export` (if present) and `procedure` / `function`. Attributed headers follow the same slot after `@intrinsic` / `@native`.
- This step has **no** record methods, so any `immutable procedure` / `immutable function` (module, program-local, `@intrinsic`, `@native`) is an **error**.
- Parse the keyword so the later method grammar can reuse it. Emit **`LV00047`** at parse in this step (one diagnostic, not parse plus semantics). Do **not** add an `Immutable` flag on `Ast.Subroutine` until step **28**.

### ABI

| Formal kind | Passing |
| --- | --- |
| Signed/unsigned integer, float, `boolean` | **By value** |
| `array<T>` (later record / `TString`) | **By reference**: `i64` pointer to the value’s storage |
| `immutable` formal | Same ABI as the underlying type |

- Arrays already lower to LIR `i64` (step **23**). Scalars already lower to their value types. This step **locks** that split for the whole language and adds tests / docs. Do not invent pointer types or `reference`.
- Forward note only: when records land, a record that escapes or is later `in` / `out` / `inout` lives on the heap; the pointer ABI then refers to that heap object.
- No new LIR opcodes. Format version stays **1.0**.

### Diagnostics

Reuse `LV00027` only for ordinary type / assignability mismatches. Add stable codes:

- **`LV00045` `Assign_To_Parameter`**: `P := EXPR`, multi-assign / unpack onto `P`, or `for P between …` when `P` is a parameter.
- **`LV00046` `Store_To_Immutable`**: `X[Y] := Z` when `X` is an immutable array parameter.
- **`LV00047` `Immutable_On_Non_Method`**: `immutable` on a subroutine that is not a record method.
- **`LV00048` `Immutable_Actual_To_Mutable`**: immutable actual passed to a non-immutable formal.

No new warning codes. Messages must name the parameter and say that the binding / contents cannot be mutated, or that an immutable value cannot be passed to a mutable formal. Last current stable code is `LV00044`. Temporary `LV90001` stays until step **27**.

### Out of scope

- Unsized array locals, user `allocate` / `deallocate` (step **27**)
- Records, fields, methods, `this`, constructors (step **28**)
- `TString`, string literals, Lovelace `Print` (steps **29–31**)
- `in` / `out` / `inout`, pointers, `reference` (2.003)
- Remaining `const` bindings (2.014)
- New `samples/` folder

---

## Current baseline

Today parameters are ordinary assignable names. [`Store_Target`](../../lovelace/compiler/src/lovelace-compiler-semantics.adb) looks up locals **and** parameters and allows `P :=`. Indexed store on a parameter array is already legal. [`Analyze_For_Loop`](../../lovelace/compiler/src/lovelace-compiler-semantics.adb) accepts a parameter as INDEX. [`Parameter`](../../lovelace/compiler/src/lovelace-compiler-ast.ads) has no immutable flag. [`Parse_Parameter_Group`](../../lovelace/compiler/src/lovelace-compiler-parser.adb) is `identifier { "," identifier } ":" type_name`. Procedure headers are `[export] [@intrinsic|@native] procedure|function` with no `immutable` slot. [`Formals_Match`](../../lovelace/compiler/src/lovelace-compiler-semantics-resolve.adb) matches assignable types only. [`Map_Value_Type`](../../lovelace/compiler/src/lovelace-compiler-ir_generator.adb) already maps arrays to `I64` and scalars to their value types. `immutable` is not a keyword. Last stable diagnostic is `LV00044`. Samples never need to assign to a parameter. [`docs/semantics.md`](../../docs/semantics.md) still describes parameters as assignable names.

```mermaid
flowchart TD
  source[".love params / immutable / :="] --> parse["Parse NAME : immutable TYPE"]
  parse --> sem["Reject param store / immutable mutate / bad actual"]
  sem --> ir["ABI: scalar by value, array i64 pointer"]
  ir --> wasm["Same Wasm types as today"]
```

---

## Implementation notes

### Tokenizer / parser / AST

- Add `Keyword_Immutable` to [`Keyword_Subtype`](../../lovelace/compiler/src/lovelace-compiler-tokens.ads). Update [`docs/token-grammar.md`](../../docs/token-grammar.md) / [`docs/tokenizer.md`](../../docs/tokenizer.md).
- Grammar: `parameter_group = identifier { "," identifier } ":" [ "immutable" ] type_name`.
- Also accept a leading `immutable` on current procedure / function headers after `export` / markers; reject with `LV00047` because no record methods exist. Headers: `[ "export" ] [ "@intrinsic" | native_clause ] [ "immutable" ] ( "procedure" | "function" ) …`.
- AST `Parameter` gains `Immutable : Boolean`. GNATdoc on the new field and on every new accessor.
- Recursive descent only; one token at a time. After `:` the parser peeks for `immutable` then `type_name`.

### Semantics

- [`Entity`](../../lovelace/compiler/src/lovelace-compiler-semantics-environment.ads) gains `Is_Immutable`. Parameters copy the AST flag. Locals stay mutable in this step.
- `Store_Target`: if the target has no index and the entity is a parameter → `LV00045`. If the target is indexed and the array entity is immutable → `LV00046`. Whole-array parameter store still `LV00043`.
- `Analyze_For_Loop`: if INDEX is a parameter → `LV00045`.
- After a call resolves, for each actual that is a name (or parenthesized name) whose entity is immutable, require the formal to be immutable; else `LV00048`.
- Resolve / overload: two formals match only when type **and** immutable flag match, then apply the ranking locked above. Update [`Lovelace.Compiler.Semantics.Resolve`](../../lovelace/compiler/src/lovelace-compiler-semantics-resolve.ads).
- Keep unused / DA behavior: parameters never get `Unused_Variable`. A rejected store is still a use of the RHS.

### IR / ABI

- No LIR change expected. Add tests that a scalar parameter is the value type and an array parameter is `i64`, with and without `immutable`.
- Document the ABI in [`docs/ir-generator.md`](../../docs/ir-generator.md) / [`docs/codegen.md`](../../docs/codegen.md).

### Docs / TextMate / samples

- Update grammar, parser, tokenizer, semantics, diagnostics, IR, codegen. Fix stale “parameters remain assignable” wording from step **23**.
- TextMate: `immutable` as a keyword; refresh [`ide/textmate/fixtures/love/surface.love`](../../ide/textmate/fixtures/love/surface.love).
- Light growth only in the four locked sample sets: e.g. a module / overload helper that takes `immutable array<integer>` and reads entries, and/or `Sink(immutable integer)` vs `Sink(integer)` in overload. Do not assign to parameters. Keep IO stdout exact. Update [`docs/samples.md`](../../docs/samples.md).

---

## Tests

- Tokenizer / parser: `immutable` keyword; `P : immutable integer`; `A : immutable array<T>`; group `A, B : immutable array<T>`; reject `immutable procedure` / `immutable function` with `LV00047` (including after `export` and on `@intrinsic` / `@native`).
- Semantics: `P := 1` → `LV00045`; multi-assign onto a parameter; `for P between …`; mutable `A[I] :=` still OK; immutable `A[I] :=` → `LV00046`; read of immutable `A[I]` OK; whole-array parameter `A :=` stays `LV00043`; pass immutable array to mutable formal → `LV00048`; pass mutable local to immutable formal OK; pass `A[I]` of immutable array to integer formal OK; overload `Sink(array<T>)` vs `Sink(immutable array<T>)` including ranking; `std.arrays.length` of an immutable array.
- IR: scalar param value type; array param `i64`; immutable does not change the LIR signature types.
- Existing samples still compile; grown sample still validates.

---

## Execution steps

1. Create GitHub issue (roadmap 1.002 step 24 non-assignable parameters + passing ABI); record `<n>`. **Done:** `#75`.
2. Keep uncommitted roadmap edits; do **not** revert or checkout latest `main`. Do **not** `git pull origin main`. Create, link, and check out `feature/75-non-assignable-parameters` from the **current local tree** that still contains those edits. **Done.**
3. Save plan as `.cursor/plans/075-non-assignable-parameters.plan.md` with `#75`. **Done.**
4. Envelope: lock step 24 TBC items (`LV00045`–`LV00048`, overload includes `immutable` plus ranking, immutable actuals, `for` INDEX, ABI docs); mark step 24 **In progress**. **Done.**
5. Tokenizer: keyword `immutable`; AUnit; token docs. **Done.**
6. AST + environment: `Immutable` flag on `Parameter` and `Entity`; AUnit; gnatformat. **Done.**
7. Parser: `NAME : immutable TYPE`; parse `immutable` on subroutine headers then reject non-methods with `LV00047`; AUnit; grammar docs. **Done.**
8. Diagnostics `LV00045`–`LV00048` + reporting; AUnit. **Done.**
9. Semantics: reject parameter `:=`, immutable indexed store, immutable actual to mutable formal, `for` INDEX on a parameter; overload by type+`immutable` with exact-match ranking; AUnit; [docs/semantics.md](../../docs/semantics.md). **Done.**
10. IR / ABI: confirm scalars by value and arrays by `i64` pointer; `immutable` does not change LIR types; AUnit. **Done.**
11. Docs (grammar, parser, semantics, diagnostics, IR, codegen ABI) + TextMate keyword `immutable` + fixtures. **Done.**
12. Light sample growth in the four locked sample sets; no new sample folder. **Done.**
13. Envelope: mark roadmap 1.002 step 24 **Done**. **Done.**
14. Quality gates: `run-tests`; `coverage` (statement ≥ 97%, decision ≥ 95%, fun_call ≥ 97%, uncovered calls ≤ 55, no gnatcov dotted-name warnings); `metrics` (CC/essential ≤ 10, nesting ≤ 4); `crap` (≤ 15, average ≤ 3); `check-encoding` last. **Done.**
15. Push and open PR closing `#<n>` only if gates passed. **Done:** `#76`.
