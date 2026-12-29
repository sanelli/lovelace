# Compiler parser

`Lovelace.Compiler.Parser` turns a successful tokenizer `Token_Sequence` into a frontend AST module. It lives in crate `lovelace_compiler`. The parser is **recursive descent** (LL(k)): it consumes **one token at a time** and mirrors a non-left-recursive grammar. See also [compilation-unit-grammar.md](compilation-unit-grammar.md) and the Cursor rule `parser-recursive-descent`.

This slice accepts:

```text
{ using QUALIFIED_NAME; } program IDENTIFIER is { program_local_subroutine } block .
{ using QUALIFIED_NAME; } module QUALIFIED_NAME is { module_declaration } end.
```

Leading `using` declarations (if any) come **before** `program` / `module`. A `module_declaration` is a procedure, function, or **flavor conditional** (`#if` … `#end`). Programs may declare **program-local** procedures (and functions) after `is` and before the outer `begin`; they are not `export`ed. Parameter lists are Ada-style (commas within a typed group; semicolons between groups). A group may write `NAME : immutable TYPE`. Flavor selection: [directives.md](directives.md). After parse, **semantics** (environment, definite assignment, types, call resolve, unused warnings) runs before IR; see [semantics.md](semantics.md), [diagnostics.md](diagnostics.md), and [ir-generator.md](ir-generator.md). Frontend AST and types remain distinct from LIR packages. The CLI wires Tokenize → Parse → Semantics → Generate → backends; see [cli.md](cli.md).

Public Ada APIs stay on the package specs (GNATdoc); see [gnatdoc.md](gnatdoc.md). Lexical tokens come from [tokenizer.md](tokenizer.md). Source spans and filenames: [source-locations.md](source-locations.md).

## Pipeline

```text
UTF-8 .love  →  Tokenize  →  Token_Sequence  →  Parse (Active_Flavor)  →  Ast.Module
                                                                              ↓
                                                                         Semantics
                                                                              ↓
                                                                         Generate → LIR
```

Callers tokenize first. `Parse` does not call `Tokenize`. Callers that need LIR call semantics then `Ir_Generator.Generate` after a successful parse.

## API

| Package | Role |
| --- | --- |
| `Lovelace.Compiler.Flavor` | `Wasi` / `Native` / `Web`, `Default`, `Name`, `Try_Parse_Name` |
| `Lovelace.Compiler.Types` | Frontend `Type_Expression` (`Unit`, `Boolean`, `Integer`, `Float`, `Array`) |
| `Lovelace.Compiler.Ast` | Module, `Unit_Kind`, usings, subroutine, parameters, `Full_Name`, flags, blocks / expressions |
| `Lovelace.Compiler.Parser` | `Parse`, `Parse_Result`, `Parser_Error` |
| `Lovelace.Compiler.Semantics` | Environment, DA, typecheck, call resolve, unused warnings (before IR); see [semantics.md](semantics.md) |
| `Lovelace.Compiler.Ir_Generator` | AST → LIR (see [ir-generator.md](ir-generator.md)) |

```ada
function Parse
  (Source_Text   : String;
   Token_List    : Tokens.Token_Sequence;
   Active_Flavor : Flavor.Flavor_Name := Flavor.Default) return Parse_Result;
```

`Active_Flavor` selects which arm of each `#if` / `#elsif` / `#else` chain survives into the AST. Default is `Wasi` (same as CLI `--flavor` default).

`Parse_Result` is a module **or** errors, not both:

| `Ok` | Payload |
| --- | --- |
| `True` | `The_Module` — one compilation-unit AST |
| `False` | `Errors` — typically one located error (stop at first) |

Handle both discriminants. Do not read `The_Module` when `Ok` is `False`.

## Grammar (this slice)

See [compilation-unit-grammar.md](compilation-unit-grammar.md) for the full EBNF. Summary:

- Leading usings: zero or more `using` qualified-name `;` before the unit keyword.
- Programs: `program` name `is` { program-local subroutine } block `.` (no `#if`).
- Modules: `module` qualified name `is` zero or more `module_declaration`s, then `end` `.`.
- **Block:** `{ using …; }` `[ declare … ] begin { statement } end`. Usings (if any) come before `declare` before `begin`. When `declare` is present, at least one variable declaration is required.
- Statements: qualified call, assignment (`id` or `id[INDEX]` `{ , lhs }` `:= expr { , expr };` — n ≥ 1; equal LHS/RHS counts, **or** n ≥ 2 LHS with a **single** RHS for tuple unpack — otherwise `Assignment_Arity_Mismatch` / `LV00037`; sequential pair sugar; look-ahead treats `id [` as an assignment start), **result assignment** (`:= expr { , expr };` — bare `:=`, no LHS; legal only inside nested block/loop bodies — semantics `LV00038` if top-level), nested `block` + `;` (nested terminator is `end;`), `if` / `then` / `elsif` / `else` (optional `else`; no `end if`; each arm is a statement ending in `;`; `else`/`elsif` bind to the closest open `if`/`elsif`), or loop forms — `while E do S`, `for I between A and B [with step S] do S` (A/B/S are additive expressions so the `and` separator is unambiguous), `do S while E;`, `repeat S until E;`, `forever S` (body is a statement; conditions are boolean; `for` INDEX is an existing integral variable).
- Expressions (this slice): layered precedence — **if-expression** (`if` / `then` / `elsif` / `else`, else required) | **block-expression** (`using`/`declare`/`begin`/`end`, no trailing `;`) | **loop-expression** (same lead-ins as loop statements) | disjunction (`or` / `or else`) → conjunction (`and` / `and then`) → comparison / `between` / `<=>` (non-associative) → additive (`+` `-`) → multiplicative (`*` `/` `mod` `rem`) → unary (`+` `-` `not`) **and `cast<TYPE>(EXPRESSION)`** (same high band) → primary (integer literal | float literal | `true` | `false` | **call expression** `MODULE.SUBROUTINE(…)` | identifier | **`VARIABLE[INDEX]`** | `( expression )`). Context-driven: statement parse owns block/loop lead-ins as statements; expression parse owns them as expressions (same pattern as `if`). Arithmetic and boolean binary ops are left-associative. Call arguments are general expressions. Operand use of an if-/block-/loop-expression under a tighter operator needs parentheses. `cast<T>(x) * 2` binds as `(cast<T>(x)) * 2`; use `cast<T>(-x)` to cast a negated value.
- `module_declaration`: `procedure` or `function` (ordinary, `@intrinsic`, or `@native`) **or** flavor conditional (`#if $flavor = "…" … `#end`).
- Flavor conditional: parse **all** arms; keep only the active arm’s declarations; discard the rest (no AST for inactive arms). Conditions are only `$flavor = "wasi"|"native"|"web"`. See [directives.md](directives.md).
- Ordinary procedure: `[ export ] [ immutable ] procedure` name `(` [parameter list] `)` `is` statement (statement carries its terminating `;`). A leading `immutable` is parsed, then rejected as `Immutable_On_Non_Method` (`LV00047`) until record methods exist.
- Ordinary function: `[ export ] [ immutable ] function` name `(` [parameter list] `)` `returns` type { `,` type } `is` expression { `,` expression } `;` — returns list has **no** parentheses; multi-expr `is` bodies use the same comma-list discipline as bare `:=` (trailing `;` shared with do/repeat loop expressions).
- `@intrinsic` / `@native`: `[ immutable ]` after the marker is parsed the same way and rejected with `LV00047`. Signature only — **no** `is` body (procedures and functions); still take a `returns` list on functions.
- Program: `program` name `is` { program-local subroutine } block `.` — `export` on a program-local → `Export_On_Program_Local` (`LV00036`). Nested scopes: **no shadowing** → `Name_Clash` (`LV00011`).
- Module: `module` qualified-name `is` { declaration } `end` `.`
- Intrinsic: `[ export ] @intrinsic procedure` name `(` [parameter list] `)` `;` or `@intrinsic function` … `returns` … `;` — **no** body; AST sets `Intrinsic_Flag` (signature checked in IR).
- Native FFI: `[ export ] @native ( string , string ) procedure` name `(` [parameter list] `)` `;` — **no** body; AST sets `Native_Flag` and stores library/function (quotes stripped).
- Bare `native(…)` procedure headers are not accepted (`native` is an ordinary identifier; use `@intrinsic` / `@native`).
- Call statements: qualified call `MODULE.SUBROUTINE(` [expressions] `);` — callee must contain at least one `.`.
- Call expressions: same `MODULE.SUBROUTINE(…)` shape as a **primary** (no trailing `;`); disambiguated from bare identifiers by lookahead for a dotted name followed by `(`.
- Types: `integer` / `signed integer` / `unsigned integer` with optional `<8|16|32|64>`; `float` with optional `<32|64>`; `boolean`; `array<T>` with scalar `T`. Locals may write `array<T>[SIZE]` (`SIZE` is stored on the local, not on the type). Unsized `array<T>` locals parse. Parameters accept unsized `array<T>` only. Parameter groups may write `NAME : immutable TYPE` (also `A, B : immutable TYPE`); the AST stores `Parameter.Immutable`.
- **Scopes:** scope stack while parsing (usings + parameters → declare parts). No shadowing of usings/locals; no clash with unit name / subroutine names (`Name_Clash` / [`LV00011`](diagnostics.md)). Sibling nested blocks may reuse the same using or local name.

Keywords are case-sensitive. The unit terminator after a unit-level `end` is only `.` (`Full_Stop`). Ordinary procedure bodies end with the body’s terminating `;` (a `begin`…`end` body ends with `end;`). Modules have **no** unit-level `begin`. Extra tokens after a complete unit are `Unexpected_Trailing`. `#if` is **not** allowed inside procedure bodies in this slice. Lexeme `import` is an ordinary identifier (not a keyword); misplaced `import` fails as `Unexpected_Token`. `using … as …` is reserved and not parsed.

## AST shape

**Program** (`Unit_Kind = Program_Unit`):

- A module named `IDENTIFIER`
- Ordered `Using_Declaration` list (may be empty) — unit-leading usings
- One subroutine with the same name
- Body is a **block** (optional usings + locals + statements); return type **unit**; no parameters on the synthetic entry
- Flags: both `Export_Flag` and `Entrypoint_Flag`

**Module** (`Unit_Kind = Module_Unit`):

- A module named the qualified identifier (UTF-8 with `.` separators, e.g. `Foo.Bar`)
- Ordered `Using_Declaration` list (may be empty)
- Zero or more procedures from **active** declarations only. Optional `export` sets `Export_Flag` (not `Entrypoint_Flag`); optional `@intrinsic` sets `Intrinsic_Flag`; optional `@native(…)` sets `Native_Flag` and a present native binding; plain procedures keep flags `0`. Inactive `#if` arms do not appear in the AST.
- Each subroutine has unqualified `Name`, `Full_Name` = `ModuleName.SubroutineName`, ordered parameters (each with type and `Immutable` flag), `Return_Types` (empty ≡ unit / procedure), statement body (`Empty_Body_Statement` when intrinsic/native/function), `Body_Expressions` for ordinary functions (length ≥ 1), `Name_Span` (identifier), and `Span` (whole declaration through the final `;`)
- `Name_Span` on the module covers the whole qualified name; module `Span` covers the compilation unit

**Call statement / call expression:** shared `Call_Statement` payload (`Callee_Name` dotted, `Name_Span`, ordered expression arguments). Expressions use AST kind `Call_Expression`. Call-target resolve runs in **semantics**, not the parser.

**Function returns / body:** `Return_Types` is an ordered type list (empty ≡ procedure / unit). Ordinary functions store `Body_Expressions` (length ≥ 1); multi-expr sugar is length ≥ 2.

**Assignment:** LHS target list (identifier or `VARIABLE[INDEX]`) + RHS expression list (equal counts, or n ≥ 2 LHS with one RHS for tuple unpack).

**Result assignment:** bare `:=` + RHS expression list → AST `Result_Assignment` (no LHS). Distinct from ordinary `Assignment`.

**Expression tree:** leaves (`Integer_Literal`, `Float_Literal`, `Boolean_Literal`, `Name_Reference`); `Unary_Expression` / `Binary_Expression` with operator enums; `Group_Expression` for parentheses; `Cast_Expression`; `Call_Expression`; `Block_Expression`; `Loop_Expression`; `If_Expression`; array indexing `VARIABLE[INDEX]`. Children are heap `Expression_Access` values.

**If statement:** condition expression; then-arm statement; ordered `elsif` arms (condition + body); optional else-arm statement. No `end if`. Nested `if` is a normal statement body; `else`/`elsif` bind to the closest open `if`/`elsif`.

**If expression:** `if` condition `then` value { `elsif` condition `then` value } `else` value. Else is required. Parsed only in expression positions (assignment RHS, call actuals, conditions, arms). AST kind `If_Expression` (Left=condition, Operand=then, Right=else, Elsifs=elsif value arms). Distinct from statement `If_Statement`.

**Block / loop expressions:** same `block` / loop productions as statements, but without a statement terminator after the outer block. AST kinds `Block_Expression` / `Loop_Expression` (loop wraps a `Loop_Statement` payload). Value-yielding when the construct contains ≥1 bare `:=` — types / warnings: [semantics.md](semantics.md).

**Loop statement:** one AST kind `Loop_Statement` with `Loop_Kind` = `While_Loop` | `For_Loop` | `Do_While_Loop` | `Repeat_Until_Loop` | `Forever_Loop`. Shared body statement; condition for while / do-while / repeat-until; `for` carries INDEX target + FROM / TO / optional STEP (additive expressions). First token disambiguates `do`/`while` vs `while` … `do`.

**Block / locals / usings:** each block holds ordered using list, local list (name + type + optional array `SIZE` + span), and statements (`Call`, `Assignment`, `Result_Assignment`, `Nested_Block`, `If_Statement`, or `Loop_Statement`). Nested structure is AST-only; IR flattens locals later ([ir-generator.md](ir-generator.md)). Unit graph collects **all** usings (unit-leading and nested, including usings inside `if` / loop bodies).

### Name rules

- Using module names unique in a scope; using name ≠ unit module name (self-using); nested using must not shadow an enclosing using
- Parameter names unique within a procedure
- Parameter name ≠ module name; ≠ any procedure name in the module
- Procedure name ≠ module name; same procedure name allowed when **parameter type sequences including `immutable`** differ (return type ignored); identical name + identical param types **and** identical immutable flags → `Name_Clash`
- Local names unique within a declare part; must not shadow enclosing locals/parameters; must not reuse the unit name or any subroutine name in the unit
- Clash rules for procedure **signatures** apply to the **selected** set only (two identical signatures in mutually exclusive arms may share a name; different param types may overload even in the same arm)
- Violations → `Name_Clash` ([`LV00011`](diagnostics.md))

Spans cover names and the whole unit (first token through the final `.`). Optional filenames come from tokenization ([source-locations.md](source-locations.md)).

## Errors

| Code | Meaning |
| --- | --- |
| `Internal_Error` | Compiler bug (listed first) |
| `Unexpected_End_Of_Input` | A token was required but the cursor was at end |
| `Unexpected_Token` | Wrong kind/subtype at the cursor (including bad type sizes such as `float<16>`, or `#if` / `#elsif` / `#else` / `#end` misplaced; also misuse of identifier `import`) |
| `Unexpected_Trailing` | Tokens remain after a complete unit |
| `Name_Clash` | Duplicate or conflicting procedure/parameter/using/local name (selected set only; includes self-using, no-shadow usings/locals, and identical procedure signatures) |
| `Invalid_Flavor_Condition` | Flavor string is not exactly `wasi` / `native` / `web` ([`LV00012`](diagnostics.md)) |
| `Immutable_On_Non_Method` | `immutable` on a subroutine that is not a record method ([`LV00047`](diagnostics.md)) |

Empty input / empty token list reports `Unexpected_End_Of_Input` at a synthetic span `(1,1,1)` when nothing was consumed.
