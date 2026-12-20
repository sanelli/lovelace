with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with AUnit.Assertions;
with GNAT.OS_Lib;
with Interfaces;

with Lovelace.Compiler.Backend;
with Lovelace.Compiler.Backend.Memory;
with Lovelace.Compiler.Backend.Model;
with Lovelace.Compiler.Backend.Names;
with Lovelace.Compiler.Backend.Wasm;
with Lovelace.Compiler.Backend.Wat;
with Lovelace.Compiler.Tests.Support;
with Lovelace.Lir.Instructions;
with Lovelace.Lir.Modules;
with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Subroutines;
with Lovelace.Lir.Types;

package body Lovelace.Compiler.Tests.Backend is

   package Modules renames Lovelace.Lir.Modules;
   package Names renames Lovelace.Compiler.Backend.Names;
   package Subroutines renames Lovelace.Lir.Subroutines;
   package Types renames Lovelace.Lir.Types;
   package Wasm_Backend renames Lovelace.Compiler.Backend.Wasm;
   package Wat_Backend renames Lovelace.Compiler.Backend.Wat;

   use type GNAT.OS_Lib.String_Access;
   use type Lovelace.Compiler.Backend.Backend_Error_Code;
   use type Lovelace.Compiler.Backend.Memory.Memory_Strategy;
   use type Interfaces.Integer_32;
   use type Interfaces.Unsigned_8;
   use type Subroutines.Subroutine_Flags;

   procedure Assert_Bytes_Contain
     (Bytes : Lovelace.Compiler.Backend.Byte_Sequence; Fragment : String; Message : String);
   --  Assert Fragment UTF-8 bytes appear contiguously in Bytes.

   procedure Assert_Component_Preamble (Bytes : Lovelace.Compiler.Backend.Byte_Sequence; Message : String);
   --  Assert component magic, version 0x0d, layer 1.

   procedure Assert_Contains (Text : String; Fragment : String; Message : String);
   --  Assert Text contains Fragment.

   procedure Assert_Not_Contains (Text : String; Fragment : String; Message : String);
   --  Assert Text does not contain Fragment.

   procedure Assert_Trap_If_I32 (The_Sub : in out Subroutines.Subroutine);
   --  Append If_I32 / Unreachable / End_If so a true condition traps.

   function File_Contains (Path : String; Fragment : String) return Boolean;
   --  True when Path bytes contain Fragment.

   function Make_Arena_Module (Name : String) return Modules.Module;
   --  Empty module used by arena tests.

   function Make_Arena_Run return Subroutines.Subroutine;
   --  Unit entrypoint used by arena runtime fixtures.

   function Make_Unit_Subroutine
     (Name : String; Flags : Subroutines.Subroutine_Flags; Noop_Count : Natural := 0) return Subroutines.Subroutine;
   --  Build a Unit/no-params subroutine with optional noop instructions.

   function Make_Unit_Subroutine_With_Parameters
     (Name : String; Flags : Subroutines.Subroutine_Flags; Parameters : Types.Parameter_Sequence)
      return Subroutines.Subroutine;
   --  Build a Unit-return subroutine with Parameters.

   function Must_Emit_Wasm
     (The_Module : Modules.Module;
      Message    : String;
      Strategy   : Lovelace.Compiler.Backend.Memory.Memory_Strategy := Lovelace.Compiler.Backend.Memory.Arena)
      return Lovelace.Compiler.Backend.Wasm_Emit_Result;
   --  Require Emit_Wasm success.

   function Must_Emit_Wat
     (The_Module : Modules.Module;
      Message    : String;
      Strategy   : Lovelace.Compiler.Backend.Memory.Memory_Strategy := Lovelace.Compiler.Backend.Memory.Arena)
      return Lovelace.Compiler.Backend.Wat_Emit_Result;
   --  Require Emit_Wat success.

   function Read_File_Text (Path : String) return String;
   --  Read Path as a UTF-8 byte string.

   procedure Require_Cabi_Realloc_Heap (Wasm_Path : String; Message : String);
   --  Unbundle Wasm_Path and require guest cabi_realloc to return a heap pointer.

   procedure Require_Print_Output
     (The_Module : Modules.Module; File_Stem : String; Expected : String; Message : String);
   --  Run a stdout entrypoint and require Expected wasmtime output.

   procedure Require_Wasm_Tools_Cm64 (Path : String; Message : String);
   --  Validate Path with wasm-tools --features cm64 when wasm-tools is on PATH.

   procedure Require_Wasmtime_Run
     (The_Module : Modules.Module;
      File_Stem  : String;
      Message    : String;
      Strategy   : Lovelace.Compiler.Backend.Memory.Memory_Strategy := Lovelace.Compiler.Backend.Memory.Arena);
   --  Emit The_Module and run it with wasmtime when wasmtime is on PATH.

   procedure Store_Wasm_File (Bytes : Lovelace.Compiler.Backend.Byte_Sequence; Path : String);
   --  Write Wasm_Bytes to Path.

   procedure Assert_Bytes_Contain (Bytes : Lovelace.Compiler.Backend.Byte_Sequence; Fragment : String; Message : String)
   is
      package Backend renames Lovelace.Compiler.Backend;
      Found : Boolean := False;
   begin
      if Fragment'Length = 0 then
         AUnit.Assertions.Assert (False, Message & ": empty fragment");
         return;
      end if;

      if Backend.Length (Bytes) >= Fragment'Length then
         for Start in 1 .. Backend.Length (Bytes) - Fragment'Length + 1 loop
            declare
               Match : Boolean := True;
            begin
               for Offset in 0 .. Fragment'Length - 1 loop
                  if Backend.Element (Bytes, Start + Offset)
                    /= Interfaces.Unsigned_8 (Character'Pos (Fragment (Fragment'First + Offset)))
                  then
                     Match := False;
                     exit;
                  end if;
               end loop;

               if Match then
                  Found := True;
                  exit;
               end if;
            end;
         end loop;
      end if;

      AUnit.Assertions.Assert (Found, Message & ": missing bytes `" & Fragment & "`");
   end Assert_Bytes_Contain;

   procedure Assert_Component_Preamble (Bytes : Lovelace.Compiler.Backend.Byte_Sequence; Message : String) is
      package Backend renames Lovelace.Compiler.Backend;
   begin
      AUnit.Assertions.Assert (Backend.Length (Bytes) >= 8, Message & ": preamble length");
      AUnit.Assertions.Assert (Backend.Element (Bytes, 1) = 16#00#, Message & ": magic 0");
      AUnit.Assertions.Assert (Backend.Element (Bytes, 2) = 16#61#, Message & ": magic a");
      AUnit.Assertions.Assert (Backend.Element (Bytes, 3) = 16#73#, Message & ": magic s");
      AUnit.Assertions.Assert (Backend.Element (Bytes, 4) = 16#6D#, Message & ": magic m");
      AUnit.Assertions.Assert (Backend.Element (Bytes, 5) = 16#0D#, Message & ": version 0x0d");
      AUnit.Assertions.Assert (Backend.Element (Bytes, 6) = 16#00#, Message & ": version low");
      AUnit.Assertions.Assert (Backend.Element (Bytes, 7) = 16#01#, Message & ": layer 1");
      AUnit.Assertions.Assert (Backend.Element (Bytes, 8) = 16#00#, Message & ": layer high");
   end Assert_Component_Preamble;

   procedure Assert_Contains (Text : String; Fragment : String; Message : String) is
   begin
      AUnit.Assertions.Assert (Ada.Strings.Fixed.Index (Text, Fragment) > 0, Message & ": missing `" & Fragment & "`");
   end Assert_Contains;

   procedure Assert_Not_Contains (Text : String; Fragment : String; Message : String) is
   begin
      AUnit.Assertions.Assert
        (Ada.Strings.Fixed.Index (Text, Fragment) = 0, Message & ": unexpected `" & Fragment & "`");
   end Assert_Not_Contains;

   procedure Assert_Trap_If_I32 (The_Sub : in out Subroutines.Subroutine) is
   begin
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.If_I32));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Unreachable));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.End_If));
   end Assert_Trap_If_I32;

   function File_Contains (Path : String; Fragment : String) return Boolean is
      File  : Ada.Streams.Stream_IO.File_Type;
      Bytes : String (1 .. 8192);
      Last  : Natural := 0;
      Byte  : Character;
   begin
      Ada.Streams.Stream_IO.Open (File, Ada.Streams.Stream_IO.In_File, Path);
      while not Ada.Streams.Stream_IO.End_Of_File (File) loop
         Character'Read (Ada.Streams.Stream_IO.Stream (File), Byte);
         if Last < Bytes'Last then
            Last := Last + 1;
            Bytes (Last) := Byte;
         end if;
      end loop;
      Ada.Streams.Stream_IO.Close (File);
      return Ada.Strings.Fixed.Index (Bytes (1 .. Last), Fragment) > 0;
   end File_Contains;

   function Make_Arena_Module (Name : String) return Modules.Module is
   begin
      return Modules.Create (Name);
   end Make_Arena_Module;

   function Make_Arena_Run return Subroutines.Subroutine is
   begin
      return Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
   end Make_Arena_Run;

   function Make_Unit_Subroutine
     (Name : String; Flags : Subroutines.Subroutine_Flags; Noop_Count : Natural := 0) return Subroutines.Subroutine
   is
      The_Signature : constant Subroutines.Signature :=
        (Name         => Ada.Strings.Unbounded.To_Unbounded_String (Name),
         Return_Types => Lovelace.Lir.Types.Empty_Sequence,
         Parameters   => Types.Empty_Sequence);
      Result        : Subroutines.Subroutine := Subroutines.Create (The_Signature => The_Signature, Flags => Flags);
   begin
      for Index in 1 .. Noop_Count loop
         pragma Unreferenced (Index);
         Subroutines.Append_Instruction (Result, (Operation => Lovelace.Lir.Opcodes.No_Operation));
      end loop;

      return Result;
   end Make_Unit_Subroutine;

   function Make_Unit_Subroutine_With_Parameters
     (Name : String; Flags : Subroutines.Subroutine_Flags; Parameters : Types.Parameter_Sequence)
      return Subroutines.Subroutine
   is
      The_Signature : constant Subroutines.Signature :=
        (Name         => Ada.Strings.Unbounded.To_Unbounded_String (Name),
         Return_Types => Lovelace.Lir.Types.Empty_Sequence,
         Parameters   => Parameters);
   begin
      return Subroutines.Create (The_Signature => The_Signature, Flags => Flags);
   end Make_Unit_Subroutine_With_Parameters;

   function Must_Emit_Wasm
     (The_Module : Modules.Module;
      Message    : String;
      Strategy   : Lovelace.Compiler.Backend.Memory.Memory_Strategy := Lovelace.Compiler.Backend.Memory.Arena)
      return Lovelace.Compiler.Backend.Wasm_Emit_Result
   is
      Emitted : constant Lovelace.Compiler.Backend.Wasm_Emit_Result := Wasm_Backend.Emit_Wasm (The_Module, Strategy);
   begin
      case Emitted.Ok is
         when False =>
            AUnit.Assertions.Assert
              (False, Message & ": Emit_Wasm failed: " & Ada.Strings.Unbounded.To_String (Emitted.Error.Detail));
            return Emitted;

         when True  =>
            return Emitted;
      end case;
   end Must_Emit_Wasm;

   function Must_Emit_Wat
     (The_Module : Modules.Module;
      Message    : String;
      Strategy   : Lovelace.Compiler.Backend.Memory.Memory_Strategy := Lovelace.Compiler.Backend.Memory.Arena)
      return Lovelace.Compiler.Backend.Wat_Emit_Result
   is
      Emitted : constant Lovelace.Compiler.Backend.Wat_Emit_Result := Wat_Backend.Emit_Wat (The_Module, Strategy);
   begin
      case Emitted.Ok is
         when False =>
            AUnit.Assertions.Assert
              (False, Message & ": Emit_Wat failed: " & Ada.Strings.Unbounded.To_String (Emitted.Error.Detail));
            return Emitted;

         when True  =>
            return Emitted;
      end case;
   end Must_Emit_Wat;

   function Read_File_Text (Path : String) return String is
      File   : Ada.Text_IO.File_Type;
      Line   : String (1 .. 4096);
      Last   : Natural := 0;
      Buffer : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Ada.Text_IO.Open (File, Ada.Text_IO.In_File, Path);
      while not Ada.Text_IO.End_Of_File (File) loop
         Ada.Text_IO.Get_Line (File, Line, Last);
         if Ada.Strings.Unbounded.Length (Buffer) > 0 then
            Ada.Strings.Unbounded.Append (Buffer, ASCII.LF);
         end if;
         Ada.Strings.Unbounded.Append (Buffer, Line (1 .. Last));
      end loop;
      Ada.Text_IO.Close (File);
      return Ada.Strings.Unbounded.To_String (Buffer);
   end Read_File_Text;

   procedure Require_Cabi_Realloc_Heap (Wasm_Path : String; Message : String) is
      Wasm_Tools : GNAT.OS_Lib.String_Access := GNAT.OS_Lib.Locate_Exec_On_Path ("wasm-tools");
      Wasmtime   : GNAT.OS_Lib.String_Access := GNAT.OS_Lib.Locate_Exec_On_Path ("wasmtime");
      Directory  : constant String := "obj/print-cabi";
      Found      : Boolean := False;
   begin
      if Wasm_Tools = null or else Wasmtime = null then
         GNAT.OS_Lib.Free (Wasm_Tools);
         GNAT.OS_Lib.Free (Wasmtime);
         return;
      end if;

      if not Ada.Directories.Exists (Directory) then
         Ada.Directories.Create_Path (Directory);
      end if;

      declare
         Status : Integer;
         Args   : constant GNAT.OS_Lib.Argument_List :=
           [new String'("component"),
            new String'("unbundle"),
            new String'(Wasm_Path),
            new String'("--module-dir"),
            new String'(Directory),
            new String'("--threshold"),
            new String'("0"),
            new String'("-o"),
            new String'(Directory & "/component.wasm")];
      begin
         Status := GNAT.OS_Lib.Spawn (Wasm_Tools.all, Args);
         AUnit.Assertions.Assert (Status = 0, Message & ": wasm-tools unbundle failed");
      end;

      for Index in 0 .. 8 loop
         declare
            Image : constant String := Ada.Strings.Fixed.Trim (Integer'Image (Index), Ada.Strings.Left);
            Path  : constant String := Directory & "/unbundled-module" & Image & ".wasm";
         begin
            if Ada.Directories.Exists (Path) and then File_Contains (Path, "cabi_realloc") then
               declare
                  Output_Path : constant String := Directory & "/realloc-" & Image & ".txt";
                  Success     : Boolean;
                  Status      : Integer;
                  Args        : constant GNAT.OS_Lib.Argument_List :=
                    [new String'("run"),
                     new String'("-W"),
                     new String'("memory64=y"),
                     new String'("-W"),
                     new String'("unknown-imports-default=y"),
                     new String'("--invoke"),
                     new String'("cabi_realloc"),
                     new String'(Path),
                     new String'("0"),
                     new String'("0"),
                     new String'("8"),
                     new String'("16")];
               begin
                  GNAT.OS_Lib.Spawn
                    (Program_Name => Wasmtime.all,
                     Args         => Args,
                     Output_File  => Output_Path,
                     Success      => Success,
                     Return_Code  => Status,
                     Err_To_Out   => True);
                  if Success and then Status = 0 then
                     declare
                        Text  : constant String := Read_File_Text (Output_Path);
                        Start : Natural := Text'First;
                     begin
                        while Start <= Text'Last loop
                           declare
                              Stop    : Natural := Start;
                              Numeric : Boolean;
                              Pointer : Integer := 0;
                              Digit   : Natural;
                           begin
                              while Stop <= Text'Last and then Text (Stop) /= ASCII.LF loop
                                 Stop := Stop + 1;
                              end loop;

                              if Stop > Start then
                                 Numeric := True;
                                 for Digit_Index in Start .. Stop - 1 loop
                                    if Text (Digit_Index) not in '0' .. '9' then
                                       Numeric := False;
                                    end if;
                                 end loop;

                                 if Numeric then
                                    for Digit_Index in Start .. Stop - 1 loop
                                       Digit := Character'Pos (Text (Digit_Index)) - Character'Pos ('0');
                                       Pointer := Pointer * 10 + Integer (Digit);
                                    end loop;

                                    if Pointer >= 17408 then
                                       Found := True;
                                    end if;
                                 end if;
                              end if;

                              Start := Stop + 1;
                           end;
                        end loop;
                     end;
                  end if;
               end;
            end if;
         end;
      end loop;

      GNAT.OS_Lib.Free (Wasm_Tools);
      GNAT.OS_Lib.Free (Wasmtime);
      AUnit.Assertions.Assert (Found, Message & ": cabi_realloc heap pointer");
   end Require_Cabi_Realloc_Heap;

   procedure Require_Print_Output (The_Module : Modules.Module; File_Stem : String; Expected : String; Message : String)
   is
      Wasm_Emitted : constant Lovelace.Compiler.Backend.Wasm_Emit_Result := Must_Emit_Wasm (The_Module, Message);
      Wasmtime     : GNAT.OS_Lib.String_Access := GNAT.OS_Lib.Locate_Exec_On_Path ("wasmtime");
      Path         : constant String := "obj/" & File_Stem & ".wasm";
      Output_Path  : constant String := "obj/" & File_Stem & ".out";
   begin
      if Wasmtime = null then
         return;
      end if;

      Store_Wasm_File (Wasm_Emitted.Wasm_Bytes, Path);
      declare
         Success : Boolean;
         Status  : Integer;
         Args    : constant GNAT.OS_Lib.Argument_List :=
           [new String'("run"),
            new String'("-W"),
            new String'("memory64=y"),
            new String'("-W"),
            new String'("component-model-memory64=y"),
            new String'(Path)];
      begin
         GNAT.OS_Lib.Spawn
           (Program_Name => Wasmtime.all,
            Args         => Args,
            Output_File  => Output_Path,
            Success      => Success,
            Return_Code  => Status,
            Err_To_Out   => False);
         GNAT.OS_Lib.Free (Wasmtime);
         AUnit.Assertions.Assert (Success and then Status = 0, Message & ": wasmtime print failed");
         AUnit.Assertions.Assert
           (Ada.Strings.Fixed.Trim (Read_File_Text (Output_Path), Ada.Strings.Both) = Expected, Message & ": stdout");
      end;
   end Require_Print_Output;

   procedure Require_Wasm_Tools_Cm64 (Path : String; Message : String) is
      Wasm_Tools : GNAT.OS_Lib.String_Access := GNAT.OS_Lib.Locate_Exec_On_Path ("wasm-tools");
   begin
      if Wasm_Tools = null then
         return;
      end if;

      declare
         Status : Integer;
         Args   : constant GNAT.OS_Lib.Argument_List :=
           [new String'("validate"), new String'("--features"), new String'("cm64"), new String'(Path)];
      begin
         Status := GNAT.OS_Lib.Spawn (Wasm_Tools.all, Args);
         GNAT.OS_Lib.Free (Wasm_Tools);
         AUnit.Assertions.Assert (Status = 0, Message);
      end;
   end Require_Wasm_Tools_Cm64;

   procedure Require_Wasmtime_Run
     (The_Module : Modules.Module;
      File_Stem  : String;
      Message    : String;
      Strategy   : Lovelace.Compiler.Backend.Memory.Memory_Strategy := Lovelace.Compiler.Backend.Memory.Arena)
   is
      Wasm_Emitted : constant Lovelace.Compiler.Backend.Wasm_Emit_Result :=
        Must_Emit_Wasm (The_Module, Message, Strategy);
      Wasmtime     : GNAT.OS_Lib.String_Access := GNAT.OS_Lib.Locate_Exec_On_Path ("wasmtime");
      Path         : constant String := "obj/" & File_Stem & ".wasm";
      Status       : Integer;
   begin
      if Wasmtime = null then
         return;
      end if;

      Store_Wasm_File (Wasm_Emitted.Wasm_Bytes, Path);
      declare
         Args : constant GNAT.OS_Lib.Argument_List := [new String'("run"), new String'(Path)];
      begin
         Status := GNAT.OS_Lib.Spawn (Wasmtime.all, Args);
      end;

      if Status /= 0 then
         declare
            Args : constant GNAT.OS_Lib.Argument_List :=
              [new String'("run"),
               new String'("-W"),
               new String'("memory64=y"),
               new String'("-W"),
               new String'("component-model-memory64=y"),
               new String'(Path)];
         begin
            Status := GNAT.OS_Lib.Spawn (Wasmtime.all, Args);
         end;
      end if;

      if Status /= 0 then
         declare
            Args : constant GNAT.OS_Lib.Argument_List :=
              [new String'("run"), new String'("-W"), new String'("threads=y"), new String'(Path)];
         begin
            Status := GNAT.OS_Lib.Spawn (Wasmtime.all, Args);
         end;
      end if;

      GNAT.OS_Lib.Free (Wasmtime);
      AUnit.Assertions.Assert (Status = 0, Message & ": wasmtime run failed");
   end Require_Wasmtime_Run;

   procedure Store_Wasm_File (Bytes : Lovelace.Compiler.Backend.Byte_Sequence; Path : String) is
      package Backend renames Lovelace.Compiler.Backend;
      File : Ada.Streams.Stream_IO.File_Type;
   begin
      if not Ada.Directories.Exists ("obj") then
         Ada.Directories.Create_Path ("obj");
      end if;

      Ada.Streams.Stream_IO.Create (File, Ada.Streams.Stream_IO.Out_File, Path);
      for Index in 1 .. Backend.Length (Bytes) loop
         Character'Write (Ada.Streams.Stream_IO.Stream (File), Character'Val (Backend.Element (Bytes, Index)));
      end loop;
      Ada.Streams.Stream_IO.Close (File);
   end Store_Wasm_File;

   procedure Test_Arena_Allocate_Runtime (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      procedure Run_Case (The_Sub : Subroutines.Subroutine; Stem : String; Message : String);
      --  Emit a Run entrypoint and require wasmtime success.

      procedure Run_Case (The_Sub : Subroutines.Subroutine; Stem : String; Message : String) is
         The_Module : Modules.Module := Make_Arena_Module ("Arena_" & Stem);
      begin
         Modules.Append_Subroutine (The_Module, The_Sub);
         Require_Wasmtime_Run (The_Module, Stem, Message);
      end Run_Case;

      Below_Heap   : Subroutines.Subroutine := Make_Arena_Run;
      Overlap      : Subroutines.Subroutine := Make_Arena_Run;
      Zero_Size    : Subroutines.Subroutine := Make_Arena_Run;
      Zero_Fill    : Subroutines.Subroutine := Make_Arena_Run;
      Save_Restore : Subroutines.Subroutine := Make_Arena_Run;
      Grow         : Subroutines.Subroutine := Make_Arena_Run;
   begin
      --  allocate 16,8 >= 17408
      Subroutines.Append_Instruction
        (Below_Heap, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction (Below_Heap, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Below_Heap, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction
        (Below_Heap, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 17408));
      Subroutines.Append_Instruction (Below_Heap, (Operation => Lovelace.Lir.Opcodes.Lt_U_I64));
      Assert_Trap_If_I32 (Below_Heap);
      Run_Case (Below_Heap, "arena-heap-base", "allocate heap base");

      --  second alloc does not overlap the first 16-byte block
      Subroutines.Append_Local (Overlap, "First", Types.I64);
      Subroutines.Append_Local (Overlap, "Second", Types.I64);
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 2));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 2));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 1));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Add_I64));
      Subroutines.Append_Instruction (Overlap, (Operation => Lovelace.Lir.Opcodes.Lt_U_I64));
      Assert_Trap_If_I32 (Overlap);
      Run_Case (Overlap, "arena-overlap", "allocate overlap");

      --  size = 0 still returns unique pointers >= 17408
      Subroutines.Append_Local (Zero_Size, "First", Types.I64);
      Subroutines.Append_Local (Zero_Size, "Second", Types.I64);
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 0));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 0));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 2));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 1));
      Subroutines.Append_Instruction
        (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 17408));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Lt_U_I64));
      Assert_Trap_If_I32 (Zero_Size);
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 1));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 2));
      Subroutines.Append_Instruction (Zero_Size, (Operation => Lovelace.Lir.Opcodes.Eq_I64));
      Assert_Trap_If_I32 (Zero_Size);
      Run_Case (Zero_Size, "arena-zero-size", "allocate zero size");

      --  zero-fill is observable
      Subroutines.Append_Local (Zero_Fill, "Pointer", Types.I64);
      Subroutines.Append_Instruction (Zero_Fill, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 4));
      Subroutines.Append_Instruction (Zero_Fill, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 4));
      Subroutines.Append_Instruction (Zero_Fill, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Zero_Fill, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Subroutines.Append_Instruction (Zero_Fill, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 1));
      Subroutines.Append_Instruction (Zero_Fill, (Operation => Lovelace.Lir.Opcodes.I32_Load8_U));
      Subroutines.Append_Instruction (Zero_Fill, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 0));
      Subroutines.Append_Instruction (Zero_Fill, (Operation => Lovelace.Lir.Opcodes.Ne_I32));
      Assert_Trap_If_I32 (Zero_Fill);
      Run_Case (Zero_Fill, "arena-zero-fill", "allocate zero fill");

      --  save / restore reuses the next address
      Subroutines.Append_Local (Save_Restore, "Mark", Types.I64);
      Subroutines.Append_Local (Save_Restore, "Second", Types.I64);
      Subroutines.Append_Local (Save_Restore, "Third", Types.I64);
      Subroutines.Append_Instruction
        (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction
        (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Drop));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Memory_Save));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Subroutines.Append_Instruction
        (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction
        (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 2));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 1));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Memory_Restore));
      Subroutines.Append_Instruction
        (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction
        (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 3));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 2));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 3));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Ne_I64));
      Assert_Trap_If_I32 (Save_Restore);
      Run_Case (Save_Restore, "arena-save-restore", "save restore");

      --  70000-byte alloc grows memory
      Subroutines.Append_Instruction (Grow, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 70000));
      Subroutines.Append_Instruction (Grow, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Grow, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Grow, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 17408));
      Subroutines.Append_Instruction (Grow, (Operation => Lovelace.Lir.Opcodes.Lt_U_I64));
      Assert_Trap_If_I32 (Grow);
      Run_Case (Grow, "arena-grow", "allocate grow");
   end Test_Arena_Allocate_Runtime;

   procedure Test_Arena_Call_Preserved (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Make_Arena_Module ("Arena_Calls");
      Params     : Types.Parameter_Sequence := Types.Empty_Sequence;
      Sink       : Subroutines.Subroutine;
      Caller     : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", 0);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Types.Append (Params, "Value", Types.I32);
      Sink := Make_Unit_Subroutine_With_Parameters ("Sink", 0, Params);
      Subroutines.Append_Instruction (Sink, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 8));
      Subroutines.Append_Instruction (Sink, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Sink, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Sink, (Operation => Lovelace.Lir.Opcodes.Drop));
      Subroutines.Append_Instruction
        (Caller, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'(42)));
      Subroutines.Append_Instruction (Caller, (Operation => Lovelace.Lir.Opcodes.Call, Target_Index => 1));
      Modules.Append_Subroutine (The_Module, Sink);
      Modules.Append_Subroutine (The_Module, Caller);
      Emitted := Must_Emit_Wat (The_Module, "arena call preserved");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "call $Sink", "call Sink");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text),
         "call $std_2ememory_2enative_2e$allocate",
         "allocate helper call");
   end Test_Arena_Call_Preserved;

   procedure Test_Arena_Helpers_Emit (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module   : Modules.Module := Make_Arena_Module ("Arena_Helpers");
      The_Sub      : Subroutines.Subroutine := Make_Unit_Subroutine ("Probe", 0);
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
      Wat_Text     : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Drop));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 17408));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 0));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 4));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Memory_Fill));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 17408));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Memory_Deallocate));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Memory_Reset));
      Modules.Append_Subroutine (The_Module, The_Sub);

      AUnit.Assertions.Assert
        (Lovelace.Compiler.Backend.Memory.Default = Lovelace.Compiler.Backend.Memory.Arena,
         "default memory strategy is arena");

      Wat_Emitted := Must_Emit_Wat (The_Module, "arena helpers wat");
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "arena helpers wasm");
      Wat_Text := Wat_Emitted.Wat_Text;

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(memory (export ""memory"") i64 1)", "guest wasm64 memory");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "$std_2ememory_2enative_2e$allocate", "allocate helper");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "$std_2ememory_2enative_2e$deallocate", "deallocate helper");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "call $std_2ememory_2enative_2e$deallocate", "deallocate call");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "$std_2ememory_2enative_2e$save", "save helper");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "$std_2ememory_2enative_2e$restore", "restore helper");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "$std_2ememory_2enative_2e$reset", "reset helper");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "call $std_2ememory_2enative_2e$reset", "reset call");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "$std_2ememory_2enative_2e$fill", "fill helper");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "(global $tid (mut i32) (i32.const 0))", "tid");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(global $heap_base i64 (i64.const 17408))", "heap base");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "(global $heap_offset (mut i64) (i64.const 17408))",
         "heap offset");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(global $end_pages (mut i64) (i64.const 1))", "end pages");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(global $live_bytes (mut i64) (i64.const 0))", "live bytes");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.div_u", "page div_u");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.rem_u", "page rem_u");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "memory.size", "refresh memory.size");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.atomic.rmw.cmpxchg", "grow lock");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.const 1024", "thread-arena table");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "global.set", "live_bytes update");
      Assert_Not_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "65535", "no 65535-page cap");
      Assert_Not_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "(memory (export ""memory"") 1)", "not wasm32");
      Assert_Not_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "$large_cursor", "default arena has no large cursor");

      Store_Wasm_File (Wasm_Emitted.Wasm_Bytes, "obj/arena-helpers.wasm");
      Require_Wasm_Tools_Cm64 ("obj/arena-helpers.wasm", "arena helpers wasm-tools validate");
   end Test_Arena_Helpers_Emit;

   procedure Test_Arena_Large_Emit (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module   : Modules.Module := Make_Arena_Module ("Arena_Large");
      The_Sub      : Subroutines.Subroutine := Make_Unit_Subroutine ("Probe", 0);
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
      Wat_Text     : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 70000));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Drop));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Memory_Save));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Memory_Restore));
      Modules.Append_Subroutine (The_Module, The_Sub);

      Wat_Emitted := Must_Emit_Wat (The_Module, "arena large wat", Lovelace.Compiler.Backend.Memory.Arena_Large);
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "arena large wasm", Lovelace.Compiler.Backend.Memory.Arena_Large);
      Wat_Text := Wat_Emitted.Wat_Text;

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(memory (export ""memory"") i64 1)", "guest wasm64 memory");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "(global $large_cursor (mut i64) (i64.const 65536))",
         "large cursor global");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "(global $large_watermark (mut i64) (i64.const 65536))",
         "large watermark global");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.const 65536", "occupied span threshold");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.le_u", "occupied span compare");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "$std_2ememory_2enative_2e$align_down", "align_down helper");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "$std_2ememory_2enative_2e$allocate", "allocate helper");

      Store_Wasm_File (Wasm_Emitted.Wasm_Bytes, "obj/arena-large-helpers.wasm");
      Require_Wasm_Tools_Cm64 ("obj/arena-large-helpers.wasm", "arena large wasm-tools validate");
   end Test_Arena_Large_Emit;

   procedure Test_Arena_Large_Runtime (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      procedure Run_Case (The_Sub : Subroutines.Subroutine; Stem : String; Message : String);
      --  Emit a Run entrypoint under arena-large and require wasmtime success.

      procedure Run_Case (The_Sub : Subroutines.Subroutine; Stem : String; Message : String) is
         The_Module : Modules.Module := Make_Arena_Module ("Arena_Large_" & Stem);
      begin
         Modules.Append_Subroutine (The_Module, The_Sub);
         Require_Wasmtime_Run (The_Module, Stem, Message, Lovelace.Compiler.Backend.Memory.Arena_Large);
      end Run_Case;

      Small_Then_Large : Subroutines.Subroutine := Make_Arena_Run;
      Save_Restore     : Subroutines.Subroutine := Make_Arena_Run;
   begin
      Subroutines.Append_Local (Small_Then_Large, "Small", Types.I64);
      Subroutines.Append_Local (Small_Then_Large, "Large", Types.I64);
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 70000));
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 2));
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 1));
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 17408));
      Subroutines.Append_Instruction (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Lt_U_I64));
      Assert_Trap_If_I32 (Small_Then_Large);
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 2));
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 1));
      Subroutines.Append_Instruction
        (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 16));
      Subroutines.Append_Instruction (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Add_I64));
      Subroutines.Append_Instruction (Small_Then_Large, (Operation => Lovelace.Lir.Opcodes.Lt_U_I64));
      Assert_Trap_If_I32 (Small_Then_Large);
      Run_Case (Small_Then_Large, "arena-large-split", "arena large split");

      Subroutines.Append_Local (Save_Restore, "Mark", Types.I64);
      Subroutines.Append_Local (Save_Restore, "First", Types.I64);
      Subroutines.Append_Local (Save_Restore, "Second", Types.I64);
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Memory_Save));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Subroutines.Append_Instruction
        (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 70000));
      Subroutines.Append_Instruction
        (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 2));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 1));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Memory_Restore));
      Subroutines.Append_Instruction
        (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 70000));
      Subroutines.Append_Instruction
        (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 8));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Memory_Allocate));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 3));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 2));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 3));
      Subroutines.Append_Instruction (Save_Restore, (Operation => Lovelace.Lir.Opcodes.Ne_I64));
      Assert_Trap_If_I32 (Save_Restore);
      Run_Case (Save_Restore, "arena-large-save-restore", "arena large save restore");
   end Test_Arena_Large_Runtime;

   procedure Test_Arena_Unused_Emit (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : constant Modules.Module := Make_Arena_Module ("Arena_Unused");
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Emitted := Must_Emit_Wat (The_Module, "arena unused");
      Assert_Not_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(memory", "unused emit has no memory");
      Assert_Not_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "std_2ememory_2enative", "unused emit has no helpers");
   end Test_Arena_Unused_Emit;

   procedure Test_Arithmetic_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Arith");
      The_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wat_Text   : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Subroutines.Append_Local (The_Sub, "X", Types.I32);
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'(10)));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'(3)));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Add_I32));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Sub_I32));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Mul_I32));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Div_S_I32));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Rem_S_I32));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'(-7)));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'(3)));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Mod_I32));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Modules.Append_Subroutine (The_Module, The_Sub);
      Emitted := Must_Emit_Wat (The_Module, "arithmetic");
      Wat_Text := Emitted.Wat_Text;

      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.add", "add");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.sub", "sub");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.mul", "mul");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.div_s", "div_s");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.rem_s", "rem_s");
      --  Mod expands to rem + adjust; scratch locals are appended after X.
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "(local i32 i32 i32)", "mod scratch locals");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.lt_s", "mod sign compare");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.eqz", "mod zero check");
   end Test_Arithmetic_Body;

   procedure Test_Boolean_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Bool");
      The_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Bad_Module : Modules.Module := Modules.Create ("Bad");
      Bad_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Bad_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction);
      --  Append Item to The_Sub.

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction) is
      begin
         Subroutines.Append_Instruction (The_Sub, Item);
      end Append_Op;
   begin
      Subroutines.Append_Local (The_Sub, "X", Types.I32);
      --  or / eqz
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Or_I32));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Eqz_I32));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      --  1 and then (1 or else 1)
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.And_Then_I32));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Or_Else_I32));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.End_Short_Circuit));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.End_Short_Circuit));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Modules.Append_Subroutine (The_Module, The_Sub);
      Emitted := Must_Emit_Wat (The_Module, "boolean");

      declare
         Wat_Text : constant String := Ada.Strings.Unbounded.To_String (Emitted.Wat_Text);
      begin
         Assert_Contains (Wat_Text, "i32.or", "or");
         Assert_Contains (Wat_Text, "i32.eqz", "eqz");
         Assert_Contains (Wat_Text, "if (result i32)", "short-circuit if");
         Assert_Contains (Wat_Text, "else", "short-circuit else");
         Assert_Contains (Wat_Text, "i32.const 0", "and_then false arm");
         --  Short-circuit needs no scratch locals (only X).
         Assert_Contains (Wat_Text, "(local i32)", "no scratch locals");
         Assert_Not_Contains (Wat_Text, "(local i32 i32 i32)", "no scratch locals extra");
      end;

      declare
         Wasm_Emitted : constant Lovelace.Compiler.Backend.Wasm_Emit_Result := Must_Emit_Wasm (The_Module, "boolean");
      begin
         AUnit.Assertions.Assert
           (Lovelace.Compiler.Backend.Length (Wasm_Emitted.Wasm_Bytes) > 0, "boolean wasm: non-empty");
      end;

      --  A stray End_Short_Circuit is rejected.
      Subroutines.Append_Instruction (Bad_Sub, (Operation => Lovelace.Lir.Opcodes.End_Short_Circuit));
      Modules.Append_Subroutine (Bad_Module, Bad_Sub);
      Bad_Wat := Wat_Backend.Emit_Wat (Bad_Module);
      case Bad_Wat.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "unbalanced end: expected failure");

         when False =>
            Assert_Contains
              (Ada.Strings.Unbounded.To_String (Bad_Wat.Error.Detail), "unbalanced short-circuit", "unbalanced end");
      end case;

      --  An unclosed And_Then_I32 is rejected too.
      declare
         Open_Module : Modules.Module := Modules.Create ("Open");
         Open_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Open_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Open_Sub, (Operation => Lovelace.Lir.Opcodes.And_Then_I32));
         Modules.Append_Subroutine (Open_Module, Open_Sub);
         Open_Wat := Wat_Backend.Emit_Wat (Open_Module);
         AUnit.Assertions.Assert (not Open_Wat.Ok, "unclosed and_then: expected failure");
      end;
   end Test_Boolean_Body;

   procedure Test_Comparison_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Cmp");
      The_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;

      procedure Append_Compare (Compare : Lovelace.Lir.Instructions.Instruction);
      --  Append `const 1; const 2; <Compare>; local.set 1`.

      procedure Append_Compare (Compare : Lovelace.Lir.Instructions.Instruction) is
      begin
         Subroutines.Append_Instruction
           (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'(1)));
         Subroutines.Append_Instruction
           (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'(2)));
         Subroutines.Append_Instruction (The_Sub, Compare);
         Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      end Append_Compare;
   begin
      Subroutines.Append_Local (The_Sub, "X", Types.I32);
      Append_Compare ((Operation => Lovelace.Lir.Opcodes.Eq_I32));
      Append_Compare ((Operation => Lovelace.Lir.Opcodes.Ne_I32));
      Append_Compare ((Operation => Lovelace.Lir.Opcodes.Lt_S_I32));
      Append_Compare ((Operation => Lovelace.Lir.Opcodes.Gt_S_I32));
      Append_Compare ((Operation => Lovelace.Lir.Opcodes.Le_S_I32));
      Append_Compare ((Operation => Lovelace.Lir.Opcodes.Ge_S_I32));
      --  between: low <= value and value <= high
      Append_Compare ((Operation => Lovelace.Lir.Opcodes.Le_S_I32));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 0));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.And_I32));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Modules.Append_Subroutine (The_Module, The_Sub);
      Emitted := Must_Emit_Wat (The_Module, "comparison");

      declare
         Wat_Text : constant String := Ada.Strings.Unbounded.To_String (Emitted.Wat_Text);
      begin
         Assert_Contains (Wat_Text, "i32.eq", "eq");
         Assert_Contains (Wat_Text, "i32.ne", "ne");
         Assert_Contains (Wat_Text, "i32.lt_s", "lt_s");
         Assert_Contains (Wat_Text, "i32.gt_s", "gt_s");
         Assert_Contains (Wat_Text, "i32.le_s", "le_s");
         Assert_Contains (Wat_Text, "i32.ge_s", "ge_s");
         Assert_Contains (Wat_Text, "i32.and", "and");
         --  Plain compares need no scratch locals (only X).
         Assert_Contains (Wat_Text, "(local i32)", "no scratch locals");
         Assert_Not_Contains (Wat_Text, "(local i32 i32 i32)", "no spaceship scratch");
      end;
   end Test_Comparison_Body;

   procedure Test_Const_And_Call_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Calls");
      Params     : Types.Parameter_Sequence := Types.Empty_Sequence;
      Sink       : Subroutines.Subroutine;
      Caller     : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", 0);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Types.Append (Params, "Value", Types.I32);
      Sink := Make_Unit_Subroutine_With_Parameters ("Sink", 0, Params);
      Subroutines.Append_Instruction
        (Caller, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'(42)));
      Subroutines.Append_Instruction (Caller, (Operation => Lovelace.Lir.Opcodes.Call, Target_Index => 1));
      Modules.Append_Subroutine (The_Module, Sink);
      Modules.Append_Subroutine (The_Module, Caller);
      Emitted := Must_Emit_Wat (The_Module, "const and call");

      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "i32.const 42", "i32.const");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "call $Sink", "call Sink");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(func $Run", "Run func");
   end Test_Const_And_Call_Body;

   procedure Test_Dollar_Name_Edges (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Digit_Mod : Modules.Module := Modules.Create ("Lib");
      Weird_Mod : Modules.Module := Modules.Create ("Lib");
      Emitted   : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      --  Non-export keeps the LIR name (export path kebab-cases first).
      Modules.Append_Subroutine (Digit_Mod, Make_Unit_Subroutine ("1bad", 0));
      Emitted := Must_Emit_Wat (Digit_Mod, "digit name");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "$n_1bad", "digit prefix guard");

      Modules.Append_Subroutine (Weird_Mod, Make_Unit_Subroutine ("a b", 0));
      Emitted := Must_Emit_Wat (Weird_Mod, "space name");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "$a_20b", "space escaped in id");
   end Test_Dollar_Name_Edges;

   procedure Test_Duplicate_Entrypoint (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Lib");
      Wat_Out    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("First", Subroutines.Entrypoint_Flag));
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Second", Subroutines.Entrypoint_Flag));
      Wat_Out := Wat_Backend.Emit_Wat (The_Module);

      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "duplicate entrypoint: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Invalid_Module, "duplicate entrypoint: code");
            Assert_Contains
              (Ada.Strings.Unbounded.To_String (Wat_Out.Error.Detail),
               "Validate failed",
               "duplicate entrypoint: detail");
      end case;
   end Test_Duplicate_Entrypoint;

   procedure Test_Duplicate_Func_Names (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Lib");
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      --  Both exports so lowering kebab-cases both to the same "same" core name.
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Same", Subroutines.Export_Flag));
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Same", Subroutines.Export_Flag));
      Emitted := Must_Emit_Wat (The_Module, "dup names");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "$same_1", "dup name first");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "$same_2", "dup name second");
   end Test_Duplicate_Func_Names;

   procedure Test_Empty_Module_Emit (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module   : constant Modules.Module := Modules.Create ("Empty");
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
   begin
      Wat_Emitted := Must_Emit_Wat (The_Module, "empty wat");
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "empty wasm");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text), "(component", "empty wat component");
      Assert_Component_Preamble (Wasm_Emitted.Wasm_Bytes, "empty wasm");
   end Test_Empty_Module_Emit;

   procedure Test_Entrypoint (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module   : Modules.Module := Modules.Create ("Hello");
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
      Empty_Model  : constant Lovelace.Compiler.Backend.Model.Component_Model :=
        Lovelace.Compiler.Backend.Model.Create ("Empty");
      Run_Model    : Lovelace.Compiler.Backend.Model.Component_Model :=
        Lovelace.Compiler.Backend.Model.Create ("RunHost");
   begin
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Hello", Subroutines.Entrypoint_Flag));
      Wat_Emitted := Must_Emit_Wat (The_Module, "entrypoint wat");
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "entrypoint wasm");

      AUnit.Assertions.Assert
        (not Lovelace.Compiler.Backend.Model.Has_Run_Export (Empty_Model), "empty model has no run export");
      Lovelace.Compiler.Backend.Model.Append_Export
        (Run_Model,
         (Export_Name         => Ada.Strings.Unbounded.To_Unbounded_String ("aux"),
          Core_Function_Index => 2,
          Returns_Result      => False));
      AUnit.Assertions.Assert
        (not Lovelace.Compiler.Backend.Model.Has_Run_Export (Run_Model), "non-result export is not a run export");
      Lovelace.Compiler.Backend.Model.Append_Export
        (Run_Model,
         (Export_Name         => Ada.Strings.Unbounded.To_Unbounded_String ("run"),
          Core_Function_Index => 1,
          Returns_Result      => True));
      AUnit.Assertions.Assert
        (Lovelace.Compiler.Backend.Model.Has_Run_Export (Run_Model), "run export model reports Has_Run_Export");

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wit_Text), "export wasi:cli/run@0.3.0;", "entrypoint wit run");
      Assert_Not_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wit_Text), "export Hello:", "entrypoint wit named");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text), "$_start", "entrypoint wat start");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text), "i32.const 0", "entrypoint wat success");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text),
         "(export ""wasi:cli/run@0.3.0""",
         "entrypoint wat run");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text),
         "(instance (export ""run""",
         "entrypoint wat run instance");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text), "call $Hello", "entrypoint wat call");
      Assert_Component_Preamble (Wasm_Emitted.Wasm_Bytes, "entrypoint wasm");
      Assert_Bytes_Contain (Wasm_Emitted.Wasm_Bytes, "wasi:cli/run@0.3.0", "entrypoint wasm run");
      Assert_Bytes_Contain (Wasm_Emitted.Wasm_Bytes, "_start", "entrypoint wasm start");
   end Test_Entrypoint;

   procedure Test_Entrypoint_And_Export (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Hello");
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Flags      : constant Subroutines.Subroutine_Flags := Subroutines.Export_Flag or Subroutines.Entrypoint_Flag;
   begin
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Hello", Flags));
      Emitted := Must_Emit_Wat (The_Module, "both flags");

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "export hello: func();", "both flags wit Hello");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "export wasi:cli/run@0.3.0;", "both flags wit run");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(export ""hello""", "both flags wat Hello");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(export ""wasi:cli/run@0.3.0""", "both flags wat run");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text),
         "(instance (export ""run""",
         "both flags wat run instance");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(func (type", "both flags wat canon func");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(type (result))", "both flags wat result type");
   end Test_Entrypoint_And_Export;

   procedure Test_Export_Only (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module   : Modules.Module := Modules.Create ("Lib");
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
   begin
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Helper", Subroutines.Export_Flag));
      Wat_Emitted := Must_Emit_Wat (The_Module, "export only wat");
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "export only wasm");

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wit_Text), "package lovelace:lib@0.0.1;", "export only wit");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wit_Text), "export helper: func();", "export only wit helper");
      Assert_Not_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wit_Text), "wasi:cli/run", "export only wit run");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text), "(export ""helper""", "export only wat helper");
      Assert_Not_Contains (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text), "$_start", "export only wat start");
      Assert_Not_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text), "wasi:cli/run", "export only wat run");
      Assert_Component_Preamble (Wasm_Emitted.Wasm_Bytes, "export only wasm");
      Assert_Bytes_Contain (Wasm_Emitted.Wasm_Bytes, "helper", "export only wasm helper");
   end Test_Export_Only;

   procedure Test_Export_With_Parameters (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Parameters   : Types.Parameter_Sequence := Types.Empty_Sequence;
      The_Module   : Modules.Module := Modules.Create ("Lib");
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
   begin
      Types.Append (Parameters, "Value", Types.I32);
      Modules.Append_Subroutine
        (The_Module, Make_Unit_Subroutine_With_Parameters ("Print", Subroutines.Export_Flag, Parameters));
      Wat_Emitted := Must_Emit_Wat (The_Module, "export params wat");
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "export params wasm");

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text),
         "(func $Print (param i32)",
         "export params wat functype");
      Assert_Not_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wit_Text), "export print:", "export params wit no kebab");
      Assert_Not_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text),
         "(export ""Print""",
         "export params wat no core export");
      Assert_Component_Preamble (Wasm_Emitted.Wasm_Bytes, "export params wasm");
   end Test_Export_With_Parameters;

   procedure Test_Full_Numeric_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      package Op renames Lovelace.Lir.Opcodes;
      The_Module : Modules.Module := Modules.Create ("Num");
      The_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction);
      --  Append Item to The_Sub.

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction) is
      begin
         Subroutines.Append_Instruction (The_Sub, Item);
      end Append_Op;
   begin
      Subroutines.Append_Local (The_Sub, "X", Types.I32);
      Subroutines.Append_Local (The_Sub, "W", Types.I64);
      Subroutines.Append_Local (The_Sub, "R", Types.F32);
      Subroutines.Append_Local (The_Sub, "D", Types.F64);
      --  W := 5 + 6 (i64)
      Append_Op ((Operation => Op.Constant_I64, Immediate_I64 => 5));
      Append_Op ((Operation => Op.Constant_I64, Immediate_I64 => 6));
      Append_Op ((Operation => Op.Add_I64));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 2));
      --  X := 7 / 2 (unsigned)
      Append_Op ((Operation => Op.Constant_I32, Immediate_I32 => 7));
      Append_Op ((Operation => Op.Constant_I32, Immediate_I32 => 2));
      Append_Op ((Operation => Op.Div_U_I32));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 1));
      --  R := 1.0 + 1.0
      Append_Op ((Operation => Op.Constant_F32, Immediate_F32 => 16#3F80_0000#));
      Append_Op ((Operation => Op.Constant_F32, Immediate_F32 => 16#3F80_0000#));
      Append_Op ((Operation => Op.Add_F32));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 3));
      --  Hex-float edges: +0, -0, denormal, +inf, nan (exercise WAT formatting).
      Append_Op ((Operation => Op.Constant_F32, Immediate_F32 => 16#0000_0000#));
      Append_Op ((Operation => Op.Constant_F32, Immediate_F32 => 16#8000_0000#));
      Append_Op ((Operation => Op.Constant_F32, Immediate_F32 => 16#0000_0001#));
      Append_Op ((Operation => Op.Constant_F32, Immediate_F32 => 16#7F80_0000#));
      Append_Op ((Operation => Op.Constant_F32, Immediate_F32 => 16#7FC0_0000#));
      Append_Op ((Operation => Op.Constant_F64, Immediate_F64 => 16#0000_0000_0000_0000#));
      Append_Op ((Operation => Op.Constant_F64, Immediate_F64 => 16#8000_0000_0000_0000#));
      Append_Op ((Operation => Op.Constant_F64, Immediate_F64 => 16#0000_0000_0000_0001#));
      Append_Op ((Operation => Op.Constant_F64, Immediate_F64 => 16#7FF0_0000_0000_0000#));
      Append_Op ((Operation => Op.Constant_F64, Immediate_F64 => 16#7FF8_0000_0000_0000#));
      --  W := if 1 then W else 0 (i64 valued if)
      Append_Op ((Operation => Op.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Op.If_Result_I64));
      Append_Op ((Operation => Op.Local_Get, Local_Index => 2));
      Append_Op ((Operation => Op.Else_Result));
      Append_Op ((Operation => Op.Constant_I64, Immediate_I64 => 0));
      Append_Op ((Operation => Op.End_If_Result));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 2));
      --  if 0 then trap
      Append_Op ((Operation => Op.Constant_I32, Immediate_I32 => 0));
      Append_Op ((Operation => Op.If_I32));
      Append_Op ((Operation => Op.Unreachable));
      Append_Op ((Operation => Op.End_If));
      --  R := cast<float>(X) (ties away); D := cast<float<64>>(X) (exact)
      Append_Op ((Operation => Op.Local_Get, Local_Index => 1));
      Append_Op ((Operation => Op.F32_Convert_I32_S));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 3));
      Append_Op ((Operation => Op.Local_Get, Local_Index => 1));
      Append_Op ((Operation => Op.F64_Convert_I32_S));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 4));
      --  Unsigned i32->f32 ties-away; signed i64->f64 ties-away.
      Append_Op ((Operation => Op.Local_Get, Local_Index => 1));
      Append_Op ((Operation => Op.F32_Convert_I32_U));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 3));
      Append_Op ((Operation => Op.Local_Get, Local_Index => 2));
      Append_Op ((Operation => Op.F64_Convert_I64_S));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 4));
      Modules.Append_Subroutine (The_Module, The_Sub);
      Emitted := Must_Emit_Wat (The_Module, "full numeric");

      declare
         Wat_Text : constant String := Ada.Strings.Unbounded.To_String (Emitted.Wat_Text);
      begin
         Assert_Contains (Wat_Text, "i64.const 5", "i64 const");
         Assert_Contains (Wat_Text, "i64.add", "i64 add");
         Assert_Contains (Wat_Text, "i32.div_u", "unsigned div");
         Assert_Contains (Wat_Text, "f32.add", "f32 add");
         Assert_Contains (Wat_Text, "f32.const -0x0p+0", "f32 -0");
         Assert_Contains (Wat_Text, "f32.const 0x0.", "f32 denormal");
         Assert_Contains (Wat_Text, "f32.const inf", "f32 inf");
         Assert_Contains (Wat_Text, "f32.const nan:", "f32 nan");
         Assert_Contains (Wat_Text, "f64.const -0x0p+0", "f64 -0");
         Assert_Contains (Wat_Text, "f64.const 0x0.", "f64 denormal");
         Assert_Contains (Wat_Text, "f64.const inf", "f64 inf");
         Assert_Contains (Wat_Text, "f64.const nan:", "f64 nan");
         Assert_Contains (Wat_Text, "if (result i64)", "i64 valued if");
         Assert_Contains (Wat_Text, "unreachable", "trap");
         --  Ties-away expand: widen to i64, test significant bits, convert the magnitude, restore sign.
         Assert_Contains (Wat_Text, "i64.extend_i32_s", "ties-away widen");
         Assert_Contains (Wat_Text, "i64.extend_i32_u", "unsigned ties-away widen");
         Assert_Contains (Wat_Text, "i64.clz", "ties-away precision test");
         Assert_Contains (Wat_Text, "f32.convert_i64_u", "ties-away convert");
         Assert_Contains (Wat_Text, "f32.mul", "ties-away sign restore");
         Assert_Contains (Wat_Text, "f64.convert_i64_u", "i64->f64 ties-away convert");
         Assert_Not_Contains (Wat_Text, "f32.convert_i32_s", "no tie-to-even convert");
         Assert_Contains (Wat_Text, "f64.convert_i32_s", "exact f64 convert");
      end;

      declare
         Wasm_Emitted : constant Lovelace.Compiler.Backend.Wasm_Emit_Result :=
           Must_Emit_Wasm (The_Module, "full numeric");
      begin
         AUnit.Assertions.Assert
           (Lovelace.Compiler.Backend.Length (Wasm_Emitted.Wasm_Bytes) > 0, "full numeric wasm: non-empty");
      end;
   end Test_Full_Numeric_Body;

   procedure Test_Guest_Memory_Emit (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      package Model renames Lovelace.Compiler.Backend.Model;

      The_Model    : Model.Component_Model := Model.Create ("Guest_Memory");
      Instructions : Model.Instruction_Sequence := Model.Empty_Instructions;
      The_Function : Model.Core_Function;
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
      Wat_Text     : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Model.Enable_Guest_Memory (The_Model, Minimum_Pages => 1);
      Model.Append_Global
        (The_Model,
         (Name        => Ada.Strings.Unbounded.To_Unbounded_String ("tid"),
          Value_Type  => Model.I32,
          Mutable     => True,
          Initial_I32 => 0,
          Initial_I64 => 0));
      Model.Append_Global
        (The_Model,
         (Name        => Ada.Strings.Unbounded.To_Unbounded_String ("heap_base"),
          Value_Type  => Model.I64,
          Mutable     => True,
          Initial_I32 => 0,
          Initial_I64 => 17408));

      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.I32_Load));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.I32_Constant, Value => 0));
      Model.Append (Instructions, (Kind => Model.I32_Store));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.I64_Load));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.I64_Store));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.F32_Load));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.F32_Constant, Value_F32_Bits => 0));
      Model.Append (Instructions, (Kind => Model.F32_Store));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.F64_Load));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.F64_Constant, Value_F64_Bits => 0));
      Model.Append (Instructions, (Kind => Model.F64_Store));
      Model.Append (Instructions, (Kind => Model.Memory_Size));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.Memory_Grow));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.I32_Constant, Value => 0));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 4));
      Model.Append (Instructions, (Kind => Model.Memory_Fill));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 8));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 4));
      Model.Append (Instructions, (Kind => Model.Memory_Copy));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 8));
      Model.Append (Instructions, (Kind => Model.I32_Atomic_Load));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 8));
      Model.Append (Instructions, (Kind => Model.I32_Constant, Value => 0));
      Model.Append (Instructions, (Kind => Model.I32_Atomic_Store));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 8));
      Model.Append (Instructions, (Kind => Model.I32_Constant, Value => 0));
      Model.Append (Instructions, (Kind => Model.I32_Constant, Value => 1));
      Model.Append (Instructions, (Kind => Model.I32_Atomic_Rmw_Cmpxchg));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 8));
      Model.Append (Instructions, (Kind => Model.I64_Atomic_Load));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 8));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 0));
      Model.Append (Instructions, (Kind => Model.I64_Atomic_Store));
      Model.Append (Instructions, (Kind => Model.Global_Get, Global_Index => 0));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 17408));
      Model.Append (Instructions, (Kind => Model.Global_Set, Global_Index => 1));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 1));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 2));
      Model.Append (Instructions, (Kind => Model.I64_And));
      Model.Append (Instructions, (Kind => Model.Drop));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 1));
      Model.Append (Instructions, (Kind => Model.I64_Constant, Value_I64 => 2));
      Model.Append (Instructions, (Kind => Model.I64_Xor));
      Model.Append (Instructions, (Kind => Model.Drop));

      The_Function :=
        (Name            => Ada.Strings.Unbounded.To_Unbounded_String ("probe"),
         Parameter_Types => Model.Empty_Parameters,
         Local_Types     => Model.Empty_Locals,
         Result_Types    => Model.Empty_Parameters,
         Instructions    => Instructions,
         Core_Exported   => False);
      Model.Append_Function (The_Model, The_Function);

      Wat_Emitted := Wat_Backend.Emit_Wat (The_Model);
      Wasm_Emitted := Wasm_Backend.Emit_Wasm (The_Model);
      AUnit.Assertions.Assert (Wat_Emitted.Ok, "guest memory wat emit");
      AUnit.Assertions.Assert (Wasm_Emitted.Ok, "guest memory wasm emit");
      Wat_Text := Wat_Emitted.Wat_Text;

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(memory (export ""memory"") i64 1)", "guest wasm64 memory");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(global $tid (mut i32) (i32.const 0))", "tid global");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "(global $heap_base (mut i64) (i64.const 17408))",
         "heap base global");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.load", "i32.load");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.store", "i32.store");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      i64.load", "i64.load");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      i64.store", "i64.store");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      f32.load", "f32.load");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      f32.store", "f32.store");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      f64.load", "f64.load");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      f64.store", "f64.store");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "memory.size", "memory.size");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "memory.grow", "memory.grow");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "memory.fill", "memory.fill");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "memory.copy", "memory.copy");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.atomic.load", "i32.atomic.load");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.atomic.store", "i32.atomic.store");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.atomic.rmw.cmpxchg", "i32.atomic.rmw.cmpxchg");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.atomic.load", "i64.atomic.load");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.atomic.store", "i64.atomic.store");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "global.get 0", "global.get");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "global.set 1", "global.set");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.and", "i64.and");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.xor", "i64.xor");
      Assert_Not_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(memory (export ""memory"") 1)", "guest memory is not wasm32");
      Assert_Bytes_Contain (Wasm_Emitted.Wasm_Bytes, "memory", "wasm memory export");
      AUnit.Assertions.Assert
        (Lovelace.Compiler.Backend.Length (Wasm_Emitted.Wasm_Bytes) > 0, "guest memory wasm non-empty");

      declare
         Max_Model : Model.Component_Model := Model.Create ("Guest_Memory_Max");
         Max_Wat   : Lovelace.Compiler.Backend.Wat_Emit_Result;
         Max_Wasm  : Lovelace.Compiler.Backend.Wasm_Emit_Result;
      begin
         Model.Enable_Guest_Memory
           (Max_Model, Minimum_Pages => 1, Shared => False, Has_Maximum => True, Maximum_Pages => 2);
         Max_Wat := Wat_Backend.Emit_Wat (Max_Model);
         Max_Wasm := Wasm_Backend.Emit_Wasm (Max_Model);
         AUnit.Assertions.Assert (Max_Wat.Ok, "unshared memory with maximum wat emit");
         AUnit.Assertions.Assert (Max_Wasm.Ok, "unshared memory with maximum wasm emit");
         Assert_Contains
           (Ada.Strings.Unbounded.To_String (Max_Wat.Wat_Text),
            "(memory (export ""memory"") i64 1 2)",
            "unshared wasm64 memory with maximum");
      end;

      declare
         Bare_Model    : Model.Component_Model := Model.Create ("Guest_Bare_Load");
         Bare_Instrs   : Model.Instruction_Sequence := Model.Empty_Instructions;
         Bare_Func     : Model.Core_Function;
         Bare_Wat      : Lovelace.Compiler.Backend.Wat_Emit_Result;
         Bare_Wasm     : Lovelace.Compiler.Backend.Wasm_Emit_Result;
         Import_Model  : Model.Component_Model := Model.Create ("Guest_Unknown_Import");
         Import_Instrs : Model.Instruction_Sequence := Model.Empty_Instructions;
         Import_Func   : Model.Core_Function;
         Import_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Model.Append (Bare_Instrs, (Kind => Model.I64_Constant, Value_I64 => 0));
         Model.Append (Bare_Instrs, (Kind => Model.I32_Load));
         Model.Append (Bare_Instrs, (Kind => Model.Drop));
         Bare_Func :=
           (Name            => Ada.Strings.Unbounded.To_Unbounded_String ("probe"),
            Parameter_Types => Model.Empty_Parameters,
            Local_Types     => Model.Empty_Locals,
            Result_Types    => Model.Empty_Parameters,
            Instructions    => Bare_Instrs,
            Core_Exported   => False);
         Model.Append_Function (Bare_Model, Bare_Func);
         Bare_Wat := Wat_Backend.Emit_Wat (Bare_Model);
         Bare_Wasm := Wasm_Backend.Emit_Wasm (Bare_Model);
         AUnit.Assertions.Assert (Bare_Wat.Ok, "load without guest memory wat emit");
         AUnit.Assertions.Assert (Bare_Wasm.Ok, "load without guest memory wasm emit");

         Model.Append (Import_Instrs, (Kind => Model.Call_Import, Import_Index => 6));
         Import_Func :=
           (Name            => Ada.Strings.Unbounded.To_Unbounded_String ("probe"),
            Parameter_Types => Model.Empty_Parameters,
            Local_Types     => Model.Empty_Locals,
            Result_Types    => Model.Empty_Parameters,
            Instructions    => Import_Instrs,
            Core_Exported   => False);
         Model.Append_Function (Import_Model, Import_Func);
         Import_Wat := Wat_Backend.Emit_Wat (Import_Model);
         AUnit.Assertions.Assert (Import_Wat.Ok, "unknown import wat emit");
         Assert_Contains
           (Ada.Strings.Unbounded.To_String (Import_Wat.Wat_Text), "call $import-6", "unknown import name");
      end;
   end Test_Guest_Memory_Emit;

   procedure Test_Guest_Shared_Memory_Emit (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      package Model renames Lovelace.Compiler.Backend.Model;

      The_Model    : Model.Component_Model := Model.Create ("Guest_Shared");
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
      Wat_Text     : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Model.Enable_Guest_Memory
        (The_Model, Minimum_Pages => 1, Shared => True, Has_Maximum => True, Maximum_Pages => 65536);
      Wat_Emitted := Wat_Backend.Emit_Wat (The_Model);
      Wasm_Emitted := Wasm_Backend.Emit_Wasm (The_Model);
      AUnit.Assertions.Assert (Wat_Emitted.Ok, "shared memory wat emit");
      AUnit.Assertions.Assert (Wasm_Emitted.Ok, "shared memory wasm emit");
      Wat_Text := Wat_Emitted.Wat_Text;
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "(memory (export ""memory"") i64 1 65536 shared)",
         "shared wasm64 memory");
      Assert_Bytes_Contain (Wasm_Emitted.Wasm_Bytes, "memory", "shared wasm memory export");

      declare
         Shared_Min_Model : Model.Component_Model := Model.Create ("Guest_Shared_Min");
         Shared_Min_Wat   : Lovelace.Compiler.Backend.Wat_Emit_Result;
         Shared_Min_Wasm  : Lovelace.Compiler.Backend.Wasm_Emit_Result;
      begin
         Model.Enable_Guest_Memory (Shared_Min_Model, Minimum_Pages => 1, Shared => True, Has_Maximum => False);
         Shared_Min_Wat := Wat_Backend.Emit_Wat (Shared_Min_Model);
         Shared_Min_Wasm := Wasm_Backend.Emit_Wasm (Shared_Min_Model);
         AUnit.Assertions.Assert (Shared_Min_Wat.Ok, "shared memory without explicit maximum wat emit");
         AUnit.Assertions.Assert (Shared_Min_Wasm.Ok, "shared memory without explicit maximum wasm emit");
         Assert_Contains
           (Ada.Strings.Unbounded.To_String (Shared_Min_Wat.Wat_Text),
            "(memory (export ""memory"") i64 1 1 shared)",
            "shared wasm64 memory uses minimum as maximum");
      end;
   end Test_Guest_Shared_Memory_Emit;

   procedure Test_If_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Ifs");
      The_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction);
      --  Append Item to The_Sub.

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction) is
      begin
         Subroutines.Append_Instruction (The_Sub, Item);
      end Append_Op;
   begin
      Subroutines.Append_Local (The_Sub, "X", Types.I32);
      --  if 1 then X := 2 else X := 3 end
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.If_I32));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 2));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Else_Branch));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 3));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.End_If));
      Modules.Append_Subroutine (The_Module, The_Sub);
      Emitted := Must_Emit_Wat (The_Module, "if body");

      declare
         Wat_Text : constant String := Ada.Strings.Unbounded.To_String (Emitted.Wat_Text);
      begin
         Assert_Contains (Wat_Text, "if", "void if");
         Assert_Not_Contains (Wat_Text, "if (result i32)", "not result if");
         Assert_Contains (Wat_Text, "else", "else");
         Assert_Contains (Wat_Text, "end", "end");
         Assert_Contains (Wat_Text, "i32.const 2", "then arm");
         Assert_Contains (Wat_Text, "i32.const 3", "else arm");
      end;

      declare
         Wasm_Emitted : constant Lovelace.Compiler.Backend.Wasm_Emit_Result := Must_Emit_Wasm (The_Module, "if body");
      begin
         AUnit.Assertions.Assert (Lovelace.Compiler.Backend.Length (Wasm_Emitted.Wasm_Bytes) > 0, "if wasm: non-empty");
      end;

      --  A stray End_If is rejected.
      declare
         Bad_Module : Modules.Module := Modules.Create ("BadIf");
         Bad_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Bad_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Bad_Sub, (Operation => Lovelace.Lir.Opcodes.End_If));
         Modules.Append_Subroutine (Bad_Module, Bad_Sub);
         Bad_Wat := Wat_Backend.Emit_Wat (Bad_Module);
         case Bad_Wat.Ok is
            when True  =>
               AUnit.Assertions.Assert (False, "unbalanced end_if: expected failure");

            when False =>
               Assert_Contains
                 (Ada.Strings.Unbounded.To_String (Bad_Wat.Error.Detail), "unbalanced if", "unbalanced end_if");
         end case;
      end;

      --  An unclosed If_I32 is rejected too.
      declare
         Open_Module : Modules.Module := Modules.Create ("OpenIf");
         Open_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Open_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction
           (Open_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
         Subroutines.Append_Instruction (Open_Sub, (Operation => Lovelace.Lir.Opcodes.If_I32));
         Modules.Append_Subroutine (Open_Module, Open_Sub);
         Open_Wat := Wat_Backend.Emit_Wat (Open_Module);
         AUnit.Assertions.Assert (not Open_Wat.Ok, "unclosed if: expected failure");
      end;

      --  A stray Else_Branch is rejected.
      declare
         Else_Module : Modules.Module := Modules.Create ("StrayElse");
         Else_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Else_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Else_Sub, (Operation => Lovelace.Lir.Opcodes.Else_Branch));
         Modules.Append_Subroutine (Else_Module, Else_Sub);
         Else_Wat := Wat_Backend.Emit_Wat (Else_Module);
         case Else_Wat.Ok is
            when True  =>
               AUnit.Assertions.Assert (False, "stray else: expected failure");

            when False =>
               Assert_Contains (Ada.Strings.Unbounded.To_String (Else_Wat.Error.Detail), "unbalanced if", "stray else");
         end case;
      end;
   end Test_If_Body;

   procedure Test_If_Result_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("IfResult");
      The_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction);
      --  Append Item to The_Sub.

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction) is
      begin
         Subroutines.Append_Instruction (The_Sub, Item);
      end Append_Op;
   begin
      Subroutines.Append_Local (The_Sub, "X", Types.I32);
      Subroutines.Append_Local (The_Sub, "A", Types.F32);
      Subroutines.Append_Local (The_Sub, "B", Types.F32);
      Subroutines.Append_Local (The_Sub, "C", Types.F64);
      Subroutines.Append_Local (The_Sub, "D", Types.F64);
      --  X := if 1 then 2 else 3
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.If_Result_I32));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 2));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Else_Result));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 3));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.End_If_Result));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      --  A := if 1 then A else B  (f32 valued if)
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.If_Result_F32));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 2));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Else_Result));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 3));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.End_If_Result));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 2));
      --  C := if 0 then C else D  (f64 valued if)
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 0));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.If_Result_F64));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 4));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Else_Result));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 5));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.End_If_Result));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 4));
      Modules.Append_Subroutine (The_Module, The_Sub);
      Emitted := Must_Emit_Wat (The_Module, "if result body");

      declare
         Wat_Text : constant String := Ada.Strings.Unbounded.To_String (Emitted.Wat_Text);
      begin
         Assert_Contains (Wat_Text, "if (result i32)", "i32 result if");
         Assert_Contains (Wat_Text, "if (result f32)", "f32 result if");
         Assert_Contains (Wat_Text, "if (result f64)", "f64 result if");
         Assert_Contains (Wat_Text, "else", "else");
         Assert_Contains (Wat_Text, "end", "end");
         Assert_Contains (Wat_Text, "i32.const 2", "then arm");
         Assert_Contains (Wat_Text, "i32.const 3", "else arm");
      end;

      declare
         Wasm_Emitted : constant Lovelace.Compiler.Backend.Wasm_Emit_Result :=
           Must_Emit_Wasm (The_Module, "if result body");
      begin
         AUnit.Assertions.Assert
           (Lovelace.Compiler.Backend.Length (Wasm_Emitted.Wasm_Bytes) > 0, "if result wasm: non-empty");
      end;

      --  A stray End_If_Result is rejected.
      declare
         Bad_Module : Modules.Module := Modules.Create ("BadResultIf");
         Bad_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Bad_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Bad_Sub, (Operation => Lovelace.Lir.Opcodes.End_If_Result));
         Modules.Append_Subroutine (Bad_Module, Bad_Sub);
         Bad_Wat := Wat_Backend.Emit_Wat (Bad_Module);
         case Bad_Wat.Ok is
            when True  =>
               AUnit.Assertions.Assert (False, "unbalanced end_if_result: expected failure");

            when False =>
               Assert_Contains
                 (Ada.Strings.Unbounded.To_String (Bad_Wat.Error.Detail), "unbalanced if", "unbalanced end_if_result");
         end case;
      end;

      --  An unclosed If_Result_I32 is rejected too.
      declare
         Open_Module : Modules.Module := Modules.Create ("OpenResultIf");
         Open_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Open_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction
           (Open_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
         Subroutines.Append_Instruction (Open_Sub, (Operation => Lovelace.Lir.Opcodes.If_Result_I32));
         Modules.Append_Subroutine (Open_Module, Open_Sub);
         Open_Wat := Wat_Backend.Emit_Wat (Open_Module);
         AUnit.Assertions.Assert (not Open_Wat.Ok, "unclosed if_result: expected failure");
      end;

      --  A stray Else_Result is rejected.
      declare
         Else_Module : Modules.Module := Modules.Create ("StrayElseResult");
         Else_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Else_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Else_Sub, (Operation => Lovelace.Lir.Opcodes.Else_Result));
         Modules.Append_Subroutine (Else_Module, Else_Sub);
         Else_Wat := Wat_Backend.Emit_Wat (Else_Module);
         case Else_Wat.Ok is
            when True  =>
               AUnit.Assertions.Assert (False, "stray else_result: expected failure");

            when False =>
               Assert_Contains
                 (Ada.Strings.Unbounded.To_String (Else_Wat.Error.Detail), "unbalanced if", "stray else_result");
         end case;
      end;
   end Test_If_Result_Body;

   procedure Test_Intrinsic_Table_Miss (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Lib");
      Bad_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Unknown", 0);
      Wat_Out    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Subroutines.Set_Intrinsic (Bad_Sub);
      Modules.Append_Subroutine (The_Module, Bad_Sub);
      Wat_Out := Wat_Backend.Emit_Wat (The_Module);

      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "intrinsic miss: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Internal_Error, "intrinsic miss: code");
            Assert_Contains
              (Ada.Strings.Unbounded.To_String (Wat_Out.Error.Detail),
               "intrinsic table miss",
               "intrinsic miss: detail");
      end case;
   end Test_Intrinsic_Table_Miss;

   procedure Test_Invalid_Module (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : constant Modules.Module := Modules.Create ("");
      Wat_Out    : constant Lovelace.Compiler.Backend.Wat_Emit_Result := Wat_Backend.Emit_Wat (The_Module);
      Wasm_Out   : constant Lovelace.Compiler.Backend.Wasm_Emit_Result := Wasm_Backend.Emit_Wasm (The_Module);
   begin
      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "invalid module wat: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Invalid_Module, "invalid module wat: code");
      end case;

      case Wasm_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "invalid module wasm: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wasm_Out.Error.Code = Lovelace.Compiler.Backend.Invalid_Module, "invalid module wasm: code");
      end case;
   end Test_Invalid_Module;

   procedure Test_Kebab_Export_Dash_Collapse (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Lib");
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("A..B", Subroutines.Export_Flag));
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("...Foo...", Subroutines.Export_Flag));
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("___", Subroutines.Export_Flag));
      Emitted := Must_Emit_Wat (The_Module, "kebab collapse");

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "export a-b: func();", "kebab collapse consecutive");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "export foo: func();", "kebab collapse trim");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "export export: func();", "kebab collapse empty fallback");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(export ""a-b""", "kebab collapse wat a-b");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(export ""foo""", "kebab collapse wat foo");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(export ""export""", "kebab collapse wat export");
   end Test_Kebab_Export_Dash_Collapse;

   procedure Test_Local_Get_Set_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Locals");
      The_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Subroutines.Append_Local (The_Sub, "Foo", Types.I32);
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'(1)));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 1));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 1));
      Modules.Append_Subroutine (The_Module, The_Sub);
      Emitted := Must_Emit_Wat (The_Module, "local get set");

      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "i32.const 1", "local get set const");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "local.set 0", "local.set 0-based");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "local.get 0", "local.get 0-based");
   end Test_Local_Get_Set_Body;

   procedure Test_Loop_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Loops");
      The_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction);
      --  Append Item to The_Sub.

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction) is
      begin
         Subroutines.Append_Instruction (The_Sub, Item);
      end Append_Op;
   begin
      --  block / loop / i32.const 1 / br_if 1 / br 0 / end / end
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Block));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Begin_Loop));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Br_If, Label_Depth => 1));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.Br, Label_Depth => 0));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.End_Loop));
      Append_Op ((Operation => Lovelace.Lir.Opcodes.End_Block));
      Modules.Append_Subroutine (The_Module, The_Sub);
      Emitted := Must_Emit_Wat (The_Module, "loop body");

      declare
         Wat_Text : constant String := Ada.Strings.Unbounded.To_String (Emitted.Wat_Text);
      begin
         Assert_Contains (Wat_Text, "block", "block");
         Assert_Contains (Wat_Text, "loop", "loop");
         Assert_Contains (Wat_Text, "br_if 1", "br_if");
         Assert_Contains (Wat_Text, "br 0", "br");
         Assert_Contains (Wat_Text, "end", "end");
      end;

      declare
         Wasm_Emitted : constant Lovelace.Compiler.Backend.Wasm_Emit_Result := Must_Emit_Wasm (The_Module, "loop body");
      begin
         AUnit.Assertions.Assert
           (Lovelace.Compiler.Backend.Length (Wasm_Emitted.Wasm_Bytes) > 0, "loop wasm: non-empty");
      end;

      declare
         Bad_Module : Modules.Module := Modules.Create ("BadLoop");
         Bad_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Bad_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Bad_Sub, (Operation => Lovelace.Lir.Opcodes.End_Loop));
         Modules.Append_Subroutine (Bad_Module, Bad_Sub);
         Bad_Wat := Wat_Backend.Emit_Wat (Bad_Module);
         case Bad_Wat.Ok is
            when True  =>
               AUnit.Assertions.Assert (False, "unbalanced end_loop: expected failure");

            when False =>
               Assert_Contains
                 (Ada.Strings.Unbounded.To_String (Bad_Wat.Error.Detail),
                  "unbalanced block/loop",
                  "unbalanced end_loop");
         end case;
      end;

      declare
         Open_Module : Modules.Module := Modules.Create ("OpenLoop");
         Open_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Open_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Open_Sub, (Operation => Lovelace.Lir.Opcodes.Begin_Loop));
         Modules.Append_Subroutine (Open_Module, Open_Sub);
         Open_Wat := Wat_Backend.Emit_Wat (Open_Module);
         AUnit.Assertions.Assert (not Open_Wat.Ok, "unclosed loop: expected failure");
      end;

      declare
         Mismatch : Modules.Module := Modules.Create ("Mismatch");
         Mis_Sub  : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Mis_Wat  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Mis_Sub, (Operation => Lovelace.Lir.Opcodes.Block));
         Subroutines.Append_Instruction (Mis_Sub, (Operation => Lovelace.Lir.Opcodes.End_Loop));
         Modules.Append_Subroutine (Mismatch, Mis_Sub);
         Mis_Wat := Wat_Backend.Emit_Wat (Mismatch);
         case Mis_Wat.Ok is
            when True  =>
               AUnit.Assertions.Assert (False, "block/end_loop mismatch: expected failure");

            when False =>
               Assert_Contains
                 (Ada.Strings.Unbounded.To_String (Mis_Wat.Error.Detail),
                  "unbalanced block/loop",
                  "block/end_loop mismatch");
         end case;
      end;

      declare
         End_Block_Module : Modules.Module := Modules.Create ("StrayEndBlock");
         End_Block_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         End_Block_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (End_Block_Sub, (Operation => Lovelace.Lir.Opcodes.End_Block));
         Modules.Append_Subroutine (End_Block_Module, End_Block_Sub);
         End_Block_Wat := Wat_Backend.Emit_Wat (End_Block_Module);
         AUnit.Assertions.Assert (not End_Block_Wat.Ok, "stray end_block: expected failure");
      end;

      declare
         Loop_End_Block : Modules.Module := Modules.Create ("LoopEndBlock");
         Loop_Sub       : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Loop_Wat       : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Loop_Sub, (Operation => Lovelace.Lir.Opcodes.Begin_Loop));
         Subroutines.Append_Instruction (Loop_Sub, (Operation => Lovelace.Lir.Opcodes.End_Block));
         Modules.Append_Subroutine (Loop_End_Block, Loop_Sub);
         Loop_Wat := Wat_Backend.Emit_Wat (Loop_End_Block);
         AUnit.Assertions.Assert (not Loop_Wat.Ok, "loop/end_block mismatch: expected failure");
      end;

      declare
         Deep_Module : Modules.Module := Modules.Create ("DeepBr");
         Deep_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Deep_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Deep_Sub, (Operation => Lovelace.Lir.Opcodes.Begin_Loop));
         Subroutines.Append_Instruction (Deep_Sub, (Operation => Lovelace.Lir.Opcodes.Br, Label_Depth => 5));
         Subroutines.Append_Instruction (Deep_Sub, (Operation => Lovelace.Lir.Opcodes.End_Loop));
         Modules.Append_Subroutine (Deep_Module, Deep_Sub);
         Deep_Wat := Wat_Backend.Emit_Wat (Deep_Module);
         AUnit.Assertions.Assert (not Deep_Wat.Ok, "br depth past stack: expected failure");
      end;

      declare
         Deep_If_Module : Modules.Module := Modules.Create ("DeepBrIf");
         Deep_If_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
         Deep_If_Wat    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      begin
         Subroutines.Append_Instruction (Deep_If_Sub, (Operation => Lovelace.Lir.Opcodes.Begin_Loop));
         Subroutines.Append_Instruction
           (Deep_If_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
         Subroutines.Append_Instruction (Deep_If_Sub, (Operation => Lovelace.Lir.Opcodes.Br_If, Label_Depth => 3));
         Subroutines.Append_Instruction (Deep_If_Sub, (Operation => Lovelace.Lir.Opcodes.End_Loop));
         Modules.Append_Subroutine (Deep_If_Module, Deep_If_Sub);
         Deep_If_Wat := Wat_Backend.Emit_Wat (Deep_If_Module);
         AUnit.Assertions.Assert (not Deep_If_Wat.Ok, "br_if depth past stack: expected failure");
      end;
   end Test_Loop_Body;

   procedure Test_Module_Dependency (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Host");
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Modules.Append_Dependency (The_Module, "Lib", "1.2.3");
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag));
      Emitted := Must_Emit_Wat (The_Module, "dependency");

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "lovelace:lib@1.2.3", "dependency wat identity");
   end Test_Module_Dependency;

   procedure Test_Multi_Results_And_Drop (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Returns    : Lovelace.Lir.Types.Value_Type_Sequence := Lovelace.Lir.Types.Empty_Sequence;
      The_Module : Modules.Module := Modules.Create ("Lib");
      Pair       : Subroutines.Subroutine;
      Caller     : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", 0);
      Wat_Out    : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Out   : Lovelace.Compiler.Backend.Wasm_Emit_Result;
   begin
      Lovelace.Lir.Types.Append (Returns, Types.I32);
      Lovelace.Lir.Types.Append (Returns, Types.I64);
      Pair :=
        Subroutines.Create
          (The_Signature =>
             (Name         => Ada.Strings.Unbounded.To_Unbounded_String ("Pair"),
              Return_Types => Returns,
              Parameters   => Types.Empty_Sequence),
           Flags         => 0);
      Subroutines.Append_Instruction (Pair, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 1));
      Subroutines.Append_Instruction (Pair, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 2));
      Subroutines.Append_Instruction (Caller, (Operation => Lovelace.Lir.Opcodes.Call, Target_Index => 1));
      Subroutines.Append_Instruction (Caller, (Operation => Lovelace.Lir.Opcodes.Drop));
      Subroutines.Append_Instruction (Caller, (Operation => Lovelace.Lir.Opcodes.Drop));
      Modules.Append_Subroutine (The_Module, Pair);
      Modules.Append_Subroutine (The_Module, Caller);

      Wat_Out := Must_Emit_Wat (The_Module, "multi results wat");
      Wasm_Out := Must_Emit_Wasm (The_Module, "multi results wasm");

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Out.Wat_Text), "(func $Pair (result i32 i64)", "pair result types");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Out.Wat_Text), "drop", "caller drops");
      --  Core functype for Pair: 0x60, 0 params, 2 results i32 i64.
      Assert_Bytes_Contain
        (Wasm_Out.Wasm_Bytes,
         Character'Val (16#60#)
         & Character'Val (16#00#)
         & Character'Val (16#02#)
         & Character'Val (16#7F#)
         & Character'Val (16#7E#),
         "pair wasm functype");
      Assert_Bytes_Contain (Wasm_Out.Wasm_Bytes, "" & Character'Val (16#1A#), "wasm drop opcode");
   end Test_Multi_Results_And_Drop;

   procedure Test_Names_Sanitize_Edges (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Cafe       : constant String := "caf" & Support.To_Utf_8 (Wide_Wide_Character'Val (16#00E9#));
      The_Module : Modules.Module := Modules.Create ("lib2." & Cafe);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      AUnit.Assertions.Assert (Names.Sanitize_Segment ("") = "module", "sanitize empty");
      AUnit.Assertions.Assert (Names.Sanitize_Segment ("---") = "module", "sanitize dashes");
      AUnit.Assertions.Assert (Names.Sanitize_Segment ("!Foo!") = "foo", "sanitize trim");
      AUnit.Assertions.Assert (Names.Sanitize_Segment ("A!!B") = "a-b", "sanitize collapse");
      AUnit.Assertions.Assert (Names.Sanitize_Segment ("x9") = "x9", "sanitize digit");
      AUnit.Assertions.Assert
        (Names.Component_Identity ("", "0.0.1") = "lovelace:module@0.0.1", "component empty name");
      AUnit.Assertions.Assert
        (Names.Component_Identity (".a..b.", "1.0.0") = "lovelace:module/a/module/b/module@1.0.0",
         "component empty dotted segments");
      AUnit.Assertions.Assert
        (Names.Wit_Package_Identity ("a..b", "2.0.0") = "lovelace:a-module-b@2.0.0", "wit empty middle segment");
      AUnit.Assertions.Assert
        (Names.Wit_Package_Identity (Cafe, "0.0.1") = "lovelace:caf@0.0.1", "wit non-ascii segment");

      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Go", Subroutines.Export_Flag));
      Emitted := Must_Emit_Wat (The_Module, "names emit");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "package lovelace:lib2-caf@", "names emit wit package");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "lovelace:lib2/caf@", "names emit wat component");
   end Test_Names_Sanitize_Edges;

   procedure Test_Native_Empty_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Lib");
      Native_Sub : Subroutines.Subroutine := Make_Unit_Subroutine ("Foreign", Subroutines.Export_Flag);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Subroutines.Set_Native_Binding (Native_Sub, "wasi", "foreign");
      Modules.Append_Subroutine (The_Module, Native_Sub);
      Emitted := Must_Emit_Wat (The_Module, "native empty");

      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(func $foreign", "native empty wat func");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "export foreign: func();", "native empty wit");
   end Test_Native_Empty_Body;

   procedure Test_Native_Print_Integer (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module   : Modules.Module := Modules.Create ("std.io");
      Params       : Types.Parameter_Sequence := Types.Empty_Sequence;
      Print_Sub    : Subroutines.Subroutine;
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
      Wat_Text     : Ada.Strings.Unbounded.Unbounded_String;
      Wit_Text     : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Types.Append (Params, "value", Types.I32);
      Print_Sub := Make_Unit_Subroutine_With_Parameters ("print", 0, Params);
      Subroutines.Set_Intrinsic (Print_Sub);
      Modules.Append_Subroutine (The_Module, Print_Sub);
      --  Zero-param export is Core_Exported; with stdout that aliases via $guest (not "0").
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Go", Subroutines.Export_Flag));

      Wat_Emitted := Must_Emit_Wat (The_Module, "native print wat");
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "native print wasm");
      Wat_Text := Wat_Emitted.Wat_Text;
      Wit_Text := Wat_Emitted.Wit_Text;

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wit_Text), "import wasi:cli/stdout@0.3.0;", "wit stdout import");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "wasi:cli/stdout@0.3.0", "wat stdout import");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "canon stream.new", "wat stream.new");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "write-via-stream", "wat write-via-stream");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "(func $print", "wat print func");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(core module $guest", "wat guest module with stdout");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "(alias core export $guest ""go"" (core func))",
         "wat guest alias for zero-param export");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(memory (export ""memory"") i64 1)", "stdout wasm64 memory");
      Assert_Not_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(memory (export ""memory"") 1)", "stdout memory is not wasm32");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "call $std_2ememory_2enative_2e$save", "print save helper");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.const 16", "print digit allocate size");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i64.const 8", "print result allocate size");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "call $std_2ememory_2enative_2e$allocate",
         "print allocate helper");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "call $std_2ememory_2enative_2e$deallocate",
         "print deallocate helper");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "call $std_2ememory_2enative_2e$restore", "print restore helper");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "(local i32 i32 i64 i64 i32 i32 i32 i32 i64 i64 i64 i64 i64 i64)",
         "print i64 scratch locals");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "(func $stream-write (param i32 i64 i64) (result i64)",
         "stream.write i64 ptr/len");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "(func $future-read (param i32 i64) (result i32)",
         "future.read i64 pointer");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text),
         "(func $cabi_realloc (param i64 i64 i64 i64) (result i64)",
         "cabi_realloc i64 signature");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "i32.wrap_i64", "cabi_realloc align wrap");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "memory.copy", "cabi_realloc copy");
      Assert_Bytes_Contain (Wasm_Emitted.Wasm_Bytes, "wasi:cli/stdout@0.3.0", "wasm stdout");
      Assert_Bytes_Contain (Wasm_Emitted.Wasm_Bytes, "std.memory.native.$save", "wasm save name");
      Assert_Bytes_Contain (Wasm_Emitted.Wasm_Bytes, "std.memory.native.$allocate", "wasm allocate name");
      Assert_Bytes_Contain (Wasm_Emitted.Wasm_Bytes, "std.memory.native.$deallocate", "wasm deallocate name");
      Assert_Bytes_Contain (Wasm_Emitted.Wasm_Bytes, "std.memory.native.$restore", "wasm restore name");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded."=" (Wat_Emitted.Wit_Text, Wasm_Emitted.Wit_Text), "native print wit equality");

      Store_Wasm_File (Wasm_Emitted.Wasm_Bytes, "obj/native-print.wasm");
      Require_Wasm_Tools_Cm64 ("obj/native-print.wasm", "native print wasm-tools validate");
      Require_Cabi_Realloc_Heap ("obj/native-print.wasm", "native print cabi_realloc");

      declare
         Runtime_Module : Modules.Module := Modules.Create ("std.io");
         Runtime_Params : Types.Parameter_Sequence := Types.Empty_Sequence;
         Runtime_Print  : Subroutines.Subroutine;
         Runtime_Run    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      begin
         Types.Append (Runtime_Params, "value", Types.I32);
         Runtime_Print := Make_Unit_Subroutine_With_Parameters ("print", 0, Runtime_Params);
         Subroutines.Set_Intrinsic (Runtime_Print);
         Modules.Append_Subroutine (Runtime_Module, Runtime_Print);
         Subroutines.Append_Instruction
           (Runtime_Run, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 42));
         Subroutines.Append_Instruction (Runtime_Run, (Operation => Lovelace.Lir.Opcodes.Call, Target_Index => 1));
         Subroutines.Append_Instruction
           (Runtime_Run, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => 0));
         Subroutines.Append_Instruction (Runtime_Run, (Operation => Lovelace.Lir.Opcodes.Call, Target_Index => 1));
         Subroutines.Append_Instruction
           (Runtime_Run,
            (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'First));
         Subroutines.Append_Instruction (Runtime_Run, (Operation => Lovelace.Lir.Opcodes.Call, Target_Index => 1));
         Modules.Append_Subroutine (Runtime_Module, Runtime_Run);
         Require_Print_Output (Runtime_Module, "native-print-run", "420-2147483648", "print 42 / zero / int-min");
      end;
   end Test_Native_Print_Integer;

   procedure Test_Native_Print_Signature_Mismatch (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Params_F64   : Types.Parameter_Sequence := Types.Empty_Sequence;
      Params_Two   : Types.Parameter_Sequence := Types.Empty_Sequence;
      Module_F64   : Modules.Module := Modules.Create ("std.io");
      Module_Arity : Modules.Module := Modules.Create ("std.io");
      Module_Empty : Modules.Module := Modules.Create ("std.io");
      Print_F64    : Subroutines.Subroutine;
      Print_Two    : Subroutines.Subroutine;
      Print_Empty  : Subroutines.Subroutine;
      Wat_Out      : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Types.Append (Params_F64, "value", Types.F64);
      Print_F64 := Make_Unit_Subroutine_With_Parameters ("print", 0, Params_F64);
      Subroutines.Set_Intrinsic (Print_F64);
      Modules.Append_Subroutine (Module_F64, Print_F64);
      Wat_Out := Wat_Backend.Emit_Wat (Module_F64);

      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "print f64 mismatch: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Internal_Error, "print f64 mismatch: code");
            Assert_Contains
              (Ada.Strings.Unbounded.To_String (Wat_Out.Error.Detail),
               "intrinsic table miss",
               "print f64 mismatch: detail");
      end case;

      Types.Append (Params_Two, "a", Types.I32);
      Types.Append (Params_Two, "b", Types.I32);
      Print_Two := Make_Unit_Subroutine_With_Parameters ("print", 0, Params_Two);
      Subroutines.Set_Intrinsic (Print_Two);
      Modules.Append_Subroutine (Module_Arity, Print_Two);
      Wat_Out := Wat_Backend.Emit_Wat (Module_Arity);

      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "print arity mismatch: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Internal_Error, "print arity mismatch: code");
            Assert_Contains
              (Ada.Strings.Unbounded.To_String (Wat_Out.Error.Detail),
               "intrinsic table miss",
               "print arity mismatch: detail");
      end case;

      Print_Empty := Make_Unit_Subroutine ("print", 0);
      Subroutines.Set_Intrinsic (Print_Empty);
      Modules.Append_Subroutine (Module_Empty, Print_Empty);
      Wat_Out := Wat_Backend.Emit_Wat (Module_Empty);

      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "print empty mismatch: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Internal_Error, "print empty mismatch: code");
            Assert_Contains
              (Ada.Strings.Unbounded.To_String (Wat_Out.Error.Detail),
               "intrinsic table miss",
               "print empty mismatch: detail");
      end case;

      declare
         Length_Params : Types.Parameter_Sequence := Types.Empty_Sequence;
         Length_Rets   : Types.Value_Type_Sequence := Types.Empty_Sequence;
         Length_Module : Modules.Module := Modules.Create ("std.arrays");
         Length_Sub    : Subroutines.Subroutine;
      begin
         Types.Append (Length_Params, "values", Types.I64);
         Types.Append (Length_Rets, Types.U32);
         Length_Sub :=
           Subroutines.Create
             (The_Signature =>
                (Name         =>
                   Ada.Strings.Unbounded.To_Unbounded_String ("length"),
                 Return_Types => Length_Rets,
                 Parameters   => Length_Params),
              Flags        => 0);
         Subroutines.Set_Intrinsic (Length_Sub);
         Modules.Append_Subroutine (Length_Module, Length_Sub);
         Wat_Out := Wat_Backend.Emit_Wat (Length_Module);
         case Wat_Out.Ok is
            when True  =>
               AUnit.Assertions.Assert
                 (False, "length intrinsic: expected failure");

            when False =>
               AUnit.Assertions.Assert
                 (Wat_Out.Error.Code
                  = Lovelace.Compiler.Backend.Internal_Error,
                  "length intrinsic: code");
               Assert_Contains
                 (Ada.Strings.Unbounded.To_String (Wat_Out.Error.Detail),
                  "length intrinsic is lowered in IR",
                  "length intrinsic: detail");
         end case;
      end;
   end Test_Native_Print_Signature_Mismatch;

   procedure Test_Noop_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Lib");
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Helper", Subroutines.Export_Flag, Noop_Count => 2));
      Emitted := Must_Emit_Wat (The_Module, "noop body");

      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(func $helper", "noop body wat func");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "export helper: func();", "noop body wit");
   end Test_Noop_Body;

   procedure Test_Spaceship_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      package Op renames Lovelace.Lir.Opcodes;
      The_Module : Modules.Module := Modules.Create ("Ship");
      The_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Emitted    : Lovelace.Compiler.Backend.Wat_Emit_Result;

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction);
      --  Append Item to The_Sub.

      procedure Append_Op (Item : Lovelace.Lir.Instructions.Instruction) is
      begin
         Subroutines.Append_Instruction (The_Sub, Item);
      end Append_Op;
   begin
      Subroutines.Append_Local (The_Sub, "X", Types.I32);
      Subroutines.Append_Local (The_Sub, "W", Types.I64);
      Subroutines.Append_Local (The_Sub, "R", Types.F32);
      Subroutines.Append_Local (The_Sub, "D", Types.F64);
      --  X := 1 <=> 2 (i32 spaceship)
      Append_Op ((Operation => Op.Constant_I32, Immediate_I32 => 1));
      Append_Op ((Operation => Op.Constant_I32, Immediate_I32 => 2));
      Append_Op ((Operation => Op.Spaceship_I32));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 1));
      --  W := 5 mod 3 (i64 mod expand)
      Append_Op ((Operation => Op.Constant_I64, Immediate_I64 => 5));
      Append_Op ((Operation => Op.Constant_I64, Immediate_I64 => 3));
      Append_Op ((Operation => Op.Mod_I64));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 2));
      --  W := 1 <=> 2 (i64 spaceship)
      Append_Op ((Operation => Op.Constant_I64, Immediate_I64 => 1));
      Append_Op ((Operation => Op.Constant_I64, Immediate_I64 => 2));
      Append_Op ((Operation => Op.Spaceship_I64));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 2));
      --  R := 1.0 <=> 2.0; D := 1.0 <=> 2.0
      Append_Op ((Operation => Op.Constant_F32, Immediate_F32 => 16#3F80_0000#));
      Append_Op ((Operation => Op.Constant_F32, Immediate_F32 => 16#4000_0000#));
      Append_Op ((Operation => Op.Spaceship_F32));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 1));
      Append_Op ((Operation => Op.Constant_F64, Immediate_F64 => 16#3FF0_0000_0000_0000#));
      Append_Op ((Operation => Op.Constant_F64, Immediate_F64 => 16#4000_0000_0000_0000#));
      Append_Op ((Operation => Op.Spaceship_F64));
      Append_Op ((Operation => Op.Local_Set, Local_Index => 1));
      Modules.Append_Subroutine (The_Module, The_Sub);
      Emitted := Must_Emit_Wat (The_Module, "spaceship");

      declare
         Wat_Text : constant String := Ada.Strings.Unbounded.To_String (Emitted.Wat_Text);
      begin
         --  Spaceship expands as (a > b) - (a < b) with scratch locals.
         Assert_Contains (Wat_Text, "i32.gt_s", "spaceship i32 greater");
         Assert_Contains (Wat_Text, "i32.lt_s", "spaceship i32 less");
         Assert_Contains (Wat_Text, "i32.sub", "spaceship i32 subtract");
         Assert_Contains (Wat_Text, "i64.rem_s", "mod i64 rem");
         Assert_Contains (Wat_Text, "i64.gt_s", "spaceship i64 greater");
         Assert_Contains (Wat_Text, "f32.gt", "spaceship f32 greater");
         Assert_Contains (Wat_Text, "f64.gt", "spaceship f64 greater");
      end;
   end Test_Spaceship_Body;

   procedure Test_Two_Exports (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module   : Modules.Module := Modules.Create ("Lib");
      Emitted      : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
   begin
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Alpha", Subroutines.Export_Flag));
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Beta", Subroutines.Export_Flag));
      Emitted := Must_Emit_Wat (The_Module, "two exports");
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "two exports wasm");
      Assert_Component_Preamble (Wasm_Emitted.Wasm_Bytes, "two exports wasm");

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "export alpha: func();", "two exports wit Alpha");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "export beta: func();", "two exports wit Beta");
      Assert_Not_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wit_Text), "wasi:cli/run", "two exports wit run");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(export ""alpha""", "two exports wat Alpha");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "(export ""beta""", "two exports wat Beta");
      Assert_Not_Contains (Ada.Strings.Unbounded.To_String (Emitted.Wat_Text), "$_start", "two exports wat start");
   end Test_Two_Exports;

   procedure Test_Typed_Locals (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module  : Modules.Module := Modules.Create ("Locals");
      The_Sub     : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Wat_Emitted : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Subroutines.Append_Local (The_Sub, "a", Types.I32);
      Subroutines.Append_Local (The_Sub, "b", Types.F64);
      Subroutines.Append_Local (The_Sub, "c", Types.U8);
      Modules.Append_Subroutine (The_Module, The_Sub);
      Wat_Emitted := Must_Emit_Wat (The_Module, "typed locals wat");

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text),
         "(local i32 f64 i32)",
         "typed locals wat local section");
   end Test_Typed_Locals;

   procedure Test_Typed_Parameters (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Parameters   : Types.Parameter_Sequence := Types.Empty_Sequence;
      The_Module   : Modules.Module := Modules.Create ("Types");
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
   begin
      Types.Append (Parameters, "i8", Types.I8);
      Types.Append (Parameters, "i16", Types.I16);
      Types.Append (Parameters, "i32", Types.I32);
      Types.Append (Parameters, "i64", Types.I64);
      Types.Append (Parameters, "u8", Types.U8);
      Types.Append (Parameters, "u16", Types.U16);
      Types.Append (Parameters, "u32", Types.U32);
      Types.Append (Parameters, "u64", Types.U64);
      Types.Append (Parameters, "f32", Types.F32);
      Types.Append (Parameters, "f64", Types.F64);
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine_With_Parameters ("Map", 0, Parameters));
      Wat_Emitted := Must_Emit_Wat (The_Module, "typed parameters wat");
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "typed parameters wasm");

      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wat_Text),
         "(func $Map (param i32 i32 i32 i64 i32 i32 i32 i64 f32 f64)",
         "typed parameters wat functype");
      Assert_Not_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Emitted.Wit_Text), "export map:", "typed parameters wit no export");
      Assert_Component_Preamble (Wasm_Emitted.Wasm_Bytes, "typed parameters wasm");
      --  Core functype: 0x60, 10 params, i32 i32 i32 i64 i32 i32 i32 i64 f32 f64, 0 results.
      Assert_Bytes_Contain
        (Wasm_Emitted.Wasm_Bytes,
         Character'Val (16#60#)
         & Character'Val (16#0A#)
         & Character'Val (16#7F#)
         & Character'Val (16#7F#)
         & Character'Val (16#7F#)
         & Character'Val (16#7E#)
         & Character'Val (16#7F#)
         & Character'Val (16#7F#)
         & Character'Val (16#7F#)
         & Character'Val (16#7E#)
         & Character'Val (16#7D#)
         & Character'Val (16#7C#)
         & Character'Val (16#00#),
         "typed parameters wasm functype");
   end Test_Typed_Parameters;

   procedure Test_Unsupported_Type (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Entrypoint_Params : Types.Parameter_Sequence := Types.Empty_Sequence;
      Entrypoint_Module : Modules.Module := Modules.Create ("Lib");
   begin
      Types.Append (Entrypoint_Params, "x", Types.I32);
      Modules.Append_Subroutine
        (Entrypoint_Module,
         Make_Unit_Subroutine_With_Parameters ("Main", Subroutines.Entrypoint_Flag, Entrypoint_Params));

      declare
         Wat_Out : constant Lovelace.Compiler.Backend.Wat_Emit_Result := Wat_Backend.Emit_Wat (Entrypoint_Module);
      begin
         case Wat_Out.Ok is
            when True  =>
               AUnit.Assertions.Assert (False, "entrypoint params wat: expected failure");

            when False =>
               AUnit.Assertions.Assert
                 (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Unsupported_Type, "entrypoint params wat: code");
         end case;
      end;
   end Test_Unsupported_Type;

   procedure Test_Unsupported_Unit_Local (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Lib");
      The_Sub    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", 0);
      Wat_Out    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Subroutines.Append_Local (The_Sub, "Ghost", Types.Unit);
      Modules.Append_Subroutine (The_Module, The_Sub);
      Wat_Out := Wat_Backend.Emit_Wat (The_Module);

      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "unit local: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Unsupported_Type, "unit local: code");
            Assert_Contains
              (Ada.Strings.Unbounded.To_String (Wat_Out.Error.Detail), "unsupported local type", "unit local: detail");
      end case;
   end Test_Unsupported_Unit_Local;

   procedure Test_Unsupported_Unit_Parameter (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Parameters : Types.Parameter_Sequence := Types.Empty_Sequence;
      The_Module : Modules.Module := Modules.Create ("Lib");
      Wat_Out    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Types.Append (Parameters, "Voidish", Types.Unit);
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine_With_Parameters ("TakesUnit", 0, Parameters));
      Wat_Out := Wat_Backend.Emit_Wat (The_Module);

      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "unit parameter: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Unsupported_Type, "unit parameter: code");
            Assert_Contains
              (Ada.Strings.Unbounded.To_String (Wat_Out.Error.Detail),
               "unsupported parameter type",
               "unit parameter: detail");
      end case;
   end Test_Unsupported_Unit_Parameter;

   procedure Test_Wasm_Component_Preamble (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Lib");
      Emitted    : Lovelace.Compiler.Backend.Wasm_Emit_Result;
   begin
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Helper", Subroutines.Export_Flag));
      Emitted := Must_Emit_Wasm (The_Module, "preamble");
      Assert_Component_Preamble (Emitted.Wasm_Bytes, "preamble");
   end Test_Wasm_Component_Preamble;

   procedure Test_Wasm_Wit_Equality (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module   : Modules.Module := Modules.Create ("Hello");
      Flags        : constant Subroutines.Subroutine_Flags := Subroutines.Export_Flag or Subroutines.Entrypoint_Flag;
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
   begin
      Modules.Append_Subroutine (The_Module, Make_Unit_Subroutine ("Hello", Flags));
      Wat_Emitted := Must_Emit_Wat (The_Module, "wit eq wat");
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "wit eq wasm");

      AUnit.Assertions.Assert (Ada.Strings.Unbounded."=" (Wat_Emitted.Wit_Text, Wasm_Emitted.Wit_Text), "wit equality");
   end Test_Wasm_Wit_Equality;

   procedure Test_Wide_Load_Store_Body (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module   : Modules.Module := Modules.Create ("Wide_Load_Store");
      The_Sub      : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", Subroutines.Entrypoint_Flag);
      Wat_Emitted  : Lovelace.Compiler.Backend.Wat_Emit_Result;
      Wasm_Emitted : Lovelace.Compiler.Backend.Wasm_Emit_Result;
      Wat_Text     : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 0));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.I64_Load));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Drop));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 0));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 0));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.I64_Store));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 0));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.F32_Load));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Drop));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 0));
      Subroutines.Append_Instruction
        (The_Sub,
         (Operation => Lovelace.Lir.Opcodes.Constant_F32, Immediate_F32 => 16#0000_0000#));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.F32_Store));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 0));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.F64_Load));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.Drop));
      Subroutines.Append_Instruction
        (The_Sub, (Operation => Lovelace.Lir.Opcodes.Constant_I64, Immediate_I64 => 0));
      Subroutines.Append_Instruction
        (The_Sub,
         (Operation     => Lovelace.Lir.Opcodes.Constant_F64,
          Immediate_F64 => 16#0000_0000_0000_0000#));
      Subroutines.Append_Instruction (The_Sub, (Operation => Lovelace.Lir.Opcodes.F64_Store));
      Modules.Append_Subroutine (The_Module, The_Sub);
      Wat_Emitted := Must_Emit_Wat (The_Module, "wide load store wat");
      Wasm_Emitted := Must_Emit_Wasm (The_Module, "wide load store wasm");
      Wat_Text := Wat_Emitted.Wat_Text;

      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      i64.load", "i64.load");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      i64.store", "i64.store");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      f32.load", "f32.load");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      f32.store", "f32.store");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      f64.load", "f64.load");
      Assert_Contains (Ada.Strings.Unbounded.To_String (Wat_Text), "      f64.store", "f64.store");
      Assert_Contains
        (Ada.Strings.Unbounded.To_String (Wat_Text), "(memory (export ""memory"") i64 1)", "wide load store memory");
      AUnit.Assertions.Assert
        (Lovelace.Compiler.Backend.Length (Wasm_Emitted.Wasm_Bytes) > 0, "wide load store wasm non-empty");
   end Test_Wide_Load_Store_Body;

   procedure Test_Zero_Call_Target (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("Calls");
      Caller     : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", 0);
      Wat_Out    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Subroutines.Append_Instruction (Caller, (Operation => Lovelace.Lir.Opcodes.Call, Target_Index => 0));
      Modules.Append_Subroutine (The_Module, Caller);
      Wat_Out := Wat_Backend.Emit_Wat (The_Module);

      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "zero call target: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Invalid_Module, "zero call target: code");
            Assert_Contains
              (Ada.Strings.Unbounded.To_String (Wat_Out.Error.Detail), "Validate failed", "zero call target: detail");
      end case;
   end Test_Zero_Call_Target;

   procedure Test_Zero_Local_Index (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Module_Get : Modules.Module := Modules.Create ("Locals");
      Module_Set : Modules.Module := Modules.Create ("Locals");
      Sub_Get    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", 0);
      Sub_Set    : Subroutines.Subroutine := Make_Unit_Subroutine ("Run", 0);
      Wat_Out    : Lovelace.Compiler.Backend.Wat_Emit_Result;
   begin
      Subroutines.Append_Local (Sub_Get, "Foo", Types.I32);
      Subroutines.Append_Instruction (Sub_Get, (Operation => Lovelace.Lir.Opcodes.Local_Get, Local_Index => 0));
      Modules.Append_Subroutine (Module_Get, Sub_Get);
      Wat_Out := Wat_Backend.Emit_Wat (Module_Get);

      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "zero local get: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Invalid_Module, "zero local get: code");
      end case;

      Subroutines.Append_Local (Sub_Set, "Foo", Types.I32);
      Subroutines.Append_Instruction
        (Sub_Set, (Operation => Lovelace.Lir.Opcodes.Constant_I32, Immediate_I32 => Interfaces.Integer_32'(1)));
      Subroutines.Append_Instruction (Sub_Set, (Operation => Lovelace.Lir.Opcodes.Local_Set, Local_Index => 0));
      Modules.Append_Subroutine (Module_Set, Sub_Set);
      Wat_Out := Wat_Backend.Emit_Wat (Module_Set);

      case Wat_Out.Ok is
         when True  =>
            AUnit.Assertions.Assert (False, "zero local set: expected failure");

         when False =>
            AUnit.Assertions.Assert
              (Wat_Out.Error.Code = Lovelace.Compiler.Backend.Invalid_Module, "zero local set: code");
      end case;
   end Test_Zero_Local_Index;

end Lovelace.Compiler.Tests.Backend;
