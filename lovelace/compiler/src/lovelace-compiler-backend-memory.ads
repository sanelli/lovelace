with Lovelace.Compiler.Backend.Model;
with Lovelace.Lir.Modules;

--  Synthesize the thread-safe wasm64 arena runtime and reserved memory helpers.

package Lovelace.Compiler.Backend.Memory is

   --  Compile-time allocator strategy. LIR opcodes stay identical.
   --  @enum Arena Upward bump per thread; any size stays in that arena.
   --  @enum Arena_Large Small bump for occupied span <= 65536; larger spans use the downward tail.
   type Memory_Strategy is (Arena, Arena_Large);

   --  Default allocator when the CLI omits `--memory-strategy`.
   --  @return Arena.
   function Default return Memory_Strategy;

   --  Canonical CLI name for Strategy.
   --  @param Strategy Allocator strategy.
   --  @return "arena" or "arena-large".
   function Name (Strategy : Memory_Strategy) return String;

   --  Parse Text as a memory-strategy name (case-sensitive exact match).
   --  @param Text Candidate UTF-8 name.
   --  @param Strategy Set when the function returns True.
   --  @return True when Text is arena or arena-large.
   function Try_Parse_Name (Text : String; Strategy : out Memory_Strategy) return Boolean;

   --  Number of synthesized core functions appended when a module needs memory.
   Helper_Function_Count : constant Natural := 15;

   --  Offset of std.memory.native.$allocate from Helper_Base (0-based).
   Allocate_Helper_Offset : constant Natural := 8;

   --  Offset of std.memory.native.$deallocate from Helper_Base (0-based).
   Deallocate_Helper_Offset : constant Natural := 9;

   --  Offset of std.memory.native.$save from Helper_Base (0-based).
   Save_Helper_Offset : constant Natural := 10;

   --  Offset of std.memory.native.$restore from Helper_Base (0-based).
   Restore_Helper_Offset : constant Natural := 11;

   --  Offset of std.memory.native.$reset from Helper_Base (0-based).
   Reset_Helper_Offset : constant Natural := 12;

   --  Offset of std.memory.native.$fill from Helper_Base (0-based).
   Fill_Helper_Offset : constant Natural := 13;

   --  1-based core index of the helper at Offset when helpers start at Helper_Base.
   --  @param Helper_Base 1-based index of the first synthesized helper.
   --  @param Offset 0-based helper offset.
   --  @return 1-based core function index.
   function Helper_Index (Helper_Base : Positive; Offset : Natural) return Positive;

   --  Offset of cabi_realloc after the reserved helper block (0-based from Helper_Base).
   Cabi_Realloc_Offset : constant Natural := 15;

   --  True when The_Module contains any memory allocate / load / store opcode.
   --  @param The_Module LIR module to scan.
   --  @return True iff guest wasm64 memory and the arena runtime are required.
   function Module_Needs_Memory (The_Module : Lovelace.Lir.Modules.Module) return Boolean;

   --  Enable guest wasm64 memory, accounting globals, and the arena helper functions.
   --  Helpers occupy core indices Helper_Base .. Helper_Base + Helper_Function_Count - 1.
   --  @param The_Model Model to extend.
   --  @param Helper_Base 1-based index of the first helper (must equal Function_Count + 1).
   --  @param Strategy Arena or Arena_Large runtime to synthesize.
   procedure Append_Runtime
     (The_Model : in out Model.Component_Model; Helper_Base : Positive; Strategy : Memory_Strategy := Arena);

end Lovelace.Compiler.Backend.Memory;
