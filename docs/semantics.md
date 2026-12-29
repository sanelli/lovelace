# Semantic analysis

`Lovelace.Compiler.Semantics` runs **after parse** and **before IR** on the compilation set from `Unit_Graph.Load`. It owns name resolution / scopes, call-target resolve, definite assignment, `Lovelace_Type` checking, and unused-variable warnings. IR assumes a unit set that passed this stage without **errors** (warnings alone do not block IR).

Pipeline: [parser.md](parser.md) → **semantics** → [ir-generator.md](ir-generator.md). Codes: [diagnostics.md](diagnostics.md). CLI promote/suppress: [cli.md](cli.md). Grammar / using scopes: [compilation-unit-grammar.md](compilation-unit-grammar.md). Locked design: [roadmap 1.002 step 6](roadmap/1.002-roadmap-replace-synthesized-print.md).

Public Ada APIs stay on the package specs (GNATdoc); see [gnatdoc.md](gnatdoc.md).

## Packages

| Package | Role |
| --- | --- |
| `Lovelace.Compiler.Semantics` | `Analyze` entry; error vs warning partition |
| `…Semantics.Environment` | Scope stack: locals, parameters, modules via `using`, unit subroutines |
| `…Semantics.Resolve` | Call-target resolve (`MODULE.SUBROUTINE`) |
| `…Semantics.Definite_Assignment` | Assigned-bit tracker; `Snapshot` / `Restore` / `Intersect` for `if` joins |
| `…Semantics.Lovelace_Types` | Semantic type model (`Lovelace_Type`) |
| `…Semantics.Typecheck` | Assignability and explicit-cast queries |
| `…Semantics.Unused` | Unused_Variable / Unused_Assignment |
| (environment `Used` flag) | Unused_Using for module bindings via `using` |

```ada
function Analyze (Units : Unit_Graph.Compilation_Set) return Analysis_Result;
--  Errors fail the build; Warnings are non-fatal unless the CLI promotes them.
```

`Succeeded` is true when `Errors` is empty (warnings ignored). Diagnostics carry a `Unit_Index` into the compilation set so the build can print the right filename/source.

## Environment (scopes)

The environment is a **scope stack** (innermost first on lookup). Entity kinds today:

| Kind | Bound by | Looked up for |
| --- | --- | --- |
| Local | Block `declare` | Expression / `:=` LHS |
| Parameter | Subroutine header | Expression (assigned on entry; the binding is not assignable) |
| Module | `using M;` (unit-leading or block) | Call module prefix |
| Subroutine | Unit procedure / function list | Same-unit call resolve |

Each subroutine is analyzed in its **own** pushed scope (parameters + body). Nested `declare` / block `using` push further frames that pop at `end`.

### Program-local subroutines and declare isolation

Programs may declare program-local procedures/functions **before** the optional program `declare` / `begin`…`end.` body ([compilation-unit-grammar.md](compilation-unit-grammar.md)). Isolation rules:

| Rule | Behavior |
| --- | --- |
| Program `declare` locals | Bound only while analyzing the **entrypoint** body block — not visible to program-local subroutines |
| Program-local params / body locals | Visible only inside that subroutine |
| Unit-leading `using` + sibling subroutine names | Visible to every subroutine in the unit (including program-locals and the entrypoint) |
| Cross-subroutine locals | A program-local **cannot** read or assign a program `declare` name → `Unresolved_Name` (`LV00031`) |

Shadowing remains a **parser** hard error (`Name_Clash` / `LV00011`); semantics does not “allow” innermost-wins for Lovelace source names.

### Using visibility

| Rule | Behavior |
| --- | --- |
| Unit-leading `using` | Visible for the whole unit (all procedures / program body) |
| Block `using` | Visible for the rest of that block (inward); not visible after `end` |
| No shadowing | Nested `using M;` when `M` is already visible → parser `Name_Clash` (`LV00011`) |
| Same block duplicate | Duplicate `using M;` → `LV00011` |
| Sibling blocks | Each may `using M;` — allowed |
| Self-using | Using name equals unit name → `LV00011` |
| `using … as …` | Reserved; not parsed |

Call sites use the environment **at the call**, not only unit-leading usings. Lexeme `import` is an ordinary identifier (parser `Unexpected_Token` if used as a using).

### Name resolution for variables

- Identifier expressions and `:=` LHS resolve through `Lookup_Variable` (locals + parameters).
- A whole-name store `P := EXPR` (including multi-assign and tuple unpack) is illegal when `P` is a parameter (`Assign_To_Parameter` / `LV00045`). The RHS is still analysed and counted as a read of the names it uses. Parameters stay definitely assigned on entry.
- `VARIABLE[INDEX]` resolves `VARIABLE`, requires an array type, typechecks `INDEX`, and has the array’s element type.
- Unknown / out-of-scope name → `Unresolved_Name` (`LV00031`).
- Shadowing of locals/parameters is rejected at parse (`LV00011`).

### Procedure and function bodies

| Form | Semantics |
| --- | --- |
| Ordinary `procedure … is STATEMENT ;` | Analyze the statement (call, assignment, `if`, or nested `using`/`declare`/`begin`/`end` block) |
| Ordinary `function … returns T1 { , Tn } is E1 { , Em } ;` | `returns` list → scalar (n = 1) or `Tuple_Class` (n ≥ 2). One body expression: assignability to that return type (`LV00027`). Multi-expr body: arity must equal `returns` arity (`Result_Arity_Mismatch` / `LV00039`); components form a tuple checked with `Check_Assignable` (`LV00027`). Parameters are in scope and definitely assigned. Functions cannot return arrays (`LV00027`) |
| `@intrinsic` / `@native` | Signature only — empty body; no expression walk |

### Call expressions and statement calls

- **Call expression** (`MODULE.SUBROUTINE(…)` as a primary): same resolve path as statement calls; type is the callee’s declared return type (unit / scalar / tuple).
- **Statement call** of a valued function (return arity ≥ 1): warning **`Unused_Result` (`LV00040`)** — results are discarded (IR emits `Drop` × n).
- Multi-value results are consumed with existing multi-assign unpack (`A, B := M.F(x);`).

## Call-target resolve

Callees remain **qualified**: `MODULE.SUBROUTINE(…)`. Resolve runs here (not in IR). Actual expressions are typed **before** resolve so overloads can be selected by parameter types.

### Overload by parameter types

Multiple procedures may share a **name** in one module when their **ordered parameter type sequences including `immutable`** differ. **Return type is not part of the signature.** Identical name + identical param types **and** identical immutable flags → parser `Name_Clash` (`LV00011`). `Sink(A : array<integer>)` and `Sink(A : immutable array<integer>)` are distinct overloads.

Resolution:

1. Split `MODULE.SUBROUTINE`.
2. Same-unit prefix **or** module in scope via `using` (mark that using **used**); else `Call_Without_Using` (`LV00017`).
3. Collect same-name procedures (cross-module: only `export`ed).
4. Keep candidates where arity matches **and** each actual is assignable to the corresponding formal (`Typecheck.Is_Assignable`).
5. An **immutable actual** for `LV00048` is a **by-reference** value: an immutable array name (optionally parenthesized), later an immutable record / `TString` / immutable field / immutable `this`. **By-value** scalars are copied, so an immutable scalar name may match a mutable scalar formal. A string-literal `TString` is an immutable actual. Numeric / boolean literals, indexed scalar copies, call results, and other non-name scalar expressions count as mutable actuals. Literals of by-reference type are immutable actuals. An immutable actual matches **only** an immutable formal of the same type.
6. A mutable actual may match both a mutable formal and an immutable formal of the same type. Prefer the **exact** mutable formal.
7. If type-matching overloads exist but every remaining candidate would pass an immutable actual to a mutable formal → `Immutable_Actual_To_Mutable` (`LV00048`), not `LV00014`. If both overloads exist and the actual is immutable, the immutable formal matches. If both exist and the actual is mutable, the mutable formal matches (not `LV00033`). Rank each parameter independently. If two or more overloads remain after that ranking → `LV00033`.
8. **0** type-matching candidates → `Unresolved_Call` (`LV00014`); **1** remaining after ranking → use it; **≥2** → `Ambiguous_Call` (`LV00033`), except the bare-integer-literal tie-break below.
9. If cross-module same-name procedures exist but none are exported → `Not_Exported` (`LV00018`).

Passing a mutable local or mutable parameter to an `immutable` formal is legal. `X[Y]` of an immutable array yields a scalar copy and may be passed to a mutable integer formal.

Bare integer literals (`1`) are `Integer_Literal` and match by range. If more than one overload remains and **exactly one** remaining formal is default **`integer`** and the literal fits `integer`, pick that overload. Otherwise `Sink(integer<8>)` vs `Sink(integer<16>)` for `Sink(1)` stays `LV00033`. A trailing signedness/size suffix pins a concrete integer type (`1s8` → `integer<8>`, `1s32` / `1s` → `integer`) and removes that ambiguity — see [literals.md](literals.md). `"count: " + 42` binds `operator+(Value : integer)` once numeric `operator+` exists.

Same-unit calls do **not** mark usings used. Unqualified calls stay illegal at parse.

| Situation | Code |
| --- | --- |
| Module prefix is neither the current unit nor in scope via `using` | `Call_Without_Using` (`LV00017`) |
| No matching overload (wrong arity/types) or procedure missing | `Unresolved_Call` (`LV00014`) |
| Two or more overloads match equally | `Ambiguous_Call` (`LV00033`) |
| Immutable actual passed to a non-immutable formal | `Immutable_Actual_To_Mutable` (`LV00048`) |
| Cross-module: same name exists but none exported | `Not_Exported` (`LV00018`) |

Samples: [`samples/overload/`](../samples/overload/) (same-module `Overload.love`; cross-module `OverloadCaller.love` + `OverloadLib.love`).

## Assignment (`:=`)

Single and multi-assignment share one AST shape: parallel **Targets** and **Values** (each length ≥ 1 after a successful parse). The parser admits equal LHS/RHS counts, or **one** RHS with **n ≥ 2** LHS names (tuple unpack). Any other count pair is a parse error `Assignment_Arity_Mismatch` / `LV00037`.

```text
LHS₁, LHS₂, … , LHSₙ := RHS₁, RHS₂, … , RHSₙ ;
```

| Rule | Decision |
| --- | --- |
| Sugar | Exactly `LHS₁ := RHS₁; … ; LHSₙ := RHSₙ;` **in order** — each RHS is analyzed (and later lowered) against its LHS **before** the next pair |
| Not parallel eval | Not “evaluate all RHS then store”; later pairs see DA / unused effects of earlier pairs |
| Duplicate LHS | Allowed (sequential sugar), e.g. `A, A := 1, 2` leaves `A` assigned from the second store |
| Types | Each pair uses the same assignability rules as a single `:=` (`Type_Mismatch` / `LV00027` per mismatched pair) |
| Whole array | `ARRAY := EXPR` is illegal even when `EXPR` has the same array type (`Whole_Array_Assignment` / `LV00043`), including when `ARRAY` is a parameter |
| Parameter binding | `P := EXPR` is illegal when `P` is a parameter (`Assign_To_Parameter` / `LV00045`). Same for every name in a multi-assignment LHS and for tuple unpack onto a parameter |
| Indexed store | `ARRAY[INDEX] := EXPR` analyzes `INDEX` before `EXPR`; `EXPR` must be assignable to the element type (`LV00027`). The store is a use of `ARRAY`. A **mutable** array parameter still accepts indexed stores. An **immutable** array parameter rejects `X[Y] := Z` (`Store_To_Immutable` / `LV00046`); reading `X[Y]` stays legal |
| Tuple unpack | `LHS₁, …, LHSₙ := E;` when **E** has semantic class **`Tuple_Class`** with **n** components — unpack left-to-right (same DA / unused order as sequential multi-assign). Otherwise → `Assignment_Arity_Mismatch` (`LV00037`) when **E**’s type is known |
| Leading `:=` | **Result assignment** (`Result_Assignment` statement) — not this assignment form; see below |

### Result assignment (`:= E₁, …, Eₙ;`)

Bare `:=` with **no** LHS names a **result site** inside a value-yielding **nested block** or **loop** (statement or expression form). Illegal at procedure / program **top-level** statement lists → `Illegal_Result_Assignment` (`LV00038`).

| Rule | Decision |
| --- | --- |
| Arity | One RHS expression → scalar result type; **n ≥ 2** comma-separated RHS → `Tuple_Class` with **n** components (no 1-tuple wrapper) |
| Multiple sites | Every bare `:=` in the **same** construct must agree on arity; first site sets the running type, later sites join with `Check_Join` — arity mismatch → `Result_Arity_Mismatch` (`LV00039`); incompatible joined types → `Type_Mismatch` (`LV00027`) |
| Expression form | `block_expression` / `loop_expression`: type is the joined result type, or **`unit`** when the construct has no bare `:=` |
| Statement form | Same stores into hidden result temps (IR); values are **dropped** after the construct — if any bare `:=` appeared → warning `Unused_Result` (`LV00040`) |
| `forever` | Never completes — if it contains ≥1 bare `:=` → warning `Forever_With_Result` (`LV00041`); statement-form `forever` may emit **both** LV00040 and LV00041 |

Hidden result temporaries are compiler-managed (not named locals): **no** `Unused_Variable` / `Unused_Assignment` on result slots. Ordinary locals inside the construct still use the usual DA / unused rules.

## Value-yielding blocks and loops (expression form)

`Parse_Expression` recognizes the same `using` / `declare` / `begin` / `end` and loop lead-ins as statements, but without the statement’s trailing `;` after a block (loops keep production-specific `;` where the statement form does).

| Form | Typing | DA escape |
| --- | --- | --- |
| `block_expression` | Joined bare-`:=` sites, else `unit` | Assignments to outer names escape after `end` (block always runs) — same as nested `block_statement` |
| `loop_expression` | Same site join as the matching loop statement | Same loop table as statement form (step **19**): `while` / `for` / `forever` → after = pre-loop; `do`/`while` / `repeat`/`until` → after = after body |

## Definite assignment

One assigned bit per variable slot (`Definite_Assignment.Tracker`). Straight-line code and nested blocks that always run update the bit in place. Branching uses `Snapshot` / `Restore` / `Intersect`.

| Rule | Decision |
| --- | --- |
| Parameters | **Assigned** at procedure entry. Rejecting a store does not change DA of the parameter |
| Locals | Start **unassigned**; each `LHS := …` (including each multi-assign pair in order) marks that name assigned afterward |
| Sized array locals | **Assigned** at block entry after `SIZE` is analyzed. Reading `A[I]` does not require a prior store to that index. Indexed `:=` does not change the array’s assigned bit |
| Array `SIZE` | Analyzed in declaration order. Names used in `SIZE` must already be definitely assigned (parameters, outer locals, earlier locals / arrays in the same `declare`) |
| Read of unassigned local | `Use_Before_Assignment` (`LV00026`) — RHS, call actual, condition, `SIZE`, index, … |
| Nested block | Assignments inside remain assigned after the nested `end` (block always executes) |
| `if` / `elsif` / `else` **statement** | Each arm starts from the **same** pre-`if` assigned set (sibling arms do not see each other’s writes). After the `if`, a name is assigned iff it is assigned on **every completing branch** (`then` + each `elsif` + `else` when present). **Missing `else`** = implicit empty branch → assign-only-in-`then`/`elsif` does **not** assign afterward |
| `if` / `then` / `elsif` / `else` **expression** | Each condition and value arm is analyzed from the **same** pre-expression assigned set (sibling arms isolated). After the expression, the assigned set is **unchanged** (arms are expressions only in this slice — they do not assign) |
| `while` | Condition at pre-loop; body from pre-loop; **after = pre-loop** (body assigns do not escape; zero-trip path). No back-edge credit |
| `for` | Bounds/step at pre-loop (integral, assignable to INDEX’s concrete integer type); INDEX must be a local, not a parameter (`LV00045`); body sees **INDEX marked assigned**; **after = pre-loop** |
| `do`/`while` | Body from pre-loop; condition after body; **after = after body** (runs ≥1) |
| `repeat`/`until` | Body from pre-loop; condition after body; **after = after body** |
| `forever` | Body from pre-loop; **after = pre-loop** (no normal exit) |

## Types (`Lovelace_Type`)

Syntactic `Types.Type_Expression` is lifted into a semantic `Lovelace_Type` with classes: `Unknown`, `Unit`, `Boolean`, `Integer` (signedness + width), `Float` (width), `Integer_Literal` (value known), `Tuple_Class` (ordered **n ≥ 2** components — value-yielding multi-`:=` sites and tuple unpack targets), `Array_Class` (`array<T>` of one element type).

`Unknown` is used after earlier errors and is assignable both ways to limit cascades.

### Assignability (this slice)

Each `:=` pair (single or multi) uses `Typecheck.Is_Assignable` / `Check_Assignable`. Mismatch → `Type_Mismatch` (`LV00027`). Call actuals use the same assignability rules inside overload resolve; when no overload matches → `Unresolved_Call` (`LV00014`), not a separate `Type_Mismatch` on the call.

| Target | Source | Result |
| --- | --- | --- |
| `boolean` | `boolean` / `true` / `false` | OK |
| `boolean` | integer / integer literal | Error |
| integer width *W* (signed/unsigned) | same signedness + same width integer variable | OK |
| integer width *W* (any, including 64) | integer literal in range of *W* | OK (literal fits) |
| unsigned integer | negative literal | Error |
| float width *W* | float same width | OK |
| float | integer / boolean / literal | Error |
| integer | float / boolean | Error |
| `array<T>` | `array<T>` (same element type) | OK |
| `array<T>` | `array<U>` when `T` ≠ `U` | Error |
| `array<T>` | scalar / boolean | Error |
| scalar / boolean | `array<T>` | Error |
| any | `Unknown` (or target `Unknown`) | OK (cascade suppression) |

No implicit narrowing between distinct integer widths. No boolean ↔ integer. Distinct widths/signedness/float-widths need `cast<>`. A sized local `array<T>[…]` is assignable to a formal `array<T>` of the same `T`. There are no array ↔ scalar / boolean / unit casts.

Bare integer literals are typed as `Integer_Literal_Class` until checked against a target. Literals with a signedness/size suffix are typed as a concrete `Integer_Class` (and must fit that width).

### `cast<TYPE>(EXPRESSION)`

Spelling **`cast<TYPE>(EXPRESSION)`** (keyword `cast`). **Precedence:** high, same band as unary `+` / `-` / `not` (tighter than `*` `/` `mod` / `rem`). The operand is a full expression. Legality is `Typecheck.Check_Cast`:

| From → to | Compile-time |
| --- | --- |
| Same concrete type (incl. boolean) | OK + warning `Redundant_Cast` (`LV00035`) |
| Integer ↔ integer (any width/signedness) | OK (out-of-range → run-time trap; foldable integer-literal OOR → `LV00027`). A **foldable** integer expression is a literal, grouping, unary `+` / `-`, or `+` `-` `*` `/` of foldable operands with a non-zero divisor |
| Float ↔ float (any width) | OK (f64→f32 overflow → ±Inf at run time) |
| Integer ↔ float | OK (int→float ties away from zero; float→int trunc toward zero). `cast<integer>(NaN)` and `cast<integer>(±Inf)` **trap** |
| Integer literal → integer | OK iff value fits target range; else `LV00027` |
| Integer literal → float | OK |
| Boolean ↔ numeric; anything involving unit | `Type_Mismatch` (`LV00027`) |

IR lowers `cast<>` to convert + range-check (`Unreachable` on OOR); f64→f32 demotes with ±Inf on overflow. See [ir-generator.md](ir-generator.md) / [codegen.md](codegen.md).

### Arithmetic operators (this slice)

Unary `+` / `-` and binary `+` `-` `*` `/` `mod` `rem` use `Typecheck.Check_Unary_Arithmetic` / `Check_Binary_Arithmetic`. Operands must share the **same concrete numeric type** after literal resolution: any integer width/signedness, or float width (`Unknown` cascades). Two `Integer_Literal`s stay `Integer_Literal_Class`; literal + concrete integer → concrete if the literal range-fits; literal + float → fail (needs `cast<float…>`). Result type is that concrete type. Float `mod` / `rem` → `Type_Mismatch` (`LV00027`). Boolean or mismatched widths/signedness → `Type_Mismatch` (`LV00027`). Integer `+` `-` `*` and unary `-` wrap. `/` `rem` `mod` by zero trap. Signed `INT_MIN / -1` and `INT_MIN rem -1` trap.

### Comparison and boolean operators (this slice)

Relational `<` `>` `<=` `>=`, `between`, and `<=>` use `Check_Comparison` / `Check_Between` / `Check_Spaceship` with the same same-concrete numeric rule (integers all widths + floats). Results: comparisons/`between` → `boolean`; `<=>` → `signed integer<8>`. Float `NaN <=> X` traps. `-0.0 = +0.0` is true; `-0.0 <=> +0.0` is `0`.

`=` / `<>` use `Check_Equality`: both boolean, or both same-concrete numeric. Eager `and` / `or` and short-circuit `and then` / `or else` use `Check_Boolean_Binary`. Unary `not` uses `Check_Unary_Not`.

## Arrays

Unsized `array<T>` and sized `array<T>[SIZE]` share semantic type `array<T>`. `SIZE` lives on the local, not on the type. Nested `array<array<T>>` is rejected at parse.

| Rule | Decision |
| --- | --- |
| Local / nested `declare` | Sized `array<T>[SIZE]` only. Unsized local `array<T>` → temporary `Unsized_Array_Local` (`LV90001`) |
| Parameter | Unsized `array<T>`. Mutable parameters accept `A[I] := EXPR`. Immutable parameters reject indexed stores (`LV00046`) |
| `SIZE` | Full integral expression (any integer width or integer literal). Not required to be constant. A **foldable** integer expression is a literal, grouping, unary `+` / `-`, or `+` `-` `*` `/` of foldable operands with a non-zero divisor. Foldable `SIZE` that is negative or `> 2^32-1` → `Invalid_Array_Length` (`LV00044`). Non-integral `SIZE` → `LV00027`. `SIZE = 0` is legal |
| Declaration group | `A, B : array<T>[SIZE];` analyzes `SIZE` once |
| Index read / write | `INDEX` is `unsigned integer<8>` / `<16>` / `<32>`, or an integer-literal expression whose foldable value is in `0 .. 2^32-1`. Signed integers, `unsigned integer<64>`, floats, booleans, and foldable negative indexes → `LV00027`. Result type is the element type. Valid indices are `0 .. length-1`. Default codegen traps when `INDEX >= length`; `--no-array-bound-checks` omits that trap |
| Illegal uses | Array identifier in arithmetic, comparison, `if` conditions, if-expression values, function / program results, or bare result `:=` → `LV00027`. Array `=` / `<>` stay illegal |
| `std.arrays.length` | Call actual may be any array type, including an immutable array (the call only reads). Result type is `unsigned integer<32>`. The Augusta declaration writes `array<integer>`; resolve matches every legal element type `T` through a closed-table bypass until generics |
| Unused | Passing the array, indexing, indexed store, or `length` is a use. Unused-array rules reuse `LV00028` / `LV00029` |

## Unused analysis (warnings)

Runs after resolve / DA / types on a successful-enough walk. Codes are warnings (`LV00028` / `LV00029` / `LV00032`); see [diagnostics.md](diagnostics.md) for CLI promote/suppress.

| Code | When |
| --- | --- |
| `Unused_Variable` (`LV00028`) | Local **never read** (assignment alone is not a use). An array is read by indexing, indexed store, passing it, or `std.arrays.length` |
| `Unused_Assignment` (`LV00029`) | A specific `:=` whose value is never read before overwrite/end — only if the local is read at least once elsewhere |
| `Unused_Using` (`LV00032`) | A `using M;` (unit-leading or block) was never required for call resolve — `Lookup_Module` never found that binding for a call |
| `Redundant_Cast` (`LV00035`) | `cast<T>(E)` where `E` already has concrete type `T` (legal no-op) |
| `Unused_Result` (`LV00040`) | Statement-form nested block / loop contained ≥1 bare `:=`, or statement call of a valued function (results dropped) |
| `Forever_With_Result` (`LV00041`) | `forever` contains bare `:=` (never yields to a consumer) |

A using is marked **used** when call resolve successfully finds that module in scope (even if the procedure is later missing / not exported). Same-unit calls do not use usings. Nested block usings are checked at block end; remaining unit-level usings after all subroutines.

**Priority:** never-read local → only `Unused_Variable` (do not also emit Unused_Assignment for that name). Parameters never get `Unused_Variable`. Unused_Using is independent of Unused_Variable.

## `if` statements

Statement-form `if` / `then` / `elsif` / `else` (optional `else`; no `end if`) is analyzed here: each condition must be assignable to **`boolean`** (`Type_Mismatch` / `LV00027` otherwise). Path-sensitive DA uses the join rules above. IR lowers nested `If_I32` / `Else_Branch` / `End_If`; the backend emits void Wasm `if` / `else` / `end` ([ir-generator.md](ir-generator.md), [codegen.md](codegen.md)).

## `if` expressions

Expression-form `if` / `then` / { `elsif` / `then` } / `else` (**`else` required**; lowest precedence; short-circuit evaluation). Each condition must be assignable to **`boolean`**. Value arms are joined with **`Typecheck.Check_Join`**: Unknown cascades; two `Integer_Literal` arms stay literal class; otherwise mutual `Check_Assignable` (literal range-fit into concrete integer); incompatible arms → `Type_Mismatch` (`LV00027`). DA: each condition/arm from the pre-expression set; assigned set restored afterward. IR lowers nested `If_Result_*` / `Else_Result` / `End_If_Result`; the backend emits valued Wasm `if (result T)` / `else` / `end` ([ir-generator.md](ir-generator.md), [codegen.md](codegen.md)).

## Loop statements

Statement-form `while` / `for … between` / `do`/`while` / `repeat`/`until` / `forever` (roadmap 1.002 step **19**). Conditions for `while` / `do`/`while` / `repeat`/`until` must be assignable to **`boolean`**. `for` INDEX is an existing integral **local**; FROM / TO / STEP (default `+1`) must be assignable to INDEX’s concrete integer type. If INDEX is a parameter → `Assign_To_Parameter` (`LV00045`). After the body, if the next increment would pass `TO` or wrap, the loop exits without wrapping; it **must** terminate when `TO` is `Integer_32'Last`. `do` / `repeat` loop **expressions** keep the statement trailing `;` (`X := do S; while C;;`). 1.002 has no `break` / `continue` / `exit`; `forever` stays non-returning. Path-sensitive DA uses the loop table above (no back-edge credit). IR lowers to `Block` / `Begin_Loop` / `End_*` / `Br` / `Br_If`; the backend emits Wasm `block` / `loop` / `end` / `br` / `br_if` ([ir-generator.md](ir-generator.md), [codegen.md](codegen.md)).

## Out of scope (here)

- `using … as …`, unqualified use after using
- Module-level variables, initializers on `declare`
- Returning arrays and nested arrays → [2.002](roadmap/2.002-roadmap-arrays-type-records.md)
- Unsized / heap array locals → 1.002 step **27**; pointer allocate → [2.003](roadmap/2.003-roadmap-allocation-pointers.md)
- Exotic loop flavors → [2.001](roadmap/2.001-roadmap-more-language-features.md)

Those extend this API rather than inventing parallel checkers (see roadmap 1.002 / 2.001).
