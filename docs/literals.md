# Numeric literals

`Lovelace.Compiler.Literals` interprets integer and float **lexemes** produced by the [tokenizer](tokenizer.md), and evaluates integer literals to `Integer_32` for call-argument lowering.

Public Ada APIs stay on the package specs (GNATdoc); see [gnatdoc.md](gnatdoc.md). Lexical shapes: [token-grammar.md](token-grammar.md).

## API

| Package | Role |
| --- | --- |
| `Lovelace.Compiler.Literals` | `Interpret_Integer`, `Interpret_Float`, `To_Integer_32`, Result-shaped outcomes |

```ada
function Interpret_Integer (Lexeme : String) return Integer_Literal_Results.Result;
function Interpret_Float (Lexeme : String) return Float_Literal_Results.Result;
function To_Integer_32 (The_Value : Integer_Literal_Value) return Integer_32_Results.Result;
function To_Integer_32 (Lexeme : String) return Integer_32_Results.Result;
```

Handle both `Ok` discriminants. Failure codes: `Internal_Error` (first) and `Invalid_Literal`.

`To_Integer_32` range-checks against `Interfaces.Integer_32'First .. Integer_32'Last` (including `-2147483648`). Size/signedness suffixes are preserved by `Interpret_Integer` and are used by **semantics** when typing the literal (see below); they do not change the `To_Integer_32` evaluate range in this slice.

## Integer forms

Optional leading `+` / `-`, then one of:

| Prefix | Base | Digits |
| --- | --- | --- |
| *(none)* | 10 | `0`–`9` |
| `0b` / `0B` | 2 | `0`–`1` |
| `0o` / `0O` | 8 | `0`–`7` |
| `0x` / `0X` | 16 | `0`–`9`, `A`–`F`, `a`–`f` |

Optional `s` / `u` signedness, optional size `8` / `16` / `32` / `64`.

Examples: `42`, `-3`, `0xFF`, `0b1010u8`, `0o755`, `+0Xdeads32`, `1_000`, `1'000_000`, `0b0110_0011`.

Ada-style `#BASE#` forms are **not** supported (they fail tokenization).

### Digit separators

Integer and float digit runs may use **`_`** and/or **`'`** as separators (mixable). Rules:

| Rule | Example |
| --- | --- |
| Only between digits | `1_000`, `0xF_F` valid; `_1`, `1_`, `0x_FF` invalid |
| No adjacent separators | `1__0`, `1''0`, `1'_0` invalid |
| No required group width | `1_0_0` valid |

`Interpret_Integer` strips separators from `Digits_Text` before magnitude evaluation. Invalid placement fails interpretation (and typically does not form a single numeric token in the tokenizer).

Apostrophe is **not** a character-literal delimiter: Lovelace has **no** character type (text is UTF-8 `array<unsigned integer<8>>`). After 1.002 steps **29**–**30**, user-facing strings and string literals type as `std.strings.TString`. A lone `'` is `Unrecognized_Symbol`.

## Float forms

Optional leading `+` / `-`, then one of:

1. `digits . [digits] [exponent] [width]` — e.g. `3.14`, `7.`, `1.0e-3`, `2.3f64`, `1_000.000_001`
2. `digits exponent [width]` — e.g. `1e3`, `1E3f32`, `1_000E12`
3. `digits width` — e.g. `7f32`, `0F64` (width required when there is no `.` / exponent)

Where `exponent = (e|E) [+|-] digits` and `width = f32|F32|f64|F64`. Digit runs follow the same `_` / `'` separator rules as integers.

| Lexeme shape | Resolved width (`Float_Literal_Value.The_Width`) |
| --- | --- |
| Has `.` and/or exponent, no width suffix | `float<32>` (`Bits_32`) |
| Trailing `f32` / `F32` | `float<32>` |
| Trailing `f64` / `F64` | `float<64>` |

There is **no** lone `f` / `F` suffix. Hex integers such as `0xf` / `0xF32` stay integers (based prefix wins). Type-position bare `float` remains an alias of `float<32>` (parser default unchanged by this slice).

## Integer suffixes and semantic typing

| Lexeme | Semantic type |
| --- | --- |
| Bare (`42`, `0xFF`) | `Integer_Literal` — matches a formal/variable by **range fit**, including 64-bit targets when the value fits |
| Size and/or signedness (`1s8`, `255u8`, `2s`, `0xFFs32`) | Concrete `integer` / `unsigned integer` / `integer<N>` — defaults: missing signedness → signed; missing size → `32` |

The value must still fit the pinned type (e.g. `300s8` is a type error). Suffixed literals do **not** range-match other widths, so they disambiguate overloads such as `Sink(integer)` vs `Sink(integer<8>)` (`1s8` picks the latter). A bare integer literal that range-fits more than one overload prefers the unique default **`integer`** formal when the literal fits `integer`; `Sink(integer<8>)` vs `Sink(integer<16>)` for `Sink(1)` stays `LV00033`. Details: [semantics.md](semantics.md).

## Evaluation

`Interpret_Float` evaluates float literals to `Float_32` / `Float_64`. Semantics and IR use that evaluation from step **15**.
