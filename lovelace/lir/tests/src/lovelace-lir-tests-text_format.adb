with Ada.Streams;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with AUnit.Assertions;
with GNAT.OS_Lib;

with Interfaces;

with Lovelace.Common.Source;
with Lovelace.Lir.Errors;
with Lovelace.Lir.Instructions;
with Lovelace.Lir.Modules;
with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Subroutines;
with Lovelace.Lir.Text;
with Lovelace.Lir.Tests.Support;
with Lovelace.Lir.Types;

package body Lovelace.Lir.Tests.Text_Format is

   use type Errors.Error_Code;
   use type GNAT.OS_Lib.File_Descriptor;
   use type Subroutines.Subroutine_Flags;

   procedure Test_Empty_Module_Golden (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : constant Modules.Module := Modules.Create ("example");
      Rendered   : constant Ada.Strings.Unbounded.Unbounded_String :=
        Support.Must_To_Text (The_Module, "empty");
      Text       : constant String :=
        Ada.Strings.Unbounded.To_String (Rendered);
      Expected   : constant String :=
        "(module"
        & ASCII.LF
        & "  (lir-version 1 0)"
        & ASCII.LF
        & "  (module-version ""0.0.1"")"
        & ASCII.LF
        & "  (name ""example"")"
        & ASCII.LF
        & ")"
        & ASCII.LF;
   begin
      AUnit.Assertions.Assert (Text = Expected, "empty module golden");
      Support.Assert_Not_Contains (Text, "(flags", "no zero flags");
      Support.Assert_Not_Contains (Text, "(dependency", "no dependency");
      Support.Assert_Not_Contains (Text, "(subroutine", "no subroutine");
   end Test_Empty_Module_Golden;

   procedure Test_Numeric_Tokens (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : Modules.Module := Modules.Create ("m");
      Caller     : Subroutines.Subroutine :=
        Support.Make_Subroutine ("Caller", Types.Unit);
   begin
      Subroutines.Append_Instruction
        (Caller,
         (Operation     => Opcodes.Constant_I64,
          Immediate_I64 => Interfaces.Integer_64'First));
      Subroutines.Append_Instruction
        (Caller,
         (Operation => Opcodes.Constant_F32, Immediate_F32 => 16#3F80_0000#));
      Subroutines.Append_Instruction
        (Caller,
         (Operation     => Opcodes.Constant_F64,
          Immediate_F64 => 16#BFF0_0000_0000_0000#));
      for Operation in Opcodes.Div_U_I32 .. Opcodes.Eqz_I64 loop
         declare
            Item : Instructions.Instruction (Operation);
         begin
            Subroutines.Append_Instruction (Caller, Item);
         end;
      end loop;
      for Operation in Opcodes.Block .. Opcodes.End_Loop loop
         declare
            Item : Instructions.Instruction (Operation);
         begin
            Subroutines.Append_Instruction (Caller, Item);
         end;
      end loop;
      Subroutines.Append_Instruction
        (Caller, (Operation => Opcodes.Br, Label_Depth => 2));
      Subroutines.Append_Instruction
        (Caller, (Operation => Opcodes.Br_If, Label_Depth => 1));
      Modules.Append_Subroutine (The_Module, Caller);
      declare
         Text : constant String :=
           Ada.Strings.Unbounded.To_String
             (Support.Must_To_Text (The_Module, "numeric"));
      begin
         Support.Assert_Contains
           (Text, "(i64.const -9223372036854775808)", "i64.const");
         Support.Assert_Contains
           (Text, "(f32.const (bits 0x3F800000))", "f32.const");
         Support.Assert_Contains
           (Text, "(f64.const (bits 0xBFF0000000000000))", "f64.const");
         Support.Assert_Contains (Text, "(i32.div_u)", "i32.div_u");
         Support.Assert_Contains (Text, "(i32.ge_u)", "i32.ge_u");
         Support.Assert_Contains (Text, "(i64.add)", "i64.add");
         Support.Assert_Contains (Text, "(i64.mod)", "i64.mod");
         Support.Assert_Contains (Text, "(i64.lt_u)", "i64.lt_u");
         Support.Assert_Contains (Text, "(i64.spaceship)", "i64.spaceship");
         Support.Assert_Contains (Text, "(f32.div)", "f32.div");
         Support.Assert_Contains (Text, "(f64.spaceship)", "f64.spaceship");
         Support.Assert_Contains (Text, "(i64.if_result)", "i64.if_result");
         Support.Assert_Contains (Text, "(i32.extend8_s)", "i32.extend8_s");
         Support.Assert_Contains (Text, "(i32.wrap_i64)", "i32.wrap_i64");
         Support.Assert_Contains
           (Text, "(i64.extend_i32_u)", "i64.extend_i32_u");
         Support.Assert_Contains
           (Text, "(f64.convert_i64_s)", "f64.convert_i64_s");
         Support.Assert_Contains
           (Text, "(i32.trunc_f32_u)", "i32.trunc_f32_u");
         Support.Assert_Contains
           (Text, "(f64.promote_f32)", "f64.promote_f32");
         Support.Assert_Contains
           (Text, "(f32.demote_f64)", "f32.demote_f64");
         Support.Assert_Contains (Text, "(unreachable)", "unreachable");
         Support.Assert_Contains (Text, "(i64.eqz)", "i64.eqz");
         Support.Assert_Contains (Text, "(block)", "block");
         Support.Assert_Contains (Text, "(loop)", "loop");
         Support.Assert_Contains (Text, "(end_block)", "end_block");
         Support.Assert_Contains (Text, "(end_loop)", "end_loop");
         Support.Assert_Contains (Text, "(br 2)", "br");
         Support.Assert_Contains (Text, "(br_if 1)", "br_if");
      end;
   end Test_Numeric_Tokens;

   procedure Test_Print (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : constant Modules.Module := Modules.Create ("example");
      Expected   : constant Ada.Strings.Unbounded.Unbounded_String :=
        Support.Must_To_Text (The_Module, "print expected");
      Path       : constant String := "obj/lir_test_print.tlir";
      File       : Ada.Text_IO.File_Type;
      Printed    : Text.Write_Result;
      Contents   : Ada.Strings.Unbounded.Unbounded_String;
   begin
      Ada.Text_IO.Create (File, Ada.Text_IO.Out_File, Path);
      Ada.Text_IO.Set_Output (File);
      Printed := Text.Print (The_Module);
      Ada.Text_IO.Set_Output (Ada.Text_IO.Standard_Output.all);
      Ada.Text_IO.Close (File);

      AUnit.Assertions.Assert (Printed.Ok, "print succeeds");
      declare
         Read_File : Ada.Text_IO.File_Type;
      begin
         Ada.Text_IO.Open (Read_File, Ada.Text_IO.In_File, Path);
         while not Ada.Text_IO.End_Of_File (Read_File) loop
            Ada.Strings.Unbounded.Append
              (Contents, Ada.Text_IO.Get_Line (Read_File) & ASCII.LF);
         end loop;
         Ada.Text_IO.Close (Read_File);
      end;
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Contents)
         = Ada.Strings.Unbounded.To_String (Expected),
         "print matches To_Text");
      declare
         Deleted : Boolean;
      begin
         GNAT.OS_Lib.Delete_File (Path, Deleted);
      end;
   end Test_Print;

   procedure Test_Print_Invalid (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Bad     : constant Modules.Module := Modules.Create ("");
      Printed : constant Text.Write_Result := Text.Print (Bad);
   begin
      AUnit.Assertions.Assert (not Printed.Ok, "print invalid fails");
      AUnit.Assertions.Assert
        (Printed.Error = Errors.Empty_Name, "print invalid empty name");
   end Test_Print_Invalid;

   procedure Test_Quoted_Escapes (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      package Source renames Lovelace.Common.Source;
      --  Module name exercises ", \, LF, CR, tab, low and mid controls.
      --  Include U+1F680 so Hex_Digits needs more than 4 digits (covers Digits_Needed < 4 = false).
      Rocket     : constant String :=
        Character'Val (16#F0#)
        & Character'Val (16#9F#)
        & Character'Val (16#9A#)
        & Character'Val (16#80#);
      Name       : constant String :=
        "a"
        & '"'
        & '\'
        & Character'Val (10)
        & Character'Val (13)
        & Character'Val (9)
        & Character'Val (1)
        & Character'Val (16)
        & Rocket
        & "z";
      Holder     : constant Source.Shared_Filename :=
        Source.From_Utf_8 ("escapes.love");
      The_Module : Modules.Module := Modules.Create (Name);
      Text       : Ada.Strings.Unbounded.Unbounded_String;
   begin
      --  Origin spans force Unsigned_Image (leading-space strip) on line/column.
      Modules.Set_Origin
        (The_Module,
         (Name_Span =>
            (First => (Byte_Index => 1, Line => 1, Column => 1),
             Last  => (Byte_Index => 1, Line => 2, Column => 3)),
          Span      =>
            (First => (Byte_Index => 1, Line => 4, Column => 5),
             Last  => (Byte_Index => 1, Line => 6, Column => 7)),
          Filename  => Source.Some_Filename (Holder)));
      Text := Support.Must_To_Text (The_Module, "escapes");
      Support.Assert_Contains
        (Ada.Strings.Unbounded.To_String (Text),
         "(name ""a\""\\\n\r\t\u{0001}\u{0010}\u{1F680}z"")",
         "quoted escapes");
      Support.Assert_Contains
        (Ada.Strings.Unbounded.To_String (Text),
         "(row 2)",
         "origin row image");
      Support.Assert_Contains
        (Ada.Strings.Unbounded.To_String (Text),
         "(column 3)",
         "origin column image");
   end Test_Quoted_Escapes;

   procedure Test_Subroutine_Goldens (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Params    : Types.Parameter_Sequence := Types.Empty_Sequence;
      Unit_Only : Modules.Module := Modules.Create ("m");
      I32_Only  : Modules.Module := Modules.Create ("m");
      Param_Mod : Modules.Module := Modules.Create ("m");
      Flagged   : Modules.Module := Modules.Create ("m");
   begin
      Types.Append (Params, "a", Types.I8);
      Types.Append (Params, "b", Types.U8);
      Types.Append (Params, "c", Types.F32);

      Modules.Append_Subroutine
        (Unit_Only, Support.Make_Subroutine ("P", Types.Unit));
      Modules.Append_Subroutine
        (I32_Only, Support.Make_Subroutine ("F", Types.I32));
      Modules.Append_Subroutine
        (Param_Mod,
         Support.Make_Subroutine ("G", Types.Unit, Parameters => Params));
      Modules.Append_Subroutine
        (Flagged,
         Support.Make_Subroutine
           ("Main",
            Types.I32,
            Parameters => Params,
            Flags      =>
              Subroutines.Export_Flag or Subroutines.Entrypoint_Flag,
            Noop_Count => 1));

      declare
         Unit_Text  : constant String :=
           Ada.Strings.Unbounded.To_String
             (Support.Must_To_Text (Unit_Only, "unit"));
         I32_Text   : constant String :=
           Ada.Strings.Unbounded.To_String
             (Support.Must_To_Text (I32_Only, "i32"));
         Param_Text : constant String :=
           Ada.Strings.Unbounded.To_String
             (Support.Must_To_Text (Param_Mod, "param"));
         Flag_Text  : constant String :=
           Ada.Strings.Unbounded.To_String
             (Support.Must_To_Text (Flagged, "flags"));
      begin
         Support.Assert_Contains (Unit_Text, "(result unit)", "result unit");
         Support.Assert_Contains
           (Unit_Text,
            "(index" & ASCII.LF & "    (1 ""P"" (result unit))",
            "unit index");
         Support.Assert_Not_Contains (Unit_Text, "(param", "no param form");
         Support.Assert_Contains (I32_Text, "(result i32)", "result i32");
         Support.Assert_Contains
           (I32_Text, "(1 ""F"" (result i32))", "i32 index entry");

         declare
            Multi_Mod  : Modules.Module := Modules.Create ("m");
            Results    : Types.Value_Type_Sequence := Types.Empty_Sequence;
            Multi_Text : Ada.Strings.Unbounded.Unbounded_String;
         begin
            Types.Append (Results, Types.I32);
            Types.Append (Results, Types.F32);
            Modules.Append_Subroutine
              (Multi_Mod,
               Subroutines.Create
                 (The_Signature =>
                    (Name         =>
                       Ada.Strings.Unbounded.To_Unbounded_String ("Pair"),
                     Return_Types => Results,
                     Parameters   => Types.Empty_Sequence),
                  Flags         => 0));
            Multi_Text := Support.Must_To_Text (Multi_Mod, "multi");
            Support.Assert_Contains
              (Ada.Strings.Unbounded.To_String (Multi_Text),
               "(result i32 f32)",
               "multi result clause");
         end;
         Support.Assert_Contains
           (Param_Text,
            "(locals (1 ""a"" i8 param) (2 ""b"" u8 param) (3 ""c"" f32 param))",
            "params in locals");
         Support.Assert_Contains (Param_Text, "(result unit)", "param result");
         Support.Assert_Contains
           (Param_Text,
            "(1 ""G"" (param ""a"" i8 ""b"" u8 ""c"" f32) (result unit))",
            "param index entry");
         Support.Assert_Contains
           (Flag_Text, "(flags export entrypoint)", "flags form");
         Support.Assert_Contains (Flag_Text, "(noop)", "noop");
         Support.Assert_Contains (Flag_Text, "(body", "body");
      end;

      declare
         Local_Mod  : Modules.Module := Modules.Create ("m");
         Local_Sub  : Subroutines.Subroutine :=
           Support.Make_Subroutine ("P", Types.Unit);
         Local_Text : Ada.Strings.Unbounded.Unbounded_String;
      begin
         Subroutines.Append_Local (Local_Sub, "tmp", Types.I32);
         Subroutines.Append_Local (Local_Sub, "flag", Types.I32);
         Modules.Append_Subroutine (Local_Mod, Local_Sub);
         Local_Text := Support.Must_To_Text (Local_Mod, "locals");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Local_Text),
            "(locals (1 ""tmp"" i32) (2 ""flag"" i32))",
            "locals list");
         --  With a parameter first, slots stay local.get order and params tag.
         declare
            Mixed_Mod    : Modules.Module := Modules.Create ("m");
            Mixed_Params : Types.Parameter_Sequence := Types.Empty_Sequence;
            Mixed_Sub    : Subroutines.Subroutine;
         begin
            Types.Append (Mixed_Params, "V", Types.I32);
            Mixed_Sub :=
              Support.Make_Subroutine
                ("P", Types.Unit, Parameters => Mixed_Params);
            Subroutines.Append_Local (Mixed_Sub, "tmp", Types.I32);
            Modules.Append_Subroutine (Mixed_Mod, Mixed_Sub);
            Support.Assert_Contains
              (Ada.Strings.Unbounded.To_String
                 (Support.Must_To_Text (Mixed_Mod, "mixed")),
               "(locals (1 ""V"" i32 param) (2 ""tmp"" i32))",
               "param+local slots");
         end;
         Support.Assert_Not_Contains
           (Ada.Strings.Unbounded.To_String (Local_Text),
            "(body",
            "empty body omitted");
         Support.Assert_Binary_Round_Trip (Local_Mod, "locals round-trip");
      end;

      declare
         Native_Module : Modules.Module := Modules.Create ("io");
         Print_Sub     : Subroutines.Subroutine :=
           Support.Make_Subroutine
             ("print", Types.Unit, Flags => Subroutines.Export_Flag);
      begin
         Subroutines.Set_Native_Binding
           (Print_Sub, "wasi", "native-print-integer");
         Modules.Append_Subroutine (Native_Module, Print_Sub);
         declare
            Text : constant String :=
              Ada.Strings.Unbounded.To_String
                (Support.Must_To_Text (Native_Module, "native"));
         begin
            Support.Assert_Contains
              (Text, "(flags export native)", "native flags");
            Support.Assert_Contains
              (Text,
               "(native ""wasi"" ""native-print-integer"")",
               "native binding");
            Support.Assert_Not_Contains (Text, "(body", "native empty body");
         end;
      end;

      declare
         Intrinsic_Module : Modules.Module := Modules.Create ("io");
         Print_Sub        : Subroutines.Subroutine :=
           Support.Make_Subroutine
             ("print", Types.Unit, Flags => Subroutines.Export_Flag);
      begin
         Subroutines.Set_Intrinsic (Print_Sub);
         Modules.Append_Subroutine (Intrinsic_Module, Print_Sub);
         declare
            Text : constant String :=
              Ada.Strings.Unbounded.To_String
                (Support.Must_To_Text (Intrinsic_Module, "intrinsic"));
         begin
            Support.Assert_Contains
              (Text, "(flags export intrinsic)", "intrinsic flags");
            Support.Assert_Not_Contains
              (Text, "(body", "intrinsic empty body");
         end;
      end;

      declare
         Call_Module : Modules.Module := Modules.Create ("m");
         Sink        : constant Subroutines.Subroutine :=
           Support.Make_Subroutine ("Sink", Types.Unit);
         Caller      : Subroutines.Subroutine :=
           Support.Make_Subroutine ("Caller", Types.Unit);
         Call_Text   : Ada.Strings.Unbounded.Unbounded_String;
      begin
         Subroutines.Append_Local (Caller, "x", Types.I32);
         Subroutines.Append_Instruction
           (Caller,
            (Operation     => Opcodes.Constant_I32,
             Immediate_I32 => Interfaces.Integer_32'(42)));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Local_Set, Local_Index => 1));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Local_Get, Local_Index => 1));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Constant_I32, Immediate_I32 => 2));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Add_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Mod_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Eq_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Ne_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Lt_S_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Gt_S_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Le_S_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Ge_S_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Spaceship_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.And_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Or_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Eqz_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.And_Then_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Or_Else_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.End_Short_Circuit));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.If_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Else_Branch));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.End_If));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.If_Result_I32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.If_Result_F32));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.If_Result_F64));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Else_Result));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.End_If_Result));
         Subroutines.Append_Instruction
           (Caller, (Operation => Opcodes.Call, Target_Index => 1));
         Modules.Append_Subroutine (Call_Module, Sink);
         Modules.Append_Subroutine (Call_Module, Caller);
         Call_Text := Support.Must_To_Text (Call_Module, "call text");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.const 42)",
            "i32.const");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(local.set 1)",
            "local.set");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(local.get 1)",
            "local.get");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.add)",
            "i32.add");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.mod)",
            "i32.mod");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text), "(i32.eq)", "i32.eq");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text), "(i32.ne)", "i32.ne");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.lt_s)",
            "i32.lt_s");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.gt_s)",
            "i32.gt_s");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.le_s)",
            "i32.le_s");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.ge_s)",
            "i32.ge_s");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.spaceship)",
            "i32.spaceship");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.and)",
            "i32.and");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text), "(i32.or)", "i32.or");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.eqz)",
            "i32.eqz");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.and_then)",
            "i32.and_then");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.or_else)",
            "i32.or_else");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(end_short_circuit)",
            "end_short_circuit");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text), "(i32.if)", "i32.if");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text), "(else)", "else");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text), "(end_if)", "end_if");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(i32.if_result)",
            "i32.if_result");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(f32.if_result)",
            "f32.if_result");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(f64.if_result)",
            "f64.if_result");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(else_result)",
            "else_result");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(end_if_result)",
            "end_if_result");
         Support.Assert_Contains
           (Ada.Strings.Unbounded.To_String (Call_Text),
            "(call 1)",
            "call index");
      end;

      for The_Type in Types.Value_Type loop
         declare
            Token      : constant String :=
              (case The_Type is
                 when Types.Unit => "unit",
                 when Types.I8   => "i8",
                 when Types.I16  => "i16",
                 when Types.I32  => "i32",
                 when Types.I64  => "i64",
                 when Types.U8   => "u8",
                 when Types.U16  => "u16",
                 when Types.U32  => "u32",
                 when Types.U64  => "u64",
                 when Types.F32  => "f32",
                 when Types.F64  => "f64");
            Lone_Param : Types.Parameter_Sequence := Types.Empty_Sequence;
            As_Param   : Modules.Module := Modules.Create ("m");
            As_Result  : Modules.Module := Modules.Create ("m");
         begin
            Types.Append (Lone_Param, "p", The_Type);
            Modules.Append_Subroutine
              (As_Param,
               Support.Make_Subroutine
                 ("P", Types.Unit, Parameters => Lone_Param));
            Modules.Append_Subroutine
              (As_Result, Support.Make_Subroutine ("R", The_Type));
            Support.Assert_Contains
              (Ada.Strings.Unbounded.To_String
                 (Support.Must_To_Text (As_Param, "p")),
               "(locals (1 ""p"" " & Token & " param))",
               "param token " & Token);
            Support.Assert_Contains
              (Ada.Strings.Unbounded.To_String
                 (Support.Must_To_Text (As_Result, "r")),
               "(result " & Token & ")",
               "result token " & Token);
         end;
      end loop;
   end Test_Subroutine_Goldens;

   procedure Test_To_Text_Invalid (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Bad      : constant Modules.Module := Modules.Create ("");
      Rendered : constant Text.To_Text_Result := Text.To_Text (Bad);
      Written  : constant Text.Write_Result :=
        Text.Write (Bad, "obj/lir_invalid_should_not_write.tlir");
   begin
      AUnit.Assertions.Assert (not Rendered.Ok, "to_text invalid fails");
      AUnit.Assertions.Assert
        (Rendered.Error = Errors.Empty_Name, "to_text invalid empty name");
      AUnit.Assertions.Assert (not Written.Ok, "write invalid fails");
      AUnit.Assertions.Assert
        (Written.Error = Errors.Empty_Name, "write invalid empty name");
   end Test_To_Text_Invalid;

   procedure Test_Write_Invalid_Path (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : constant Modules.Module := Modules.Create ("example");
      Written    : constant Text.Write_Result :=
        Text.Write (The_Module, "obj/lir_no_such_dir_xyz/does-not-exist.tlir");
   begin
      AUnit.Assertions.Assert (not Written.Ok, "write missing dir fails");
   end Test_Write_Invalid_Path;

   procedure Test_Write_Tlir (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      The_Module : constant Modules.Module := Modules.Create ("example");
      Path       : constant String := "obj/lir_test_roundtrip.tlir";
      Written    : Text.Write_Result;
      Deleted    : Boolean;
      Expected   : constant Ada.Strings.Unbounded.Unbounded_String :=
        Support.Must_To_Text (The_Module, "expected");
   begin
      Written := Text.Write (The_Module, Path);
      case Written.Ok is
         when False =>
            AUnit.Assertions.Assert
              (False,
               "write failed " & Errors.Error_Code'Image (Written.Error));

         when True  =>
            declare
               Read_Descriptor : constant GNAT.OS_Lib.File_Descriptor :=
                 GNAT.OS_Lib.Open_Read (Path, GNAT.OS_Lib.Binary);
               File_Size       : Long_Integer;
            begin
               if Read_Descriptor = GNAT.OS_Lib.Invalid_FD then
                  AUnit.Assertions.Assert (False, "reopen failed");
               else
                  File_Size := GNAT.OS_Lib.File_Length (Read_Descriptor);
                  declare
                     Buffer     :
                       Ada.Streams.Stream_Element_Array
                         (1 .. Ada.Streams.Stream_Element_Offset (File_Size));
                     Got        : Integer;
                     Text_Bytes : String (1 .. Integer (File_Size));
                  begin
                     Got :=
                       GNAT.OS_Lib.Read
                         (Read_Descriptor, Buffer'Address, Buffer'Length);
                     GNAT.OS_Lib.Close (Read_Descriptor);
                     AUnit.Assertions.Assert
                       (Got = Integer (File_Size), "read size");
                     for Index in Text_Bytes'Range loop
                        Text_Bytes (Index) :=
                          Character'Val
                            (Natural
                               (Buffer
                                  (Ada.Streams.Stream_Element_Offset
                                     (Index))));
                     end loop;
                     AUnit.Assertions.Assert
                       (Text_Bytes
                        = Ada.Strings.Unbounded.To_String (Expected),
                        "tlir file matches To_Text");
                  end;
               end if;
            end;
      end case;
      GNAT.OS_Lib.Delete_File (Path, Deleted);
   end Test_Write_Tlir;

end Lovelace.Lir.Tests.Text_Format;
