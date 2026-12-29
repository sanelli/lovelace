# Compilation-unit grammar (this slice)

Syntactic grammar recognized by [`Lovelace.Compiler.Parser`](parser.md) for one compilation unit (one `.love` file). Not a full Lovelace language grammar. Productions are **non-left-recursive** (LL(k) / recursive descent).

Lexical tokens come from [token-grammar.md](token-grammar.md). Whitespace between tokens is ignored by the tokenizer and does not appear in the token stream. Flavor directives: [directives.md](directives.md).

```ebnf
compilation_unit     = { using_declaration } , [ version_attribute ] , ( program_unit | module_unit ) ;
version_attribute    = "@version" , "(" , string_literal , ")" ;
using_declaration    = "using" , qualified_identifier , ";" ;
program_unit         = "program" , identifier , "is" ,
                       { program_local_subroutine } , block , "." ;
program_local_subroutine = procedure_declaration | function_declaration ;
(* program-local: no export — Export_On_Program_Local / LV00036 *)
module_unit          = "module" , qualified_identifier , "is" ,
                       { module_declaration } , "end" , "." ;
module_declaration   = procedure_declaration | function_declaration | flavor_conditional ;
qualified_identifier = identifier , { "." , identifier } ;

procedure_declaration = ordinary_procedure | attributed_procedure ;
ordinary_procedure    = [ "export" ] , [ "immutable" ] , "procedure" , identifier ,
                        "(" , [ parameter_list ] , ")" , "is" , statement ;
(* statement already ends with ";" *)
(* `immutable` is parsed, then rejected: Immutable_On_Non_Method / LV00047 until record methods exist *)
attributed_procedure  = [ "export" ] , native_clause , [ "immutable" ] , "procedure" , identifier ,
                        "(" , [ parameter_list ] , ")" , ";" ;
(* @intrinsic / @native: signature only — no "is" body *)
function_declaration  = ordinary_function | attributed_function ;
ordinary_function     = [ "export" ] , [ "immutable" ] , "function" , identifier ,
                        "(" , [ parameter_list ] , ")" , returns_clause ,
                        "is" , function_body , ";" ;
attributed_function   = [ "export" ] , native_clause , [ "immutable" ] , "function" , identifier ,
                        "(" , [ parameter_list ] , ")" , returns_clause , ";" ;
returns_clause        = "returns" , type_name , { "," , type_name } ;
(* n ≥ 1; no parentheses after returns *)
function_body         = expression
                      | expression , "," , expression , { "," , expression } ;
(* multi-expr sugar is for returns arity n ≥ 2 (exactly n expressions); legality is semantic *)
native_clause         = "@native" , "(" , string_literal , "," , string_literal , ")"
                      | "@intrinsic" ;
block                 = { using_declaration } , [ declare_part ] , "begin" , { statement } , "end" ;
declare_part          = "declare" , variable_declaration , { variable_declaration } ;
variable_declaration  = identifier , { "," , identifier } , ":" , type_name ,
                        [ "[" , expression , "]" ] , ";" ;
(* "[" SIZE "]" is legal only when type_name is array_type; SIZE is a full expression *)
statement             = call_statement | assignment_statement | result_assignment_statement
                      | block_statement | if_statement
                      | while_statement | for_statement | do_while_statement
                      | repeat_until_statement | forever_statement ;
result_assignment_statement =
    ":=" , expression , { "," , expression } , ";" ;
(* n ≥ 1 RHS; no LHS — value-yielding block / loop result sites; legality is semantic (LV00038) *)
block_statement       = block , ";" ;
assignment_statement  = assignment_target , { "," , assignment_target } , ":=" ,
                        expression , { "," , expression } , ";" ;
assignment_target     = identifier , [ "[" , expression , "]" ] ;
(* n ≥ 1 LHS; RHS count equals LHS count **or** is 1 (tuple unpack of a single expression).
   Other LHS/RHS count pairs → Assignment_Arity_Mismatch / LV00037 at parse.
   Sequential sugar: LHS₁ := RHS₁; … ; LHSₙ := RHSₙ; in order. Leading ":=" without LHS is result_assignment_statement. *)
call_statement        = call_expression , ";" ;
call_expression       = callee_name , "(" , [ argument_list ] , ")" ;
(* same dotted MODULE.SUBROUTINE form as call statements; primary *)
if_statement          = "if" , expression , "then" , statement ,
                        { "elsif" , expression , "then" , statement } ,
                        [ "else" , statement ] ;
(* each arm body is a full statement and ends with ";" — including before elsif/else; no end if;
   else/elsif bind to the closest open if/elsif *)
while_statement       = "while" , expression , "do" , statement ;
for_statement         = "for" , identifier , "between" , additive_expression , "and" , additive_expression ,
                        [ "with" , "step" , additive_expression ] , "do" , statement ;
(* FROM/TO/STEP stop before boolean `and`/`or` so the `and` separator stays unambiguous
   (same additive band as `between` … `and` … in comparisons) *)
do_while_statement    = "do" , statement , "while" , expression , ";" ;
repeat_until_statement = "repeat" , statement , "until" , expression , ";" ;
forever_statement     = "forever" , statement ;
(* loop bodies are a single statement (often a block_statement); do/while and repeat/until
   take an extra ";" after the condition *)
callee_name           = identifier , "." , identifier , { "." , identifier } ;
argument_list         = argument , { "," , argument } ;
argument              = expression ;
expression            = if_expression | block_expression | loop_expression | disjunction_expression ;
block_expression      = block ;
(* same using/declare/begin/end as block_statement body; no trailing ";" after `end` *)
loop_expression       = while_expression | for_expression | do_while_expression
                      | repeat_until_expression | forever_expression ;
while_expression      = "while" , expression , "do" , statement ;
for_expression        = "for" , identifier , "between" , additive_expression , "and" , additive_expression ,
                        [ "with" , "step" , additive_expression ] , "do" , statement ;
do_while_expression   = "do" , statement , "while" , expression , ";" ;
repeat_until_expression = "repeat" , statement , "until" , expression , ";" ;
forever_expression    = "forever" , statement ;
(* loop expressions reuse the same productions as loop statements; do/repeat keep their trailing ";" *)
if_expression         = "if" , expression , "then" , expression ,
                        { "elsif" , expression , "then" , expression } ,
                        "else" , expression ;
(* if-expression has lowest precedence (below or / or else); else is required;
   only the taken arm is evaluated (short-circuit); statement if stays separate *)
disjunction_expression = conjunction_expression ,
                         { ( "or" | "or" , "else" ) , conjunction_expression } ;
conjunction_expression = comparison_expression ,
                         { ( "and" | "and" , "then" ) , comparison_expression } ;
comparison_expression = additive_expression ,
                        [ ( "<" | ">" | "<=" | ">=" | "=" | "<>" | "<=>" ) , additive_expression
                        | "between" , additive_expression , "and" , additive_expression ] ;
(* comparisons are non-associative — no chaining; between's middle and is form syntax *)
additive_expression   = multiplicative_expression ,
                        { ( "+" | "-" ) , multiplicative_expression } ;
multiplicative_expression = unary_expression ,
                            { ( "*" | "/" | "mod" | "rem" ) , unary_expression } ;
unary_expression      = ( "+" | "-" | "not" ) , unary_expression
                      | cast_expression
                      | primary_expression ;
(* cast has high precedence with unary (tighter than * / mod / rem) *)
cast_expression       = "cast" , "<" , type_name , ">" , "(" , expression , ")" ;
primary_expression    = integer_literal | float_literal | "true" | "false" | call_expression
                      | identifier , [ "[" , expression , "]" ]
                      | "(" , expression , ")" ;
(* VARIABLE[INDEX] is a single index; nested A[I][J] is not accepted *)
parameter_list        = parameter_group , { ";" , parameter_group } ;
parameter_group       = identifier , { "," , identifier } , ":" , [ "immutable" ] , type_name ;
(* array parameters are unsized: array<T>, not array<T>[SIZE] *)
type_name             = integer_type | float_type | boolean_type | array_type ;
array_type            = "array" , "<" , scalar_type , ">" ;
scalar_type           = integer_type | float_type | boolean_type ;
integer_type          = [ "signed" | "unsigned" ] , "integer" , [ "<" , integer_size , ">" ] ;
integer_size          = "8" | "16" | "32" | "64" ;
float_type            = "float" , [ "<" , float_size , ">" ] ;
float_size            = "32" | "64" ;
boolean_type          = "boolean" ;

flavor_conditional    = "#if" , flavor_condition , { module_declaration } ,
                        { "#elsif" , flavor_condition , { module_declaration } } ,
                        [ "#else" , { module_declaration } ] ,
                        "#end" ;
flavor_condition      = "$flavor" , "=" , string_literal ;
```

`string_literal` content for `@version` must be a module version, `MAJOR.MINOR.BUILD[-preview-name[.preview-number]]`: numeric parts are non-negative integers without leading zeroes, and the preview name is `[A-Za-z0-9-]+` ([`LV00034`](diagnostics.md) otherwise). The attribute is optional and, when present, comes after the leading usings and before `program` / `module`. Version priority: `@version`, then the library's `.loveversion`, then `lovelace compile --module-version`, then `0.0.1` ([cli.md](cli.md)).

Defaults: omitted signedness → signed; omitted integer size → 32; omitted float size → 32.

`string_literal` content for a flavor condition must be exactly `wasi`, `native`, or `web` ([`LV00012`](diagnostics.md) otherwise). Active flavor comes from `lovelace compile --flavor` (default `wasi`). Inactive arms are parsed for syntax but omitted from the AST.

| Terminal | Token |
| --- | --- |
| `"@version"` | identifier token with lexeme `@version` |
| `"program"` | keyword `program` |
| `"module"` | keyword `module` |
| `"using"` | keyword `using` |
| `"export"` | keyword `export` |
| `"procedure"` | keyword `procedure` |
| `"integer"` / `"float"` / `"signed"` / `"unsigned"` / `"boolean"` / `"array"` | matching keywords |
| `"true"` / `"false"` | boolean literal keywords (expressions / call arguments) |
| `"mod"` / `"rem"` | arithmetic keywords (multiplicative operators) |
| `"and"` / `"or"` / `"not"` / `"then"` / `"else"` / `"between"` | boolean / between keywords (`and then` / `or else` are two tokens) |
| `"cast"` / `"is"` / `"function"` / `"returns"` / `"with"` / `"step"` | cast, unit/subroutine `is`, function header, and `for` step keywords |
| `"begin"` | keyword `begin` |
| `"end"` | keyword `end` |
| `"declare"` | keyword `declare` |
| `"if"` / `"elsif"` | keyword `if` / `elsif` (statements and if-expressions) |
| `"while"` / `"for"` / `"do"` / `"repeat"` / `"until"` / `"forever"` | loop keywords |
| `"#if"` / `"#elsif"` / `"#else"` / `"#end"` | directive tokens |
| `identifier` | identifier (including `@foo`, Unicode names; also `import` / `native`) |
| `"$flavor"` | system-variable token (directive conditions) |
| `string_literal` | double-quoted string (no escapes in this slice) |
| integer / float literals | `Integer_Literal` / `Float_Literal` tokens |
| `";"` / `"."` / `"("` / `")"` / `"["` / `"]"` / `","` / `":"` / `":="` / `"<=>"` / `"<="` / `"<>"` / `">="` / `"<"` / `">"` / `"="` / `"+"` / `"-"` / `"*"` / `"/"` | punctuation |
| integer sizes in types | `Integer_Literal` tokens `8` / `16` / `32` / `64` |

Operator precedence (high → low): `( … )` overrides; unary `+` / `-` / `not` and **`cast<TYPE>(…)`** (same high band); then `*` / `/` / `mod` / `rem` (left-assoc); then binary `+` / `-` (left-assoc); then comparisons / `between` / `<=>` (**non-associative**); then `and` / `and then` (left-assoc); then `or` / `or else` (left-assoc).

Examples (all valid when tokenized then parsed):

| Source | Notes |
| --- | --- |
| `program Hello is begin end.` | Canonical program |
| `program P is declare X : integer; begin end.` | Optional non-empty `declare` before `begin` |
| `program P is begin declare Y : boolean; begin end; end.` | Nested `block_statement` (`end;`) |
| `using std.io; program Hello is begin end.` | Leading using before program |
| `program P is begin using Lib; declare X : integer; begin X := 1; end; end.` | Block-scoped using then declare |
| `program P is declare X : integer; begin X := 7; end.` | Assignment (n = 1) |
| `program P is declare A, B : integer; begin A, B := 1, 2; end.` | Multi-assignment (sequential pairs) |
| `program P is declare F : boolean; X : integer; begin F := true; while F do X := 1; end.` | `while` … `do` |
| `program P is declare I, A, B : integer; begin A := 1; B := 2; for I between A and B do I := I; end.` | `for` … `between` … `do` |
| `program P is declare F : boolean; X : integer; begin do X := 1; while F; end.` | `do`/`while` |
| `program P is declare X : integer; begin X := 1+2*3; end.` | `*` binds tighter than `+` |
| `program P is declare X : integer; begin X := (1+2)*3; end.` | Parentheses override precedence |
| `program P is declare X, A, B : integer; begin X := A mod B; end.` | `mod` / `rem` are keywords |
| `program P is declare F : boolean; X : integer; begin X := 5; F := X between 1 and 10; end.` | `between` form |
| `program P is declare F : boolean; begin F := true or false and not true; end.` | `and` binds tighter than `or`; `not` is unary |
| `module C is procedure S(V : integer) is begin end; procedure R() is begin C.S(1+2); end; end.` | Call actual is a general expression |
| `program IDENTIFIER is begin end.` | No space after `is` |
| `    program   X is begin end .  ` | Arbitrary spaces |
| `module Empty is end.` | Canonical empty module |
| `using Lib.A; module Host is end.` | Leading using before module |
| `module Foo.Bar is end.` | Dotted module name |
| `module MyModule is procedure Whatever(x : integer; y, z : float<32>) is begin end; end.` | Module procedure with Ada-style params |
| `module Lib is procedure Peek(A : immutable array<integer>) is begin end; end.` | Immutable parameter (`NAME : immutable TYPE`) |
| `module Lib is export procedure Print(Value : integer) is begin end; end.` | Exported module procedure (`Export_Flag`) |
| `module Lib is export @intrinsic procedure print(value : integer); end.` | Intrinsic (`Intrinsic_Flag`; no `is` body; IR matches closed table) |
| `program P is declare A : array<integer>[2]; begin A[0] := 1; end.` | Sized array local and indexed assignment |
| `module Lib is export @native("libx", "print_fn") procedure print(value : integer); end.` | Native FFI (`Native_Flag` + library/function; no `is` body) |
| `module Calls is procedure Sink(V : integer) is begin end; procedure Run() is begin Calls.Sink(42); end; end.` | Qualified call with integer literal arg |
| `module Math is function Pair(X : integer) returns integer, integer is X, X + 1; end.` | Multi-value `returns` + multi-expr `is` body |
| `module Host is function Double(X : integer) returns integer is X * 2; procedure Run() is declare Y : integer; begin Y := Host.Double(21); end; end.` | Call expression as assignment RHS |
| `module Bools is procedure Sink(F : boolean) is begin end; procedure Run() is begin Bools.Sink(true); end; end.` | `boolean` param + `true`/`false` args |
| `module FlavorSelect is #if $flavor = "wasi" procedure WasiOnly() is begin end; #end end.` | Flavor selection (see [samples](samples.md)) |

Usings may be **file-leading** (before `program` / `module`) **or** at the start of a **block** (before optional `declare` / `begin`). Duplicate using names and self-using (using name equals the unit name), or a nested using that shadows an enclosing using, are `Name_Clash` ([`LV00011`](diagnostics.md)). Sibling nested blocks may each `using M;`. `using … as …` is reserved and not parsed. Lexeme `import` is not a keyword — writing `import M;` fails as `Unexpected_Token`.

Not accepted in this slice: `using` after `declare` / after `begin` (wrong preamble order), `end;` after a program `end`, `module … is begin end.` (modules have no unit-level `begin`), `export` on program-local procedures, `#if` in `program` units or inside procedure bodies, empty `declare` (`declare begin`), shadowing / duplicate locals / locals that reuse unit entity or parameter names ([`LV00011`](diagnostics.md)), bare `native(…)` headers (`native` is an ordinary identifier), `@intrinsic`/`@native` together with a `begin`…`end` body, unqualified call targets (`Sink(42);` — need `MODULE.SUBROUTINE`), chained comparisons (`1 < 2 < 3`), `float<16>` / `integer<128>` / `boolean<…>`, wrong keyword order, missing final `.`, trailing tokens after `.`, `Program` / `Module` as the unit keyword (identifiers, not keywords), trailing `.` in a qualified name (`module Foo.;`), duplicate parameter names, or duplicate procedure **signatures** (same name + same ordered parameter types **and** identical `immutable` flags; return type ignored) among **surviving** declarations ([`LV00011`](diagnostics.md)). Same procedure name with different parameter types or immutable flags is allowed (overload). Float relational / arithmetic **are** accepted since step **15**. `immutable procedure` / `immutable function` parse, then fail as `Immutable_On_Non_Method` ([`LV00047`](diagnostics.md)) until record methods exist. Call-target / overload resolve, definite assignment, and typecheck run in **semantics** after parse ([`diagnostics.md`](diagnostics.md)). `@intrinsic` signature matching against the closed table is an IR concern ([`LV00025`](diagnostics.md)).

## Locked future productions (1.002 steps 26–36)

These productions are locked by roadmap 1.002 step **25**. The parser lands them with the named implementation steps. They are **not** accepted by the current compiler.

```ebnf
(* step 36 *)
primary_expression    = … | system_variable ;
system_variable       = "$line" | "$column" | "$filename" | "$filepath"
                      | "$filepathname" | "$flavor" ;
assert_statement      = "assert" , "(" , expression , [ "," , string_literal ] , ")" , ";" ;

(* step 27 *)
allocate_expression   = "allocate" , [ "<" , type_name , ">" ] , "[" , expression , "]"
                      | "allocate" , "<" , "array" , "<" , type_name , ">" , ">" , "[" , expression , "]" ;
deallocate_statement  = "deallocate" , "(" , identifier , ")" , ";" ;
(* allocate is a primary, same high band as calls / grouping *)

(* step 28 *)
type_declaration      = [ "export" ] , "type" , "record" , identifier , ";"
                      | [ "export" ] , "type" , "record" , identifier , "is" ,
                        { record_member } , "end" , ";" ;
constructor_call      = identifier , "(" , [ argument_list ] , ")" ;
method_call           = postfix_expression , "." , identifier , "(" , [ argument_list ] , ")" ;
this_method_call      = "this" , "." , identifier , "(" , [ argument_list ] , ")" ;
```

Unqualified `TRecord(…)` is a constructor call. Postfix method calls on a primary (`GetRecord().Method()`, `Arr[0].Method()`) are legal once records exist. Nested `A[I][J]` stays illegal. If a dotted prefix names a local, parameter, or module variable, parse `VARIABLE.SUBROUTINE`; otherwise `MODULE.SUBROUTINE`.

**Scopes:** each block’s usings and `declare` push names for that block only (visible inward, not outward). Nested blocks must not shadow enclosing usings/locals/parameters or clash with the unit name / subroutine names in the same unit. Sibling nested blocks may reuse the same local or using name. Semantic resolve / DA / types / unused: [semantics.md](semantics.md).

The `.love` basename (excluding the extension) must equal the program or module name, including dots for modules (`Foo.Bar.love` ↔ `module Foo.Bar is`). See [cli.md](cli.md) and [`LV00009`](diagnostics.md).
