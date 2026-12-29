# Token grammar (this slice)

Lexical grammar recognized by [`Lovelace.Compiler.Tokenizer`](tokenizer.md). Not a full Lovelace language grammar. The compilation-unit syntax for this slice is in [compilation-unit-grammar.md](compilation-unit-grammar.md). Directives: [directives.md](directives.md).

```ebnf
tokens        = { whitespace | comment | token | error } ;
token         = keyword | identifier | punctuation | integer_literal
              | float_literal | directive | string_literal | system_variable ;
keyword       = "program" | "module" | "begin" | "end" | "declare" | "export" | "using"
              | "procedure" | "integer" | "float" | "signed" | "unsigned"
              | "boolean" | "true" | "false" | "mod" | "rem" | "and" | "between"
              | "or" | "not" | "then" | "else" | "if" | "elsif" | "cast"
              | "is" | "function" | "returns"
              | "while" | "for" | "do" | "repeat" | "until" | "forever" | "with" | "step"
              | "array" | "immutable" ;
(* Locked future keywords, landed with the named 1.002 steps: allocate, deallocate
   (step 27); type, record, constructor, destructor, operator, this, private (step 28);
   assert (step 36). *)
punctuation   = ";" | "." | "(" | ")" | "," | ":" | ":="
              | "<=>" | "<=" | "<>" | "<" | ">=" | ">" | "="
              | "+" | "-" | "*" | "/" | "[" | "]" ;
directive     = "#if" | "#elsif" | "#else" | "#end" ;
string_literal = '"' , { string_character } , '"' ;
(* this slice: no escape sequences; Lexeme includes both quotes.
   Locked for 1.002 step 30: escapes \" \\ \n \r \t and \u{H…} (1–6 hex digits,
   Unicode scalar, encoded as UTF-8). Invalid escape → LV00067. Multi-line
   string literals stay illegal. Empty "" is legal. *)

system_variable = "$" , identifier_first , { identifier_continue } ;
(* not a user identifier; `$` alone is unrecognized_symbol *)

identifier    = [ "@" ] identifier_first { identifier_continue } ;
(* "@" only after start, whitespace, punctuation, directive, or string *)

integer_literal = [ "+" | "-" ] , prefixed_or_decimal , [ signedness ] , [ size ] ;
(* Leading +/- is rejected when the previous token ends a primary (identifier, literal,
   true/false, `)`, `]`), so `1+2` is three tokens rather than `1` and `+2`. *)
prefixed_or_decimal = "0b" , binary_digits | "0B" , binary_digits
                    | "0o" , octal_digits | "0O" , octal_digits
                    | "0x" , hex_digits | "0X" , hex_digits
                    | digits ;
binary_digits   = binary_run , { digit_separator , binary_run } ;
octal_digits    = octal_run , { digit_separator , octal_run } ;
hex_digits      = hex_run , { digit_separator , hex_run } ;
digits          = digit_run , { digit_separator , digit_run } ;
binary_run      = ( "0" | "1" ) , { "0" | "1" } ;
octal_run       = octal_digit , { octal_digit } ;
hex_run         = hex_or_digit , { hex_or_digit } ;
digit_run       = decimal_digit , { decimal_digit } ;
digit_separator = "_" | "'" ;
(* separators only between digits: not leading, trailing, after 0b/0o/0x, or adjacent *)
decimal_digit   = "0" | "1" | "2" | "3" | "4" | "5" | "6" | "7" | "8" | "9" ;
signedness      = "s" | "u" ;
size            = "8" | "16" | "32" | "64" ;

float_literal   = [ "+" | "-" ] ,
                  ( digits , "." , [ fraction ] , [ exponent ] , [ float_width ]
                  | digits , exponent , [ float_width ]
                  | digits , float_width ) ;
fraction        = digits ;
exponent        = ( "e" | "E" ) , [ "+" | "-" ] , digits ;
float_width     = "f32" | "F32" | "f64" | "F64" ;

whitespace    = whitespace_scalar , { whitespace_scalar } ;
(* ignored: not emitted, not part of the adjacent tokens *)

comment       = "{" , { comment_character } , "}" ;
(* ignored like whitespace; not emitted. No nesting: `{` inside a comment is an error.
   `{` / `}` inside a string_literal are not comment delimiters. *)

error         = unrecognized_symbol | invalid_utf_8 | unterminated_string_literal
              | unterminated_comment | nested_comment | stray_comment_closer ;
```

`identifier_first` / `identifier_continue` are Unicode-scalar predicates documented in [tokenizer.md](tokenizer.md). `_` is allowed; ASCII digits may continue an identifier but must not start one (except after `@`).

Scan order (longest match): float → integer → directive → string → system variable → identifier → punctuation. Exact directive lexemes (`#if`, …) still match; old Ada-style `#BASE#` integer spellings are not tokens (ordinary tokenization failure). Punctuation `:=` / `<=>` / `<=` / `<>` / `>=` are single tokens (longer forms before prefixes). Signed numeric literals (longer match) win over unary `+` / `-` punctuation.

Float forms are tried before integer forms so `1.0`, `1e3`, and `7f32` are each one `Float_Literal`. Hex prefixes win over float suffixes (`0xf` / `0xF32` are integers).

Examples:

| Source | Tokens (on success) |
| --- | --- |
| `program begin end.` | `program` `begin` `end` `.` |
| `declare X : integer;` | `declare` `X` `:` `integer` `;` |
| `X := 7;` | `X` `:=` `7` `;` |
| `module Foo.Bar is end.` | `module` `Foo` `.` `Bar` `is` `end` `.` |
| `procedure P(x : integer) is begin end;` | `procedure` `P` `(` `x` `:` `integer` `)` `is` `begin` `end` `;` |
| `export procedure Print(Value : integer) is begin end;` | `export` `procedure` `Print` `(` `Value` `:` `integer` `)` `is` `begin` `end` `;` |
| `export @intrinsic procedure print(value : integer);` | `export` `@intrinsic` `procedure` … |
| `export @native("libx", "print_fn") procedure print(value : integer);` | `export` `@native` `(` `"libx"` `,` `"print_fn"` `)` `procedure` … |
| `using Foo.Bar;` | `using` `Foo` `.` `Bar` `;` |
| `42` `-3u16` `0xFFs32` `0b1010` `0o755` | integer literals |
| `3.14` `7.` `1e3` `7f32` `2.3f64` | float literals |
| `boolean` `true` `false` | keywords |
| `#if` `#elsif` `#else` `#end` | directive tokens |
| `"wasi"` | string literal (lexeme includes quotes) |
| `$flavor = "web"` | system variable `$flavor`, `=`, string `"web"` |
| `end;` | `end` `;` |
| `Program` | identifier `Program` |
| `programmer` | identifier `programmer` |
| `modulex` | identifier `modulex` |
| `@foo` | identifier `@foo` |
| `array<integer>[10]` | `array` `<` `integer` `>` `[` `10` `]` |
| `immutable` | keyword `immutable` |
| `Immutable` | identifier `Immutable` |
| `Array` | identifier `Array` |
| `A[0]+2` | `A` `[` `0` `]` `+` `2` |
