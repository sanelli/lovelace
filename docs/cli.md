# Lovelace CLI

Crate `lovelace` (`lovelace/lovelace/`) is the host executable. Build it with `alr -C lovelace/lovelace build`; the binary is `lovelace/lovelace/bin/lovelace`.

Related docs: [diagnostics](diagnostics.md), [semantics](semantics.md), [codegen](codegen.md), [samples](samples.md), [LIR](lir.md), [directives](directives.md).

## Invocation

```text
lovelace [global-options...] <command> [command-parameters...]
```

Global options must appear **before** the command. Unknown globals, unknown commands, and compile usage mistakes print a plain `[err]` block on stderr (no `LV#####` code) and exit non-zero.

With **no command**, the CLI prints the same text as `lovelace help` on **stderr** and exits non-zero (no `[err]` line).

| Global option | Effect |
| --- | --- |
| `--no-logo` | Do not print the startup banner |
| `--no-colour` | Disable ANSI colours (`[info]` green, `[err]` / `[LVxxxxx]` red) |
| `--use-version <ver>` | Re-invoke the installed `lovelace` for `<ver>` with the remaining arguments. The version must exist under the install root; otherwise the CLI prints `[err]` and exits non-zero. |

British spelling: the flag is `--no-colour`, not `--no-color`.

## Commands

| Command | Role |
| --- | --- |
| `compile` | Compile a `.love` file through tokenize → parse → semantics → LIR → WASM/WAT/WIT |
| `help` | General help, or `lovelace help <command>` |
| `list-versions` | List installed versions under `LOVELACE_HOME`, or `~/.lovelace` when `LOVELACE_HOME` is unset |
| `switch-version` | Point `LOVELACE_HOME/latest` or `~/.lovelace/latest` at an installed version |
| `version` | Print `0.0.1-alpha.1 @ <short-git-hash>` (`nogit` if unavailable at build time) |

Other commands (`run`, `doc`, `format`, project/solution) are not implemented yet.

### `lovelace version`

Prints one line to stdout. The short git hash is generated at `alr build` by [`scripts/embed-git-hash.ps1`](../scripts/embed-git-hash.ps1) (file is gitignored).

### `lovelace help`

| Form | Output |
| --- | --- |
| `lovelace help` | General usage (stdout) |
| `lovelace help compile` | Compile usage and options |
| `lovelace help list-versions` | List-versions usage |
| `lovelace help switch-version` | Switch-version usage |
| `lovelace help version` | Version usage |

### `lovelace compile`

```text
lovelace compile <file.love> [options...]
```

A `.love` path is **required** for now. Future builds may accept `.pjlove` / `.slnlove` with no file operand; that is not implemented yet.

| Option | Effect |
| --- | --- |
| `--force` | Rebuild every stage from the `.love` file; ignore incremental mtime skips |
| `--generate-tlir` | Also write `obj/<Unit>.tlir` (textual LIR) next to the binary `.lir`. Not used for incremental mtime decisions. |
| `--no-wit` | Do not write the companion `.wit` file (WIT may still be computed when emitting) |
| `--no-array-bound-checks` | Omit unsigned `INDEX >= length` traps on array access. The flag takes no value. Does not skip `SIZE` range traps or allocate OOM traps. Bound-check mode is an IR choice; a mode change regenerates `.lir` and outputs. |
| `--output-format <fmt>` | `wasm` (default), `wat`, `wasm,wat`, or `wat,wasm` |
| `--output-folder <path>` | Output root (default `.output` in the current working directory) |
| `--flavor <name>` | Active compile-time flavor for `#if` selection: `wasi` (default), `native`, or `web`. See [directives.md](directives.md). |
| `--include-path <dir>` / `-I <dir>` | Extra module search root (repeatable; `-Idir` glued form also accepted). See module search below. |
| `--memory-strategy <name>` | Allocator synthesized when the module needs memory: `arena` (default) or `arena-large`. Unknown name or missing value → CLI `[err]` (no `LV` code), same class as a bad `--flavor`. See [codegen.md](codegen.md). |
| `--module-version <ver>` | Fallback module version for every loaded unit when no `@version` attribute and no library `.loveversion` applies (see [Module versions](#module-versions)). Must match `MAJOR.MINOR.BUILD[-preview-name[.preview-number]]`; otherwise a CLI `[err]` block. |
| `--warning-as-errors` | Promote every warning to an error (fail the build) |
| `--no-warnings <ids>` | Suppress warning codes (comma-separated `LV` ids, one argv value). Invalid / non-warning ids → [`LV00030`](diagnostics.md) |

#### Unit name vs filename

The `program` or `module` identifier must **exactly** match the `.love` basename without the extension (case-sensitive). Module names may include dots (`module Foo.Bar is` ↔ `Foo.Bar.love`). Mismatch → [`LV00009`](diagnostics.md).

#### Module search (usings)

Module names from `using` declarations are resolved under an ordered list of search roots:

1. Directory of the root `.love` file
2. Current working directory
3. Each `--include-path` / `-I` directory (CLI order)
4. Augusta stdlib root — **exactly one** slot:
   - `AUGUSTA_HOME` if set
   - else `LOVELACE_HOME/<product-version>/lib/augusta` if `LOVELACE_HOME` is set
   - else `~/.lovelace/<product-version>/lib/augusta`

`<product-version>` is the Lovelace product version without the git hash (e.g. `0.0.1-alpha.1`). That slot is a normal search root: `using std.io;` looks for `std.io.love` / `std/io.love` (and the other mixed forms) **under** the slot. For the in-tree sources, set `AUGUSTA_HOME` to [`augusta/lovelace/`](../augusta/lovelace/) (or pass `-I augusta/lovelace`). Details: [augusta.md](augusta.md).

Installed versions live under `LOVELACE_HOME/<version>/` (default `LOVELACE_HOME` is `~/.lovelace`). The installer also maintains `latest` and puts `LOVELACE_HOME/latest` or `~/.lovelace/latest` on `$PATH`. See [roadmap 1.006](roadmap/1.006-roadmap-installer.md).

For module `a.b.c`, every mixed slash/dot relative form is a candidate (`a/b/c.love`, `a/b.c.love`, `a.b/c.love`, `a.b.c.love`). Exactly one existing file must match; zero → [`LV00016`](diagnostics.md); two or more → [`LV00020`](diagnostics.md). See [ir-generator.md](ir-generator.md).

#### Module versions

Each loaded unit gets one version, recorded in the `.lir` module header (and per dependency) and used for the guest package identity (`lovelace:<segments>@<version>` in WIT/WAT/WASM; see [codegen.md](codegen.md)). Priority, highest first:

1. The unit's own `@version("…")` attribute (after its `using` declarations; see [compilation-unit-grammar.md](compilation-unit-grammar.md))
2. A `.loveversion` file in the library search root that contains the unit's `.love` file (the longest matching root; the file holds exactly `@version("…")`)
3. `--module-version <ver>`
4. The default, `0.0.1`

Invalid versions in source or in `.loveversion` → [`LV00034`](diagnostics.md). The in-tree Augusta library pins its version with [`augusta/lovelace/.loveversion`](../augusta/lovelace/.loveversion).

#### Output layout

Under the output root:

```text
obj/<Unit>.lir
obj/<Unit>.tlir                 # only with --generate-tlir
obj/<Unit>.memory-strategy      # arena or arena-large
obj/<Unit>.array-bound-checks   # on or off
bin/<Unit>.wasm                 # if format includes wasm
bin/<Unit>.wat                  # if format includes wat
bin/<Unit>.wit                  # unless --no-wit
```

The `.lir` file is LIR **1.0** (origins included; see [lir-binary.md](lir-binary.md)). With `--generate-tlir`, the CLI also writes the companion textual form ([lir-text.md](lir-text.md)). Backends: [codegen.md](codegen.md).

#### Incremental builds

| Stage | Skip when (unless `--force`) |
| --- | --- |
| Frontend (tokenize / parse / IR / write `.lir`) | `mtime(.lir) >= mtime(.love)` **and** `obj/<Unit>.array-bound-checks` matches the current `--no-array-bound-checks` mode (`on` / `off`) |
| Backend (wasm / wat / wit) | each artifact’s mtime is `>=` mtime of `.lir`, **and** `obj/<Unit>.memory-strategy` matches `--memory-strategy` |

`.tlir` is **never** used for skip decisions (presence or mtime). When `--generate-tlir` is set, textual LIR is rewritten whenever the in-memory LIR module is available (including when the frontend was skipped and `.lir` was only re-read).

Skipped stages log an `[info]` line (for example `LIR up to date, skipping frontend`).

#### Info and errors

- `[info] …` on **stdout** (green when colour is on)
- Located compiler diagnostics (`[err]` / `[warning]`) and CLI `[err]` blocks on **stderr**
- Exit status `0` on success (warnings alone do not fail); non-zero after any remaining **error** (including promoted warnings)

#### Examples

```text
lovelace compile samples/io/Io.love -I augusta/lovelace
lovelace compile samples/flavor/FlavorSelect.love
lovelace compile samples/flavor/FlavorSelect.love --flavor native
lovelace --no-logo compile samples/io/Io.love -I augusta/lovelace --force
lovelace compile samples/module/ExportDemo.love --generate-tlir
lovelace compile samples/overload/OverloadCaller.love --output-format wasm,wat --output-folder /tmp/out
lovelace compile samples/module/ModuleDemo.love -I augusta/lovelace --no-wit --output-format wat
lovelace compile samples/io/Io.love -I augusta/lovelace --memory-strategy arena-large
lovelace compile samples/io/Io.love -I augusta/lovelace --no-array-bound-checks
lovelace list-versions
lovelace switch-version 0.0.1-alpha.1
lovelace --use-version 0.0.1-alpha.1 compile samples/io/Io.love --force
```

Samples: the four sets under [`samples/`](../samples/) (`io/`, `module/`, `overload/`, `flavor/`). Policy: [samples.md](samples.md).

#### Running the artifact

With an entrypoint, Wasmtime finds `wasi:cli/run@0.3.0`. Stdout programs emit wasm64 memory, so wasmtime 51.0.2 needs component-model memory64, and `wasm-tools` 1.264.0 needs `--features cm64`:

```text
wasm-tools validate --features cm64 .output/bin/Io.wasm
wasm-tools validate --features cm64 .output/bin/Io.wat
wasmtime run -Sp3 -W component-model-async=y -W memory64=y -W component-model-memory64=y .output/bin/Io.wasm
wasmtime run -Sp3 -W component-model-async=y -W memory64=y -W component-model-memory64=y .output/bin/Io.wat
```

Programs that emit no memory still run with `-Sp3 -W component-model-async=y`. If a wasmtime build disables the threads proposal, also pass `-W threads=y`. Later [3.004](roadmap/3.004-roadmap-native-libraries.md) shared memory needs `-W shared-memory=y`; experimental `wasi-threads` is `-S threads=y`.

Modules without an entrypoint are compile-only (do not expect `wasmtime run` to succeed).

See [codegen.md](codegen.md) for export naming and kebab-case rules.

## Tests

From the repository root, build and run the nested AUnit crates with:

```powershell
pwsh -NoProfile -File scripts/run-tests.ps1
pwsh -NoProfile -File scripts/run-tests.ps1 -SkipIntegration
pwsh -NoProfile -File scripts/run-tests.ps1 -SkipUnit
```

By default the script runs workspace `alr build`, all unit crates below, then the integration crate. `-SkipUnit` skips the unit crates; `-SkipIntegration` skips `lovelace/lovelace/integration_tests`. Both may be combined.

| Crate | Command | Role |
| --- | --- | --- |
| `lovelace/common/tests` | `alr -C lovelace/common/tests run` | Shared host library unit tests |
| `lovelace/lir/tests` | `alr -C lovelace/lir/tests run` | LIR types / codecs unit tests |
| `lovelace/compiler/tests` | `alr -C lovelace/compiler/tests run` | Compiler frontend / backend unit tests |
| `lovelace/lovelace/tests` (`lovelace_tests`) | `alr -C lovelace/lovelace/tests run` | Unit tests for argument parsing, output-format, help, version, basename |
| `lovelace/lovelace/integration_tests` (`lovelace_integration_tests`) | `alr -C lovelace/lovelace/integration_tests run` | Optional: compile the four sample sets into `.tests/integration-tests/` and run Wasmtime on program entrypoints (prints `INCONCLUSIVE: wasmtime not found` and passes if Wasmtime is missing); also validates module-only samples |

Integration tests are **not** part of the default unit-test checklist; use `-SkipIntegration` when you only want units, or `-SkipUnit` when you only want integration.

## Logo

Unless `--no-logo`, startup prints a FIGlet-style **Lovelace** banner and `Lovelace compiler toolchain <version>` on stdout.
