---
name: memory-allocate-arena
overview: "Implement roadmap 1.002 macro step 22 — LIR/Wasm allocate, deallocate, region save/restore, and zero-fill, with compile-time selectable Arena / Bump + Reset strategies, wasm64 addressing where needed, per-thread arenas so later multithreading is safe, Print_Integer_Stdout scratch taken from the same allocator, and envelope roadmap updates for future allocate / pointer auto-pointee operations / reference, a GC allocator on a separate Wasm memory, 1.002 array assignment and bound checks, non-assignable subroutine parameters, plus 3.004 experimental wasmtime libraries such as wasi-threads."
todos:
  - id: "1"
    content: "1. Create GitHub issue (roadmap 1.002 step 22 LIR/Wasm arena memory + wasm64); record <n>."
    status: completed
  - id: "2"
    content: "2. Sync main; gh issue develop <n> --name feature/<n>-memory-allocate-arena --checkout --base main."
    status: completed
  - id: "3"
    content: "3. Save plan as .cursor/plans/<nnn>-memory-allocate-arena.plan.md with #<n>."
    status: completed
  - id: "4"
    content: "4. Envelope: update 1.002 step 22 (arena, wasm64, per-thread arenas, print scratch via allocate/deallocate); mark In progress."
    status: completed
  - id: "5"
    content: "5. Envelope: update 1.002 step 23 — ARRAY := EXPR illegal; ARRAY[X] := EXPR legal; bound checks on access; --no-array-bound-checks."
    status: completed
  - id: "6"
    content: "6. Envelope: add 1.002 macro step for non-assignable subroutine parameters; array entries and later record fields stay mutable; 2.003 out/inout may override."
    status: completed
  - id: "7"
    content: "7. Envelope: update 2.003 — allocate surface, pointer auto-pointee ops, reference(VARIABLE) TBC, pointer rebind, heap-storage rules, no pointer operations."
    status: completed
  - id: "8"
    content: "8. Envelope: update 3.004 experimental wasmtime libraries and remaining allocate/optional/heap cross-links (1.002 null/deferred, 1.003, 1.004, 2.002, 2.007, 2.010, 2.011, 2.013, 3.002, 3.005, README)."
    status: completed
  - id: "9"
    content: "9. Envelope: update roadmaps for the GC allocator: gcallocate()/gcallocate[N]/gcallocate<…> create gcpointer and gcarray; GC uses a separate Wasm memory; GC helpers use the same reserved std.memory.native.$… names."
    status: completed
  - id: "10"
    content: "10. LIR opcodes 115-124 with i64 addresses/sizes; binary/text codecs; validate; AUnit; lir docs."
    status: completed
  - id: "11"
    content: "11. Backend model: wasm64 memory, i64 globals, atomics for grow lock, grow/size/fill/copy, i64-addressed load/store; Wasm+WAT emit; AUnit."
    status: completed
  - id: "12"
    content: "12. Synthesize thread-safe arena allocator (per-thread bump, overflow-safe grow, zero-fill, trap OOM, save/restore); reserved std.memory.native.$… helpers; guest owns memory; AUnit."
    status: completed
  - id: "13"
    content: "13. Second strategy arena-large: route occupied span > 65536 to that thread’s downward tail; region marks spill i64 large cursor; AUnit."
    status: completed
  - id: "14"
    content: "14. CLI --memory-strategy arena|arena-large (default arena) through compile/Lower/Emit; help + tests."
    status: completed
  - id: "15"
    content: "15. Unify stdout memory as wasm64; Print_Integer_Stdout allocate/deallocate scratch; cabi_realloc and Canonical ABI ptr/len use i64; AUnit."
    status: completed
  - id: "16"
    content: "16. Docs (codegen, cli, lir*, wasmtime flags) + TLIR TextMate fixtures. No new sample folder."
    status: completed
  - id: "17"
    content: "17. Envelope: mark roadmap 1.002 step 22 Done."
    status: completed
  - id: "18"
    content: "18. Quality gates: run-tests; coverage; metrics; crap; check-encoding last."
    status: completed
  - id: "19"
    content: "19. Push and open PR closing #<n> only if gates passed."
    status: completed
isProject: false
---

# LIR / Wasm arena memory (roadmap 1.002 step 22)

Issue: `#71` (created in step 1). Branch: `feature/71-memory-allocate-arena` from `main` via `gh issue develop`.

Plan file after issue: `.cursor/plans/071-memory-allocate-arena.plan.md`.

Roadmap: [docs/roadmap/1.002-roadmap-replace-synthesized-print.md](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Macro step **22**.

Allocator notes: [docs/gemini-allocate.md](../../docs/gemini-allocate.md). Use the corrected algorithm, not the first WAT sketch. That sketch is wasm32; this plan widens addresses and heap math to wasm64.

Prerequisite: step **21** done (`Drop` word **114**). Arrays that consume this infrastructure land in step **23**. User `allocate` / `deallocate` keywords stay in [2.003](../../docs/roadmap/2.003-roadmap-allocation-pointers.md). Thread spawn stays in [3.004](../../docs/roadmap/3.004-roadmap-native-libraries.md). This plan still **records** the future `allocate` / `allocate[N]` / `allocate<…>` surface, pointer auto-pointee operations, `reference(VARIABLE)`, heap storage for referenced values, the GC allocator surface (`gcallocate` / `gcpointer` / `gcarray` on a separate Wasm memory), 1.002 array-assignment / bound-check locks, non-assignable subroutine parameters, and the 3.004 experimental-library lock so later roadmaps stay consistent with step **22** memory, wasm64 pointers, per-thread arenas, and the language-wide `null` ban. Roadmap edits are numbered envelope steps **4**–**9**. Marking step **22** Done is envelope step **17**, after implementation.

**How to execute:** one numbered step per invocation (or an explicit consecutive range). After each Ada edit: `gnatformat` on touched files only; no dotted `Peek().Field` / dotted callees (gnatcov). Prefer `case Ok is` over `if not Ok` for new failure branches (coverage). Build/run the relevant test crate before moving on.

---

## Goal

Compiler-owned **allocate / deallocate / region reclaim / zero-fill** in LIR and the Wasm backend. Track live guest memory. Select the allocator at **compile time**. Each Wasm thread allocates from **its own arena**. `Print_Integer_Stdout` takes its digit buffer and `future.read` slot from the same allocate/deallocate helpers. This step is infrastructure only: no Lovelace array syntax, no user `allocate` keywords, no thread spawn, no IR emission from `.love` source. Tests build LIR by hand and lower it; existing stdout samples still run through the synthesized print body.

Default algorithm: **Arena / Bump + Reset (region-based)**, one arena per thread. Nested block lifetimes in step **23** map to `Memory_Save` at block entry and `Memory_Restore` at block exit on the calling thread.

Guest linear memory is **wasm64** (`i64` addresses) whenever the backend emits memory. wasm32’s 4 GiB ceiling, `i32` end-byte overflow, and the 65 535-page workaround are out of the design. The same layout must run later with **shared** wasm64 memory when [3.004](../../docs/roadmap/3.004-roadmap-native-libraries.md) starts threads.

---

## Locked decisions

### wasm32 → wasm64 (only where needed)

Switch to 64-bit addressing **only** on the linear-memory path. Lovelace scalars, function indices, and local indices stay as they are today.

| Surface | Width after this step | Why |
| --- | --- | --- |
| Guest linear memory | **wasm64** / address type **`i64`** | wasm32 cannot exceed 4 GiB; `pages * 65536` does not fit in `i32` at 65 536 pages |
| Heap pointers, marks, bump/large cursors, watermarks, thread-arena records | **`i64`** | Must address the whole memory |
| `Memory_Allocate` / `Fill` / `Deallocate` **size** | **`i64`** | Step **23** max array length is `u32`; `u32` length × 4-byte slots can exceed 4 GiB |
| `align` | **`i32`** in LIR; extend to `i64` inside the runtime | Alignment is a small power of two |
| `memory.size` / `memory.grow` / `memory.fill` / `memory.copy` | **`i64`** operands/results | Required by wasm64 |
| Load/store **address** | **`i64`** | wasm64 memarg; loaded **values** keep their LIR types (`i32.load` still yields `i32`) |
| `cabi_realloc` | `(param i64 i64 i64 i64) (result i64)` | Canonical ABI pointer type follows the memory address type |
| Canonical ABI `string` / `list` ptr+len | **`i64`** | Spec: memory64 uses `i64` pointers; fat pointer is 16 bytes |
| Print scratch pointers / WASI stream ptr+len | **`i64`** | Scratch comes from the arena; `canon lower` of `write-via-stream` follows addrtype |
| Lovelace `integer` / `boolean` / `float` values | unchanged (`i32` / `i64` / `f32` / `f64` as today) | Not addresses |
| Array **length field** (step **23**) | still **`u32`** | Roadmap max length stays unsigned 32-bit |
| Array **index** (step **23**) | still ≤32-bit unsigned | Roadmap index types unchanged |
| Modules that emit **no** memory | unchanged | No address type to switch |
| Later GC heap memory (roadmap only) | **wasm64** / address type **`i64`**, **memory index 1** | Separate from the arena memory; GC pointers are offsets into that second memory |

There is **no** dual wasm32/wasm64 emitter in this step. When memory is present, it is wasm64. A later `--wasm-memory 32` escape hatch is out of scope.

Step **22** emits **one** linear memory (index **0**): the arena / Canonical ABI / print heap. Load/store in this step address memory 0. Later GC work adds memory index **1** and must not reuse arena addresses as GC pointers.

**Hosts**

| Host | Requirement |
| --- | --- |
| `wasm-tools` 1.264.0 | Validates memory64 by default. Later GC modules also need multi-memory validation |
| `wasmtime` 51.0.2 | Runs memory64 by default; pass `-W memory64=y -W component-model-memory64=y` in docs/tests if a given CLI build needs it. Step **22** stdout runs keep unshared memory. If a build disables the threads proposal, pass `-W threads=y` so atomic grow-lock ops validate. Shared memory needs `-W shared-memory=y` (3.004). Experimental `wasi-threads` is `-S threads=y`. Component-model threading is `-W component-model-threading`. Later GC uses a second memory; wasmtime multi-memory is `-W multi-memory` |
| Browser / `--flavor web` | memory64 needs a supporting engine (Chrome/Edge 133+, Firefox 134+, Safari **27.3+**). Safari **27.2** on some machines cannot run it. Web flavor work in [1.003](../../docs/roadmap/1.003-roadmap-print-integer-web.md) must not assume wasm32 memories once this step lands |
| Architectural wasm64 max | \(2^{48}\) pages (16 EiB). Practical max is host RAM / engine caps. Browser JS API caps a memory at **16 GiB** |

Keep overflow traps on `i64` add / `align_up`. 64-bit arithmetic still wraps.

### Strategies (CLI)

| Name | Role | Default |
| --- | --- | --- |
| `arena` | One upward bump **per thread**. Allocations of any size, including **> 1 page**, stay in that thread’s arena. `memory.grow` requests as many pages as the deficit needs. | **yes** |
| `arena-large` | Same per-thread bump for occupied span **≤ 65536**. Occupied span **> 65536** goes to that thread’s large tail, which grows **downward** inside the thread’s region. Both cursors participate in save/restore so step **23** block exit still reclaims large arrays. | no |

Flag: `lovelace compile --memory-strategy <name>`. Unknown / missing value → CLI `[err]` (no `LV` code), same class as a bad `--flavor`. Document the default in [cli.md](../../docs/cli.md) and [codegen.md](../../docs/codegen.md).

The strategy is a **backend** choice. LIR opcodes stay identical; only the synthesized runtime changes. Same `.lir` can be re-emitted under either strategy.

Do **not** implement a freelist in this step. Individual out-of-order `free` is a later 2.003 concern. The roadmap example “bump vs freelist” is replaced by the two arena implementations above.

### Why two arenas, not Gemini’s “never reset large”

Gemini’s tail-segment sketch leaves large blocks alive across `reset()`. Step **23** requires arrays allocated in a block to die at `end`. `arena-large` therefore snapshots **both** cursors on `Memory_Save` and restores both on `Memory_Restore`. Wasm still cannot shrink linear memory; restore only rewinds bump pointers. Peak committed pages stay reserved.

### Guest linear-memory layout

```text
0                 reserved; never returned as a live pointer (no null)
[0, 1024)         reserved for Canonical ABI / cabi scratch
[1024, Heap_Base) thread-arena table (Max_Threads records; shared across threads)
Heap_Base         first allocatable address (8-byte aligned)
...               per-thread upward bump inside that thread’s region
                  Print_Integer_Stdout digit buffer and future.read slot come from the calling thread’s arena
                  arena-large only: that thread’s large tail grows downward from its large cursor
end               committed bytes = pages * 65536   (i64; no 65535-page i32 cap)
```

Locks:

- `Max_Threads` = **256**. Each arena record is **64** bytes, 8-aligned (`heap_offset`, `large_cursor`, `large_watermark`, `live_bytes`, `region_base`, `region_limit`, `in_use` padded). Table size = 16 384. `Heap_Base` = **17 408**.
- Initial memory: **1 page** (65536 bytes), matching today’s `$libc` memory, declared `(memory i64 1)` in this step.
- Step **22** emits **unshared** memory. Host / engine limits still make `memory.grow` return `-1`. No declared `max` on the unshared memory.
- `$end_pages` is a **cache**. After any grow, and on every allocate that needs the committed size, recompute end bytes from **`memory.size`**. Per-instance globals are stale after another thread grows shared memory.
- Do **not** refuse page count 65 536; that cap existed only because wasm32 could not represent a 4 GiB byte length in `i32`.
- Print scratch is allocated from the calling thread’s arena. Store Heap_Base as `i64`.
- Grow lock: `i32` at address **8**. First allocate / module start initializes `arena[0]`: `in_use = 1`, `region_base = Heap_Base`, `region_limit =` committed bytes, `heap_offset = Heap_Base`.
- When 3.004 enables threads, the same layout is emitted as **shared** wasm64 memory. Shared memories **must** declare a `max`. Choose a max the installed wasmtime accepts for shared+memory64 (static plan / `-W max-memory-size`). `memory.grow` still returns `-1` at that cap.

### Multithreading (allocator is thread-safe)

Step **22** does not spawn threads. The synthesized allocator is already safe for later threads so 3.004 does not have to replace the heap.

**Wasm model**

- Wasm threads are **instance-per-thread**. Mutable globals belong to one instance and may hold that thread’s hot cursors.
- Threads that share Lovelace arrays/pointers import **one** linear memory. wasi-threads requires that memory to be `shared`.
- Isolated instances with private unshared memories are allowed for threads that share no guest pointers. That path needs no extra allocator work; each instance already has its own heap.
- Cross-thread state lives in **linear memory**: the thread-arena table, the grow lock, and any slab cursor. Do **not** put those fields only in globals.

**Per-thread arenas**

- `$tid` is an `i32` global, **0** on the main instance. 3.004 spawn writes the new thread’s id into that instance before guest code runs.
- Allocate / deallocate / save / restore / reset / fill / print / `cabi_realloc` use `arena[$tid]`.
- Thread 0 owns `[Heap_Base, committed_end)` until a second thread is registered. That keeps today’s single-thread bump.
- Registering thread `T > 0` claims a disjoint region from the shared pool (atomic). Thread `T` bumps only inside `[region_base, region_limit)`.
- A restore/deallocate on thread `T` may rewind only thread `T`’s cursors. A mark from another thread traps.
- Print scratch and Canonical ABI realloc on a thread use that thread’s arena, so concurrent prints do not share a digit buffer.

**Grow and atomics**

- Serialize `memory.grow` with an `i32` lock word in the reserved/table area (`i32.atomic.rmw.cmpxchg` / store). Two threads must not observe a torn committed size.
- Use atomic loads/stores for table fields that another thread may read (`in_use`, region bounds, grow lock).
- Atomic instructions are **backend internals** in this step. They are not new LIR opcodes. 3.005 may add language atomics later.
- Atomic accesses are valid on unshared memory when the threads proposal is enabled, so step **22** tests can emit them before memory is marked `shared`.

**3.004 spawn (record only; do not implement here)**

- 3.004 may use any thread library the installed **wasmtime** provides, including **experimental** ones: `wasi-threads` (`-S threads=y`), component-model threading, shared-everything-threads if that build has it, and native OS threads through the wasmtime embed / `libaugusta`.
- Prefer a stable wasmtime API when one exists. Experimental is allowed while wasmtime still ships it.
- wasi-threads `thread-spawn` historically takes an `i32` start argument. Pass a **handle / table index**, never a raw wasm64 pointer truncated to `i32`.
- Native host config must be able to enable the same wasmtime bits (`threads`, `shared_memory`, and the chosen spawn API).
- If a later wasmtime drops an experimental import, 3.004 switches to the replacement and keeps this allocator ABI.

### Pointer and failure policy

| Topic | Decision |
| --- | --- |
| Null | Banned. A successful allocation **never** returns `0`. |
| OOM / grow failure / overflow / bad align | **Trap** (`unreachable`) for compiler-managed allocations and for later `allocate` / `gcallocate` whose target is `array<T>`, `pointer<T>`, `gcarray<T>`, or `gcpointer<T>`. Do not return `0` to Lovelace (that is the Gemini WAT convention and would invent a null pointer). Fallible user allocation uses a target of `optional<array<T>>`, `optional<pointer<T>>`, `optional<gcarray<T>>`, or `optional<gcpointer<T>>` in 2.003, not a null pointer. |
| `size = 0` | Still returns a unique aligned pointer **≥ Heap_Base**. Charge **`align` bytes** (minimum 1 after align validation) so the next allocation cannot alias it. Zero-fill of 0 payload bytes is a no-op; the charged bytes may still be filled. |
| Alignment | Must be a power of two and **≥ 1**. `align = 0` or non-power-of-two → trap. Default alignment used by later compiler-managed allocations: **8**. Pointer-sized Canonical ABI fields use **8-byte** alignment on wasm64. |
| Comparisons / arithmetic | Unsigned (`lt_u`, `gt_u`, `div_u`, `rem_u`, …) on **`i64`** addresses and sizes. |
| JS / host views | After any call that can `memory.grow`, hosts must re-acquire typed-array views. Document in codegen; no extra LIR opcode. |

### Allocate algorithm (`arena`)

```text
alloc(size:i64, align:i32):
  rec = arena[$tid]
  trap unless align >= 1 and (align & (align - 1)) == 0
  charge = size
  if charge == 0: charge = i64(align)
  aligned = align_up(rec.heap_offset, i64(align))
  trap if aligned < rec.heap_offset              // align_up wrapped
  new_offset = aligned + charge
  trap if new_offset < aligned                  // add wrapped
  if new_offset > rec.region_limit:
    claim more pages for this thread            // grow lock + memory.size
  if new_offset > rec.region_limit: trap        // OOM
  memory.fill(aligned, 0, charge)
  rec.heap_offset = new_offset
  rec.live_bytes  = rec.live_bytes + charge     // accounting
  return aligned
```

`align_up(val, align) = (val + align - 1) & ~(align - 1)` on `i64`, with the wrap trap above.

### Overflow-safe multi-page grow

The first Gemini WAT form is **forbidden** (and was wasm32):

```text
pages = (deficit + 65535) / 65536     // wraps in i32 when deficit > 0xFFFF0000
```

Use **`i64`** math:

```text
acquire grow lock
end_bytes = memory.size * 65536           // refresh; do not trust a stale global
if new_offset > end_bytes:
  deficit = new_offset - end_bytes        // unsigned i64
  pages   = deficit / 65536
  if deficit rem 65536 != 0: pages = pages + 1
  trap if pages == 0                      // defensive
  prev = memory.grow(pages)               // i64 page delta; -1 on failure
  trap if prev == -1
  new_pages = prev + pages
  trap if new_pages < prev                // add wrapped
  end_pages = new_pages
end_bytes = memory.size * 65536
if thread_count == 1: arena[0].region_limit = end_bytes
else: assign the new pages to the requesting thread’s region
release grow lock
```

After a successful grow, `new_offset` must be `<=` that thread’s `region_limit` and `<=` committed bytes.

Allocations larger than one page are legal in `arena`: one `memory.grow(pages)` extends linear memory; the returned block is contiguous. A single allocation may also exceed 4 GiB; that is why `size` is `i64`.

### Zero-fill

Every successful `Memory_Allocate` fills the charged span with `0` via `memory.fill`. Explicit `Memory_Fill` remains available for later compiler use (array init, copies). Roadmap “memset new allocations to zero” is satisfied by allocate itself.

### Region save / restore / deallocate

| Opcode | Stack | Meaning |
| --- | --- | --- |
| `Memory_Save` | `→ mark:i64` | Checkpoint. `arena`: mark is the current thread’s `heap_offset`. |
| `Memory_Restore` | `mark:i64 →` | Rewind the current thread. Trap if `mark` is outside that thread’s `[region_base, heap_offset]`. |
| `Memory_Reset` | `→` | Restore the current thread to its `region_base` (and its large cursor = `region_limit`). Equivalent to restore of that thread’s initial mark. |
| `Memory_Deallocate` | `ptr:i64, size:i64 →` | Arena: if this block is the current thread’s top (LIFO), rewind that thread’s `heap_offset` to `ptr`; otherwise **no-op**. Always subtract `size` from that thread’s `live_bytes` with a saturating floor at 0. Trap if `ptr = 0`, `ptr < Heap_Base`, or `ptr` is outside the current thread’s region. |

Step **23** must reclaim block-scoped arrays with **Save / Restore**, not by hoping LIFO deallocate sees reverse order after alignment padding. LIFO deallocate exists so the opcode is real and so a single top allocation can be popped.

`arena-large` marks: `Memory_Save` writes that thread’s `large_cursor` (**8 bytes**, 8-aligned) into the thread’s small arena, bumps past that word, and returns the address of the spill slot as the opaque `i64` mark. `Memory_Restore` loads `large_cursor` from the mark, then sets that thread’s `heap_offset = mark`. Nested saves form a stack because each spill sits at the then-current bump. A mark must lie in the current thread’s region.

### `arena-large` routing

Threshold uses **occupied span**, not raw `size` (Gemini note: `size = 65535` with large align can consume more than a page):

```text
aligned = align_up(cursor, align)
occupied = (aligned - cursor) + charge     // padding + payload; all i64
```

- If `occupied <= 65536`: allocate from the small bump (same as `arena`).
- If `occupied > 65536`: allocate from the large tail.

Large tail:

```text
large_cursor starts at the thread’s region_limit
aligned_high = align_down(large_cursor - charge, align)
trap on wrap / aligned_high < heap_offset     // collision with this thread’s small bump
if the tail cannot fit: claim pages for this thread, raise region_limit, retry
zero-fill [aligned_high, aligned_high + charge)
large_cursor = aligned_high
return aligned_high
```

Grow for the tail uses the same overflow-safe `i64` page math and the grow lock. Collision check: thread `heap_offset <= large_cursor` after every allocation.

Large deallocate: **Locked check:** a pointer is large when `ptr >=` that thread’s `large_watermark`, where `large_watermark` is the lowest large address that thread has handed out since the last reset (updated on each large alloc; restored with the region mark). Large `Memory_Deallocate` is a no-op except accounting. Region restore reclaims that thread’s large blocks.

Do **not** add object headers in user payloads. Array layout in step **23** stays `u32 length + payload`. The **pointer** to that layout is `i64`. Param ABI remains “pass pointer only”; the pointer width becomes 64-bit.

### LIR opcodes (format version stays **1.0**)

Words continue after `Drop` (**114**). Text names follow existing dotted style. Addresses and sizes are **`i64`**. Align stays **`i32`**.

| Opcode | Word | Text | Stack | Immediates |
| --- | ---: | --- | --- | --- |
| `Memory_Allocate` | 115 | `(memory.allocate)` | `size:i64, align:i32 → ptr:i64` | none |
| `Memory_Deallocate` | 116 | `(memory.deallocate)` | `ptr:i64, size:i64 →` | none |
| `Memory_Save` | 117 | `(memory.save)` | `→ mark:i64` | none |
| `Memory_Restore` | 118 | `(memory.restore)` | `mark:i64 →` | none |
| `Memory_Reset` | 119 | `(memory.reset)` | `→` | none |
| `Memory_Fill` | 120 | `(memory.fill)` | `ptr:i64, value:i32, size:i64 →` | none |
| `I32_Load8_U` | 121 | `(i32.load8_u)` | `ptr:i64 → value:i32` | none |
| `I32_Store8` | 122 | `(i32.store8)` | `ptr:i64, value:i32 →` | none |
| `I32_Load` | 123 | `(i32.load)` | `ptr:i64 → value:i32` | none |
| `I32_Store` | 124 | `(i32.store)` | `ptr:i64, value:i32 →` | none |

Load/store are required so AUnit can observe zero-fill and so step **23** indexing has a LIR surface. The loaded/stored **value** is still `i32`; only the address is `i64`. Alignment of `i32.load` / `i32.store` is the Wasm default (natural align hint 2). Out-of-bounds access traps in the engine.

No new LIR validation beyond “module must be otherwise valid”. The backend emits wasm64 memory + runtime when the module contains any of these opcodes **or** the stdout print intrinsic.

### Reserved helper names (LIR / WAT / binary Wasm)

The lower allocate family is **compiler-synthesized**. Lovelace source cannot declare or call these names.

Canonical LIR / binary name: **`std.memory.native.$<op>`**.

| Helper | LIR / binary name |
| --- | --- |
| Allocate | `std.memory.native.$allocate` |
| Deallocate | `std.memory.native.$deallocate` |
| Save | `std.memory.native.$save` |
| Restore | `std.memory.native.$restore` |
| Reset | `std.memory.native.$reset` |
| Fill | `std.memory.native.$fill` |

Locks:

- The subroutine part starts with **`$`**. In Lovelace, `$name` is a **system variable**, not an identifier, so source cannot write `procedure $allocate` or call `std.memory.native.$allocate(...)`. A leading `@` is **not** reserved (`@allocate` is a legal identifier).
- The module namespace is **`std.memory.native`**. Reserve that module name: a `.love` unit named `std.memory.native` is a compile error. User code may still declare `std.memory.allocate` or another ordinary name; that is a different LIR name.
- These helpers have **no Lovelace body**. LIR memory opcodes lower to `call` of the matching helper. Print and `cabi_realloc` call the same helpers.
- LIR and the Wasm **name section** store the canonical UTF-8 name, including `$`.
- WAT `$` labels use the existing sanitizer (`.` → `_2e`). `$` stays in the label when WAT allows it, for example `$std_2ememory_2enative_2e$allocate`. Binary `call` stays by function index.
- Do **not** export these helpers as WIT / Canonical ABI functions.
- Later GC helpers use the **same** namespace and `$` rule (see the GC section).

### Accounting

Mutable globals (names illustrative). Address-sized counters are **`i64`**:

| Global | Type | Role |
| --- | --- | --- |
| `$heap_base` | `i64` | immutable `17408` |
| `$tid` | `i32` | current thread id; `0` in this step |
| `$heap_offset` | `i64` | hot copy of `arena[$tid].heap_offset` (per instance) |
| `$end_pages` | `i64` | cache of `memory.size`; refresh after grow |
| `$live_bytes` | `i64` | hot copy of `arena[$tid].live_bytes` |
| `$large_cursor` | `i64` | `arena-large` only; per thread |
| `$large_watermark` | `i64` | `arena-large` only; per thread |

The authoritative copies of bump state live in the thread-arena table in linear memory. Globals are per-instance caches. Tests assert WAT/Wasm contain the table, `$tid`, these globals, and that allocate updates `$live_bytes`. No host export of the counters in this step.

### Memory ownership (backend)

Today, modules without the print intrinsic emit **no** memory. Stdout modules put 1-page **wasm32** memory in `$libc`, and `$guest` imports it. `cabi_realloc` is a stub that returns the `new_size` argument as an `i32`.

Locked change when memory is required (stdout intrinsic **or** any memory opcode):

1. **`$guest` owns and exports wasm64 linear memory** (`(memory i64 1)` in this step; 3.004 re-emits the same memory as `shared` with a declared `max` when threads are enabled).
2. `$libc`, when still needed for `cabi_realloc`, **imports** that memory with the same `i64` address type (and the same shared flag once 3.004 turns it on).
3. Synthesized allocator helpers live in `$guest` under the reserved names `std.memory.native.$allocate`, `$deallocate`, `$save`, `$restore`, `$reset`, `$fill`. LIR opcodes lower to `call` of those helpers (keeps guest bodies small and CC down). Helpers index the current thread arena.
4. `cabi_realloc(old_ptr, old_size, align, new_size)` uses **`i64`** for every pointer and size, allocates `new_size` from the **calling thread’s** arena, copies `min(old_size, new_size)` bytes when `old_ptr` is nonzero, and returns the new pointer. Arena deallocate of the old block is optional (no-op unless LIFO). Align comes from the Canonical ABI argument.
5. `Print_Integer_Stdout` allocates and deallocates its digit buffer and `future.read` slot from the arena (see below). Widen print pointers, `stream.write` ptr/len, and `future.read` result pointer to **`i64`**. Update `Native_Print` address locals (`ptr`, digit end, result slot, save mark) from `i32` to `i64`.
6. `canon lift` / `canon lower` that touch memory must use the memory64 Canonical ABI (🐘): pointers and lengths are `i64`.

Modules with neither stdout nor memory opcodes keep today’s no-memory emission.

`Lower` / `Emit_Wasm` / `Emit_Wat` gain a `Memory_Strategy` parameter (default `Arena`). CLI compile passes the flag through. Existing emit call sites in tests use the default unless a test is strategy-specific.

### Backend core instructions to add

The model already has `I32_Store8` / `I32_Load8_U` for print. Those two become **i64-addressed** when memory is wasm64 (Wasm load/store address type follows the memory). Add at least:

- `I32_Load`, `I32_Store` (i64 address)
- `I64_Xor`, `I64_And`, `I64_Add` already partly present; add missing `I64_Shl` / unsigned `I64` compares if the synthesizer needs them
- `I64_Extend_I32_U` already exists for widening `align`
- `Memory_Grow`, `Memory_Size`, `Memory_Fill`, `Memory_Copy` with **i64** stack types
- `Global_Get`, `Global_Set` for `i64` and `i32` globals (`$tid`)
- `I32_Atomic_Load`, `I32_Atomic_Store`, `I32_Atomic_Rmw_Cmpxchg` (and matching `i64` atomic load/store if table fields use them)
- `I64_Constant` already exists

Wasm and WAT emitters must encode wasm64 memory limits (`i64` min pages) and i64 memargs. Keep helper extraction so `metrics.ps1` stays within CC ≤ 10 / nesting ≤ 4.

### `Print_Integer_Stdout` scratch (allocate / deallocate)

The synthesized print body uses the same guest allocator as every other heap user. Drop the fixed addresses `Int_Min_Addr = 16`, `Result_Addr = 32`, and `Buffer_End = 96`. Digit writes, the int-min literal, `stream.write` ptr, and `future.read` ptr all use allocated `i64` pointers.

On each print call:

```text
mark       = Memory_Save()
digit_ptr  = Memory_Allocate(16, 8)     // enough for "-2147483648" (11 bytes) plus slack
result_ptr = Memory_Allocate(8, 8)      // future.read status slot
digit_end  = digit_ptr + 16
format decimal into [digit_ptr, digit_end)
             // zero / signed digits write downward from digit_end
             // int-min stores the 11-byte literal at digit_ptr
write-via-stream(ptr, len)               // ptr is the first live digit
future.read(result_ptr)                 // wait until the write completes
Memory_Deallocate(result_ptr, 8)        // LIFO: result is the later alloc
Memory_Deallocate(digit_ptr, 16)
Memory_Restore(mark)
```

Locks:

- Scratch lives only for that print call. The synthesizer already awaits the write future before returning, so deallocate happens **after** the host has finished reading the bytes.
- Alignment **8**, sizes as above. Zero-fill from `Memory_Allocate` is fine; the formatter overwrites the used bytes. Deallocate uses the same charged sizes (`16` and `8`).
- Address arithmetic that today uses `Buffer_End` / `Int_Min_Addr` becomes `digit_end` / `digit_ptr`. Length is `digit_end - ptr` on `i64`, then the stream write length is narrowed or passed as `i64` to match the Canonical ABI addrtype.
- OOM / grow failure **traps**, same as other compiler-managed allocations.
- `arena-large`: 16- and 8-byte requests stay on the small bump (`occupied <= 65536`).
- `cabi_realloc` and Canonical ABI lowering may allocate **during** `write-via-stream`. That can leave the print buffers off the arena top, so LIFO `Memory_Deallocate` may skip the bump rewind. Wrap the whole print body in **`Memory_Save` / `Memory_Restore`**: save on entry, allocate / format / write / deallocate inside, restore on the normal return path after every current branch (zero, int-min, signed digits). Restore reclaims the call’s allocations even when `cabi_realloc` ran in the middle. Deallocate still runs so `$live_bytes` and the LIFO pop stay honest when print is the top allocation.
- Each call gets its own allocation. There is one print buffer per live call, held in that call’s locals.
- Step **24** Lovelace `print` will allocate the digit **array** the same way and pass it to `PrintString`; this intrinsic path must already exercise allocate/deallocate.
- Print allocates from `arena[$tid]`. Concurrent prints on different threads use different arenas and different digit buffers. Thread spawn itself stays in 3.004.
- Add `i64` locals for mark, `digit_ptr`, `digit_end`, and `result_ptr`. Stream/future handles stay as they are today unless a Canonical ABI width change forces otherwise.

### IR generator

No change in this step. Step **23** emits Save / Allocate / Restore around array locals, extending integral `SIZE` to the `i64` allocate size and treating array locals as `i64` pointers. Step **23** also emits a bound check on every array access unless `--no-array-bound-checks` is set (roadmap lock only in this work).

### Future `allocate` surface (do not implement in this step)

Record these locks in the roadmaps listed below. Step **22** stays infrastructure: no `allocate` keyword, no `pointer<>`, no `optional<>`.

Everyday spelling omits the type argument. `(…)` allocates one pointer value. `[N]` allocates an array of length `N`. `allocate<…>` stays **legal**: the type argument may name the stored type `T`, or the full result type (`array<T>`, `pointer<T>`, `optional<…>`). The **target type** of the declaration, assignment, return, or typed actual still decides trap vs empty optional, and must agree with any type argument.

`allocate` / `gcallocate` are keywords (or reserved builtin forms), so `allocate[N]` is array allocation and not indexing of a variable named `allocate`.

| Target type | Everyday call | Result | OOM |
| --- | --- | --- | --- |
| `pointer<T>` | `allocate()` or `allocate(X)` / `allocate(…)` | one heap `T` | **trap** |
| `array<T>` | `allocate[N]` | heap array of `N` elements | **trap** |
| `optional<pointer<T>>` | `allocate()` or `allocate(X)` / `allocate(…)` | optional pointer | return the empty optional |
| `optional<array<T>>` | `allocate[N]` | optional array | return the empty optional |

Legal typed spellings for the same jobs:

| Target type | Also legal |
| --- | --- |
| `pointer<T>` | `allocate<T>()`, `allocate<T>(X)`, `allocate<pointer<T>>()`, `allocate<pointer<T>>(X)` |
| `array<T>` | `allocate<T>[N]`, `allocate<array<T>>[N]`, `allocate<array<T>>(N)` |
| `optional<pointer<T>>` | `allocate<T>()`, `allocate<T>(X)`, `allocate<pointer<T>>()`, `allocate<optional<pointer<T>>>()`, `allocate<optional<pointer<T>>>(X)` |
| `optional<array<T>>` | `allocate<T>[N]`, `allocate<array<T>>[N]`, `allocate<array<T>>(N)`, `allocate<optional<array<T>>>[N]`, `allocate<optional<array<T>>>(N)` |

Locks:

- Every `allocate` needs an **expected type**. Reject a context with no target, including a discarded `allocate[N];`.
- Abbreviated `allocate()` / `allocate(…)` is the pointer form. Abbreviated `allocate[N]` is the array form.
- `allocate(X)` for an **integer** or **boolean** pointee initializes that heap value with `X`. `X` must match the pointee type. Lovelace still has no automatic casts.
- `allocate()` for an integer or boolean pointee leaves the zero-filled value (`0` / `false`).
- Record pointees use the same pointer form as a constructor call: `allocate()` / `allocate<THERECORD>()` run the empty constructor; `allocate(param1, param2)` passes constructor actuals.
- `allocate[N]` zero-fills integer/boolean arrays and default-constructs record elements.
- A type argument, when present, must match the target’s stored type and, if the type argument names `array` / `pointer` / `optional`, the target’s shape and OOM policy.
- Nested `optional<optional<…>>` is illegal as an allocate target.
- Heap arrays stay spelled `array<T>`, matching step **23** parameters.

Illustrative uses (exact size-argument spelling locks in 2.003):

```love
P  : pointer<integer>            := allocate();
P2 : pointer<integer>            := allocate(42);
B  : pointer<boolean>            := allocate(true);
A  : array<integer>              := allocate[N];
OP : optional<pointer<integer>>  := allocate(42);   -- empty on OOM
OA : optional<array<integer>>    := allocate[N];    -- empty on OOM

-- allocate<…> remains legal
P3 : pointer<integer>            := allocate<integer>(42);
P4 : pointer<integer>            := allocate<pointer<integer>>();
A2 : array<integer>              := allocate<integer>[N];
A3 : array<integer>              := allocate<array<integer>>[N];
OA2: optional<array<integer>>    := allocate<optional<array<integer>>>[N];
```

**Records (forward lock; 2.002 / 2.003 implement later):**

```love
R  : pointer<THERECORD> := allocate();                          -- empty constructor
R2 : pointer<THERECORD> := allocate(param1, param2);           -- constructor with args
R3 : pointer<THERECORD> := allocate<THERECORD>(param1, param2);
A  : array<THERECORD>   := allocate[N];                        -- N default-constructed records
OR : optional<pointer<THERECORD>> := allocate(param1, param2);
OA : optional<array<THERECORD>>   := allocate[N];
```

- Target `pointer<THERECORD>` / `optional<pointer<THERECORD>>`: `(…)` arguments are constructor actuals, same idea as `allocate(X)` for an integer.
- Target `array<THERECORD>` / `optional<array<THERECORD>>`: `[N]` is the length; each element is default-constructed.
- `allocate(N)` with a record pointer target is a constructor argument when that constructor exists. Array length uses `allocate[N]`.

**Pointers carry length**, same idea as arrays:

- Step **23** arrays already store a **`u32` length** plus payload.
- A `pointer<T>` is not a raw address. Like an array, it carries the **length of memory allocated** (byte length and/or element count — 2.003 locks which field; prefer one length story shared with arrays).
- `length` / bounds checks on a pointer use that stored length. A pointer is never a length-less C pointer.
- The guest address inside the array/pointer object is an **`i64`** wasm64 offset. Lovelace source still has **no `null`**.

**`optional<TYPE>`** is a **generic enum record** modeled on Rust [`Option`](https://doc.rust-lang.org/std/option/enum.Option.html):

- Two variants, equivalent to `None` and `Some(TYPE)`.
- For `allocate`, the optional payload is only `array<…>` or `pointer<…>`. For `gcallocate`, the optional payload is only `gcarray<…>` or `gcpointer<…>`.
- Empty optional is **not** a null pointer and **not** address `0` in Lovelace source.
- A target of `optional<array<T>>` / `optional<pointer<T>>` is the supported way to handle allocation failure without trapping. Targets `array<T>` / `pointer<T>` still trap on OOM. A legal `allocate<optional<…>>` type argument must agree with that target.
- Matching / `is some` / unwrap-style APIs coordinate with 2.010 / 2.011; 3.005 may ship Augusta helpers, but the `allocate` result type is a language type, not only a library convention.

**Step 22 compatibility (must not paint 2.003 into a corner):**

- Compiler-managed step **23** array allocation keeps trapping `Memory_Allocate`.
- Internal address `0` remains reserved and is never a successful pointer.
- 2.003 may add a fallible LIR helper (for example try-allocate that reports failure without a Lovelace `0`) and then build `optional` on that helper. Do not lower optional failure to a null literal.
- Pointer length metadata must fit the wasm64 heap; do not store pointer length only in an `i32` address.
- Arena `allocate` stays on memory **0**. GC objects never live in that memory.
- Later `reference(VARIABLE)` and auto-pointee loads/stores use this step’s wasm64 heap addresses. A variable whose pointer is obtained must be able to live in that heap.

### Future pointer semantics (do not implement in this step)

Record these locks on [2.003](../../docs/roadmap/2.003-roadmap-allocation-pointers.md). Step **22** stays infrastructure: no `pointer<>`, no `reference` keyword.

**Auto-pointee operations.** For `X : pointer<TYPE>`, ordinary operations apply to the pointee. The user does not write an explicit dereference.

```love
X : pointer<integer> := allocate();
Y : integer := X + 1;   -- reads the integer, then adds 1
X := 44;                -- stores 44 into the pointed-to integer
```

- `X + 1` is integer addition of the pointee value.
- `X := 44` stores `44` through the pointer.
- Field access and other `TYPE` operations on `pointer<THERECORD>` likewise apply to the pointed-to record.

**Reference.** A keyword **TBC** (illustrative spelling `reference`) yields a pointer to a variable, invoked as `reference(VARIABLE)`.

**Pointer rebind.** A pointer variable can change what it points to with a normal assignment when the right-hand side is `reference(VARIABLE)` or another pointer of a compatible type:

```love
X := reference(V);
X := Other_Pointer;
```

`X := 44` stores into the pointee. `X := reference(V)` / `X := Other_Pointer` rebinds `X`.

**Heap storage.** A variable that could otherwise live in a Wasm local / stack slot is stored on the heap when any of these hold:

- the variable is accessed through a pointer
- a pointer to the variable is obtained (`reference(VARIABLE)` or equivalent)
- the variable is a record passed to another procedure, including as an `in` parameter

Step **23** array locals already live in linear memory. Scalar locals that never have a pointer obtained, and that are not records passed across a call, may stay in Wasm locals.

**Pointer operations are not allowed.** There is no pointer arithmetic, no pointer-as-integer, and no address offset such as treating `X + 1` as advancing the pointer. `X + 1` is always the pointee operation above.

`gcpointer<TYPE>` follows the same auto-pointee, rebind, and no-pointer-operation rules when GC lands.

### Future GC allocator surface (do not implement in this step)

Record these locks in the roadmaps listed below. Step **22** stays arena infrastructure: no `gcallocate`, no `gcpointer`, no `gcarray`, no second memory.

`gcallocate` uses the same surface as `allocate`: `gcallocate()` / `gcallocate(X)` for a GC pointer, `gcallocate[N]` for a GC array, and legal `gcallocate<…>` type arguments. The target type chooses GC array vs GC pointer and trap vs empty optional.

| Target type | Everyday call | Result | OOM |
| --- | --- | --- | --- |
| `gcpointer<T>` | `gcallocate()` or `gcallocate(X)` / `gcallocate(…)` | GC heap pointer | **trap** |
| `gcarray<T>` | `gcallocate[N]` | GC heap array | **trap** |
| `optional<gcpointer<T>>` | `gcallocate()` or `gcallocate(X)` / `gcallocate(…)` | optional GC pointer | return the empty optional |
| `optional<gcarray<T>>` | `gcallocate[N]` | optional GC array | return the empty optional |

Typed forms stay legal: `gcallocate<T>()`, `gcallocate<T>(X)`, `gcallocate<T>[N]`, `gcallocate<gcpointer<T>>(…)`, `gcallocate<gcarray<T>>[N]`, `gcallocate<gcarray<T>>(N)`, and the matching `gcallocate<optional<…>>` spellings. Manual `allocate` and GC `gcallocate` stay separate forms. The same expected-type, scalar-init, and record-constructor rules apply.

Illustrative uses (exact size-argument spelling locks with the GC implementation issue):

```love
P  : gcpointer<integer>            := gcallocate(42);
A  : gcarray<integer>              := gcallocate[N];
OP : optional<gcpointer<integer>>  := gcallocate();
OA : optional<gcarray<integer>>    := gcallocate[N];
P2 : gcpointer<integer>            := gcallocate<integer>();
A2 : gcarray<integer>              := gcallocate<gcarray<integer>>[N];
```

**Separate Wasm memory**

- Arena / manual heap: memory index **0** (this step).
- Garbage-collected heap: memory index **1**, emitted only when a module uses GC types.
- Both memories are **wasm64** (`i64` addresses) when present.
- A `gcpointer` / `gcarray` address is an offset into memory **1**. It is never an arena address from memory **0**.
- Canonical ABI, `cabi_realloc`, stdout, and print scratch stay on memory **0**.
- GC uses Wasm **multi-memory**. Hosts need multi-memory support (`wasmtime -W multi-memory`).
- No `gcdeallocate` keyword. The collector reclaims unreachable GC objects.
- `gcpointer` and `gcarray` carry allocated length, same rule as `pointer` / `array`.
- Lovelace source still has **no `null`**. Empty `optional` is the fallible GC result.
- 2.003 currently lists **Full GC** as out of scope. The GC roadmap update moves that work into scope (2.003 or a follow-on issue named there) and keeps the separate-memory lock.

**Step 22 compatibility**

- Do not emit memory 1 in this step.
- Do not add GC LIR opcodes here.
- Keep memory-0 load/store as they are. A later GC issue adds memory-1 accesses (memory index on the op, or a dedicated opcode set).
- Reserve the same helper-name scheme now so the later GC issue does not invent a second convention.

**Reserved GC helper names** (same rules as the arena helpers; do not emit them in step **22**):

| Helper | LIR / binary name |
| --- | --- |
| GC allocate | `std.memory.native.$gcallocate` |
| GC fill | `std.memory.native.$gcfill` |
| GC collect | `std.memory.native.$gccollect` |
| GC save roots / barriers as needed | `std.memory.native.$gc…` with a `$` subroutine name |

Locks:

- GC helpers live in **`std.memory.native`**, same reserved module name as the arena helpers.
- Every GC helper subroutine name starts with **`$`**, so Lovelace source cannot declare or call it.
- LIR and the Wasm name section store the canonical UTF-8 name. WAT sanitizes `.` to `_2e` and keeps `$` when legal.
- No `$gcdeallocate`. Collection is `$gccollect` (or an equivalent `$gc…` name locked in the GC implementation issue).
- Language `gcallocate` lowers to `$gcallocate` on memory **1**. Manual `allocate` continues to lower to `$allocate` on memory **0**.
- Optional GC allocation uses the same `$gcallocate` helper and builds the empty optional on failure.

### Roadmap updates required in this work

Every roadmap edit is a numbered envelope step. Do not implement the language features here; only write the locks so later issues do not contradict step 22.

| Envelope step | Roadmap work |
| --- | --- |
| **4** | 1.002 step **22** arena / wasm64 / print scratch; mark **In progress** |
| **5** | 1.002 step **23** whole-array assignment ban, bound checks, `--no-array-bound-checks` |
| **6** | New 1.002 macro step: subroutine parameters are not assignable |
| **7** | 2.003 allocate surface, pointer auto-pointee ops, `reference`, rebind, heap storage, no pointer operations |
| **8** | 3.004 experimental libraries and remaining allocate / optional / heap cross-links |
| **9** | GC allocator rows |
| **17** | Mark 1.002 step **22** **Done** (after implementation) |

| Doc | Update |
| --- | --- |
| [1.002](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) step **22** | Arena strategies, wasm64 memory, per-thread arenas, trap OOM for compiler-managed alloc. `Print_Integer_Stdout` uses allocate/deallocate for scratch. Memory index **0** is the arena heap. Synthesized helpers are `std.memory.native.$allocate` / `$deallocate` / `$save` / `$restore` / `$reset` / `$fill`; `$` names are illegal in Lovelace; module `std.memory.native` is reserved. Forward-note: user `allocate()` / `allocate(X)` / `allocate[N]` / legal `allocate<…>` / `optional` targets → 2.003; GC `gcallocate` / `gcpointer` / `gcarray` on memory **1** → 2.003, with helpers `std.memory.native.$gcallocate` / `$gc…`; thread spawn → 3.004; `null` stays banned; optional target is the future OOM handle. |
| [1.002](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § No `null` | Add that later `optional<array<T>>` / `optional<pointer<T>>` / `optional<gcarray<T>>` / `optional<gcpointer<T>>` replace null for fallible allocation. |
| [1.002](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) § Assignment | `ARRAY := EXPR` is not a legal LHS. Indexed `ARRAY[X] := EXPR` stays legal. Later 2.003: `X := 44` on `pointer<integer>` stores through the pointer; `X := reference(V)` / `X := Other_Pointer` rebinds. |
| [1.002](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) deferred list | User allocate uses `allocate()` / `allocate(X)` for pointers and `allocate[N]` for arrays; `allocate<…>` stays legal; targets are `array<T>`, `pointer<T>`, or `optional` of those; pointers carry allocated length; pointee operations need no explicit dereference; `reference(VARIABLE)` keyword TBC; pointer operations are not allowed. GC allocate uses the same shapes with `gcallocate`, targets `gcarray<T>`, `gcpointer<T>`, or `optional` of those, on a separate Wasm memory. |
| [1.002](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) step **23** | Array length stays `u32`; param/local pointer width becomes `i64` under wasm64. **Assignment:** `ARRAY[X] := EXPR` is valid; `ARRAY := EXPR` is invalid (whole-array assignment is banned). **Bound checks:** every array access in generated LIR / WAT / Wasm checks `0 .. length-1` and traps on failure. Compiler option `--no-array-bound-checks` removes those checks. Document the flag in `cli.md` when step **23** lands. Arrays are macro step **23** (functions remain step **21**). |
| [1.002](../../docs/roadmap/1.002-roadmap-replace-synthesized-print.md) new step after **32** | **Add macro step 33.** Subroutine parameters cannot be assigned (`P := EXPR` is invalid). Users may still change array entries (`A[I] := EXPR`) and, once records / pointers exist, fields of a pointed-to record. This default matches later 2.003 `in`. 2.003 `out` / `inout` may override it so those formals can be assigned. |
| [2.002](../../docs/roadmap/2.002-roadmap-arrays-type-records.md) | Unsized / heap arrays are produced by `allocate[N]` with target `array<T>` or `optional<array<T>>`; `allocate<T>[N]` and `allocate<array<T>>[N]` stay legal. Record arrays use the same form and default-construct elements. Whole-array assignment stays illegal (`ARRAY := EXPR`); indexed assignment stays legal. Record values passed to procedures, including `in` parameters, are stored on the heap. GC arrays are `gcarray<T>` via `gcallocate[N]`, not this manual heap. Returning arrays stays here; heap allocation ownership coordinates with 2.003. Record constructors coordinate with pointer `allocate(…)` / `allocate<THERECORD>(…)`. Record-field mutation through a pointer coordinates with 2.003 auto-pointee operations and with 1.002 step **33**. |
| [2.003](../../docs/roadmap/2.003-roadmap-allocation-pointers.md) | **Primary home.** Replace TBC allocate/pointer bullets with: `allocate()` / `allocate(X)` for pointers; `allocate[N]` for arrays; `allocate<…>` remains legal (stored type `T` or full `array` / `pointer` / `optional` type); `allocate(X)` initializes integer/boolean pointees; target `array<T>` / `pointer<T>` traps on OOM; target `optional<array<T>>` / `optional<pointer<T>>` returns empty on OOM; expected type required; pointer-with-length; `deallocate` rules; wasm64 pointer ABI from 1.002 step 22; user allocate uses the calling thread’s arena; lowering calls reserved `std.memory.native.$allocate` / `$deallocate`. **Pointers:** `pointer<TYPE>` operations apply to the pointee with no explicit dereference (`X + 1`, `X := 44`); keyword TBC `reference(VARIABLE)` yields a pointer; `X := reference(V)` or `X := Other_Pointer` rebinds; variables move to the heap if accessed through a pointer, if a pointer is obtained, or if they are records passed to another procedure (including `in`); **pointer operations are not allowed** (no pointer arithmetic). `in` keeps 1.002 step **33** non-assignable formals; `out` / `inout` may allow assignment to the parameter. Drop the stale “LIR memory in step 19 / arrays in step 20 / multi-return” wording (those landed as 1.002 steps **22**, **23**, **21**). **GC:** remove “Full GC” from out of scope; add the matching `gcallocate` / `gcallocate[N]` / `gcallocate<…>` forms for `gcpointer<T>` / `gcarray<T>` (and `optional` of those); GC heap is Wasm memory index **1**, separate from arena memory **0**; lowering calls `std.memory.native.$gcallocate` / `$gccollect` / `$gc…`; no `gcdeallocate`; no `null`. Record the later record rule: pointer `allocate(…)` / `allocate<THERECORD>(…)` runs a constructor; array `allocate[N]` default-constructs `N` elements. |
| [2.007](../../docs/roadmap/2.007-roadmap-templates-generics.md) | `optional<TYPE>` (and `array` / `pointer` / `gcarray` / `gcpointer` type constructors) need generics or equivalent built-in constructors. `allocate` / `gcallocate` into `optional<…>`, and legal `allocate<optional<…>>` type arguments, depend on this. `Option`/`Result` examples stay, with `optional` as the allocate-facing name unless 2.007 locks a different spelling. |
| [2.010](../../docs/roadmap/2.010-roadmap-unions-enums.md) | `optional<TYPE>` is a generic **enum record** with empty / present variants (Rust `Option`-like). Discriminant + payload lowering; no null niche as a Lovelace value. |
| [2.011](../../docs/roadmap/2.011-roadmap-functional-features.md) | Match / destructure `optional` (None vs Some). Do not invent a second Option type. |
| [2.013](../../docs/roadmap/2.013-roadmap-generic-specializations.md) | Note only if `optional` specializations appear; default is one generic enum, not a special allocate type. |
| [3.004](../../docs/roadmap/3.004-roadmap-native-libraries.md) | Native libraries may use any API the installed **wasmtime** provides, **including experimental** libraries such as `wasi-threads` (`-S threads=y`). Also allowed: component-model threading, shared-everything-threads when that build has it, and native OS threads via the wasmtime embed. Shared guest memory uses the step **22** per-thread arenas. Document required wasmtime flags. Prefer a stable API when wasmtime has one; experimental remains allowed while wasmtime ships it. If a later wasmtime drops an experimental import, switch to the replacement. |
| [1.004](../../docs/roadmap/1.004-roadmap-print-integer-native.md) | Native wasmtime embed must be able to enable the same Config bits 3.004 needs (`threads`, `shared_memory`, chosen spawn API). |
| [3.002](../../docs/roadmap/3.002-roadmap-wasi-libraries.md) | Keep OS thread spawn on 3.004. WASI flavor may still consume wasmtime experimental thread imports when 3.004 selects them. |
| [3.005](../../docs/roadmap/3.005-roadmap-augusta-libraries.md) | `Option<T>` library row: align with language `optional<TYPE>`; allocate failure uses the language optional, not a parallel Augusta-only Option, unless 3.005 documents a thin re-export. Concurrent atomics/mutex stay here; they sit on top of the step 22 heaps. Memory-allocation library row: language `allocate` / `gcallocate` stay in 2.003; Augusta helpers may wrap them. |
| [README](../../docs/roadmap/README.md) | Refresh 2.003 / 2.007 / 2.010 summaries to mention `allocate()` / `allocate[N]`, legal `allocate<…>`, pointer auto-pointee operations, `reference`, pointer length, and `optional` targets. Refresh 2.003 to mention `gcallocate`, `gcpointer`, `gcarray`, and the separate GC memory. Refresh 3.004 to mention experimental wasmtime thread libraries. Refresh 1.002 if the README lists macro steps, to mention step **23** bound checks and new step **33**. |
| [1.003](../../docs/roadmap/1.003-roadmap-print-integer-web.md) | Already noted: web hosts need memory64. Later GC also needs multi-memory in the browser engine. Web workers, if added later, reuse per-thread arenas or private memories. |

Spelling: this plan uses **`allocate()`**, **`allocate(X)`**, **`allocate[N]`**, legal **`allocate<…>`**, the matching **`gcallocate`** forms, **`optional<TYPE>`**, **`pointer<TYPE>`**, **`gcpointer`**, and **`gcarray`**. If 2.007/2.010 later lock `Option` / `Pointer` / a different GC spelling, update every roadmap in the same change.

### Out of scope

- Lovelace arrays, indexing, `length` (step **23**)
- Implementing user `allocate` / `deallocate` / `pointer<>` / `reference` / `optional<>` (2.003 / 2.007 / 2.010)
- Implementing 1.002 step **23** arrays, bound checks, or `--no-array-bound-checks` (roadmap lock only)
- Implementing 1.002 step **33** non-assignable parameters (roadmap lock only)
- Implementing the GC allocator, `gcallocate`, `gcpointer`, `gcarray`, GC helpers, or Wasm memory index 1 (roadmap update only in this work; GC helper names are locked here)
- Dual wasm32 + wasm64 emitters / `--wasm-memory 32`
- Freelist / coalescing / `mimalloc`
- Lovelace / Augusta thread spawn, join, mutex, and language atomics (3.004 / 3.005)
- Marking step **22** memories `shared` (3.004 does that when threads start; the allocator layout is already ready)
- A process-wide static print scratch (print uses allocate/deallocate)
- Returning a Lovelace `0` / null on OOM
- New `samples/` folder (four-set policy; arrays are not in the language yet)
- Bumping LIR format version (stay **1.0**, same practice as `Drop`)
- Raising the step **23** `u32` array-length cap

---

## Corrected WAT sketch (default `arena`, wasm64)

Illustrative guest runtime. Production Ada emits the same control flow through `Backend.Model`, not by pasting this text.

```wat
(memory (export "memory") i64 1)

(global $heap_base i64 (i64.const 17408))
(global $tid (mut i32) (i32.const 0))
(global $heap_offset (mut i64) (i64.const 17408))
(global $end_pages (mut i64) (i64.const 1))
(global $live_bytes (mut i64) (i64.const 0))
;; thread-arena table at 1024; grow lock in the reserved/table area
;; helpers index arena[$tid]; committed size comes from memory.size

(func $align_up (param $val i64) (param $align i64) (result i64)
  (i64.and
    (i64.add (local.get $val) (i64.sub (local.get $align) (i64.const 1)))
    (i64.xor (i64.sub (local.get $align) (i64.const 1)) (i64.const -1))))

(func $end_bytes (result i64)
  (i64.mul (memory.size) (i64.const 65536)))

(func $pages_for_deficit (param $deficit i64) (result i64)
  (i64.add
    (i64.div_u (local.get $deficit) (i64.const 65536))
    (i64.extend_i32_u
      (i32.ne
        (i64.rem_u (local.get $deficit) (i64.const 65536))
        (i64.const 0)))))

(func $std_2ememory_2enative_2e$allocate (param $size i64) (param $align i32) (result i64)
  ;; validate align; charge = size==0 ? i64(align) : size
  ;; aligned = align_up(heap_offset, i64(align)); trap on wrap
  ;; new_offset = aligned + charge; trap on wrap
  ;; rec = arena[$tid]
  ;; if new_offset > rec.region_limit: lock; refresh memory.size; grow; claim pages; unlock
  ;; memory.fill aligned 0 charge
  ;; rec.heap_offset = new_offset; rec.live_bytes += charge
  ;; return aligned  (>= 17408, never 0)
)

;; Print_Integer_Stdout (synthesized in $guest):
;;   mark = std.memory.native.$save
;;   digit_ptr = std.memory.native.$allocate 16 8
;;   result_ptr = std.memory.native.$allocate 8 8
;;   format; write-via-stream; future.read result_ptr
;;   std.memory.native.$deallocate result_ptr 8
;;   std.memory.native.$deallocate digit_ptr 16
;;   std.memory.native.$restore mark
```

---

## Tests

| Crate | Cases |
| --- | --- |
| `lovelace_lir_tests` | Round-trip each new opcode in binary + text; unknown word still fails; `Immediate_Length` 0 |
| `lovelace_compiler_tests` backend | Default emit has no memory when unused; memory opcode forces **wasm64** guest memory + helpers; allocate returns `>= 17408`; second alloc does not overlap; `size = 0` unique pointers; zero-fill observable via `i32.load8_u`; save / restore reuses addresses; `arena` grows for a 70000-byte alloc; WAT uses `i64` `div_u`/`rem_u` page math and refreshes size with `memory.size`; grow path uses the atomic lock; WAT contains `$tid` and the thread-arena table; no 65535-page cap in the runtime; `arena-large` WAT contains per-thread `i64` large-cursor state; stdout print WAT calls the sanitized `std.memory.native.$save` / `$allocate` (16 and 8) / `$deallocate` / `$restore` labels; LIR/Wasm name section stores those canonical names; print scratch uses allocated `i64` pointers; print still writes `42` / int-min / zero; `cabi_realloc` is `(param i64 i64 i64 i64) (result i64)` and returns a heap pointer; a source unit named `std.memory.native` is rejected |
| `lovelace_tests` | `--memory-strategy arena` default; `arena-large` accepted; unknown name → `[err]`; help text lists the flag; compiling a unit named `std.memory.native` fails |
| Integration | Existing samples unchanged. `wasm-tools validate` must accept emitted wasm64 memories and the atomic ops. `wasmtime run` of stdout programs must succeed on the installed 51.x toolchain (add `-W threads=y` only if that build needs it). Optional: compiler-test fixture under tests, not `samples/`. Optional MT fixture: two core instances, shared memory, distinct `$tid`, allocations do not overlap — run only when wasmtime accepts the needed `-W` / `-S threads` flags; otherwise skip |

Runtime execution of allocate (wasmtime) is welcome in backend tests when wasmtime is on `PATH`; WAT shape assertions remain mandatory so CI without wasmtime still covers emission.

---

## Docs / TextMate

- Apply roadmap rows only in envelope steps **4**–**9** and **17**.
- [docs/lir.md](../../docs/lir.md), [docs/lir-text.md](../../docs/lir-text.md), [docs/lir-binary.md](../../docs/lir-binary.md): opcodes 115–124 and `i64` address stacks. Document reserved helper names `std.memory.native.$…`.
- [docs/codegen.md](../../docs/codegen.md): wasm64 layout, thread-arena table, strategies, trap OOM, overflow-safe grow, guest-owned memory, reserved `std.memory.native.$…` helper names and WAT sanitizing, `cabi_realloc`, Canonical ABI `i64` ptr/len, host memory64 flags, `Print_Integer_Stdout` allocate/deallocate scratch. Forward-note: later `optional` target allocate reports failure without a Lovelace address `0`; 3.004 may mark the same memory `shared`; later GC uses a second wasm64 memory and `std.memory.native.$gcallocate` / `$gc…`.
- [docs/cli.md](../../docs/cli.md) + `lovelace help compile`: `--memory-strategy`. Update wasmtime examples if extra `-W` flags are required. Note 3.004 experimental flags (`-S threads=y`, `-W shared-memory=y`) as future host requirements. Forward-note: step **23** adds `--no-array-bound-checks`.
- TLIR TextMate closed opcode list + [ide/textmate/fixtures/tlir/surface.tlir](../../ide/textmate/fixtures/tlir/surface.tlir).
- Do **not** rewrite [docs/gemini-allocate.md](../../docs/gemini-allocate.md); it is research input.

---

## Touch points

- LIR: `lovelace-lir-opcodes.*`, instructions, binary, text, tests
- Backend: `backend-model.*`, `backend-lowering.adb`, `backend-wasm.adb`, `backend-wat.adb`, `backend-native_print.adb`, new synthesizer package e.g. `Lovelace.Compiler.Backend.Memory` (full names, GNATdoc)
- CLI: `lovelace-main-compile.adb`, arguments, help, CLI tests
- Integration wasmtime flags if needed
- Docs + TLIR TextMate as above
- Roadmaps (envelope only): 1.002 steps **22**, **23**, new **33**; 1.003, 1.004, 2.002, 2.003, 2.007, 2.010, 2.011, 2.013, 3.002, 3.004, 3.005, README. GC rows in step **9**. Mark step **22** Done in step **17**.

```mermaid
flowchart TD
  lir["LIR memory opcodes 115-124; i64 ptr/size"] --> lower["Lower with Memory_Strategy"]
  lower --> guest["Guest owns wasm64 memory + synthesized helpers"]
  guest --> arena["arena: per-thread i64 bump + save/restore"]
  guest --> large["arena-large: per-thread bump + downward tail"]
  guest --> stdout["stdout path shares wasm64 memory"]
  stdout --> printAlloc["Print_Integer_Stdout allocate / write / deallocate"]
  stdout --> cabi["cabi_realloc and Canonical ABI use i64 ptr/len"]
  arena --> tls["thread-arena table; tid 0 in this step"]
```

---

## Execution steps

1. Create GitHub issue (roadmap 1.002 step 22 LIR/Wasm arena memory + wasm64); record `<n>`.
2. Sync main; `gh issue develop <n> --name feature/<n>-memory-allocate-arena --checkout --base main`.
3. Save plan as `.cursor/plans/<nnn>-memory-allocate-arena.plan.md` with `#<n>`.
4. Envelope: update 1.002 step 22 (arena, wasm64, per-thread arenas, reserved `std.memory.native.$…` helpers, `Print_Integer_Stdout` scratch via allocate/deallocate); mark step 22 **In progress**.
5. Envelope: update 1.002 step 23 and the assignment table: `ARRAY[X] := EXPR` stays valid; `ARRAY := EXPR` is invalid; generated LIR/WAT/Wasm bound-checks every array access; `--no-array-bound-checks` removes those checks. Arrays are step **23**.
6. Envelope: add 1.002 macro step **33**: subroutine parameters cannot be assigned; array entries and later pointed-to record fields may still change; 2.003 `out` / `inout` may override.
7. Envelope: update 2.003 with the allocate surface and pointer locks: auto-pointee operations, `reference(VARIABLE)` keyword TBC, pointer rebind, heap storage, **pointer operations are not allowed**.
8. Envelope: update 3.004 experimental wasmtime libraries and remaining allocate / optional / heap cross-links (1.002 null/deferred, 1.003, 1.004, 2.002, 2.007, 2.010, 2.011, 2.013, 3.002, 3.005, README).
9. Envelope: update roadmaps for the GC allocator: `gcallocate()` / `gcallocate(X)` / `gcallocate[N]` and legal `gcallocate<…>` create `gcpointer<T>` and `gcarray<T>`; GC uses a separate Wasm memory from the arena heap; GC helpers use reserved names `std.memory.native.$gcallocate` / `$gccollect` / `$gc…`. Record the closed target set, optional OOM, no `gcdeallocate`, no `null`, and multi-memory hosts. Do not implement GC in this step.
10. LIR opcodes 115–124 with i64 addresses/sizes; binary/text codecs; validate; AUnit; lir docs.
11. Backend model: wasm64 memory, i64 globals, atomics for the grow lock, grow/size/fill/copy, i64-addressed load/store; Wasm+WAT emit; AUnit.
12. Synthesize thread-safe `arena` allocator (per-thread i64 bump, overflow-safe grow, zero-fill, trap OOM, save/restore); emit reserved `std.memory.native.$…` helpers; guest owns memory; AUnit.
13. Second strategy `arena-large`: route occupied span `> 65536` to that thread’s downward tail; region marks spill i64 large cursor; AUnit.
14. CLI `--memory-strategy arena|arena-large` (default `arena`) through compile/Lower/Emit; help + tests.
15. Unify stdout memory as wasm64; `Print_Integer_Stdout` allocate/deallocate scratch (save/restore around the call); `cabi_realloc` and Canonical ABI ptr/len use i64; AUnit.
16. Docs (codegen, cli, lir*, wasmtime flags) + TLIR TextMate fixtures. No new sample folder.
17. Envelope: mark roadmap 1.002 step 22 **Done**.
18. Quality gates: `run-tests`; `coverage` (stmt/decision/fun_call ≥ 95%, uncovered calls ≤ 75, no gnatcov dotted-name warnings); `metrics` (CC/essential ≤ 10, nesting ≤ 4); `crap` (≤ 30, average ≤ 4); `check-encoding` last.
19. Push and open PR closing `#71` only if gates passed. **Done.**
