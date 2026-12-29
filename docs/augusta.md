# Augusta (standard library)

**Augusta** is Lovelace’s standard library (Ada Lovelace’s given name).

## Layout

| Path | Role |
| --- | --- |
| [`augusta/lovelace/`](../augusta/lovelace/) | Lovelace `.love` modules (in-tree `AUGUSTA_HOME` / `-I` root) |
| [`augusta/lovelace/std.io.love`](../augusta/lovelace/std.io.love) | Module `std.io` |
| [`augusta/lovelace/std.arrays.love`](../augusta/lovelace/std.arrays.love) | Module `std.arrays` |
| [`augusta/libaugusta/`](../augusta/libaugusta/) | Freestanding Ada native library (future; `--flavor native`) |
| [`augusta/libaugusta-js/`](../augusta/libaugusta-js/) | JavaScript glue (future; `--flavor web`) |

Search roots treat the module name as a relative path under each root (mixed slash/dot forms). With `AUGUSTA_HOME` set to the in-tree [`augusta/lovelace/`](../augusta/lovelace/) directory, `using std.io;` resolves to `std.io.love` in that folder (the all-dot candidate). Mixed forms such as `std/io.love` are the same module if present instead — exactly one existing form must match.

## Finding Augusta (`AUGUSTA_HOME`)

`lovelace compile` appends exactly one Augusta slot after the root-file directory, cwd, and each `-I` path (see [cli.md](cli.md)):

1. `AUGUSTA_HOME` if set
2. else `LOVELACE_HOME/<product-version>/lib/augusta` if `LOVELACE_HOME` is set
3. else `~/.lovelace/<product-version>/lib/augusta`

`<product-version>` is the Lovelace product version **without** the git hash (e.g. `0.0.1-alpha.1` from `Lovelace.Common.Release.Version`).

For **in-tree** development and CI, set `AUGUSTA_HOME` to `{repo}/augusta/lovelace` (or pass `-I {repo}/augusta/lovelace`). Installed layout under the default slot:

```text
~/.lovelace/0.0.1-alpha.1/lib/augusta/std.io.love
~/.lovelace/0.0.1-alpha.1/lib/augusta/std.arrays.love
```

## `std.io`

Public API (all flavors):

```love
export procedure print(value : integer);
```

| `--flavor` | Body |
| --- | --- |
| `wasi` (default) | `export @intrinsic procedure print(…);` — matched by signature `std.io.print(integer)→Unit`; backend synthesizes decimal ASCII + WASI 0.3 `write-via-stream` (no trailing newline). See [codegen.md](codegen.md). |
| `native` | Empty stub (compiles; does not print yet) |
| `web` | Empty stub (compiles; does not print yet) |

**TEMPORARY:** the wasi `print` is an `@intrinsic` so the backend can synthesize formatting and stdout writes. Once Lovelace has locals, assignment, loops, and integer arithmetic ([roadmap 1.002](roadmap/1.002-roadmap-replace-synthesized-print.md)), replace it with a normal Lovelace body — not an intrinsic — leaving only a narrow non-exported `@intrinsic PrintUTF8Byte(Byte : unsigned integer<8>)` synthesis until full WASI async is in-language. Enabled `assert` writes with the matching stderr intrinsic `PrintStderrUTF8Byte`. The same note lives as a `{ … }` comment above the wasi `print` declaration in [`std.io.love`](../augusta/lovelace/std.io.love).

Example:

```love
using std.io;
program HelloPrint is
begin
   std.io.print(42);
end.
```

Build with Augusta visible, then run:

```text
AUGUSTA_HOME=./augusta/lovelace lovelace compile samples/io/Io.love --force
wasmtime run -Sp3 -W component-model-async=y -W memory64=y -W component-model-memory64=y .output/bin/Io.wasm
```

## `std.arrays`

Public API (all flavors):

```love
export @intrinsic function length(values : array<integer>) returns unsigned integer<32>;
```

The Augusta declaration writes `array<integer>`. Resolve matches **every** legal element type `T` through a closed-table bypass until generics ([2.007](roadmap/2.007-roadmap-templates-generics.md)). Callers write `std.arrays.length(A)` after `using std.arrays;`. Length `N` means indices `0 .. N-1`. IR emits an ordinary LIR body that loads the `u32` length from the array pointer; the backend does not synthesize a separate length intrinsic.