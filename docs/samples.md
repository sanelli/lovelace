# Samples

The [`samples/`](../samples/) tree holds focused `.love` programs and modules for end-to-end checks (CLI compiles, integration tests, manual runs). Compile with [`lovelace compile`](cli.md).

Integration tests (`lovelace/lovelace/integration_tests`) require `wasm-tools` and `wasmtime` on `PATH`, compile these samples (suppressing `[info]` stdout), validate every `.wasm`/`.wat`, and **run** only program/entrypoint artifacts. See the integration-tests Cursor rule.

## Policy

Roadmap [1.002](roadmap/1.002-roadmap-replace-synthesized-print.md) macro step 9 locks **exactly four** sample sets for the rest of 1.002. Grow these folders as later steps land; **do not** add a new one-off `samples/<feature>/` folder per feature. **Do not** add a sample whose purpose is `@intrinsic` (that stays in Augusta / compiler tests).

- **Never** place a `.love` file directly in `samples/` (always use one of the four folders).
- Companion modules are allowed only when required for `using` / resolution / overload.
- Keep sample `program` / `module` identifiers identical to the `.love` basename (excluding the extension; dots allowed for modules).

## Current samples

| Path | Feature |
| --- | --- |
| [`samples/io/Io.love`](../samples/io/Io.love) | Program + `std.io.print`: `@version`, emoji local, `:=` / multi-assignment, value-yielding block expression (`Value := begin := Value; end;`), arithmetic (incl. `integer<64>` / `integer<8>` / `unsigned integer<8>` / `float` via `cast<>`), comparisons / `between` on mixed widths, boolean ops, digit separators / bases, nested `declare`, `if` / `elsif` / `else` statements (nested + block arm) and expressions, zero-trip `while` / `for … between … do` (stdout unchanged), digit-like `cast<unsigned integer<8>>(… rem 10)`, program-local `function` + call expression / multi-return unpack, qualified call with expression actual, sized `array<integer>[2]` buffer with indexed store/load, `std.arrays.length`, and `First_Of(immutable array<integer>)` (stdout `20527`) |
| [`samples/module/ModuleDemo.love`](../samples/module/ModuleDemo.love) | Program: `using Lib` / `using pkg.Util`, program-local `Show` (`using std.io` in its body), qualified calls, sized array passed to `Lib.First(immutable array<integer>)` |
| [`samples/module/Lib.love`](../samples/module/Lib.love) | Exported `Identity` function, `Pass(integer)` forwarding to `std.io.print`, and `First(immutable array<integer>)` that reads an entry |
| [`samples/module/pkg/Util.love`](../samples/module/pkg/Util.love) | Dotted module `pkg.Util` with exported `Sink` |
| [`samples/module/ExportDemo.love`](../samples/module/ExportDemo.love) | `export` vs internal procedures, sized formals, `Hold(immutable integer)`, same-module qualified call |
| [`samples/overload/Overload.love`](../samples/overload/Overload.love) | Same-module overload: `Sink(integer)` / `Sink(boolean)` / `Sink(integer<8>)` / `Sink(immutable integer)`; `Hold` passes an immutable actual; `Tag` function overloads + call expression |
| [`samples/overload/OverloadLib.love`](../samples/overload/OverloadLib.love) | Exported `Sink` overloads including `Sink(immutable integer)` and `Echo` function for cross-module callers |
| [`samples/overload/OverloadCaller.love`](../samples/overload/OverloadCaller.love) | `using OverloadLib;` then `Echo` / `Sink(7)` / `Sink(false)` (mutable actual prefers mutable `Sink` over `Sink(immutable integer)`) |
| [`samples/flavor/FlavorSelect.love`](../samples/flavor/FlavorSelect.love) | `#if` / `#elsif` / `#else` / `#end` with `$flavor = "…"` (default `--flavor wasi` keeps `WasiOnly`); `Hold(immutable integer)` |
