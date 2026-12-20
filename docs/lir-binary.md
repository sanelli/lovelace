# LIR binary format (`.lir`)

Version **1.0** of the Lovelace Intermediate Representation binary file. Owned by crate `lovelace_lir` (`Lovelace.Lir.Binary`). Overview of the IR: [lir.md](lir.md). Textual companion: [lir-text.md](lir-text.md).

Little-endian throughout. Integers are fixed-width (`u16` / `u32`), **not** WASM LEB128. The file is one linear image (no WASM-style section ids in v1).

File offsets in the subroutine preamble are **0-based** from the first magic byte.

## Header (8 bytes)

| Offset | Size | Value |
| --- | --- | --- |
| 0–3 | 4 | Magic `4C 49 52 00` (ASCII `LIR` plus NUL) |
| 4–5 | `u16` | `Format_Major` = `1` |
| 6–7 | `u16` | `Format_Minor` = `0` |

Wrong magic → `Invalid_Magic`. Any version other than major `1` / minor `0` → `Unsupported_Version`.

After the version words: **module-version** — encoded string (default `"0.0.1"`).

## Encoded string

Every name uses the same encoding:

1. `u32` byte length `N`
2. `N` bytes of UTF-8 (no terminator)

`N = 0` is an empty string (rejected for names by validation). Invalid UTF-8 in a name → `Invalid_Utf_8`.

## Encoded `Value_Type`

One `u8` code:

| Code | Type | Text token |
| --- | ---: | --- |
| 0 | `Unit` | `unit` |
| 1 | `I8` | `i8` |
| 2 | `I16` | `i16` |
| 3 | `I32` | `i32` |
| 4 | `I64` | `i64` |
| 5 | `U8` | `u8` |
| 6 | `U16` | `u16` |
| 7 | `U32` | `u32` |
| 8 | `U64` | `u64` |
| 9 | `F32` | `f32` |
| 10 | `F64` | `f64` |

Any other byte → `Unknown_Type`. There is no `void` code. `I128`, `U128`, and `F16` are not in this closed set yet.

## Layout after the header

### Module metadata

1. Module name (encoded string)
2. `flags` — `u32` (v1 writers emit `0`; readers store the value as-is so future bits can round-trip; v1 does **not** reject nonzero flags)
3. `dependency_count` — `u32`
4. `dependency_count` pairs, each an encoded **module name** (not a path) followed by an encoded **module version** (default `"0.0.1"`)
5. **Module origin** (see below)

### Module origin

Immediately after dependencies, before the subroutine preamble:

1. `origin_present` — `u8` (`0` = absent, `1` = present; any other value → `Invalid_Presence`)
2. When present:
   - filename (encoded string; length `0` means no filename / absent option)
   - `name_span` — encoded `Source_Span` (module name)
   - `span` — encoded `Source_Span` (whole compilation unit)

#### Encoded `Source_Position`

Three `u32` fields: `Byte_Index`, `Line`, `Column` (each must be ≥ 1).

#### Encoded `Source_Span`

`First` position, then `Last` position.

### Subroutine index preamble (binary only)

After metadata, before subroutine records. 1-based position in this table is the **subroutine id** used by `Call` immediates. Rows may share a name (overloads). Intended so tools can list id → signature and jump to definitions without parsing every record body.

1. `subroutine_count` — `u32`
2. For each subroutine, in order (id = 1 .. count):
   - name (encoded string)
   - `result_count` — `u32` (0 ≡ procedure / unit)
   - `result_count` encoded `Value_Type` bytes (must not be `Unit`; empty list is the procedure encoding)
   - `parameter_count` — `u32`
   - `parameter_count` parameters, each: name (encoded string) + type (`Value_Type`)
   - `offset` — `u32` absolute 0-based file offset to the first byte of that subroutine record

Offsets must be strictly increasing when there are two or more entries. When a record is about to be read, the decoder’s current file position must equal the preamble offset, and the record’s name / result / parameters must match the index row. Mismatch → `Invalid_Offset`.

Then follow exactly `subroutine_count` subroutine records in preamble order (no second count). The record still repeats the signature (name, result, params) after the index for a self-contained body parse.

### Subroutine record

1. Signature name (encoded string)
2. `result_count` — `u32` (0 ≡ procedure / unit), then that many `Value_Type` bytes (no `Unit` elements)
3. `parameter_count` — `u32`
4. `parameter_count` parameters, each:
   - name (encoded string)
   - type — encoded `Value_Type`
5. `local_count` — `u32`
6. `local_count` locals, each:
   - index — `u32` (1-based among locals; must equal position `1 .. local_count`, else `Invalid_Local_Index`)
   - name (encoded string)
   - type — encoded `Value_Type`
7. `flags` — `u32` (bit 0 = export, bit 1 = entrypoint, bit 2 = native, bit 3 = intrinsic; other bits preserved like module flags)
8. **Subroutine origin:**
   - `origin_present` — `u8` (`0` / `1`; other → `Invalid_Presence`)
   - when present: filename (encoded string; empty = absent), then `name_span`, then `span` (whole procedure declaration)
9. **From-dependency:**
   - `from_dependency_present` — `u8` (`0` / `1`; other → `Invalid_Presence`)
   - when present: dependency module name (encoded string)
10. **Native binding** (only when `Native_Flag`; absent for `@intrinsic`):
   - `native_present` — `u8` (`0` / `1`; other → `Invalid_Presence`)
   - when present: library (encoded string), then function name (encoded string)
11. `instruction_count` — `u32` (number of instructions, not bytes)
12. Instruction stream — concatenation of encoded instructions (no per-instruction length prefix)

### Instruction stream

| Field | Size |
| --- | --- |
| Opcode | `u16` |
| Immediates | exactly `Immediate_Length(opcode)` bytes |

| Opcode | Word | Immediates | Encoded size |
| --- | ---: | ---: | ---: |
| `No_Operation` | `0x0000` | 0 | 2 bytes |
| `Constant_I32` | `0x0001` | 4 bytes little-endian `i32` | 6 bytes |
| `Call` | `0x0002` | 4 bytes little-endian `u32` (1-based subroutine index) | 6 bytes |
| `Local_Get` | `0x0003` | 4 bytes little-endian `u32` (1-based local index) | 6 bytes |
| `Local_Set` | `0x0004` | 4 bytes little-endian `u32` (1-based local index) | 6 bytes |
| `Add_I32` | `0x0005` | 0 | 2 bytes |
| `Sub_I32` | `0x0006` | 0 | 2 bytes |
| `Mul_I32` | `0x0007` | 0 | 2 bytes |
| `Div_S_I32` | `0x0008` | 0 | 2 bytes |
| `Rem_S_I32` | `0x0009` | 0 | 2 bytes |
| `Mod_I32` | `0x000A` | 0 | 2 bytes |
| `Eq_I32` | `0x000B` | 0 | 2 bytes |
| `Ne_I32` | `0x000C` | 0 | 2 bytes |
| `Lt_S_I32` | `0x000D` | 0 | 2 bytes |
| `Gt_S_I32` | `0x000E` | 0 | 2 bytes |
| `Le_S_I32` | `0x000F` | 0 | 2 bytes |
| `Ge_S_I32` | `0x0010` | 0 | 2 bytes |
| `Spaceship_I32` | `0x0011` | 0 | 2 bytes |
| `And_I32` | `0x0012` | 0 | 2 bytes |
| `Or_I32` | `0x0013` | 0 | 2 bytes |
| `Eqz_I32` | `0x0014` | 0 | 2 bytes |
| `And_Then_I32` | `0x0015` | 0 | 2 bytes |
| `Or_Else_I32` | `0x0016` | 0 | 2 bytes |
| `End_Short_Circuit` | `0x0017` | 0 | 2 bytes |
| `If_I32` | `0x0018` | 0 | 2 bytes |
| `Else_Branch` | `0x0019` | 0 | 2 bytes |
| `End_If` | `0x001A` | 0 | 2 bytes |
| `If_Result_I32` | `0x001B` | 0 | 2 bytes |
| `If_Result_F32` | `0x001C` | 0 | 2 bytes |
| `If_Result_F64` | `0x001D` | 0 | 2 bytes |
| `Else_Result` | `0x001E` | 0 | 2 bytes |
| `End_If_Result` | `0x001F` | 0 | 2 bytes |
| `Constant_I64` | `0x0020` | 8 bytes little-endian `i64` | 10 bytes |
| `Constant_F32` | `0x0021` | 4 bytes little-endian IEEE-754 binary32 bits | 6 bytes |
| `Constant_F64` | `0x0022` | 8 bytes little-endian IEEE-754 binary64 bits | 10 bytes |
| `Div_U_I32` | `0x0023` | 0 | 2 bytes |
| `Rem_U_I32` | `0x0024` | 0 | 2 bytes |
| `Lt_U_I32` | `0x0025` | 0 | 2 bytes |
| `Gt_U_I32` | `0x0026` | 0 | 2 bytes |
| `Le_U_I32` | `0x0027` | 0 | 2 bytes |
| `Ge_U_I32` | `0x0028` | 0 | 2 bytes |
| `Add_I64` | `0x0029` | 0 | 2 bytes |
| `Sub_I64` | `0x002A` | 0 | 2 bytes |
| `Mul_I64` | `0x002B` | 0 | 2 bytes |
| `Div_S_I64` | `0x002C` | 0 | 2 bytes |
| `Rem_S_I64` | `0x002D` | 0 | 2 bytes |
| `Mod_I64` | `0x002E` | 0 | 2 bytes |
| `Div_U_I64` | `0x002F` | 0 | 2 bytes |
| `Rem_U_I64` | `0x0030` | 0 | 2 bytes |
| `Eq_I64` | `0x0031` | 0 | 2 bytes |
| `Ne_I64` | `0x0032` | 0 | 2 bytes |
| `Lt_S_I64` | `0x0033` | 0 | 2 bytes |
| `Gt_S_I64` | `0x0034` | 0 | 2 bytes |
| `Le_S_I64` | `0x0035` | 0 | 2 bytes |
| `Ge_S_I64` | `0x0036` | 0 | 2 bytes |
| `Lt_U_I64` | `0x0037` | 0 | 2 bytes |
| `Gt_U_I64` | `0x0038` | 0 | 2 bytes |
| `Le_U_I64` | `0x0039` | 0 | 2 bytes |
| `Ge_U_I64` | `0x003A` | 0 | 2 bytes |
| `Spaceship_I64` | `0x003B` | 0 | 2 bytes |
| `Add_F32` | `0x003C` | 0 | 2 bytes |
| `Sub_F32` | `0x003D` | 0 | 2 bytes |
| `Mul_F32` | `0x003E` | 0 | 2 bytes |
| `Div_F32` | `0x003F` | 0 | 2 bytes |
| `Eq_F32` | `0x0040` | 0 | 2 bytes |
| `Ne_F32` | `0x0041` | 0 | 2 bytes |
| `Lt_F32` | `0x0042` | 0 | 2 bytes |
| `Gt_F32` | `0x0043` | 0 | 2 bytes |
| `Le_F32` | `0x0044` | 0 | 2 bytes |
| `Ge_F32` | `0x0045` | 0 | 2 bytes |
| `Spaceship_F32` | `0x0046` | 0 | 2 bytes |
| `Add_F64` | `0x0047` | 0 | 2 bytes |
| `Sub_F64` | `0x0048` | 0 | 2 bytes |
| `Mul_F64` | `0x0049` | 0 | 2 bytes |
| `Div_F64` | `0x004A` | 0 | 2 bytes |
| `Eq_F64` | `0x004B` | 0 | 2 bytes |
| `Ne_F64` | `0x004C` | 0 | 2 bytes |
| `Lt_F64` | `0x004D` | 0 | 2 bytes |
| `Gt_F64` | `0x004E` | 0 | 2 bytes |
| `Le_F64` | `0x004F` | 0 | 2 bytes |
| `Ge_F64` | `0x0050` | 0 | 2 bytes |
| `Spaceship_F64` | `0x0051` | 0 | 2 bytes |
| `If_Result_I64` | `0x0052` | 0 | 2 bytes |
| `I32_Extend8_S` | `0x0053` | 0 | 2 bytes |
| `I32_Extend16_S` | `0x0054` | 0 | 2 bytes |
| `I32_Wrap_I64` | `0x0055` | 0 | 2 bytes |
| `I64_Extend_I32_S` | `0x0056` | 0 | 2 bytes |
| `I64_Extend_I32_U` | `0x0057` | 0 | 2 bytes |
| `F32_Convert_I32_S` | `0x0058` | 0 | 2 bytes |
| `F32_Convert_I32_U` | `0x0059` | 0 | 2 bytes |
| `F64_Convert_I32_S` | `0x005A` | 0 | 2 bytes |
| `F64_Convert_I32_U` | `0x005B` | 0 | 2 bytes |
| `F32_Convert_I64_S` | `0x005C` | 0 | 2 bytes |
| `F32_Convert_I64_U` | `0x005D` | 0 | 2 bytes |
| `F64_Convert_I64_S` | `0x005E` | 0 | 2 bytes |
| `F64_Convert_I64_U` | `0x005F` | 0 | 2 bytes |
| `I32_Trunc_F32_S` | `0x0060` | 0 | 2 bytes |
| `I32_Trunc_F32_U` | `0x0061` | 0 | 2 bytes |
| `I32_Trunc_F64_S` | `0x0062` | 0 | 2 bytes |
| `I32_Trunc_F64_U` | `0x0063` | 0 | 2 bytes |
| `I64_Trunc_F32_S` | `0x0064` | 0 | 2 bytes |
| `I64_Trunc_F32_U` | `0x0065` | 0 | 2 bytes |
| `I64_Trunc_F64_S` | `0x0066` | 0 | 2 bytes |
| `I64_Trunc_F64_U` | `0x0067` | 0 | 2 bytes |
| `F64_Promote_F32` | `0x0068` | 0 | 2 bytes |
| `F32_Demote_F64` | `0x0069` | 0 | 2 bytes |
| `Unreachable` | `0x006A` | 0 | 2 bytes |
| `Eqz_I64` | `0x006B` | 0 | 2 bytes |
| `Block` | `0x006C` | 0 | 2 bytes |
| `Begin_Loop` | `0x006D` | 0 | 2 bytes |
| `End_Block` | `0x006E` | 0 | 2 bytes |
| `End_Loop` | `0x006F` | 0 | 2 bytes |
| `Br` | `0x0070` | 4 | 6 bytes (u32 depth) |
| `Br_If` | `0x0071` | 4 | 6 bytes (u32 depth) |
| `Drop` | `0x0072` | 0 | 2 bytes |
| `Memory_Allocate` | `0x0073` | 0 | 2 bytes |
| `Memory_Deallocate` | `0x0074` | 0 | 2 bytes |
| `Memory_Save` | `0x0075` | 0 | 2 bytes |
| `Memory_Restore` | `0x0076` | 0 | 2 bytes |
| `Memory_Reset` | `0x0077` | 0 | 2 bytes |
| `Memory_Fill` | `0x0078` | 0 | 2 bytes |
| `I32_Load8_U` | `0x0079` | 0 | 2 bytes |
| `I32_Store8` | `0x007A` | 0 | 2 bytes |
| `I32_Load` | `0x007B` | 0 | 2 bytes |
| `I32_Store` | `0x007C` | 0 | 2 bytes |
| `I64_Load` | `0x007D` | 0 | 2 bytes |
| `I64_Store` | `0x007E` | 0 | 2 bytes |
| `F32_Load` | `0x007F` | 0 | 2 bytes |
| `F32_Store` | `0x0080` | 0 | 2 bytes |
| `F64_Load` | `0x0081` | 0 | 2 bytes |
| `F64_Store` | `0x0082` | 0 | 2 bytes |

Unknown opcode word → `Unknown_Opcode` (length is a closed table; the decoder cannot skip).

Memory opcodes `Memory_Allocate` through `F64_Store` have no immediates. Addresses, sizes, and returned pointers are `i64` stack values; `Memory_Allocate` takes `align` as `i32`. `i32` load/store values stay `i32`; `i64` / `f32` / `f64` load/store use that value type. The synthesized runtime helper names `std.memory.native.$allocate` / `$deallocate` / `$save` / `$restore` / `$reset` / `$fill` are ordinary UTF-8 subroutine names in the binary image.

### End of file

The last instruction of the last subroutine must consume the last byte. Extra bytes → `Trailing_Bytes`. Short read → `Truncated`.

## Ada API

```ada
function Encode (The_Module : Modules.Module) return Encode_Result;
function Decode (Bytes : Byte_Sequence) return Decode_Result;
function Decode (Bytes : Ada.Streams.Stream_Element_Array) return Decode_Result;
function Write (The_Module : Modules.Module; Path : String) return Write_Result;
function Read (Path : String) return Decode_Result;
```

Callers use the `.lir` extension by convention; it is not enforced. `Encode` / `Write` / `Decode` / `Read` apply validation (and format checks on decode). Handle both arms of every result discriminant.

Shared error codes live in `Lovelace.Lir.Errors` (`Internal_Error` first), including `Invalid_Offset` for preamble problems.
