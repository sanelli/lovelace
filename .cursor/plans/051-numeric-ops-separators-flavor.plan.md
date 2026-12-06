---
name: Numeric operators step9
overview: "Implement roadmap 1.002 macro step 9 — integer arithmetic (+ - * / mod rem), digit separators, $flavor system vars, and collapse samples to io/module/overload/flavor."
todos:
  - id: "1"
    content: "1. Create GitHub issue (numeric ops / separators / $flavor / samples — roadmap 1.002 step 9); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-numeric-ops-separators-flavor --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-numeric-ops-separators-flavor.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Digit separators in tokenizer + literal interpreter; AUnit; gnatformat."
    status: completed
  - id: "5"
    content: "5. Tokens: + - * / mod rem; $ system vars; AUnit; gnatformat."
    status: completed
  - id: "6"
    content: "6. AST recursive expressions (unary/binary/group); gnatformat."
    status: completed
  - id: "7"
    content: "7. Parser precedence + parentheses; AUnit; gnatformat."
    status: completed
  - id: "8"
    content: "8. Directives: $flavor condition; Augusta + docs; AUnit; gnatformat."
    status: completed
  - id: "9"
    content: "9. Semantics operator typing via Typecheck API; AUnit; gnatformat."
    status: completed
  - id: "10"
    content: "10. LIR arithmetic opcodes + IR lower + backend Wasm; AUnit; gnatformat."
    status: completed
  - id: "11"
    content: "11. Collapse samples to io/module/overload/flavor; update samples.md + integration tests."
    status: completed
  - id: "12"
    content: "12. Docs + TextMate + lock roadmap 1.002 step 9."
    status: completed
  - id: "13"
    content: "13. Run scripts/run-tests.ps1."
    status: completed
  - id: "14"
    content: "14. Push and open PR closing #<n>."
    status: completed
isProject: false
---

# Numeric operators, separators, `$flavor`, samples (roadmap 1.002 macro step 9)

#51 — [Numeric operators, digit separators, $flavor, and samples (roadmap 1.002 macro step 9)](https://github.com/sanelli/lovelace/issues/51)

Branch: `feature/51-numeric-ops-separators-flavor` (from `main` via `gh issue develop`).

Plan file: [`.cursor/plans/051-numeric-ops-separators-flavor.plan.md`](051-numeric-ops-separators-flavor.plan.md)

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step 9.

**Done:** issue #51, linked branch `feature/51-numeric-ops-separators-flavor`, this plan file.

**How to execute:** one numbered step per invocation (or an explicit consecutive range). Do not skip the envelope (1–3) or the closing tests/PR. After each Ada edit: `alr exec -- gnatformat` on touched files; build/run the relevant test crate before moving on.

## Locked decisions

### Arithmetic (this slice)

| Topic | Decision |
| --- | --- |
| Operators | Binary `+` `-` `*` `/` `mod` `rem`; unary `+` `-` |
| Operand types | **`integer` / `integer<32>`** (and integer literals). **No float arithmetic** here. Full `unsigned integer<8>` expression ops stay with step **15** |
| `rem` | Truncating remainder toward **zero** (Wasm `i32.rem_s` / Ada `rem`) |
| `mod` | Mathematical modulus — result sign follows **divisor** (Ada `mod`; lower as rem + sign adjustment, not a raw Wasm op) |
| `/` | Signed integer division toward **zero** (`i32.div_s`). Division/mod/rem by zero → Wasm trap at run time (no new compile-time diagnostic required unless both operands are literal-foldable later) |
| Result typing | Via step **6** `Typecheck` API: both operands integer-compatible → result `integer` / `integer<32>`; reject boolean / float operands |
| Precedence (high→low) | `( … )` overrides; then unary `+` `-`; then `*` `/` `mod` `rem` (left-assoc); then binary `+` `-` (left-assoc). Document table for steps 10–11 to extend (comparisons / boolean bind looser) |
| Parentheses | `( expression )` as primary |

### Digit separators

As already locked in 1.002: `_` and `'` only; mixable; not at start/end; not after `0b`/`0o`/`0x`; no doubled separators; no group-width rule; integers **and** float lexemes. **Invalid placement → ordinary tokenization failure** (no dedicated `LV` code in this slice). Interpreter strips separators before magnitude parse.

### `$` system variables

| Topic | Decision |
| --- | --- |
| Directive condition | **`$flavor = "wasi"|"native"|"web"`** (replace bare `flavor`) |
| Token | `$` + identifier continue chars → **system-variable** token (not a user identifier) |
| Recognized names (this slice) | Only **`$flavor`** in `#if` / `#elsif` conditions. Other `$name` → diagnostic (stable `LV…` TBC in issue, or reuse unexpected-token with clear text) |
| User declarations | Locals / params / unit names **must not** start with `$` |
| Lowering | `$…` **never** appears in LIR |

### Samples (exactly four sets)

| Folder | Program / modules (names TBC to match basenames) | Covers |
| --- | --- | --- |
| [`samples/io/`](../../samples/io/) | One program (+ Augusta) | Emoji, `:=`, arithmetic, separators, literals, nested declare, calls, `@version` |
| [`samples/module/`](../../samples/module/) | Program + supporting module(s) | `export`, `using`, resolution, nested block `using`, qualified calls |
| [`samples/overload/`](../../samples/overload/) | Caller + lib (keep overload story) | Overload resolve by actual types |
| [`samples/flavor/`](../../samples/flavor/) | Module with `#if $flavor` | `$flavor` arms |

Delete all other `samples/*` feature folders after migration. Update [`docs/samples.md`](../../docs/samples.md) and integration tests to the four sets only.

## Architecture

```mermaid
flowchart TD
  src[".love source"]
  tok["Tokenizer: + - * / mod rem; separators; $flavor"]
  parse["Parser: precedence expression tree"]
  sem["Semantics: Typecheck operands"]
  ir["IR: Lower_Expression binops"]
  lir["LIR: add/sub/mul/div_s/rem_s + mod sequence"]
  be["Backend: Wasm i32 ops"]

  src --> tok --> parse --> sem --> ir --> lir --> be
```

## Steps

### 1. Create GitHub issue

`gh issue create` for numeric ops / separators / `$flavor` / samples reorg (roadmap 1.002 step 9). Reuse equivalent open issue if any. Clear proxy env. Record `<n>`.

**Done:** [#51](https://github.com/sanelli/lovelace/issues/51).

### 2. Branch from main

Sync `main`; `gh issue develop <n> --name feature/<n>-numeric-ops-separators-flavor --checkout --base main`.

**Done:** `feature/51-numeric-ops-separators-flavor` (uncommitted roadmap edits carried from `main` without stash).

### 3. Save plan file

Save as [`.cursor/plans/<nnn>-numeric-ops-separators-flavor.plan.md`](051-numeric-ops-separators-flavor.plan.md) with `#<n>` in the body.

**Done:** this file.

### 4. Digit separators (tokenizer + literals)

Files: [`lovelace-compiler-tokenizer.adb`](../../lovelace/compiler/src/lovelace-compiler-tokenizer.adb), [`lovelace-compiler-literals.adb`](../../lovelace/compiler/src/lovelace-compiler-literals.adb), AUnit tokenizer/literals tests.

- Extend integer/float patterns so `_`/`'` appear only between digits (all bases / float parts / exponent)
- Strip separators in `Interpret_*` before magnitude
- AUnit: valid examples from roadmap; invalid (`_1`, `1_`, `0x_FF`, `1__0`, `1'_0`, trailing sep)

**Done:** tokenizer + interpreter + docs/TextMate numeric rules; compiler AUnit green.

### 5. Tokens for arithmetic + `mod`/`rem` + `$` system vars

- Punctuation: `+` `-` `*` `/` (keep literal leading `+/-` as today via literal patterns winning first where applicable)
- Keywords: `mod`, `rem`
- System-variable token for `$ident`; reject `$` alone / `$` in declare names
- AUnit tokenizer

**Done:** `Plus`/`Minus`/`Star`/`Slash`, `mod`/`rem` keywords, `System_Variable` kind; docs/TextMate; compiler AUnit green.

### 6. AST: recursive expressions

Files: [`lovelace-compiler-ast.ads`](../../lovelace/compiler/src/lovelace-compiler-ast.ads) / `.adb`

- Replace flat `Expression` with a tree: primary / unary / binary (operator enum) / group
- Keep assignment RHS and call args as `Expression`
- GNATdoc on new entities

**Done:** recursive `Expression` with unary/binary/group + constructors; semantics/IR stub arms; gnatformat.

### 7. Parser: precedence-climbing / layered expression

Files: [`lovelace-compiler-parser.adb`](../../lovelace/compiler/src/lovelace-compiler-parser.adb), [`docs/compilation-unit-grammar.md`](../../docs/compilation-unit-grammar.md)

- `Parse_Expression` → additive → multiplicative → unary → primary (`literal | true | false | id | ( expr )`)
- AUnit: precedence (`1+2*3`), parens, unary, `mod`/`rem`, errors

**Done:** layered RD parser; grammar + parser.md; AUnit arithmetic expressions green; gnatformat.

### 8. `$flavor` in directives

- [`Parse_Flavor_Condition`](../../lovelace/compiler/src/lovelace-compiler-parser.adb): require `$flavor` system var
- Update Augusta [`augusta.std.io.love`](../../augusta/lovelace/augusta.std.io.love), docs [`directives.md`](../../docs/directives.md)
- AUnit parser directive cases

**Done:** `$flavor` required; Augusta/sample/fixture/docs; AUnit; gnatformat.

### 9. Semantics: operator typing

Files: [`lovelace-compiler-semantics*.adb`](../../lovelace/compiler/src/), typecheck API

- Recurse into operands; DA marks name reads in operands
- Add `Typecheck` helper for arithmetic result type; `Type_Mismatch` on bad operands
- No parallel checker

**Done:** `Check_Unary_Arithmetic` / `Check_Binary_Arithmetic`; Analyze_Expression wired; AUnit; docs; gnatformat.

### 10. LIR opcodes + codecs + backend

Files: [`lovelace-lir-opcodes.ads`](../../lovelace/lir/src/lovelace-lir-opcodes.ads), instructions, binary/text codecs, [`ir_generator.adb`](../../lovelace/compiler/src/lovelace-compiler-ir_generator.adb), backend lowering / WAT / Wasm

- Add i32 add/sub/mul/div_s/rem_s (and encode `mod` as rem+adjust sequence or documented helper)
- `Lower_Expression` emits operand instructions then op
- LIR AUnit round-trips; keep format version **1.0** if additive opcodes fit existing scheme, else bump per existing codec rules
- Update [`docs/lir.md`](../../docs/lir.md), [`docs/lir-text.md`](../../docs/lir-text.md), [`docs/codegen.md`](../../docs/codegen.md), TLIR TextMate instruction list if new opcode names appear in `.tlir`

**Done:** opcodes 5–10 (format 1.0); IR unary/binary lower; backend Wasm/WAT + `Mod_I32` rem+adjust scratch locals; docs/TextMate; AUnit.

### 11. Samples reorganization

- Create/refresh the four sample sets; delete obsolete `samples/*` folders
- Rewrite [`docs/samples.md`](../../docs/samples.md)
- Retarget integration tests in [`lovelace/lovelace/integration_tests/`](../../lovelace/lovelace/integration_tests/) to the four programs (+ module companions as needed)

**Done:** `io/` `module/` `overload/` `flavor/` only; docs + integration tests retargeted.

### 12. Docs + TextMate + roadmap lock

- [`docs/literals.md`](../../docs/literals.md), [`token-grammar.md`](../../docs/token-grammar.md), [`tokenizer.md`](../../docs/tokenizer.md), [`parser.md`](../../docs/parser.md), [`semantics.md`](../../docs/semantics.md), [`ir-generator.md`](../../docs/ir-generator.md), expression precedence doc section
- Lovelace TextMate: separators in numeric rules; `$flavor` / system-var scope; fixtures
- Lock roadmap step 9 status with `#51`

**Done:** sample/CLI/augusta/directives/README paths updated; TextMate fixture separators; 1.002 step 9 locked `#51`.

### 13. Full tests

```bash
pwsh scripts/run-tests.ps1
```

**Done:** `scripts/run-tests.ps1` green (units + integration).

### 14. Push / PR

Clear proxy env; push; `gh pr create` closing `#51`, referencing roadmap 1.002 step 9.

**Done:** PR opened closing `#51`.

## Non-goals (reminders)

- Comparison / boolean operators (steps 10–11)
- Float arithmetic
- Full `unsigned integer<8>` expression matrix (step 15)
- Bare `:=` result assignment / functions / arrays (steps 17+)
- Recognizing `$` names other than `$flavor` as values in expressions
