---
name: functions-multi-returns
overview: "Implement roadmap 1.002 macro step 21 — finish ordinary functions (expression-body IR + call-as-expression ABI), add multi-value returns (T1, T2, …), LIR Return_Types + Drop, and wire callers through the step-18/20 tuple / multi-assign pipeline."
todos:
  - id: "1"
    content: "1. Create GitHub issue (roadmap 1.002 step 21 functions + multi-value returns); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-functions-multi-returns --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-functions-multi-returns.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Update 1.002 step 21: lock call sugar / Drop / returns clause / ABI; mark In progress."
    status: completed
  - id: "5"
    content: "5. LIR: Return_Types sequence + binary/text encode/decode + Drop (114); validate; AUnit; docs."
    status: pending
  - id: "6"
    content: "6. AST: Call_Expression + Return_Types sequence; migrate constructors/accessors; AUnit; gnatformat."
    status: pending
  - id: "7"
    content: "7. Parser: returns (T1, T2, …); call expression primary; reject returns (T); AUnit; grammar docs."
    status: pending
  - id: "8"
    content: "8. Semantics: body vs multi-returns; call-expression typing/resolve; stmt-call LV00040; AUnit; semantics.md."
    status: pending
  - id: "9"
    content: "9. IR: lower function expression bodies; valued Call + stmt Drop×n; multi-assign unpack from call tuples; AUnit."
    status: pending
  - id: "10"
    content: "10. Backend: multi-result functype / Wasm; Drop → drop; remove Unit-only signature reject; AUnit."
    status: pending
  - id: "11"
    content: "11. Docs + TextMate fixtures + light sample growth (IO/Overload/Module)."
    status: pending
  - id: "12"
    content: "12. Mark roadmap step 21 Done."
    status: pending
  - id: "13"
    content: "13. Quality gates: run-tests; coverage; metrics; crap; check-encoding last."
    status: pending
  - id: "14"
    content: "14. Push and open PR closing #<n> only if gates passed."
    status: pending
isProject: false
---
# Functions + multi-value returns (roadmap 1.002 step 21)

Issue: [#69](https://github.com/sanelli/lovelace/issues/69). Branch: `feature/69-functions-multi-returns` from `main` via `gh issue develop`.

Plan file: [`.cursor/plans/069-functions-multi-returns.plan.md`](069-functions-multi-returns.plan.md).

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step **21**.

Prerequisite already landed: step **16** parse+typecheck of single `returns TYPE is EXPR;` (IR body empty); step **18** multi-assign; step **20** bare `:=`, `Tuple_Class`, yielding block/loop IR temps.

**How to execute:** one numbered step per invocation (or an explicit consecutive range). After each Ada edit: `gnatformat` on touched files only; no dotted `Peek().Field` / dotted callees (gnatcov). Prefer `case Ok is` over `if not Ok` for new failure branches (coverage). Build/run the relevant test crate before moving on.

---

## Locked decisions

### Syntax

```text
ordinary_function =
    [ "export" ] , "function" , identifier ,
    "(" , [ parameter_list ] , ")" ,
    returns_clause , "is" , expression , ";" ;

returns_clause =
    "returns" , type_name                                   (* single *)
  | "returns" , "(" , type_name , "," , type_name , { "," , type_name } , ")" ;
    (* parenthesized form: n ≥ 2 only — `returns (integer)` is illegal *)

attributed_function =
    [ "export" ] , native_or_intrinsic , "function" , identifier ,
    "(" , [ parameter_list ] , ")" , returns_clause , ";" ;
    (* still signature-only; no `is` / body *)

call_expression = callee_name , "(" , [ argument_list ] , ")" ;
    (* same qualified MODULE.SUBROUTINE form as call_statement; primary *)
```

| Topic | Decision |
| --- | --- |
| Body | Expression only after `is` (incl. value-yielding block/loop / if-expr / call / arithmetic). **No** `return` keyword |
| Bare `:=` | Only inside nested block/loop of the body (step **20**); arity must match `returns` / `returns (…)` via assignability / join |
| Empty block body | **Keep step-20 typing**: block/loop with **zero** bare `:=` → type `unit` → **`Type_Mismatch` (`LV00027`)** against non-unit `returns`. Do **not** invent default-return-without-`:=`. Roadmap “defaults only” warning is **not** a separate soft path |
| Call as expression | **`Call_Expression`** primary; type = declared return (scalar or `Tuple_Class`) |
| Call as statement | Procedures unchanged. Valued function as statement → warning **`Unused_Result` (`LV00040`)** + LIR **`Drop`** × n (reuse step-20 “dropped value” story) |
| Multi-value consume | `A, B := M.F(x);` (existing tuple unpack); scalar use only when arity 1 (`M.F(x) + 1`, call actuals); tuple as a whole only where `Tuple_Class` is expected |
| Return component types | Integers, floats, `boolean` only — **not** arrays |
| Overload identity | Still **parameters only** (return type not part of overload key) — unchanged |
| Intrinsics | No new closed-table entries in this step (`ReadInteger32` / datetime → later). Intrinsic **functions** keep parsing; unknown signature still `LV00025` |

Examples:

```love
function Double(x : integer) returns integer is x * 2;
function Pair(x : integer) returns (integer, integer) is
  begin
    := x, x + 1;
  end;
Y := Mod.Double(21);
A, B := Mod.Pair(Y);
```

### AST

- Extend [lovelace-compiler-ast.ads](../../lovelace/compiler/src/lovelace-compiler-ast.ads):
  - `Expression_Kind.Call_Expression` (mirror call-statement fields: callee name/span, actuals).
  - Replace singular `Return_Type_Value` with **`Return_Types : Type_Expression_Sequence`**: procedures → **empty** (means Unit); functions → length ≥ 1.
  - Helpers: `Return_Arity`, `Is_Function` (or keep flag from parse), `Return_Types` accessor; migrate `Return_Type` call sites.
- `Create_Subroutine` / visitors (`unit_graph`, unused, semantics, IR) updated for both.

### Types / semantics

- `returns (T1,…,Tn)` → `Tuple_Type` components via existing [Lovelace_Types](../../lovelace/compiler/src/lovelace-compiler-semantics-lovelace_types.ads) / [Typecheck](../../lovelace/compiler/src/lovelace-compiler-semantics-typecheck.ads) (`Check_Assignable` / `Check_Join` already tuple-aware).
- `Analyze_Expression_Body`: expected type from full `Return_Types` (scalar or tuple); body must be assignable.
- New `Analyze_Call_Expression`: same resolve path as `Analyze_Call` (qualified, using, overload by params); result type from callee `Return_Types` (empty → `Unit`).
- Statement `Analyze_Call`: if callee arity of returns ≥ 1 → emit **`Unused_Result` (`LV00040`)**.
- DA: parameters assigned at entry (already); expression body analyzed in subroutine env; no new path-sensitive function rules beyond step 20 for nested yielding constructs.

### LIR / call ABI

```mermaid
flowchart TD
  parse["Parse returns clause + Call_Expression"] --> sem["Semantics: body vs returns; call resolve; LV00040 on stmt call"]
  sem --> irBody["IR: lower function expression; leave 1..n values on stack"]
  irBody --> irCall["IR: Call; expr keeps results; stmt emits Drop x n"]
  irCall --> wasm["Wasm functype results + multi-value call; drop"]
```

| Piece | Decision |
| --- | --- |
| `Signature` | Change `Return_Type` → **`Return_Types : Value_Type_Sequence`**. Empty ≡ procedure/`unit`; length 1 = single; ≥2 = multi |
| Text `.tlir` | `(result unit)` \| `(result t)` \| `(result t1 t2 …)` — one `(result …)` form, multiple types inside for multi |
| Binary `.lir` | Encode **count** then that many type bytes (breaking layout; keep format version **1.0** per existing practice) |
| Function body lower | Replace empty-body stub in `Lower_Source_Subroutine`: `Lower_Expression` of body; yielding block/loop already leaves n stack values via `Leave_Yielding` |
| No `Return` opcode | Fall off end of body with results on stack (Wasm-style implicit return) |
| **`Drop`** | New opcode word **114** after `Br_If` (113); pop one value; Wasm `drop`. Statement valued call: `Drop` × n |
| Call lower | Shared helper for stmt/expr: push actuals + `Call`; expr leaves results; stmt drops |
| Backend | Lift `Check_Signature` Unit-only reject; extend `Core_Function` beyond `Result_Is_I32` to an ordered result-type list; emit `(result …)` / multi-value |

### Diagnostics

| Code | Role |
| --- | --- |
| `LV00027` | Body / call-result type mismatch (incl. empty block → unit vs returns) |
| `LV00037` | Multi-assign unpack arity vs call tuple |
| `LV00040` | Warning: statement-form call of valued function (results dropped) |
| `LV00014` / `17` / `18` / `33` | Existing call resolve (shared by call expressions) |
| No new LV for “defaults only” | Covered by `LV00027` |

Parser rejects `returns (T)` with a single type inside parens via `Unexpected_Token` / clear message (prefer reuse; no new code unless a dedicated code is cleaner).

### Docs / TextMate / samples

- Grammar: [docs/compilation-unit-grammar.md](../../docs/compilation-unit-grammar.md) — `returns_clause`, `call_expression` under primaries / expression.
- Docs: [semantics.md](../../docs/semantics.md), [parser.md](../../docs/parser.md), [ir-generator.md](../../docs/ir-generator.md), [lir.md](../../docs/lir.md), [lir-binary.md](../../docs/lir-binary.md), [lir-text.md](../../docs/lir-text.md), [codegen.md](../../docs/codegen.md), [diagnostics.md](../../docs/diagnostics.md).
- TextMate: fixtures for `returns (T1, T2)` and a call expression; `function`/`returns` already highlighted.
- Samples (four-set policy): light coverage in **IO** / **Overload** / **Module** only — e.g. exported function + unpack / use as actual. No new sample folder; keep stdout expectations intentional. Full polish → step **31**.

---

## Touch points

- AST / parser: [`lovelace-compiler-ast.*`](../../lovelace/compiler/src/lovelace-compiler-ast.ads), [`lovelace-compiler-parser.adb`](../../lovelace/compiler/src/lovelace-compiler-parser.adb) (`Parse_Return_Clause`, `Parse_Primary_Expression`, call stmt sharing)
- Semantics / types: [`lovelace-compiler-semantics.adb`](../../lovelace/compiler/src/lovelace-compiler-semantics.adb), lovelace_types / typecheck
- LIR: [`lovelace-lir-subroutines.*`](../../lovelace/lir/src/lovelace-lir-subroutines.ads), opcodes, binary, text, validate, tests
- IR / backend: [`lovelace-compiler-ir_generator.adb`](../../lovelace/compiler/src/lovelace-compiler-ir_generator.adb), [`backend-lowering.adb`](../../lovelace/compiler/src/lovelace-compiler-backend-lowering.adb), [`backend-model.ads`](../../lovelace/compiler/src/lovelace-compiler-backend-model.ads)
- Tests: parser / semantics / ir_generator / lir / backend / diagnostics AUnit; integration if samples change
- Docs + TextMate as above

---

## Execution steps

1. Create GitHub issue (roadmap 1.002 step 21 functions + multi-value returns); record `<n>`.
2. Sync main; `gh issue develop <n> --name feature/<n>-functions-multi-returns --checkout --base main`.
3. Save plan as `.cursor/plans/<nnn>-functions-multi-returns.plan.md` with `#<n>`.
4. Update 1.002 step 21: lock call sugar / Drop / returns clause / ABI; mark **In progress**.
5. LIR: `Return_Types` sequence + binary/text encode/decode + `Drop` (114); validate; AUnit; docs.
6. AST: `Call_Expression` + `Return_Types` sequence; migrate constructors/accessors; AUnit; gnatformat.
7. Parser: `returns (T1, T2, …)`; call expression primary; reject `returns (T)`; AUnit; grammar docs.
8. Semantics: body vs multi-returns; call-expression typing/resolve; stmt-call `LV00040`; AUnit; semantics.md.
9. IR: lower function expression bodies; valued `Call` + stmt `Drop`×n; multi-assign unpack from call tuples; AUnit.
10. Backend: multi-result functype / Wasm; `Drop` → `drop`; remove Unit-only signature reject; AUnit.
11. Docs + TextMate fixtures + light sample growth (IO/Overload/Module).
12. Mark roadmap step 21 **Done**.
13. Quality gates: `run-tests`; `coverage`; `metrics`; `crap`; `check-encoding` last.
14. Push and open PR closing `#<n>` only if gates passed. **Done.**
