# Lovelace roadmaps

Ordered planning docs. Filenames use `{series}.{nnn}-roadmap-….md`.

## Series 1 — print integer across flavors

| Id | Doc | Summary |
| --- | --- | --- |
| 1.001 | [print integer (WASI)](1.001-roadmap-print-integer-wasi.md) | Flavor `#if`, export, multi-unit, synthesized WASI print, HelloPrint E2E (historical `import` keyword → `using` in 1.002) |
| 1.002 | [replace synthesized print](1.002-roadmap-replace-synthesized-print.md) | Comments through Lovelace `Print(TString)`, functions/blocks, wasm64 arena memory, arrays, non-assignable parameters + ABI, [shortcoming] language-definition lock, program/module structure + module variables, unsized `allocate`, basic records (methods, operators, constructors), `std.strings.TString`, string literals as `TString`, every string ↔ numeric conversion, WASI I/O/random, program params/return, `std.datetime`, assert/`$` macros, samples + guess game |
| 1.002 | [language-definition shortcomings](1.002-language-definition-shortcomings.md) | Inventory of 1.002 language-definition gaps locked by macro step **25** (`[shortcoming]`) |
| 1.003 | [web print integer](1.003-roadmap-print-integer-web.md) | `--flavor web` console integer print; flavor-keyed `@intrinsic` table |
| 1.004 | [native print + libaugusta](1.004-roadmap-print-integer-native.md) | wasmtime embed, freestanding `libaugusta` on Linux/Windows/macOS |
| 1.005 | [IDE plugins build/run](1.005-roadmap-ide-plugins-build-run.md) | IntelliJ / VS Code: configure executable + libraries; build; run default via `lovelace` (optional wasmtime for wasi; web needs browser + wasm-tools); `.lir` dump CLI + binary viewer (blocks ↔ textual form); optional WIT/WAT viewers |
| 1.006 | [installer](1.006-roadmap-installer.md) | Versioned install of Lovelace binaries (user home or shared path; multiple versions coexist); optional local IDE plugin installers |
| 1.007 | [marketplace publish](1.007-roadmap-marketplace-publish.md) | Publish VS Code and JetBrains plugins to their marketplaces (follow-on to 1.005 / 1.006 sideload) |

## Series 2 — language depth

| Id | Doc | Summary |
| --- | --- | --- |
| 2.001 | [more language features](2.001-roadmap-more-language-features.md) | More loops, `break` / `continue` / `exit`, switch/case, richer blocks beyond 1.002 step **20**, `using … as …` / unqualified use (block `using` already in 1.002). Full numerics and the cast matrix moved to 1.002 step **15** |
| 2.002 | [returning arrays & remaining productization](2.002-roadmap-arrays-type-records.md) | Returning arrays; remaining array / record polish (basic arrays, unsized `allocate`, records, `TString`, Lovelace `Print` in 1.002) |
| 2.003 | [allocation, pointers, modes](2.003-roadmap-allocation-pointers.md) | Pointer `allocate()` / `allocate(X)`, legal pointer `allocate<…>`, pointer auto-pointee operations, `reference`, `gcallocate` / `gcpointer` / `gcarray` on a separate GC memory, `in`/`out`/`inout` (array `allocate[N]` and LIR memory infra in 1.002) |
| 2.004 | [residual numerics](2.004-roadmap-floats-integer-types.md) | Soft-float / decimal / leftover numeric polish (types+casts → 2.001) |
| 2.005 | [strings](2.005-roadmap-strings.md) | Remaining `TString` library; string ↔ boolean; program `TString`-array params; datetime→string + locale database (`TString`, literals, every string ↔ numeric conversion, `GetLocale` / `SetLocale` in 1.002) |
| 2.006 | [async / await / stream](2.006-roadmap-async-await-stream.md) | WASI-aligned async language features |
| 2.007 | [templates / generics](2.007-roadmap-templates-generics.md) | Generics (module and/or type record/subroutine — TBC); `optional<TYPE>` and allocate type constructors |
| 2.008 | [inheritance / traits / interfaces](2.008-roadmap-inheritance-traits-interfaces.md) | Shared behavior model (details TBC) |
| 2.009 | [overload / override / mangling](2.009-roadmap-overload-override-mangling.md) | Overload, override, mangling, variance |
| 2.010 | [unions & enums](2.010-roadmap-unions-enums.md) | C/Rust/C#/Ada unions; C/Java-style enums; `optional<TYPE>` as a generic enum record |
| 2.011 | [functional features](2.011-roadmap-functional-features.md) | Functional-language features (set TBC) |
| 2.012 | [advanced syntax](2.012-roadmap-advanced-syntax-attributes.md) | Comprehensions, array/dict init sugar (attributes → 2.016) |
| 2.013 | [generic specializations](2.013-roadmap-generic-specializations.md) | Per-`T` specialized generic implementations |
| 2.014 | [const & immutable](2.014-roadmap-const-immutable.md) | Remaining const bindings vs immutable contents (method `immutable` / immutable params in 1.002) |
| 2.015 | [program params & return](2.015-roadmap-program-parameters-return.md) | **Absorbed** into 1.002 step 34 (kept as link stub) |
| 2.016 | [attributes](2.016-roadmap-attributes.md) | Define system + user attributes (`@intrinsic`, `@native`, `@test`, …) |

## Series 3 — linking & libraries

| Id | Doc | Summary |
| --- | --- | --- |
| 3.001 | [linking](3.001-roadmap-linking.md) | Proper component / multi-artifact linking (beyond v1 one-component) |
| 3.002 | [WASI libraries](3.002-roadmap-wasi-libraries.md) | Clock, filesystem, CLI, socket, random |
| 3.003 | [web libraries](3.003-roadmap-web-libraries.md) | WASI-shaped + DOM, storage, WebGL/WebGPU, … |
| 3.004 | [native libraries](3.004-roadmap-native-libraries.md) | WASI-shaped + console, threads, processes, pipes; experimental wasmtime thread libraries allowed |
| 3.005 | [more Augusta libs](3.005-roadmap-augusta-libraries.md) | crypto, containers, numeric, serdes, HTTP, … |

## Series 4 — projects, packages, IDE & docs

| Id | Doc | Summary |
| --- | --- | --- |
| 4.001 | [project/solution + IDE](4.001-roadmap-project-solution-ide.md) | Build `.pjlove` / `.slnlove`; IntelliJ & VS Code project support |
| 4.002 | [pack & package manager](4.002-roadmap-pack-and-package-manager.md) | `.pkglove`, `lovelace pack`, Hypatia (local + git) |
| 4.003 | [debug info for debugger](4.003-roadmap-debug-info-for-debugger.md) | `--debug` LIR/TLIR source spans + debugger export |
| 4.004 | [IDE debugger](4.004-roadmap-ide-debugger.md) | VS Code & IntelliJ debugger support (extend existing plugins) |
| 4.005 | [documentation](4.005-roadmap-documentation.md) | `lovelace doc`; `{{ … }}` documentation comments (not `{ … }`); language / Augusta / contributor docs (Alexandria) |
| 4.006 | [testing framework](4.006-roadmap-testing-framework.md) | `lovelace test`; `@test` / `@testsetup` / `@testteardown`; test isolation; advanced asserts |

## Series X — compiler analyses, opts, generators

| Id | Doc | Summary |
| --- | --- | --- |
| X.001 | [analyzers](X.001-roadmap-analyzers.md) | Dataflow, liveness, etc. |
| X.002 | [optimizers](X.002-roadmap-optimizers.md) | Const/copy prop, CSE, DCE, loops, SSA, tail recursion |
| X.003 | [source generators](X.003-roadmap-source-generators.md) | User-defined Lovelace source generators |

## Series Z — extensibility

| Id | Doc | Summary |
| --- | --- | --- |
| Z.001 | [invoke native code](Z.001-roadmap-invoke-native-code.md) | Call Rust/Ada/C (etc.) libraries from Lovelace |
| Z.002 | [native UI](Z.002-roadmap-native-ui.md) | Native Augusta UI libraries |
