---
name: language-definition-gaps
overview: "Lock roadmap 1.002 macro step 25: resolve every finding in 1.002-language-definition-shortcomings.md into 1.002 and the matching normative docs before steps 26–36. Docs / specification only; no compiler, Augusta, or sample implementation."
todos:
  - id: "1"
    content: "1. Create GitHub issue (roadmap 1.002 step 25 language-definition lock); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; create linked feature/<n>-language-definition-gaps from current main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-language-definition-gaps.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Envelope: mark step 25 In progress; record issue, 1A memory, 2A fallibility."
    status: completed
  - id: "5"
    content: "5. Lock §1 critical contradictions into 1.002 (memory regions, fallibility split, TString+literal, immutable/literals, assert stderr) and codegen.md."
    status: completed
  - id: "6"
    content: "6. Lock §2 upcoming-step syntax/semantics into 1.002 steps 24 and 26–36; leave no TBC on those rows."
    status: completed
  - id: "7"
    content: "7. Lock §3 completed-slice gaps (folding, wrap vs trap, float <=>, for overflow, forever, do/repeat ;, bitwise workaround, std.arrays.length bypass, step 11 eager/short-circuit)."
    status: completed
  - id: "8"
    content: "8. Allocate LV00049+ for every §4 unnamed error/warning; sync diagnostics.md. Confirm LV00045–LV00048 already listed."
    status: completed
  - id: "9"
    content: "9. Fix every §5 drift row (augusta, 1.003, 1.004, grammar, parser, semantics, literals, directives, README, 4.006, 1.002 stale lines)."
    status: completed
  - id: "10"
    content: "10. Update shortcomings file: mark every Summary / § finding Resolved with the locked rule; keep the inventory as the close checklist."
    status: completed
  - id: "11"
    content: "11. Envelope: mark roadmap 1.002 step 25 Done. Run check-encoding."
    status: completed
  - id: "12"
    content: "12. Push and open PR closing #<n>."
    status: completed
isProject: false
---

# Resolve 1.002 language-definition gaps (roadmap 1.002 step 25)

Issue: `#77` (created in step 1). Branch: `feature/77-language-definition-gaps` from `main`.

Plan file: `.cursor/plans/077-language-definition-gaps.plan.md`.

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step **25**.

Inventory: [docs/roadmap/1.002-language-definition-shortcomings.md](../../docs/roadmap/1.002-language-definition-shortcomings.md).

Prerequisite: step **24** done (`#75`). Steps **22**–**23** exist and may be revised when a later lifetime or overflow rule requires it.

**Do not implement here:** unsized `allocate`, records, `TString`, string literals, `Print`, conversions, I/O, program params, datetime, `assert`, or sample work. Those remain steps **26**–**38** after this specification is closed.

**How to execute:** one numbered step per invocation (or an explicit consecutive range). Docs only. After each doc edit: `check-encoding`. No Ada, no samples, no Augusta bodies.

User-locked forks (2026-12-29): **1A** memory, **2A** fallibility.

---

## Goal

Walk every numbered finding (§1–§6) and every Summary row. Write the chosen rule into 1.002 (and into the sibling doc that currently contradicts it) so steps **26**–**36** no longer say TBC for those rows. Leaving a TBC in place is not a valid close of this step.

Process order (locked on the roadmap):

1. Critical contradictions (§1), in shortcomings §6 order.
2. Underspecified syntax / semantics for steps **24** and **26**–**36** (§2).
3. Completed-slice gaps from steps **1**–**23** that later 1.002 APIs depend on (§3).
4. Allocate every missing `LV#####` and sync `diagnostics.md` (§4).
5. Fix cross-document drift (§5), including 1.002’s own stale lines.
6. Write each decision into the relevant later macro-step text.

---

## Locked decisions

These close every TBC / contradiction named by step **25**. Record them on 1.002 in envelope / lock steps **4**–**9**. Later implementation steps **must** follow these locks; they must not reopen them.

### 1.1 Memory lifetimes (user 1A)

One wasm64 linear memory (index **0**). Two regions:

| Region | What lives there | Reclaim |
| --- | --- | --- |
| **Scoped bump** | Sized step **23** scalar arrays; compiler scratch (print digit buffers, Canonical ABI scratch) | `Memory_Save` at block entry; `Memory_Restore` at block exit. Nested blocks nest Save/Restore |
| **Process heap** | User `allocate` / `deallocate`; record locals and returned records; sized and unsized **record** arrays; interned string-literal backing arrays; module-level sized arrays (process lifetime) | Freelist. `deallocate` really frees. Literals are interned once and **never** deallocated |

Rules:

- A block that declares a sized scalar array still Save/Restore. Heap objects allocated inside that block **survive** Restore.
- User `allocate` never comes from the scoped bump. Arena LIFO deallocate is no longer the user-heap contract.
- `--memory-strategy arena|arena-large` remains the **scoped-bump** strategy. The heap freelist is independent of that flag.
- Block / subroutine / program exit order: run record destructors **LIFO** (declaration order reversed), including field destructors after the record’s own destructor body; **then** scoped `Memory_Restore`.
- A function that **returns** a local record **moves** it: skip that local’s destructor; the caller owns the heap object. Same for a value-yielding block / loop that yields a record.
- Record **parameters** are not destroyed by the callee (caller owns them; step **24** pointer ABI).
- String-literal backing arrays live on the heap, are interned by decoded content, and survive every Restore. `TString` destructor skips deallocate when the literal flag is set.
- Update [docs/codegen.md](../../docs/codegen.md) with the same two-region rule. Revise step **22** / **23** lifetime text: sized **scalar** arrays keep Save/Restore; anything user-owned, returned, interned, or destructor-bearing uses the heap.
- No new LIR opcodes required for the split if heap allocate/deallocate reuse `Memory_Allocate` / `Memory_Deallocate` with a distinct runtime helper pair. If later implementation needs a flag or extra helper names, that is an implementation detail of steps **27**–**28**, not a reopen of the two-region lock. Prefer documenting reserved heap helpers next to the existing `std.memory.native.$…` names when the split is written into codegen.

### 1.2 Fallibility (user 2A)

`null` stays banned. `optional<T>` stays in 2.007 / 2.010. No exceptions.

**Programming errors trap** (same family as array bound checks, OOM, failed `cast`, divide by zero):

- `TString.Byte(Index)` when `Index` is not in `0 .. Length-1`
- `TString.Set` when `Position + Bytes length` exceeds `Allocated()`
- User `deallocate` of a live unsized local is success; double-free of an already-deallocated local is a trap (the local is not definitely assigned after the first deallocate, so a second source-level `deallocate` of that name is first a DA / illegal-operand error; a second free through an alias still traps)

**Expected I/O / parse / locale / argv failures** return `(Value, Ok : boolean)` using step **21** multi-value returns. On `Ok = false`, `Value` is that type’s default (`0` / `0.0` / empty `TString`). Callers that need the value must test `Ok`.

Apply to:

| API | Signature lock |
| --- | --- |
| Every `StringTo*` | `function StringToInteger(Value : immutable TString) returns integer, boolean` (and the matching width / float / locale overloads) |
| `SetLocale` | `function SetLocale(Name : immutable TString) returns boolean` (`false` = unknown / invalid locale; process locale unchanged) |
| `std.io.ReadInteger32` | `function ReadInteger32() returns integer, boolean`. `Ok = false` on EOF, parse failure, or overflow. Module **`std.io`**. Flavor wasi synthesizes stdin; native / web stub with `(0, false)` until those flavor roadmaps wire a host read |
| Program argv parse | `_start` calls the matching `StringTo*` / boolean parse. `Ok = false` **traps** (no guest recovery at process entry). Missing argv still default-inits the parameter |

`Byte` is **not** `(Value, Ok)`. `--no-array-bound-checks` also omits the `Byte` trap, matching array indexing.

Boolean argv: only the exact strings `true` and `false` (case-sensitive). Anything else → `Ok = false` → `_start` traps.

### 1.3 `TString` + numeric literal

Overload / operator resolution for a **bare integer literal** actual:

1. Collect every overload whose formal range-fits the literal (current rule).
2. If more than one remains, and **exactly one** remaining formal is default **`integer`** (signed 32) and the literal fits `integer`, pick that overload.
3. Otherwise keep `Ambiguous_Call` (`LV00033`). Callers may still pin with a suffix (`42s32`, `42u8`) or `cast`.

So `"count: " + 42` binds `TString.operator+(Value : integer)` once step **31** adds numeric `operator+`. Bare `Sink(1)` vs `Sink(integer)` / `Sink(integer<8>)` still prefers `integer` under this tie-break. Two non-default widths with no `integer` candidate stay `LV00033`.

Write the rule into [docs/semantics.md](../../docs/semantics.md) overload resolution.

Bare **float** literals keep the existing default width `float<32>`.

### 1.4 `immutable` on strings / literals / by-value scalars

Revise step **24**:

- An **immutable actual** for `LV00048` is a **by-reference** value: an immutable array, later an immutable record / `TString` / immutable field / immutable `this`.
- **By-value** scalars (`integer*`, `float*`, `boolean`) are copied. An immutable scalar name **may** be passed to a mutable scalar formal. `LV00048` does not apply to scalars.
- A **string literal** `TString` is an **immutable actual**. It must not match a mutable `TString` formal.
- Numeric / boolean / non-string literals, indexed scalar copies, and other non-name scalar expressions stay mutable actuals.
- Literals of by-reference type are immutable actuals.

Upcoming signatures (write `immutable` into steps **29**–**31**):

- `IsValidUTF8(Bytes : immutable array<unsigned integer<8>>) returns boolean`
- `Join(Left, Right : immutable TString) returns TString`
- `TString.operator+` : method is `immutable`; RHS is `immutable TString` or a numeric type (numeric is by-value)
- `SetLocale(Name : immutable TString) returns boolean`
- `GetLocale() returns TString` (returns a copy; caller may mutate the copy)
- `Print(Value : immutable TString)` already locked
- `std.arrays.length` already accepts an immutable array

`Join` / `operator+` / `IsValidUTF8` / `SetLocale` without those `immutable` marks would reject literal and `Print` actuals under `LV00048`.

### 1.5 `assert` stderr

Rename the stdout octet intrinsic (see §2.5). Add a matching stderr intrinsic. Do **not** lower `assert` through `Print`.

| Intrinsic | Stream | Visibility |
| --- | --- | --- |
| `@intrinsic procedure PrintUTF8Byte(Byte : unsigned integer<8>);` | stdout | non-exported |
| `@intrinsic procedure PrintStderrUTF8Byte(Byte : unsigned integer<8>);` | stderr | non-exported |

- WASI: stdout stays `wasi:cli/stdout@0.3.0`; stderr is `wasi:cli/stderr@0.3.0` (same write-via-stream shape).
- Web: stdout → console; stderr → `console.error` (or the host equivalent). Record in 1.003.
- Native: stdout / stderr OS writes via libaugusta. Record in 1.004.
- Enabled `assert` lowering: format the critical line, write each octet with `PrintStderrUTF8Byte`, then trap.
- If a flavor has no distinct stderr, write the same critical path used by other fatal diagnostics; the line must still be visible under wasmtime / CLI.

### 2.1 Step 24 leftovers

- `LV00045`–`LV00048` are already in [docs/diagnostics.md](../../docs/diagnostics.md). This step only re-reads that table and fixes any remaining mismatch with step **24** text.
- Multi-parameter overload: rank each parameter independently with the step **24** mutable/immutable rule. If two or more overloads remain after that ranking → `LV00033`. No further “wins more parameters” tie-break. Example: `(integer, immutable array<integer>)` vs `(immutable integer, array<integer>)` with mutable actuals is `LV00033`.

### 2.2 Step 26 program / module structure

- Comma-grouped module variables `A, B : TYPE;` are legal (same grouping as locals).
- Sized array module variables `Buf : array<T>[SIZE];` are legal. `SIZE` must be **foldable** (see §3). Evaluated once at process start, **before** the program body, in declaration order. Never reclaimed by scoped Restore. Live until process end.
- Unsized array module variables are **illegal** in 1.002 (they cannot be default-initialized). Diagnostic: new code (see §4).
- Record module variables are legal once records exist. Zero-parameter constructor runs at process start in declaration order. Destructor runs at process end in reverse declaration order, after the program body and after `_start` has the exit status.
- Module variables are **not** `export`ed in 1.002. Other modules cannot name them.
- A record field or method that reuses a module-variable name is **legal**. Methods do not see module variables; `Field` / `this.Field` bind inside the record. No `Name_Clash` for that pair.
- Incomplete `type record T;` that is never completed → error.
- Incomplete `T` **may** appear in subroutine parameter / return signatures and in field types of a later record. A **value** of `T` (local, allocate, constructor call, field access) requires the completing definition.
- `export` must match on the incomplete declaration and the completing definition. Mismatch → error.
- Visibility: types and module variables are visible **only after** declaration. Module / program-local **subroutines** stay collected up front (forward / mutual calls stay legal).
- `#if` may wrap types, module variables, and subroutines in a module. Inactive arms are parsed and discarded, same as today. `#if` stays illegal in programs and in subroutine bodies.
- Unused analysis `LV00028` / `LV00029` **applies** to module variables.

### 2.3 Step 27 allocate / deallocate

- Bare `allocate[N]` is legal only when the expected type is a unique unsized `array<T>`: assignment into an unsized array local, a call actual whose resolved formal is that array type, or a typed result context. No expected type, or two possible array types → error (`Ambiguous_Allocate` or `Type_Mismatch`).
- `allocate<T>[N]` and `allocate<array<T>>[N]` stay legal and pin `T`.
- Unsized-array assignment: **only** an `allocate…` result may be stored into an unsized array local. Copy / move / alias of another unsized array stays **invalid** (`LV00043`). Delete the step **27** “if copy/move is locked” TBC.
- `deallocate` is a **statement keyword form**: `deallocate(A);`. Multi-operand `deallocate(A, B);` is illegal.
- Illegal `deallocate` operands (compile-time): sized step **23** local, array parameter, `immutable` array, unassigned unsized local, any non-array.
- After `deallocate(A)`, `A` is not definitely assigned.
- Passing an unsized array to a helper aliases the same heap object. `deallocate` of a parameter is illegal, so the helper cannot free the caller’s array. Double-free through a remaining alias traps.
- `allocate` is a primary (same high band as calls / grouping). Add `allocate` / `deallocate` and precedence to token grammar and compilation-unit grammar **in this docs step** as the locked future productions; the parser itself lands in step **27**.

### 2.4 Step 28 records

**Bodies.** Record methods use the step **16** rule: ordinary procedure `is` *statement*; ordinary function `is` *function_body* `;`. There is **no** extra method `end;`. A `begin`…`end;` statement is the way to write a multi-statement method. Rewrite the step **28** illustrative example to drop the spurious `end;`.

**Constructors / destructor.**

```love
[export | private] constructor [( PARAMS )] is statement
destructor is statement
```

- Zero-parameter constructor may omit `()`.
- `export` / `private` on constructors follow method visibility. Step **29** `private` constructor is legal.
- No constructor chaining keyword. A constructor initializes fields; it may call methods.
- `immutable` on a destructor is illegal.
- `@intrinsic` is legal only on the compiler literal constructor (closed table). Other `@intrinsic` constructors follow unknown-intrinsic rules.
- `foo : TRecord;` calls the zero-parameter constructor. If that constructor is `private`, the declaration is legal only in the defining module; elsewhere → visibility error.
- Destructor cannot be invoked from source.

**Lifecycle.**

- Return / yield of a local record: **move** (destructor skipped). No extra copy.
- Destructors skip parameters.
- Destruction order: LIFO locals; after a record’s destructor body, destroy fields in reverse field-declaration order.
- `X := Y`: call `operator:=`. The compiler does **not** auto-destroy `X` first. User `operator:=` must free owned heap and must handle `X := X`. Generated shallow copy does not free the previous array / record-field aliases (document the double-free risk). `TString` **must** define `operator:=` that frees a non-literal previous array.
- Default shallow copy of unsized-array fields is legal in 1.002; ownership discipline is the type author’s.

**Fields / `this`.**

- Methods may write `Field` or `this.Field`.
- Methods may access another instance’s fields of the **same** record type (`Other.Field`). Required by `TString.operator:=` and `Join`. Outside the record, `V.Field` stays illegal.
- `this` is non-assignable (same as a parameter). `Foo(this)` is legal. `:= this` yields a **copy** via `operator:=` (the parameter/receiver is not moved).
- Fields cannot be marked `export` or `private`.
- Recursive record fields (`Next : TRecord` inside `TRecord`) are illegal in 1.002 (no pointers). Incomplete types in **other** records’ fields are legal once both complete.
- Built-in record `=` / `<>` do not exist. 1.002 **does** allow `operator=` and `operator<>` as functions so `TString` comparison and `assert(S = "ok")` can be written. Other relationals, `between`, `<=>`, `mod`, `rem` stay later (2.005 for strings).

**Operators.**

- `operator:=` mutates `this` in place. The `returns TRecord` value is **discarded** in an assignment statement. Assignment is a statement; `X := Y := Z` is illegal.
- `operator+` / `-` / `*` / `/` may be `immutable`. Unary `operator-` is not in 1.002. `numeric + TRecord` is not required.
- Record operators use the same precedence / associativity as the built-in operators.
- `operator=` / `operator<>` : `immutable function operator=(VAR : TYPE1) returns boolean` (and `<>`).
- `operator cast` from a record uses hidden `this`: `immutable function operator cast() returns TYPE1`. Cast **to** a record keeps an explicit source: `function operator cast(VAR : TYPE1) returns TRecord`. At least one side is `TRecord`; not both. If both types define a matching cast, prefer the **destination** type’s cast; if both still match → `LV00033`.
- Read `operator[]` must be `immutable`. `A[B] := C` evaluates `A`, `B`, `C`. Chained `A[B][C]` stays illegal in 1.002.

**Calls / visibility.**

- Grammar adds: unqualified `TRecord(…)` constructor calls; `this.Method()`; postfix method calls on a primary (`GetRecord().Method()`, `Arr[0].Method()`). Nested `A[I][J]` stays illegal.
- If the dotted prefix names a local, parameter, or module variable, parse `VARIABLE.SUBROUTINE`. Otherwise `MODULE.SUBROUTINE`. A `using` cannot reuse a local name (`LV00011`).
- `private` is **per type**: methods of that record, including on `Other`, may call private methods and read fields. Same-module non-method code sees non-`private` methods. `std.strings.Set` is a non-exported method, visible in `std.strings` only.

### 2.5 Steps 29–31 strings / print / locale

**String literals (step 30 tokenizer / semantics):**

- Escapes: `\"`, `\\`, `\n`, `\r`, `\t`, `\u{H…}` (1–6 hex digits, Unicode scalar, encoded as UTF-8). Invalid escape → error.
- Multi-line string literals are illegal (a raw newline inside `"…"` is unterminated / invalid).
- Empty `""` is legal.
- Backing arrays are interned once per decoded content on the process heap. Evaluating the same literal in a loop does not leak.

**`TString`:**

- `CountCharacters` on invalid UTF-8: each ill-formed octet counts as one character.
- `Byte` traps on OOB; omitted when `--no-array-bound-checks`.
- `operator:=`: self-assign is a no-op; previous non-literal heap array is freed; assigning a literal aliases and sets the literal flag; assigning a non-literal onto a literal destination allocates and copies.
- `Set` signature: `procedure Set(Position : unsigned integer<32>; Bytes : immutable array<unsigned integer<8>>);` — module-visible, not `export`. Trap if the range exceeds `Allocated()`. Does not grow.
- Literal constructor lives **on the record**: non-exported `@intrinsic constructor` (compiler-invoked). Closed table matches that signature.
- Bare `unsigned integer` means `unsigned integer<32>`. Write `<32>` in new Augusta signatures.
- `Join` / `operator+` / `IsValidUTF8` / `SetLocale` take `immutable` as in §1.4.

**Print rename.**

- Replace every `PrintUTF32String` and `PrintUTF8Character` with **`PrintUTF8Byte`** (one stdout octet). Same closed-table / non-export / flavor notes.
- User modules cannot call it: ordinary non-`export` (`LV00018`). No extra diagnostic.
- `std.io.print(value : integer)` stays integer-only. `Print` takes `immutable TString`. Case distinction is intentional.
- Native / web `std.io` arms use the same Lovelace `print` / `Print` bodies once that flavor’s `PrintUTF8Byte` row exists; until then empty stubs stay allowed.

**Conversions (step 31) — exact names:**

Type token in the name: `Integer` (`integer` / `integer<32>`), `Integer8`, `Integer16`, `Integer64`, `UnsignedInteger`, `UnsignedInteger8`, `UnsignedInteger16`, `UnsignedInteger32`, `UnsignedInteger64`, `Float` (`float` / `float<32>`), `Float64`.

- To string: `IntegerToString(Value : integer) returns TString`, plus locale overload `IntegerToString(Value : integer; Locale : immutable TString) returns TString`. Same pattern for every type token.
- From string: `StringToInteger(Value : immutable TString) returns integer, boolean`, plus `StringToInteger(Value : immutable TString; Locale : immutable TString) returns integer, boolean`. Same pattern for every type token.
- Default locale name: **`"C"`**.
- 1.002 `IntegerToString` / `print(1000)` emit a leading `-` when negative and **no** grouping separators and no locale decimal comma. Full locale formatting stays in 2.005.
- `TString.operator+` for a numeric type converts with the matching default `*ToString`, then `Join`.

### 2.6 Steps 32, 33, and 35

- `std.io.ReadInteger32() returns integer, boolean` as in §1.2.
- `std.random.GenerateRandomInteger32() returns integer`. Map host 32 random bits by clearing the sign bit (`and 0x7FFF_FFFF`), yielding a uniform value in `0 .. Integer_32'Last`. Flavor wasi first; native / web stub returns `0` until those roadmaps wire a host RNG. Document the stub.
- `std.datetime.Now() returns unsigned integer<64>, unsigned integer<32>`: WASI wall-clock **seconds** since Unix epoch, then **nanoseconds** in that second. Flavor wasi synthesizes the clock; web / native empty stubs return `(0, 0)` until later flavor work.
- Step **38** `{DATETIME}`: until 2.005 datetime→string exists, the sample prints the two `Now` components numerically. The final `TString` form waits on 2.005. No datetime format API in 1.002.

### 2.7 Step 34 program params / return

- First program parameter binds **`argv[1]`**. `argv[0]` (executable name) is ignored.
- `_start` implicitly loads `std.strings` and, when needed, `std.environment`. The program does **not** need `using std.strings;` for argv conversion. That implicit load does not emit `LV00017` / unused-using for the user unit.
- `program Foo() is` (empty parentheses) is legal and equals `program Foo is`.
- `immutable` program parameters are legal (`NAME : immutable TString`, etc.).
- Extra argv values past the declared parameter count are **ignored**.
- Boolean argv: exact `true` / `false` only (see §1.2).
- Invalid argv: `_start` traps.
- Exit status: the returned integral value must be in **`0 .. 255`**. Negative or `> 255` **traps**. WASI / POSIX / native / web map that byte to the host status.
- `program P returns integer` with **no** bare `:=` is legal; exit status is **`0`**. Functions still require a yielded value (step **21**).
- Bare `:=` **scoping:** a bare `:=` in a program or function **statement** body, including `if Flag then := 1;`, writes the program / function result. A bare `:=` inside a nested `begin`…`end` or loop still binds to **that** construct’s result temp. `if Flag then begin := 1; end;` does **not** set the program / function result (`LV00040` if that inner result is dropped).
- Non-integral or `>32`-bit `program … returns` → error. Bare `:=` in a program **without** `returns` reuses `LV00038`.

### 2.8 Step 36 assert / `$…`

- `--enable-assertions` off: `assert` is still parsed and typechecked. Names in `Cond` **count as uses** (suppress `LV00028` / `LV00029`). Unassigned reads in `Cond` still fail `LV00026`. `Cond` is analyzed like an `if` condition: assigns inside a `block_expression` in `Cond` do **not** credit DA of the enclosing flow.
- `$filepath` for a bare filename is `""`. Rewritten path literals use POSIX `/` on every flavor. No trailing separator.
- `assert` second argument is a **string literal only**. `$filename` and other expressions are illegal there.
- `system_variable` is a `primary_expression`.
- Unknown `$…` name → new diagnostic.

### 3 Completed-slice gaps

- **Foldable** integer expressions: integer literals, grouping, unary `+` / `-`, and binary `+` `-` `*` `/` when both sides fold and the divisor is non-zero. This matches today’s `Try_Fold_Integer`. `mod` / `rem` and non-literal leaves are not foldable. Use this definition for foldable `SIZE`, foldable indexes, and literal-foldable casts.
- **Integer arithmetic:** `+` `-` `*` and unary `-` **wrap**. `/`, `rem`, and `mod` by zero **trap**. Signed `INT_MIN / -1` and `INT_MIN rem -1` **trap** (Wasm `div_s` / `rem_s`). Signed `mod -1` follows Ada `mod` after that `rem` rule. Unsigned `/` `rem` `mod` never hit the signed overflow case. Align 1.002 and [docs/ir-generator.md](../../docs/ir-generator.md).
- **Floats:** `NaN <=> X` and `X <=> NaN` **trap**. Do not return `0` for unordered. `-0.0 = +0.0` is true; `-0.0 <=> +0.0` is `0`. `cast<integer>(NaN)` and `cast<integer>(±Inf)` **trap** (already Wasm trunc). Update codegen: spaceship must trap on unordered, not yield `0`.
- **`for` increment:** after the body, if `STEP > 0` and `INDEX > TO - STEP`, exit **without** wrapping; same for negative `STEP` and `TO`. The loop must terminate when `TO` is `Integer_32'Last`. Rewrite the step **19** runtime sketch.
- **`break` / `continue` / `exit`:** not in 1.002. Defer to 2.001. `forever` stays non-returning. Keep `LV00041`. Guess-game loops use `while`.
- **`do` / `repeat` expressions:** keep the trailing `;` (current grammar). Document `X := do S; while C;;`.
- **Bitwise / shifts:** not in 1.002. `IsValidUTF8` and `CountCharacters` use arithmetic, `mod`, and range checks on `unsigned integer<8>`.
- **`std.arrays.length`:** document the closed-table bypass: the source declaration writes `array<integer>`, and resolve matches every legal element type `T` until generics (2.007).
- **Step 11:** replace “locked in issue” with eager `and` / `or` and short-circuit `and then` / `or else`.

### 4 Diagnostics

`LV00045`–`LV00048` are already registered. Last current stable code is `LV00048`. Allocate:

| Code | Name | Kind | When |
| --- | --- | --- | --- |
| `LV00049` | Declaration_After_Declare | error | Type or subroutine after program `declare` |
| `LV00050` | Incomplete_Type_Never_Completed | error | `type record T;` with no completing definition |
| `LV00051` | Record_Export_Mismatch | error | `export` differs on split record decl / def |
| `LV00052` | Unsized_Module_Array | error | Unsized `array<T>` module variable |
| `LV00053` | Illegal_Deallocate | error | `deallocate` of sized local, parameter, immutable, unassigned, or non-array |
| `LV00054` | Ambiguous_Allocate | error | Bare `allocate[N]` with no unique expected array type |
| `LV00055` | Export_Method_On_Hidden_Type | **warning** | `export` method on a non-`export` record type |
| `LV00056` | Private_And_Export | error | Same record subroutine marked `private` and `export` |
| `LV00057` | Immutable_Receiver_Call | error | Non-`immutable` method on an immutable receiver / `this` |
| `LV00058` | Illegal_Destructor_Call | error | Destructor invoked from source |
| `LV00059` | Illegal_Operator_Call | error | `operator…` called by name |
| `LV00060` | Recursive_Record_Field | error | Field type is the enclosing record |
| `LV00061` | External_Field_Access | error | `V.Field` outside the record |
| `LV00062` | Invalid_Operator_Cast | error | `operator cast` with neither or both types equal to `TRecord` |
| `LV00063` | Invalid_Operator_Kind | error | `procedure operator+` or wrong `operator[]` kind |
| `LV00064` | Illegal_Program_Return | error | Non-integral or `>32`-bit `program … returns` |
| `LV00065` | Unknown_System_Variable | error | Unknown `$…` name |
| `LV00066` | Assert_Message_Not_Literal | error | `assert` second argument is not a string literal |
| `LV00067` | Invalid_String_Escape | error | Bad `\` escape or illegal `\u{…}` |
| `LV00068` | Allocate_On_Non_Array | error | `allocate` whose target is not `array<T>` |

Reuse:

- Module variable named inside a record method as if it were in scope → `Unresolved_Name` (`LV00031`) if someone writes the module name; field/method vs module-variable **declaration** is not a clash (see §2.2).
- Multiple destructors → `Name_Clash` (`LV00011`).
- Mutate a field in an `immutable` method → `Store_To_Immutable` (`LV00046`).
- Bare `:=` in a program without `returns` → `Illegal_Result_Assignment` (`LV00038`).
- Incomplete type used as a **value** before completion → `Type_Mismatch` (`LV00027`).

Update [docs/diagnostics.md](../../docs/diagnostics.md). Add `LV00055` to the warning-code list. Point `LV90001` retirement at 1.002 step **27**.

Compiler emission of these codes lands with the later implementation steps. This step assigns sequential `LV00049`–`LV00068`. Temporary codes stay in the `9XXXX` range (`LV90001`).

### 5 Cross-document drift

Fix every shortcomings §5 row:

| Doc | Fix |
| --- | --- |
| [docs/augusta.md](../../docs/augusta.md) | `PrintUTF8Byte`; drop `PrintUTF8Character` |
| [docs/roadmap/1.003-roadmap-print-integer-web.md](../../docs/roadmap/1.003-roadmap-print-integer-web.md) | `std.io`; `$flavor = "web"`; `PrintUTF8Byte`; stderr note |
| [docs/roadmap/1.004-roadmap-print-integer-native.md](../../docs/roadmap/1.004-roadmap-print-integer-native.md) | `std.io.print`; stderr note |
| 1.002 | LIR opcodes **115–130**; step **2** Done (`#37`); closed table includes `std.arrays.length`; step **7** Done (`#47`); `LV90001` retires in step **27** |
| [docs/compilation-unit-grammar.md](../../docs/compilation-unit-grammar.md) | `float_literal`; terminals `cast` `is` `function` `returns` `with` `step`; float ops accepted; future `system_variable` / `allocate` / `deallocate` / record calls as locked productions |
| [docs/parser.md](../../docs/parser.md) | `program`/`module` `is` form; `function` in module declarations; AST kinds for float, cast, call, block, loop, if-expression, indexing |
| [docs/semantics.md](../../docs/semantics.md) | “implicit-cast” → explicit cast / assignability; drop stale “value-yielding out of scope”; literal `integer` tie-break; scalar vs by-reference `immutable` |
| [docs/literals.md](../../docs/literals.md) | Note future `TString`; 64-bit literal targets; float evaluation in scope |
| [docs/directives.md](../../docs/directives.md) | `using … as …`, not `import` |
| [docs/roadmap/README.md](../../docs/roadmap/README.md) | 2.001: beyond step **20**; numerics/casts moved to 1.002 step **15** |
| [docs/roadmap/4.006-roadmap-testing-framework.md](../../docs/roadmap/4.006-roadmap-testing-framework.md) | Keep language `assert` at 1.002 step **36** |
| [docs/ir-generator.md](../../docs/ir-generator.md) / [docs/codegen.md](../../docs/codegen.md) | Wrap vs trap; float `<=>` NaN trap; two-region memory |

Also mark [docs/roadmap/1.002-language-definition-shortcomings.md](../../docs/roadmap/1.002-language-definition-shortcomings.md) findings **Resolved** with the locked rule (do not delete the inventory).

### Out of scope

- Compiler / Augusta / sample implementation of steps **24** and **26**–**38**
- `optional<T>`, exceptions, generics, pointers, `@shared`, bitwise operators, `break` / `continue`
- New sample folders

---

## Current baseline

Step **24** is Done. `diagnostics.md` already lists `LV00045`–`LV00048`. Step **25** is Not started. The shortcomings file still describes the pre-lock gaps. Steps **26**–**36** still contain TBC rows this plan closes. Compiler folding already accepts literal `+` `-` `*` `/`. Integer arithmetic already wraps. Float spaceship currently yields `0` on NaN. Memory is still one bump arena. Stdout print is still synthesized `native-print-integer` / `std.io.print`. Issues **#37** and **#47** are closed; 1.002 still says those steps are in progress.

```mermaid
flowchart TD
  inventory["shortcomings §1–§6"] --> lock1["Lock §1 contradictions"]
  lock1 --> lock2["Lock §2 steps 24 and 26–36"]
  lock2 --> lock3["Lock §3 completed-slice gaps"]
  lock3 --> codes["Assign LV00049–LV00068"]
  codes --> drift["Fix §5 doc drift"]
  drift --> close["Mark step 25 Done"]
```

---

## Files to edit

- [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) — every locked row; stale step 2 / 7 / opcode / `PrintUTF32String` lines; steps **26**–**36** TBC text
- [docs/roadmap/1.002-language-definition-shortcomings.md](../../docs/roadmap/1.002-language-definition-shortcomings.md) — Resolved notes
- [docs/codegen.md](../../docs/codegen.md), [docs/ir-generator.md](../../docs/ir-generator.md)
- [docs/diagnostics.md](../../docs/diagnostics.md)
- [docs/semantics.md](../../docs/semantics.md), [docs/parser.md](../../docs/parser.md)
- [docs/compilation-unit-grammar.md](../../docs/compilation-unit-grammar.md), [docs/token-grammar.md](../../docs/token-grammar.md)
- [docs/literals.md](../../docs/literals.md), [docs/directives.md](../../docs/directives.md), [docs/augusta.md](../../docs/augusta.md)
- [docs/roadmap/README.md](../../docs/roadmap/README.md), [docs/roadmap/1.003-roadmap-print-integer-web.md](../../docs/roadmap/1.003-roadmap-print-integer-web.md), [docs/roadmap/1.004-roadmap-print-integer-native.md](../../docs/roadmap/1.004-roadmap-print-integer-native.md), [docs/roadmap/4.006-roadmap-testing-framework.md](../../docs/roadmap/4.006-roadmap-testing-framework.md)
- Forward notes only if a sibling roadmap still contradicts a lock (2.001 break, 2.002 `LV90001`, 2.005 `=` / datetime format)

No Ada. No TextMate. No samples.

---

## Close checklist

A finding is closed only when 1.002 (or the named sibling doc) states the rule in this plan and no TBC remains on that row.

- [x] §1.1 two-region memory + destructor / Restore order + codegen
- [x] §1.2 trap vs `(Value, Ok)` split on every listed API
- [x] §1.3 bare integer literal prefers `integer`
- [x] §1.4 `immutable` signatures, literal `TString` immutable, scalar pass-by-value exception
- [x] §1.5 `PrintStderrUTF8Byte` + flavor stderr
- [x] §2.1 multi-parameter `LV00033`; `LV00045`–`LV00048` confirmed
- [x] §2.2–§2.8 every bullet in shortcomings §2
- [x] §3 items 1–9
- [x] §4 every unnamed error / warning has a code or an explicit reuse
- [x] §5 every drift row
- [x] Summary table areas all Resolved
- [x] Steps **26**–**36** contain no TBC for rows this step owns

---

## Execution steps

1. Create GitHub issue (roadmap 1.002 step 25 language-definition lock); record `<n>`. **Done:** `#77`.
2. Sync main; `gh issue develop 77 --name feature/77-language-definition-gaps --checkout --base main`. **Done.**
3. Save plan as `.cursor/plans/077-language-definition-gaps.plan.md` with `#77`. **Done.**
4. Envelope: mark step 25 **In progress**; record `#77`, memory **1A**, fallibility **2A**. **Done.**
5. Lock §1 critical contradictions into 1.002 and `codegen.md`. **Done.**
6. Lock §2 upcoming-step syntax / semantics into 1.002 steps **24** and **26**–**36**. **Done.**
7. Lock §3 completed-slice gaps; align `ir-generator.md` / `codegen.md` / step **11** / step **19**. **Done.**
8. Assign sequential `LV00049`–`LV00068` in `diagnostics.md`; confirm `LV00045`–`LV00048`; retarget `LV90001`. **Done.**
9. Fix every §5 drift row. **Done.**
10. Mark shortcomings findings Resolved. **Done.**
11. Envelope: mark step 25 **Done**. `check-encoding`. **Done.**
12. Push and open PR closing `#77`. **Done.**
