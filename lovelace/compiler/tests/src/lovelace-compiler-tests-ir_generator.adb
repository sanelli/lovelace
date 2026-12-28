with Ada.Strings.Unbounded;
with AUnit.Assertions;
with Interfaces;

with Lovelace.Common.Source;
with Lovelace.Compiler.Ast;
with Lovelace.Compiler.Ir_Generator;
with Lovelace.Compiler.Tests.Support;
with Lovelace.Compiler.Types;
with Lovelace.Compiler.Unit_Graph;
with Lovelace.Lir.Instructions;
with Lovelace.Lir.Modules;
with Lovelace.Lir.Opcodes;
with Lovelace.Lir.Subroutines;
with Lovelace.Lir.Types;

package body Lovelace.Compiler.Tests.Ir_Generator is

   package Source renames Lovelace.Common.Source;
   package Ir_Gen renames Lovelace.Compiler.Ir_Generator;
   package Modules renames Lovelace.Lir.Modules;
   package Subroutines renames Lovelace.Lir.Subroutines;

   use type Ast.Subroutine_Flags;
   use type Interfaces.Integer_32;
   use type Interfaces.Integer_64;
   use type Interfaces.Unsigned_32;
   use type Ir_Gen.Ir_Generator_Error_Code;
   use type Lovelace.Lir.Opcodes.Opcode;
   use type Lovelace.Lir.Types.Value_Type;
   use type Source.Source_Span;

   procedure Assert_Entrypoint_Lir
     (Lir_Module    : Modules.Module;
      Expected_Name : String;
      Ast_Module    : Ast.Module;
      Message       : String);
   --  Assert LIR module/subroutine shape and origins match Expected_Name and Ast_Module.

   procedure Assert_Entrypoint_Lir
     (Lir_Module    : Modules.Module;
      Expected_Name : String;
      Ast_Module    : Ast.Module;
      Message       : String)
   is
      Lir_Subroutine : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (Lir_Module, 1);
      The_Signature  : constant Subroutines.Signature :=
        Subroutines.Get_Signature (Lir_Subroutine);
      Flags          : constant Subroutines.Subroutine_Flags :=
        Subroutines.Get_Flags (Lir_Subroutine);
      Instructions   :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Lir_Subroutine);
      Module_Origin  : constant Modules.Origin_Option :=
        Modules.Origin (Lir_Module);
      Sub_Origin     : constant Subroutines.Origin_Option :=
        Subroutines.Origin (Lir_Subroutine);
      Ast_Subroutine : constant Ast.Subroutine :=
        Ast.Get_Subroutine (Ast_Module, 1);
   begin
      AUnit.Assertions.Assert
        (Modules.Name (Lir_Module) = Expected_Name, Message & ": module name");
      AUnit.Assertions.Assert
        (Modules.Dependency_Count (Lir_Module) = 0,
         Message & ": no dependencies");
      AUnit.Assertions.Assert
        (Modules.Subroutine_Count (Lir_Module) = 1,
         Message & ": one subroutine");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (The_Signature.Name)
         = Expected_Name & "." & Expected_Name,
         Message & ": subroutine name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (The_Signature.Return_Types) = 0,
         Message & ": return Unit");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (The_Signature.Parameters) = 0,
         Message & ": no params");
      AUnit.Assertions.Assert
        (Subroutines.Has_Export (Flags), Message & ": export");
      AUnit.Assertions.Assert
        (Subroutines.Has_Entrypoint (Flags), Message & ": entrypoint");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Instructions) = 0,
         Message & ": empty instructions");

      case Module_Origin.Present is
         when False =>
            AUnit.Assertions.Assert
              (False, Message & ": module origin present");

         when True  =>
            AUnit.Assertions.Assert
              (Module_Origin.Value.Name_Span = Ast.Name_Span (Ast_Module),
               Message & ": module name span");
            AUnit.Assertions.Assert
              (Module_Origin.Value.Span = Ast.Span (Ast_Module),
               Message & ": module unit span");
            AUnit.Assertions.Assert
              (Source.Same_Storage
                 (Module_Origin.Value.Filename, Ast.Filename (Ast_Module)),
               Message & ": module filename");
      end case;

      case Sub_Origin.Present is
         when False =>
            AUnit.Assertions.Assert
              (False, Message & ": subroutine origin present");

         when True  =>
            AUnit.Assertions.Assert
              (Sub_Origin.Value.Name_Span = Ast.Name_Span (Ast_Subroutine),
               Message & ": subroutine name span");
            AUnit.Assertions.Assert
              (Sub_Origin.Value.Span = Ast.Span (Ast_Subroutine),
               Message & ": subroutine span");
            AUnit.Assertions.Assert
              (Source.Same_Storage
                 (Sub_Origin.Value.Filename, Ast.Filename (Ast_Subroutine)),
               Message & ": subroutine filename");
      end case;
   end Assert_Entrypoint_Lir;

   procedure Test_Arithmetic_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module Arith is"
        & ASCII.LF
        & "procedure Sink(Value : integer) is begin end;"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   X := 1 + 2 * 3;"
        & ASCII.LF
        & "   X := -X;"
        & ASCII.LF
        & "   X := (10 mod 3) rem 2;"
        & ASCII.LF
        & "   Arith.Sink(X);"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Ast_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "arith");
      Lir_Module  : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "arith");
      Run_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Lir_Module, 2));
   begin
      --  1 + 2 * 3 -> const 1; const 2; const 3; mul; add; local.set
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 1).Operation
         = Lovelace.Lir.Opcodes.Constant_I32
         and then Lovelace.Lir.Instructions.Element (Run_Body, 1).Immediate_I32
                  = 1,
         "arith: 1");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 2).Immediate_I32 = 2,
         "arith: 2");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 3).Immediate_I32 = 3,
         "arith: 3");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 4).Operation
         = Lovelace.Lir.Opcodes.Mul_I32,
         "arith: mul before add");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 5).Operation
         = Lovelace.Lir.Opcodes.Add_I32,
         "arith: add");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 6).Operation
         = Lovelace.Lir.Opcodes.Local_Set,
         "arith: store product sum");

      --  -X -> const 0; local.get; sub; local.set
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 7).Operation
         = Lovelace.Lir.Opcodes.Constant_I32
         and then Lovelace.Lir.Instructions.Element (Run_Body, 7).Immediate_I32
                  = 0,
         "arith: unary minus zero");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 8).Operation
         = Lovelace.Lir.Opcodes.Local_Get,
         "arith: unary get X");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 9).Operation
         = Lovelace.Lir.Opcodes.Sub_I32,
         "arith: unary sub");

      --  (10 mod 3) rem 2 (after unary store at index 10)
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 11).Immediate_I32 = 10,
         "arith: 10");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 12).Immediate_I32 = 3,
         "arith: 3 mod");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 13).Operation
         = Lovelace.Lir.Opcodes.Mod_I32,
         "arith: mod");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 14).Immediate_I32 = 2,
         "arith: 2 rem");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 15).Operation
         = Lovelace.Lir.Opcodes.Rem_S_I32,
         "arith: rem");
   end Test_Arithmetic_Expressions;

   procedure Test_Array_Ir (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      package Op renames Lovelace.Lir.Opcodes;

      function Count_Op
        (Body_Seq : Lovelace.Lir.Instructions.Instruction_Sequence;
         Expected : Op.Opcode) return Natural;
      --  Number of Expected opcodes in Body_Seq.

      function Find_Named
        (Lir_Module : Modules.Module; Needle : String)
         return Subroutines.Subroutine;
      --  First subroutine whose signature name contains Needle.

      function Count_Op
        (Body_Seq : Lovelace.Lir.Instructions.Instruction_Sequence;
         Expected : Op.Opcode) return Natural
      is
         Count : Natural := 0;
      begin
         for Index in 1 .. Lovelace.Lir.Instructions.Length (Body_Seq) loop
            if Lovelace.Lir.Instructions.Element (Body_Seq, Index).Operation
              = Expected
            then
               Count := Count + 1;
            end if;
         end loop;
         return Count;
      end Count_Op;

      function Find_Named
        (Lir_Module : Modules.Module; Needle : String)
         return Subroutines.Subroutine is
      begin
         for Index in 1 .. Modules.Subroutine_Count (Lir_Module) loop
            declare
               Item : constant Subroutines.Subroutine :=
                 Modules.Get_Subroutine (Lir_Module, Index);
               Name : constant String :=
                 Ada.Strings.Unbounded.To_String
                   (Subroutines.Get_Signature (Item).Name);
            begin
               if Name'Length >= Needle'Length
                 and then Name (Name'Last - Needle'Length + 1 .. Name'Last)
                          = Needle
               then
                  return Item;
               end if;
            end;
         end loop;
         return Modules.Get_Subroutine (Lir_Module, 1);
      end Find_Named;

      Layout_Src     : constant String :=
        "program Demo is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   A : array<integer>[2];"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   A[0] := 1;"
        & ASCII.LF
        & "   X := A[0];"
        & ASCII.LF
        & "end.";
      Nested_Src     : constant String :=
        "program Demo is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   A : array<integer>[1];"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   declare"
        & ASCII.LF
        & "      B : array<integer>[1];"
        & ASCII.LF
        & "   begin"
        & ASCII.LF
        & "      B[0] := 1;"
        & ASCII.LF
        & "   end;"
        & ASCII.LF
        & "   A[0] := 2;"
        & ASCII.LF
        & "end.";
      Zero_Src       : constant String :=
        "program Demo is declare A : array<integer>[0]; begin end.";
      Size_Src       : constant String :=
        "module M is procedure Run(N : unsigned integer<32>) is"
        & " declare A : array<integer>[N]; begin A[0] := 1; end; end.";
      Group_Src      : constant String :=
        "program Demo is declare A, B : array<integer>[2]; begin"
        & " A[0] := 1; B[0] := 2; end.";
      Wide_Src       : constant String :=
        "program Demo is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : array<float>[1];"
        & ASCII.LF
        & "   D : array<float<64>>[1];"
        & ASCII.LF
        & "   W : array<integer<64>>[1];"
        & ASCII.LF
        & "   FV : float;"
        & ASCII.LF
        & "   DV : float<64>;"
        & ASCII.LF
        & "   WV : integer<64>;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   FV := cast<float>(1);"
        & ASCII.LF
        & "   DV := cast<float<64>>(1);"
        & ASCII.LF
        & "   WV := 1;"
        & ASCII.LF
        & "   F[0] := FV;"
        & ASCII.LF
        & "   D[0] := DV;"
        & ASCII.LF
        & "   W[0] := WV;"
        & ASCII.LF
        & "   FV := F[0];"
        & ASCII.LF
        & "   DV := D[0];"
        & ASCII.LF
        & "   WV := W[0];"
        & ASCII.LF
        & "end.";
      Narrow_Src     : constant String :=
        "program Demo is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   S8 : array<integer<8>>[1];"
        & ASCII.LF
        & "   U8 : array<unsigned integer<8>>[1];"
        & ASCII.LF
        & "   S16 : array<integer<16>>[1];"
        & ASCII.LF
        & "   U16 : array<unsigned integer<16>>[1];"
        & ASCII.LF
        & "   Flags : array<boolean>[1];"
        & ASCII.LF
        & "   V8 : integer<8>;"
        & ASCII.LF
        & "   W8 : unsigned integer<8>;"
        & ASCII.LF
        & "   V16 : integer<16>;"
        & ASCII.LF
        & "   W16 : unsigned integer<16>;"
        & ASCII.LF
        & "   Flag : boolean;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   V8 := S8[0];"
        & ASCII.LF
        & "   W8 := U8[0];"
        & ASCII.LF
        & "   V16 := S16[0];"
        & ASCII.LF
        & "   W16 := U16[0];"
        & ASCII.LF
        & "   Flag := Flags[0];"
        & ASCII.LF
        & "   S8[0] := V8;"
        & ASCII.LF
        & "   U8[0] := W8;"
        & ASCII.LF
        & "   S16[0] := V16;"
        & ASCII.LF
        & "   U16[0] := W16;"
        & ASCII.LF
        & "   Flags[0] := Flag;"
        & ASCII.LF
        & "end.";
      Typed_Src      : constant String :=
        "program Demo is"
        & ASCII.LF
        & "function Pair(Dummy : integer) returns integer, integer is 1, 2;"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   A : array<integer>[2];"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "   B : array<integer>[2];"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   X := A[0] + 1;"
        & ASCII.LF
        & "   A[0], X := Demo.Pair(0);"
        & ASCII.LF
        & "   B[0] := X;"
        & ASCII.LF
        & "end.";
      Signed_Src     : constant String :=
        "module M is procedure Run(N : integer) is"
        & " declare A : array<integer>[N]; begin A[0] := 1; end; end.";
      Wide_Size_Src  : constant String :=
        "module M is procedure Run(N : unsigned integer<64>) is"
        & " declare A : array<integer>[N]; begin A[0] := 1; end; end.";
      Signed64_Src   : constant String :=
        "module M is procedure Run(N : integer<64>) is"
        & " declare A : array<integer>[N]; begin A[0] := 1; end; end.";
      Unsized_Src    : constant String :=
        "program Demo is declare A : array<integer>; begin end.";
      Missing_Src    : constant String :=
        "program Demo is declare X : integer; begin X := Missing[0]; end.";
      Scalar_Src     : constant String :=
        "program Demo is declare X, Y : integer; begin X := 1; Y := X[0]; end.";
      Scalar_Add     : constant String :=
        "program Demo is declare X, Y : integer; begin X := 1;"
        & " Y := X[0] + 1; end.";
      Unpack_Miss    : constant String :=
        "program Demo is function Pair(Dummy : integer) returns integer,"
        & " integer is 1, 2; declare X : integer; begin"
        & " Missing[0], X := Demo.Pair(0); end.";
      Bool_Size_Src  : constant String :=
        "program Demo is declare A : array<integer>[true]; begin end.";
      Bad_Index_Src  : constant String :=
        "program Demo is declare A : array<integer>[2]; X : integer; begin"
        & " X := A[Missing]; end.";
      Bad_Size_Src   : constant String :=
        "program Demo is declare A : array<integer>[Missing]; begin end.";
      Join_Fail_Src  : constant String :=
        "program Demo is declare X : integer; begin"
        & " X := begin := 1; := true; end; end.";
      Body_Fail_Src  : constant String :=
        "module Demo is function F() returns integer is Missing; end.";
      Length_Lib     : constant String :=
        "module std.arrays is export @intrinsic function length"
        & "(values : array<integer>) returns unsigned integer<32>; end.";
      Length_Src     : constant String :=
        "using std.arrays; program Caller is"
        & " declare A : array<integer>[2]; N : unsigned integer; begin"
        & " N := std.arrays.length(A); N := N + 0; end.";
      Layout_Ast     : constant Ast.Module :=
        Support.Must_Parse (Layout_Src, "array layout");
      Nested_Ast     : constant Ast.Module :=
        Support.Must_Parse (Nested_Src, "array nested");
      Zero_Ast       : constant Ast.Module :=
        Support.Must_Parse (Zero_Src, "array size 0");
      Size_Ast       : constant Ast.Module :=
        Support.Must_Parse (Size_Src, "array size param");
      Group_Ast      : constant Ast.Module :=
        Support.Must_Parse (Group_Src, "array group");
      Wide_Ast       : constant Ast.Module :=
        Support.Must_Parse (Wide_Src, "array wide");
      Narrow_Ast     : constant Ast.Module :=
        Support.Must_Parse (Narrow_Src, "array narrow");
      Typed_Ast      : constant Ast.Module :=
        Support.Must_Parse (Typed_Src, "array typed uses");
      Signed_Ast     : constant Ast.Module :=
        Support.Must_Parse (Signed_Src, "array signed size");
      Wide_Size_Ast  : constant Ast.Module :=
        Support.Must_Parse (Wide_Size_Src, "array u64 size");
      Signed64_Ast   : constant Ast.Module :=
        Support.Must_Parse (Signed64_Src, "array i64 size");
      Unsized_Ast    : constant Ast.Module :=
        Support.Must_Parse (Unsized_Src, "array unsized ir");
      Missing_Ast    : constant Ast.Module :=
        Support.Must_Parse (Missing_Src, "array missing name");
      Scalar_Ast     : constant Ast.Module :=
        Support.Must_Parse (Scalar_Src, "array scalar index");
      Scalar_Add_Ast : constant Ast.Module :=
        Support.Must_Parse (Scalar_Add, "array scalar index add");
      Unpack_Ast     : constant Ast.Module :=
        Support.Must_Parse (Unpack_Miss, "array unpack missing");
      Bool_Size_Ast  : constant Ast.Module :=
        Support.Must_Parse (Bool_Size_Src, "array boolean size");
      Bad_Index_Ast  : constant Ast.Module :=
        Support.Must_Parse (Bad_Index_Src, "array missing index name");
      Bad_Size_Ast   : constant Ast.Module :=
        Support.Must_Parse (Bad_Size_Src, "array missing size name");
      Join_Fail_Ast  : constant Ast.Module :=
        Support.Must_Parse (Join_Fail_Src, "yielding join mismatch");
      Body_Fail_Ast  : constant Ast.Module :=
        Support.Must_Parse (Body_Fail_Src, "function body unresolved");
      Layout_Lir     : constant Modules.Module :=
        Support.Must_Generate (Layout_Ast, "array layout");
      Nested_Lir     : constant Modules.Module :=
        Support.Must_Generate (Nested_Ast, "array nested");
      Zero_Lir       : constant Modules.Module :=
        Support.Must_Generate (Zero_Ast, "array size 0");
      Size_Lir       : constant Modules.Module :=
        Support.Must_Generate (Size_Ast, "array size param");
      Group_Lir      : constant Modules.Module :=
        Support.Must_Generate (Group_Ast, "array group");
      Wide_Lir       : constant Modules.Module :=
        Support.Must_Generate (Wide_Ast, "array wide");
      Narrow_Lir     : constant Modules.Module :=
        Support.Must_Generate (Narrow_Ast, "array narrow");
      Typed_Lir      : constant Modules.Module :=
        Support.Must_Generate (Typed_Ast, "array typed uses");
      Signed_Lir     : constant Modules.Module :=
        Support.Must_Generate (Signed_Ast, "array signed size");
      Wide_Size_Lir  : constant Modules.Module :=
        Support.Must_Generate (Wide_Size_Ast, "array u64 size");
      Signed64_Lir   : constant Modules.Module :=
        Support.Must_Generate (Signed64_Ast, "array i64 size");
      Layout_Sub     : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (Layout_Lir, 1);
      Layout_Body    :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Layout_Sub);
      Layout_Locals  : constant Lovelace.Lir.Types.Parameter_Sequence :=
        Subroutines.Get_Locals (Layout_Sub);
      Nested_Body    :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions
            (Modules.Get_Subroutine (Nested_Lir, 1));
      Zero_Body      :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Zero_Lir, 1));
      Size_Body      :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Size_Lir, 1));
      Group_Body     :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Group_Lir, 1));
      Wide_Body      :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Wide_Lir, 1));
      Narrow_Body    :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions
            (Modules.Get_Subroutine (Narrow_Lir, 1));
      Typed_Body     :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Find_Named (Typed_Lir, "Demo"));
      Signed_Body    :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions
            (Modules.Get_Subroutine (Signed_Lir, 1));
      Wide_Size_Body :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions
            (Modules.Get_Subroutine (Wide_Size_Lir, 1));
      Signed64_Body  :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions
            (Modules.Get_Subroutine (Signed64_Lir, 1));
      Unchecked      : Ir_Gen.Generate_Result;
      Unsized_Ir     : Ir_Gen.Generate_Result;
      Missing_Ir     : Ir_Gen.Generate_Result;
      Scalar_Ir      : Ir_Gen.Generate_Result;
      Scalar_Add_Ir  : Ir_Gen.Generate_Result;
      Unpack_Ir      : Ir_Gen.Generate_Result;
      Bool_Size_Ir   : Ir_Gen.Generate_Result;
      Bad_Index_Ir   : Ir_Gen.Generate_Result;
      Bad_Size_Ir    : Ir_Gen.Generate_Result;
      Join_Fail_Ir   : Ir_Gen.Generate_Result;
      Body_Fail_Ir   : Ir_Gen.Generate_Result;
      Origin_Units   : Unit_Graph.Compilation_Set;
      Origin_Ir      : Ir_Gen.Generate_Result;
      Length_Units   : Unit_Graph.Compilation_Set;
      Length_Ok      : Ir_Gen.Generate_Result;
   begin
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (Layout_Locals) >= 1,
         "array local present");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Lovelace.Lir.Types.Element (Layout_Locals, 1).Name)
         = "A",
         "array local name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Element (Layout_Locals, 1).The_Type
         = Lovelace.Lir.Types.I64,
         "array local is i64");
      AUnit.Assertions.Assert
        (Count_Op (Layout_Body, Op.Memory_Save) = 1, "layout save");
      AUnit.Assertions.Assert
        (Count_Op (Layout_Body, Op.Memory_Allocate) = 1, "layout allocate");
      AUnit.Assertions.Assert
        (Count_Op (Layout_Body, Op.Memory_Restore) = 1, "layout restore");
      AUnit.Assertions.Assert
        (Count_Op (Layout_Body, Op.I32_Store) >= 2,
         "length and element store");
      AUnit.Assertions.Assert
        (Count_Op (Layout_Body, Op.I32_Load) >= 2, "length and element load");
      AUnit.Assertions.Assert
        (Count_Op (Layout_Body, Op.Ge_U_I32) >= 2, "bound checks on access");
      AUnit.Assertions.Assert
        (Count_Op (Layout_Body, Op.Unreachable) >= 2, "bound trap");

      Unchecked := Ir_Gen.Generate (Layout_Ast, Bound_Checks => False);
      AUnit.Assertions.Assert (Unchecked.Ok, "unchecked generate");
      declare
         Unchecked_Body :
           constant Lovelace.Lir.Instructions.Instruction_Sequence :=
             Subroutines.Get_Instructions
               (Modules.Get_Subroutine (Unchecked.The_Module, 1));
      begin
         AUnit.Assertions.Assert
           (Count_Op (Unchecked_Body, Op.Ge_U_I32) = 0,
            "no bound compare without checks");
         AUnit.Assertions.Assert
           (Count_Op (Unchecked_Body, Op.Memory_Allocate) = 1,
            "allocate remains without checks");
         AUnit.Assertions.Assert
           (Count_Op (Unchecked_Body, Op.Unreachable) >= 1,
            "SIZE range traps remain without checks");
      end;

      AUnit.Assertions.Assert
        (Count_Op (Nested_Body, Op.Memory_Save) = 2, "nested save");
      AUnit.Assertions.Assert
        (Count_Op (Nested_Body, Op.Memory_Restore) = 2, "nested restore");
      AUnit.Assertions.Assert
        (Count_Op (Nested_Body, Op.Memory_Allocate) = 2, "nested allocate");

      AUnit.Assertions.Assert
        (Count_Op (Zero_Body, Op.Memory_Allocate) = 1, "SIZE 0 allocate");
      AUnit.Assertions.Assert
        (Count_Op (Zero_Body, Op.Memory_Save) = 1, "SIZE 0 save");

      AUnit.Assertions.Assert
        (Count_Op (Size_Body, Op.Local_Get) >= 1, "SIZE from parameter");
      AUnit.Assertions.Assert
        (Count_Op (Size_Body, Op.I64_Extend_I32_U) >= 1,
         "unsigned SIZE zero-extend");
      AUnit.Assertions.Assert
        (Count_Op (Size_Body, Op.Memory_Allocate) = 1, "SIZE param allocate");

      AUnit.Assertions.Assert
        (Count_Op (Group_Body, Op.Memory_Allocate) = 2,
         "group allocates twice");
      AUnit.Assertions.Assert
        (Count_Op (Group_Body, Op.I32_Wrap_I64) = 1,
         "group evaluates SIZE once");

      AUnit.Assertions.Assert
        (Count_Op (Wide_Body, Op.F32_Load) = 1, "float element load");
      AUnit.Assertions.Assert
        (Count_Op (Wide_Body, Op.F64_Load) = 1, "f64 element load");
      AUnit.Assertions.Assert
        (Count_Op (Wide_Body, Op.I64_Load) = 1, "i64 element load");
      AUnit.Assertions.Assert
        (Count_Op (Wide_Body, Op.F32_Store) = 1, "float element store");
      AUnit.Assertions.Assert
        (Count_Op (Wide_Body, Op.F64_Store) = 1, "f64 element store");
      AUnit.Assertions.Assert
        (Count_Op (Wide_Body, Op.I64_Store) = 1, "i64 element store");

      AUnit.Assertions.Assert
        (Count_Op (Narrow_Body, Op.I32_Extend8_S) >= 1, "signed i8 narrow");
      AUnit.Assertions.Assert
        (Count_Op (Narrow_Body, Op.I32_Extend16_S) >= 1, "signed i16 narrow");
      AUnit.Assertions.Assert
        (Count_Op (Narrow_Body, Op.And_I32) >= 2, "unsigned narrow masks");

      AUnit.Assertions.Assert
        (Count_Op (Typed_Body, Op.Add_I32) >= 1, "index expression typed");
      AUnit.Assertions.Assert
        (Count_Op (Typed_Body, Op.I32_Store) >= 1, "indexed unpack store");

      AUnit.Assertions.Assert
        (Count_Op (Signed_Body, Op.I64_Extend_I32_S) >= 1,
         "signed SIZE sign-extend");
      AUnit.Assertions.Assert
        (Count_Op (Wide_Size_Body, Op.Gt_U_I64) >= 1, "unsigned 64 SIZE trap");
      AUnit.Assertions.Assert
        (Count_Op (Signed64_Body, Op.Gt_S_I64) >= 1, "signed 64 SIZE trap");

      Unsized_Ir := Ir_Gen.Generate (Unsized_Ast);
      Missing_Ir := Ir_Gen.Generate (Missing_Ast);
      Scalar_Ir := Ir_Gen.Generate (Scalar_Ast);
      Scalar_Add_Ir := Ir_Gen.Generate (Scalar_Add_Ast);
      Unpack_Ir := Ir_Gen.Generate (Unpack_Ast);
      Bool_Size_Ir := Ir_Gen.Generate (Bool_Size_Ast);
      Bad_Index_Ir := Ir_Gen.Generate (Bad_Index_Ast);
      Bad_Size_Ir := Ir_Gen.Generate (Bad_Size_Ast);
      Join_Fail_Ir := Ir_Gen.Generate (Join_Fail_Ast);
      Body_Fail_Ir := Ir_Gen.Generate (Body_Fail_Ast);
      AUnit.Assertions.Assert (not Unsized_Ir.Ok, "unsized local fails IR");
      AUnit.Assertions.Assert
        (not Missing_Ir.Ok, "missing index name fails IR");
      AUnit.Assertions.Assert (not Scalar_Ir.Ok, "scalar index fails IR");
      AUnit.Assertions.Assert
        (not Scalar_Add_Ir.Ok, "scalar index add fails IR");
      AUnit.Assertions.Assert
        (not Unpack_Ir.Ok, "missing unpack name fails IR");
      AUnit.Assertions.Assert (Bool_Size_Ir.Ok, "boolean SIZE still lowers");
      AUnit.Assertions.Assert
        (not Bad_Index_Ir.Ok, "missing INDEX name fails IR");
      AUnit.Assertions.Assert
        (not Bad_Size_Ir.Ok, "missing SIZE name fails IR");
      AUnit.Assertions.Assert
        (Join_Fail_Ir.Ok, "yielding join mismatch still lowers");
      AUnit.Assertions.Assert
        (not Body_Fail_Ir.Ok, "unresolved function body fails IR");

      Origin_Units.Append
        (Unit_Graph.Loaded_Unit'
           (The_Module  => Layout_Ast,
            Source_Path =>
              Ada.Strings.Unbounded.To_Unbounded_String
                ("" & ASCII.NUL & "bad.love"),
            Source_Text => Ada.Strings.Unbounded.To_Unbounded_String (""),
            Version     =>
              Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1")));
      Origin_Ir := Ir_Gen.Generate (Origin_Units);
      AUnit.Assertions.Assert
        (Origin_Ir.Ok, "invalid origin path still generates");

      Length_Units.Append
        (Unit_Graph.Loaded_Unit'
           (The_Module  => Support.Must_Parse (Length_Src, "length caller"),
            Source_Path =>
              Ada.Strings.Unbounded.To_Unbounded_String ("Caller.love"),
            Source_Text => Ada.Strings.Unbounded.To_Unbounded_String (""),
            Version     =>
              Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1")));
      Length_Units.Append
        (Unit_Graph.Loaded_Unit'
           (The_Module  => Support.Must_Parse (Length_Lib, "length lib"),
            Source_Path =>
              Ada.Strings.Unbounded.To_Unbounded_String ("std.arrays.love"),
            Source_Text => Ada.Strings.Unbounded.To_Unbounded_String (""),
            Version     =>
              Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1")));
      Length_Ok := Ir_Gen.Generate (Length_Units);
      AUnit.Assertions.Assert (Length_Ok.Ok, "length generate");
      declare
         Length_Sub   : constant Subroutines.Subroutine :=
           Find_Named (Length_Ok.The_Module, "length");
         Length_Body  :
           constant Lovelace.Lir.Instructions.Instruction_Sequence :=
             Subroutines.Get_Instructions (Length_Sub);
         Length_Flags : constant Subroutines.Subroutine_Flags :=
           Subroutines.Get_Flags (Length_Sub);
      begin
         AUnit.Assertions.Assert
           (not Subroutines.Has_Intrinsic (Length_Flags),
            "length is ordinary LIR");
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Length (Length_Body) = 2,
            "length body two ops");
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Length_Body, 1).Operation
            = Op.Local_Get,
            "length local.get");
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Length_Body, 2).Operation
            = Op.I32_Load,
            "length i32.load");
      end;
   end Test_Array_Ir;

   procedure Test_Assignment_And_Local_Access (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Assign_Source : constant String :=
        "module Demo is"
        & ASCII.LF
        & "procedure Sink(Value : integer) is begin end;"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   Foo : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   Foo := 1;"
        & ASCII.LF
        & "   Demo.Sink(Foo);"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Nested_Source : constant String :=
        "module Nested is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   Outer : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   Outer := 7;"
        & ASCII.LF
        & "   declare"
        & ASCII.LF
        & "      Inner : integer;"
        & ASCII.LF
        & "   begin"
        & ASCII.LF
        & "      Inner := Outer;"
        & ASCII.LF
        & "      Outer := Inner;"
        & ASCII.LF
        & "   end;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Assign_Ast    : constant Ast.Module :=
        Support.Must_Parse (Assign_Source, "assign locals");
      Assign_Lir    : constant Modules.Module :=
        Support.Must_Generate (Assign_Ast, "assign locals");
      Run_Body      :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions
            (Modules.Get_Subroutine (Assign_Lir, 2));
      Nested_Ast    : constant Ast.Module :=
        Support.Must_Parse (Nested_Source, "nested assign");
      Nested_Lir    : constant Modules.Module :=
        Support.Must_Generate (Nested_Ast, "nested assign");
      Nested_Body   :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions
            (Modules.Get_Subroutine (Nested_Lir, 1));
   begin
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Run_Body) = 4,
         "assign: four instructions");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 1).Operation
         = Lovelace.Lir.Opcodes.Constant_I32,
         "assign: const");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 1).Immediate_I32 = 1,
         "assign: value 1");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 2).Operation
         = Lovelace.Lir.Opcodes.Local_Set,
         "assign: local.set");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 2).Local_Index = 1,
         "assign: Foo slot 1");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 3).Operation
         = Lovelace.Lir.Opcodes.Local_Get,
         "assign: local.get");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 3).Local_Index = 1,
         "assign: read Foo");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 4).Operation
         = Lovelace.Lir.Opcodes.Call,
         "assign: call");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 4).Target_Index = 1,
         "assign: call Sink");

      --  Outer = slot 1, Inner = slot 2 (params none; flattened declare order).
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Nested_Body) = 6,
         "nested: six instructions");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Nested_Body, 2).Local_Index = 1,
         "nested: set Outer");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Nested_Body, 3).Local_Index = 1,
         "nested: get Outer");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Nested_Body, 4).Local_Index = 2,
         "nested: set Inner");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Nested_Body, 5).Local_Index = 2,
         "nested: get Inner");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Nested_Body, 6).Local_Index = 1,
         "nested: set Outer from Inner");
   end Test_Assignment_And_Local_Access;

   procedure Test_Boolean_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      Source_Text : constant String :=
        "module Bool is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true and false;"
        & ASCII.LF
        & "   F := true or false;"
        & ASCII.LF
        & "   F := not true;"
        & ASCII.LF
        & "   F := true and then false;"
        & ASCII.LF
        & "   F := false or else true;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Ast_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "bool");
      Lir_Module  : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "bool");
      Run_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Lir_Module, 1));

      procedure Assert_Op
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert instruction Index of Run_Body has opcode Expected.

      procedure Assert_Op
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String) is
      begin
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Run_Body, Index).Operation
            = Expected,
            Message);
      end Assert_Op;
   begin
      --  true and false -> const 1; const 0; and; local.set  (indices 1..4)
      Assert_Op (3, Lovelace.Lir.Opcodes.And_I32, "bool: and");
      --  true or false -> const 1; const 0; or; local.set
      Assert_Op (7, Lovelace.Lir.Opcodes.Or_I32, "bool: or");
      --  not true -> const 1; eqz; local.set
      Assert_Op (10, Lovelace.Lir.Opcodes.Eqz_I32, "bool: not");
      --  true and then false -> const 1; and_then; const 0; end_sc; local.set
      Assert_Op (13, Lovelace.Lir.Opcodes.And_Then_I32, "bool: and_then");
      Assert_Op
        (15,
         Lovelace.Lir.Opcodes.End_Short_Circuit,
         "bool: end after and_then");
      --  false or else true -> const 0; or_else; const 1; end_sc; local.set
      Assert_Op (18, Lovelace.Lir.Opcodes.Or_Else_I32, "bool: or_else");
      Assert_Op
        (20,
         Lovelace.Lir.Opcodes.End_Short_Circuit,
         "bool: end after or_else");
   end Test_Boolean_Expressions;

   procedure Test_Call_Expression_Actuals (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      Source_Text : constant String :=
        "module Calls is"
        & ASCII.LF
        & "procedure Sink(V : integer) is begin end;"
        & ASCII.LF
        & "procedure FlagSink(F : boolean) is begin end;"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   X := 3;"
        & ASCII.LF
        & "   Calls.Sink(1 + 2);"
        & ASCII.LF
        & "   Calls.FlagSink(1 < 2);"
        & ASCII.LF
        & "   Calls.FlagSink(true and false);"
        & ASCII.LF
        & "   Calls.Sink(X);"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Ast_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "call exprs");
      Lir_Module  : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "call exprs");
      Run_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Lir_Module, 3));

      procedure Assert_Op
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert instruction Index of Run_Body has opcode Expected.

      procedure Assert_Op
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String) is
      begin
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Run_Body, Index).Operation
            = Expected,
            Message);
      end Assert_Op;
   begin
      --  X := 3 -> const; local.set (1-2)
      --  Sink(1+2) -> const 1; const 2; add; call (3-6)
      Assert_Op (5, Lovelace.Lir.Opcodes.Add_I32, "call: add actual");
      Assert_Op (6, Lovelace.Lir.Opcodes.Call, "call: after add");
      --  FlagSink(1<2) -> const; const; lt_s; call (7-10)
      Assert_Op (9, Lovelace.Lir.Opcodes.Lt_S_I32, "call: compare actual");
      Assert_Op (10, Lovelace.Lir.Opcodes.Call, "call: after compare");
      --  FlagSink(true and false) -> const; const; and; call (11-14)
      Assert_Op (13, Lovelace.Lir.Opcodes.And_I32, "call: boolean actual");
      Assert_Op (14, Lovelace.Lir.Opcodes.Call, "call: after boolean");
      --  Sink(X) -> local.get; call (15-16)
      Assert_Op (15, Lovelace.Lir.Opcodes.Local_Get, "call: variable actual");
      Assert_Op (16, Lovelace.Lir.Opcodes.Call, "call: after variable");
   end Test_Call_Expression_Actuals;

   procedure Test_Canonical_Multiline (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "program Hello is" & ASCII.LF & "begin" & ASCII.LF & "end.";
      Ast_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "canonical");
      Lir_Module  : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "canonical");
   begin
      Assert_Entrypoint_Lir (Lir_Module, "Hello", Ast_Module, "canonical");
   end Test_Canonical_Multiline;

   procedure Test_Comparison_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      Source_Text : constant String :=
        "module Cmp is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "   S : integer<8>;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   X := 3;"
        & ASCII.LF
        & "   F := 1 < 2;"
        & ASCII.LF
        & "   F := 1 <= 2;"
        & ASCII.LF
        & "   F := 1 > 2;"
        & ASCII.LF
        & "   F := 1 >= 2;"
        & ASCII.LF
        & "   F := 1 = 2;"
        & ASCII.LF
        & "   F := 1 <> 2;"
        & ASCII.LF
        & "   F := X between 1 and 10;"
        & ASCII.LF
        & "   S := 1 <=> 2;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Ast_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "cmp");
      Lir_Module  : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "cmp");
      Run_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Lir_Module, 1));

      procedure Assert_Op
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert instruction Index of Run_Body has opcode Expected.

      procedure Assert_Op
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String) is
      begin
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Run_Body, Index).Operation
            = Expected,
            Message);
      end Assert_Op;
   begin
      --  X := 3 -> const; local.set (indices 1-2)
      --  Each relational: const 1; const 2; <op>; local.set (4 instructions)
      Assert_Op (3, Lovelace.Lir.Opcodes.Constant_I32, "cmp: < lhs");
      Assert_Op (4, Lovelace.Lir.Opcodes.Constant_I32, "cmp: < rhs");
      Assert_Op (5, Lovelace.Lir.Opcodes.Lt_S_I32, "cmp: <");
      Assert_Op (6, Lovelace.Lir.Opcodes.Local_Set, "cmp: < store");
      Assert_Op (9, Lovelace.Lir.Opcodes.Le_S_I32, "cmp: <=");
      Assert_Op (13, Lovelace.Lir.Opcodes.Gt_S_I32, "cmp: >");
      Assert_Op (17, Lovelace.Lir.Opcodes.Ge_S_I32, "cmp: >=");
      Assert_Op (21, Lovelace.Lir.Opcodes.Eq_I32, "cmp: =");
      Assert_Op (25, Lovelace.Lir.Opcodes.Ne_I32, "cmp: <>");
      Assert_Op (26, Lovelace.Lir.Opcodes.Local_Set, "cmp: <> store");

      --  X between 1 and 10 -> 1 <= X and X <= 10:
      --  const 1; get X; le_s; get X; const 10; le_s; and; local.set
      Assert_Op (27, Lovelace.Lir.Opcodes.Constant_I32, "between: low");
      Assert_Op (28, Lovelace.Lir.Opcodes.Local_Get, "between: first X");
      Assert_Op (29, Lovelace.Lir.Opcodes.Le_S_I32, "between: low <= X");
      Assert_Op (30, Lovelace.Lir.Opcodes.Local_Get, "between: second X");
      Assert_Op (31, Lovelace.Lir.Opcodes.Constant_I32, "between: high");
      Assert_Op (32, Lovelace.Lir.Opcodes.Le_S_I32, "between: X <= high");
      Assert_Op (33, Lovelace.Lir.Opcodes.And_I32, "between: and");
      Assert_Op (34, Lovelace.Lir.Opcodes.Local_Set, "between: store");

      --  S := 1 <=> 2 -> const; const; spaceship; local.set
      Assert_Op (37, Lovelace.Lir.Opcodes.Spaceship_I32, "spaceship");
      Assert_Op (38, Lovelace.Lir.Opcodes.Local_Set, "spaceship: store");
   end Test_Comparison_Expressions;

   procedure Test_Cross_Module_Calls (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Lib_Ast    : constant Ast.Module :=
        Support.Must_Parse
          ("module Lib is export procedure Sink(Value : integer) is begin end; end.",
           "lib");
      Caller_Ast : constant Ast.Module :=
        Support.Must_Parse
          ("using Lib; program Caller is begin Lib.Sink(7); end.", "caller");
      Units      : Unit_Graph.Compilation_Set;
      Ok_Result  : Ir_Gen.Generate_Result;
   begin
      Units.Append
        (Unit_Graph.Loaded_Unit'
           (The_Module  => Caller_Ast,
            Source_Path =>
              Ada.Strings.Unbounded.To_Unbounded_String ("Caller.love"),
            Source_Text => Ada.Strings.Unbounded.To_Unbounded_String (""),
            Version     =>
              Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1")));
      Units.Append
        (Unit_Graph.Loaded_Unit'
           (The_Module  => Lib_Ast,
            Source_Path =>
              Ada.Strings.Unbounded.To_Unbounded_String ("Lib.love"),
            Source_Text => Ada.Strings.Unbounded.To_Unbounded_String (""),
            Version     =>
              Ada.Strings.Unbounded.To_Unbounded_String ("0.0.1")));
      Ok_Result := Ir_Gen.Generate (Units);
      AUnit.Assertions.Assert (Ok_Result.Ok, "cross ok");
      declare
         Caller_Body :
           constant Lovelace.Lir.Instructions.Instruction_Sequence :=
             Subroutines.Get_Instructions
               (Modules.Get_Subroutine (Ok_Result.The_Module, 1));
      begin
         AUnit.Assertions.Assert
           (Modules.Subroutine_Count (Ok_Result.The_Module) = 2,
            "flattened count");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Subroutines.Get_Signature
                 (Modules.Get_Subroutine (Ok_Result.The_Module, 1))
                 .Name)
            = "Caller.Caller",
            "qualified root name");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Subroutines.Get_Signature
                 (Modules.Get_Subroutine (Ok_Result.The_Module, 2))
                 .Name)
            = "Lib.Sink",
            "qualified dep name");
         AUnit.Assertions.Assert
           (Subroutines.From_Dependency
              (Modules.Get_Subroutine (Ok_Result.The_Module, 2))
              .Present,
            "dep from-dependency present");
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String
              (Subroutines.From_Dependency
                 (Modules.Get_Subroutine (Ok_Result.The_Module, 2))
                 .Module_Name)
            = "Lib",
            "dep from-dependency name");
         AUnit.Assertions.Assert
           (not Subroutines.From_Dependency
                  (Modules.Get_Subroutine (Ok_Result.The_Module, 1))
                  .Present,
            "root has no from-dependency");
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Caller_Body, 2).Target_Index
            = 2,
            "call Lib.Sink");
      end;

   --  Missing using / not exported / missing callee are Semantics errors (see Tests.Semantics).
   end Test_Cross_Module_Calls;

   procedure Test_Dotted_Module_Name (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text   : constant String := "module Foo.Bar is end.";
      Ast_Module    : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "dotted module");
      Lir_Module    : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "dotted module");
      Module_Origin : constant Modules.Origin_Option :=
        Modules.Origin (Lir_Module);
   begin
      AUnit.Assertions.Assert
        (Modules.Name (Lir_Module) = "Foo.Bar", "dotted module: name");
      AUnit.Assertions.Assert
        (Modules.Subroutine_Count (Lir_Module) = 0,
         "dotted module: no subroutines");
      case Module_Origin.Present is
         when False =>
            AUnit.Assertions.Assert (False, "dotted module: origin present");

         when True  =>
            AUnit.Assertions.Assert
              (Module_Origin.Value.Name_Span = Ast.Name_Span (Ast_Module),
               "dotted module: name span");
            AUnit.Assertions.Assert
              (Module_Origin.Value.Span = Ast.Span (Ast_Module),
               "dotted module: unit span");
      end case;
   end Test_Dotted_Module_Name;

   procedure Test_Empty_Module (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text   : constant String := "module Empty is end.";
      Ast_Module    : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "empty module");
      Lir_Module    : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "empty module");
      Module_Origin : constant Modules.Origin_Option :=
        Modules.Origin (Lir_Module);
   begin
      AUnit.Assertions.Assert
        (Modules.Name (Lir_Module) = "Empty", "empty module: name");
      AUnit.Assertions.Assert
        (Modules.Subroutine_Count (Lir_Module) = 0,
         "empty module: no subroutines");
      case Module_Origin.Present is
         when False =>
            AUnit.Assertions.Assert (False, "empty module: origin present");

         when True  =>
            AUnit.Assertions.Assert
              (Module_Origin.Value.Name_Span = Ast.Name_Span (Ast_Module),
               "empty module: name span");
      end case;
   end Test_Empty_Module;

   procedure Test_Export_Only_Flags (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Name_Span       : constant Source.Source_Span :=
        (First => (Byte_Index => 9, Line => 1, Column => 9),
         Last  => (Byte_Index => 11, Line => 1, Column => 11));
      Unit_Span       : constant Source.Source_Span :=
        (First => (Byte_Index => 1, Line => 1, Column => 1),
         Last  => (Byte_Index => 20, Line => 1, Column => 20));
      Ast_Sub         : constant Ast.Subroutine :=
        Ast.Create_Subroutine
          (Name         => "Lib",
           Module_Name  => "Lib",
           Name_Span    => Name_Span,
           Filename     => Source.Absent_Filename,
           Span         => Unit_Span,
           Flags        => Ast.Export_Flag,
           Return_Types => Ast.From_Single_Return (Types.Unit_Type),
           Parameters   => Ast.Empty_Parameter_Sequence,
           The_Body     => Ast.Empty_Body_Statement,
           Native       => (Present => False));
      Ast_Subroutines : Ast.Subroutine_Sequence :=
        Ast.Empty_Subroutine_Sequence;
      Ast_Module      : Ast.Module;
      Lir_Module      : Modules.Module;
      Lir_Sub         : Subroutines.Subroutine;
      Flags           : Subroutines.Subroutine_Flags;
   begin
      Ast.Append (Sequence => Ast_Subroutines, The_Subroutine => Ast_Sub);
      Ast_Module :=
        Ast.Create_Module
          (Name        => "Lib",
           Name_Span   => Name_Span,
           Filename    => Source.Absent_Filename,
           Span        => Unit_Span,
           Kind        => Ast.Program_Unit,
           Usings      => Ast.Empty_Using_Sequence,
           Subroutines => Ast_Subroutines);
      Lir_Module := Support.Must_Generate (Ast_Module, "export only");
      Lir_Sub := Modules.Get_Subroutine (Lir_Module, 1);
      Flags := Subroutines.Get_Flags (Lir_Sub);
      AUnit.Assertions.Assert
        (Subroutines.Has_Export (Flags), "export only: export");
      AUnit.Assertions.Assert
        (not Subroutines.Has_Entrypoint (Flags), "export only: no entrypoint");
      AUnit.Assertions.Assert
        (Modules.Origin (Lir_Module).Present, "export only: module origin");
      AUnit.Assertions.Assert
        (Subroutines.Origin (Lir_Sub).Present,
         "export only: subroutine origin");
   end Test_Export_Only_Flags;

   procedure Test_Export_Procedure_Parameters (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text    : constant String :=
        "module Lib is export procedure Print(Value : integer) is begin end; end.";
      Ast_Module     : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "export procedure params");
      Lir_Module     : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "export procedure params");
      Lir_Subroutine : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (Lir_Module, 1);
      The_Signature  : constant Subroutines.Signature :=
        Subroutines.Get_Signature (Lir_Subroutine);
      Flags          : constant Subroutines.Subroutine_Flags :=
        Subroutines.Get_Flags (Lir_Subroutine);
      Parameters     : constant Lovelace.Lir.Types.Parameter_Sequence :=
        The_Signature.Parameters;
   begin
      AUnit.Assertions.Assert
        (Modules.Name (Lir_Module) = "Lib", "export procedure params: module");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (The_Signature.Name) = "Lib.Print",
         "export procedure params: name");
      AUnit.Assertions.Assert
        (Subroutines.Has_Export (Flags), "export procedure params: export");
      AUnit.Assertions.Assert
        (not Subroutines.Has_Entrypoint (Flags),
         "export procedure params: no entry");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (Parameters) = 1,
         "export procedure params: one");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Lovelace.Lir.Types.Element (Parameters, 1).Name)
         = "Value",
         "export procedure params: Value");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Element (Parameters, 1).The_Type
         = Lovelace.Lir.Types.I32,
         "export procedure params: I32");
   end Test_Export_Procedure_Parameters;

   procedure Test_Filename_Shared (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text   : constant String := "program Hello is begin end.";
      Ast_Module    : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "unit.love", "filename shared");
      Lir_Module    : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "filename shared");
      Module_Origin : constant Modules.Origin_Option :=
        Modules.Origin (Lir_Module);
      Sub_Origin    : constant Subroutines.Origin_Option :=
        Subroutines.Origin (Modules.Get_Subroutine (Lir_Module, 1));
   begin
      Assert_Entrypoint_Lir
        (Lir_Module, "Hello", Ast_Module, "filename shared");

      case Module_Origin.Present is
         when False =>
            AUnit.Assertions.Assert (False, "filename shared: module origin");

         when True  =>
            AUnit.Assertions.Assert
              (Module_Origin.Value.Filename.Present,
               "filename shared: module has filename");

            case Sub_Origin.Present is
               when False =>
                  AUnit.Assertions.Assert
                    (False, "filename shared: subroutine origin");

               when True  =>
                  AUnit.Assertions.Assert
                    (Source.Same_Storage
                       (Module_Origin.Value.Filename,
                        Sub_Origin.Value.Filename),
                     "filename shared: module and subroutine Same_Storage");
            end case;
      end case;
   end Test_Filename_Shared;

   procedure Test_Flattened_Locals (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "program Demo is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   Outer : integer;"
        & ASCII.LF
        & "   Flag : boolean;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   declare"
        & ASCII.LF
        & "      Inner : float<32>;"
        & ASCII.LF
        & "      Byte : unsigned integer<8>;"
        & ASCII.LF
        & "   begin"
        & ASCII.LF
        & "   end;"
        & ASCII.LF
        & "end.";
      Ast_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "flattened locals");
      Lir_Module  : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "flattened locals");
      Lir_Sub     : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (Lir_Module, 1);
      Locals      : constant Lovelace.Lir.Types.Parameter_Sequence :=
        Subroutines.Get_Locals (Lir_Sub);
   begin
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (Locals) = 4, "four flattened locals");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Lovelace.Lir.Types.Element (Locals, 1).Name)
         = "Outer",
         "Outer name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Element (Locals, 1).The_Type
         = Lovelace.Lir.Types.I32,
         "Outer i32");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Lovelace.Lir.Types.Element (Locals, 2).Name)
         = "Flag",
         "Flag name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Element (Locals, 2).The_Type
         = Lovelace.Lir.Types.I32,
         "Flag boolean to i32");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Lovelace.Lir.Types.Element (Locals, 3).Name)
         = "Inner",
         "Inner name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Element (Locals, 3).The_Type
         = Lovelace.Lir.Types.F32,
         "Inner f32");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Lovelace.Lir.Types.Element (Locals, 4).Name)
         = "Byte",
         "Byte name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Element (Locals, 4).The_Type
         = Lovelace.Lir.Types.U8,
         "Byte u8");
   end Test_Flattened_Locals;

   procedure Test_Full_Numeric_And_Cast (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      package Op renames Lovelace.Lir.Opcodes;
      Source_Text : constant String :=
        "module Num is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   A, B, C : integer<64>;"
        & ASCII.LF
        & "   D : integer<8>;"
        & ASCII.LF
        & "   I16 : integer<16>;"
        & ASCII.LF
        & "   U : unsigned integer;"
        & ASCII.LF
        & "   U8 : unsigned integer<8>;"
        & ASCII.LF
        & "   UW : unsigned integer<64>;"
        & ASCII.LF
        & "   F, G, H : float;"
        & ASCII.LF
        & "   F64 : float<64>;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "   S : integer<8>;"
        & ASCII.LF
        & "   Flag : boolean;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   A := 1;"
        & ASCII.LF
        & "   B := 2;"
        & ASCII.LF
        & "   C := A + B;"
        & ASCII.LF
        & "   D := 1;"
        & ASCII.LF
        & "   D := D + D;"
        & ASCII.LF
        & "   I16 := 1;"
        & ASCII.LF
        & "   I16 := I16 + I16;"
        & ASCII.LF
        & "   U := 7;"
        & ASCII.LF
        & "   U := U / 2;"
        & ASCII.LF
        & "   U8 := 1;"
        & ASCII.LF
        & "   U8 := U8 + U8;"
        & ASCII.LF
        & "   F := cast<float>(1);"
        & ASCII.LF
        & "   G := cast<float>(2);"
        & ASCII.LF
        & "   H := F + G;"
        & ASCII.LF
        & "   F := -F;"
        & ASCII.LF
        & "   F64 := cast<float<64>>(F);"
        & ASCII.LF
        & "   F64 := -F64;"
        & ASCII.LF
        & "   F := cast<float>(F64);"
        & ASCII.LF
        & "   X := 3;"
        & ASCII.LF
        & "   X := cast<integer>(X);"
        & ASCII.LF
        & "   C := cast<integer<64>>(X);"
        & ASCII.LF
        & "   UW := cast<unsigned integer<64>>(U);"
        & ASCII.LF
        & "   X := cast<integer>(A);"
        & ASCII.LF
        & "   D := cast<integer<8>>(X);"
        & ASCII.LF
        & "   X := cast<integer>(F);"
        & ASCII.LF
        & "   D := cast<integer<8>>(F);"
        & ASCII.LF
        & "   U := cast<unsigned integer>(X);"
        & ASCII.LF
        & "   X := cast<integer>(U);"
        & ASCII.LF
        & "   S := U <=> U;"
        & ASCII.LF
        & "   S := UW <=> UW;"
        & ASCII.LF
        & "   Flag := true;"
        & ASCII.LF
        & "   C := if Flag then A else B;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Ast_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "full numeric");
      Lir_Module  : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "full numeric");
      Run_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Lir_Module, 1));

      function Op_At (Index : Positive) return Op.Opcode
      is (Lovelace.Lir.Instructions.Element (Run_Body, Index).Operation);

      function Has_Pair (First, Second : Op.Opcode) return Boolean;
      --  True when First is immediately followed by Second in Run_Body.

      procedure Assert_Has (Expected : Op.Opcode; Message : String);
      --  Assert Run_Body contains Expected somewhere.

      procedure Assert_Has (Expected : Op.Opcode; Message : String) is
      begin
         for Index in 1 .. Lovelace.Lir.Instructions.Length (Run_Body) loop
            if Op_At (Index) = Expected then
               return;
            end if;
         end loop;
         AUnit.Assertions.Assert (False, "full numeric: " & Message);
      end Assert_Has;

      function Has_Pair (First, Second : Op.Opcode) return Boolean is
      begin
         for Index in 1 .. Lovelace.Lir.Instructions.Length (Run_Body) - 1 loop
            if Op_At (Index) = First and then Op_At (Index + 1) = Second then
               return True;
            end if;
         end loop;
         return False;
      end Has_Pair;
   begin
      --  A := 1 binds the literal to the i64 target.
      AUnit.Assertions.Assert
        (Op_At (1) = Op.Constant_I64
         and then Lovelace.Lir.Instructions.Element (Run_Body, 1).Immediate_I64
                  = 1,
         "full numeric: i64 literal");
      Assert_Has (Op.Add_I64, "i64 add");
      AUnit.Assertions.Assert
        (Has_Pair (Op.Add_I32, Op.I32_Extend8_S),
         "full numeric: i8 add re-narrows");
      Assert_Has (Op.I32_Extend16_S, "i16 add re-narrows");
      Assert_Has (Op.Div_U_I32, "unsigned div");
      Assert_Has (Op.And_I32, "unsigned i8 mask");
      Assert_Has (Op.F32_Convert_I32_S, "int->float convert");
      Assert_Has (Op.Add_F32, "f32 add");
      Assert_Has (Op.Mul_F32, "f32 negate");
      Assert_Has (Op.Mul_F64, "f64 negate");
      Assert_Has (Op.F64_Promote_F32, "float promote");
      Assert_Has (Op.F32_Demote_F64, "float demote");
      Assert_Has (Op.I32_Trunc_F32_S, "float->int trunc");
      Assert_Has (Op.I64_Extend_I32_S, "cast signed widen");
      Assert_Has (Op.I64_Extend_I32_U, "cast unsigned widen");
      Assert_Has (Op.I32_Wrap_I64, "cast i64 wrap");
      Assert_Has (Op.Spaceship_I32, "unsigned i32 spaceship");
      Assert_Has (Op.Spaceship_I64, "unsigned i64 spaceship");
      Assert_Has (Op.Unreachable, "cast narrow range trap");
      AUnit.Assertions.Assert
        (Has_Pair (Op.If_I32, Op.Unreachable),
         "full numeric: trap guarded by if");
      Assert_Has (Op.If_Result_I64, "i64 valued if");

      declare
         Locals        : constant Lovelace.Lir.Types.Parameter_Sequence :=
           Subroutines.Get_Locals (Modules.Get_Subroutine (Lir_Module, 1));
         Found_Scratch : Boolean := False;
      begin
         for Index in 1 .. Lovelace.Lir.Types.Length (Locals) loop
            declare
               Name : constant String :=
                 Ada.Strings.Unbounded.To_String
                   (Lovelace.Lir.Types.Element (Locals, Index).Name);
            begin
               if Name'Length >= 9
                 and then Name (Name'First .. Name'First + 8) = "cast.tmp."
               then
                  Found_Scratch := True;
                  exit;
               end if;
            end;
         end loop;
         AUnit.Assertions.Assert
           (Found_Scratch, "full numeric: scratch local appended");
      end;
   end Test_Full_Numeric_And_Cast;

   procedure Test_Identifier_Names (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Cafe_Name   : constant String :=
        "caf" & Support.To_Utf_8 (Wide_Wide_Character'Val (16#00E9#));
      Cafe_Source : constant String :=
        "program " & Cafe_Name & " is begin end.";
      At_Source   : constant String := "program @foo is begin end.";
      Cafe_Ast    : constant Ast.Module :=
        Support.Must_Parse (Cafe_Source, "unicode name");
      At_Ast      : constant Ast.Module :=
        Support.Must_Parse (At_Source, "@foo name");
      Cafe_Lir    : constant Modules.Module :=
        Support.Must_Generate (Cafe_Ast, "unicode name");
      At_Lir      : constant Modules.Module :=
        Support.Must_Generate (At_Ast, "@foo name");
   begin
      Assert_Entrypoint_Lir (Cafe_Lir, Cafe_Name, Cafe_Ast, "unicode name");
      Assert_Entrypoint_Lir (At_Lir, "@foo", At_Ast, "@foo name");
   end Test_Identifier_Names;

   procedure Test_If_Expression_Edges (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      package U renames Ada.Strings.Unbounded;
      Origin : constant Source.Source_Span :=
        (First => (Byte_Index => 1, Line => 1, Column => 1),
         Last  => (Byte_Index => 1, Line => 1, Column => 1));

      procedure Append_Local
        (Locals : in out Ast.Local_Sequence;
         Name   : String;
         Typ    : Types.Type_Expression);
      --  Append a typed local.

      function Assign_If
        (Target : String; Value : Ast.Expression) return Ast.Statement;
      --  Build Target := Value as a multi-capable assignment statement.

      function Bool_Lit (Lexeme : String) return Ast.Expression
      is (Ast.Make_Boolean_Literal (Lexeme, Origin, Source.Absent_Filename));

      procedure Generate_If_Assign
        (Locals    : Ast.Local_Sequence;
         Target    : String;
         Value     : Ast.Expression;
         Message   : String;
         Expect_Ok : Boolean);
      --  Lower Target := Value; Expect_Ok selects success vs Internal_Error.

      function Int_Lit (Lexeme : String) return Ast.Expression
      is (Ast.Make_Integer_Literal (Lexeme, Origin, Source.Absent_Filename));

      function Make_Module
        (Name : String; Subs : Ast.Subroutine_Sequence) return Ast.Module
      is (Ast.Create_Module
            (Name        => Name,
             Name_Span   => Origin,
             Filename    => Source.Absent_Filename,
             Span        => Origin,
             Kind        => Ast.Module_Unit,
             Usings      => Ast.Empty_Using_Sequence,
             Subroutines => Subs,
             Version     => ""));

      function Make_Sub (Run_Block : Ast.Block) return Ast.Subroutine
      is (Ast.Create_Subroutine
            (Name         => "Run",
             Module_Name  => "Host",
             Name_Span    => Origin,
             Filename     => Source.Absent_Filename,
             Span         => Origin,
             Flags        => Ast.Export_Flag,
             Return_Types => Ast.From_Single_Return (Types.Unit_Type),
             Parameters   => Ast.Empty_Parameter_Sequence,
             The_Body     => Ast.Make_Nested_Block_Statement (Run_Block),
             Native       => (Present => False)));

      function Name_Ref (Lexeme : String) return Ast.Expression
      is (Ast.Make_Name_Reference (Lexeme, Origin, Source.Absent_Filename));

      procedure Append_Local
        (Locals : in out Ast.Local_Sequence;
         Name   : String;
         Typ    : Types.Type_Expression) is
      begin
         Ast.Append
           (Locals,
            (Parameter_Name => U.To_Unbounded_String (Name),
             Name_Span      => Origin,
             Filename       => Source.Absent_Filename,
             Parameter_Type => Typ,
             Size           => (Present => False),
             Size_Group     => 0));
      end Append_Local;

      function Assign_If
        (Target : String; Value : Ast.Expression) return Ast.Statement
      is
         Targets : Ast.Assignment_Target_Sequence :=
           Ast.Empty_Assignment_Target_Sequence;
         Values  : Ast.Expression_Sequence := Ast.Empty_Expression_Sequence;
      begin
         Ast.Append
           (Targets,
            (Name      => U.To_Unbounded_String (Target),
             Name_Span => Origin,
             Filename  => Source.Absent_Filename,
             Index     => (Present => False)));
         Ast.Append (Values, Value);
         return
           Ast.Make_Assignment_Statement
             ((Targets => Targets, Values => Values));
      end Assign_If;

      procedure Generate_If_Assign
        (Locals    : Ast.Local_Sequence;
         Target    : String;
         Value     : Ast.Expression;
         Message   : String;
         Expect_Ok : Boolean)
      is
         Stmts     : Ast.Statement_Sequence := Ast.Empty_Body;
         Run_Block : Ast.Block;
         Subs      : Ast.Subroutine_Sequence := Ast.Empty_Subroutine_Sequence;
         Modu      : Ast.Module;
      begin
         Ast.Append (Stmts, Assign_If (Target, Value));
         Run_Block :=
           Ast.Create_Block
             (Usings     => Ast.Empty_Using_Sequence,
              Locals     => Locals,
              Statements => Stmts);
         Ast.Append (Subs, Make_Sub (Run_Block));
         Modu := Make_Module ("Host", Subs);
         case Expect_Ok is
            when True  =>
               declare
                  Lir    : constant Modules.Module :=
                    Support.Must_Generate (Modu, Message);
                  Instrs :
                    constant Lovelace.Lir.Instructions.Instruction_Sequence :=
                      Subroutines.Get_Instructions
                        (Modules.Get_Subroutine (Lir, 1));
                  Found  : Boolean := False;
               begin
                  for Index in 1 .. Lovelace.Lir.Instructions.Length (Instrs)
                  loop
                     declare
                        Op : constant Lovelace.Lir.Opcodes.Opcode :=
                          Lovelace.Lir.Instructions.Element (Instrs, Index)
                            .Operation;
                     begin
                        if Op = Lovelace.Lir.Opcodes.If_Result_F32
                          or else Op = Lovelace.Lir.Opcodes.If_Result_F64
                        then
                           Found := True;
                        end if;
                     end;
                  end loop;
                  AUnit.Assertions.Assert
                    (Found, Message & ": float if_result");
               end;

            when False =>
               declare
                  Error : constant Ir_Gen.Ir_Generator_Error :=
                    Support.Must_Fail_Generate (Modu, Message);
               begin
                  AUnit.Assertions.Assert
                    (Error.Code = Ir_Gen.Internal_Error, Message & ": code");
               end;
         end case;
      end Generate_If_Assign;

      Locals_Bad  : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
      Locals_F32  : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
      Locals_F64  : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
      Locals_Miss : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
   begin
      Append_Local (Locals_F32, "F", Types.Boolean_Type);
      Append_Local (Locals_F32, "A", Types.Float_Type (Types.Bits_32));
      Append_Local (Locals_F32, "B", Types.Float_Type (Types.Bits_32));
      Generate_If_Assign
        (Locals_F32,
         "A",
         Ast.Make_If_Expression
           (Name_Ref ("F"),
            Name_Ref ("A"),
            Ast.Empty_Elsif_Expression_Sequence,
            Name_Ref ("B")),
         "if-expr f32",
         True);

      Append_Local (Locals_F64, "F", Types.Boolean_Type);
      Append_Local (Locals_F64, "A", Types.Float_Type (Types.Bits_64));
      Append_Local (Locals_F64, "B", Types.Float_Type (Types.Bits_64));
      Generate_If_Assign
        (Locals_F64,
         "A",
         Ast.Make_If_Expression
           (Name_Ref ("F"),
            Name_Ref ("A"),
            Ast.Empty_Elsif_Expression_Sequence,
            Name_Ref ("B")),
         "if-expr f64",
         True);

      Append_Local
        (Locals_Bad, "X", Types.Integer_Type (Types.Signed, Types.Bits_32));
      Generate_If_Assign
        (Locals_Bad,
         "X",
         Ast.Make_If_Expression
           (Bool_Lit ("true"),
            Int_Lit ("1"),
            Ast.Empty_Elsif_Expression_Sequence,
            Bool_Lit ("false")),
         "if-expr join fail",
         False);
      declare
         Bad_Elsifs : Ast.Elsif_Expression_Sequence :=
           Ast.Empty_Elsif_Expression_Sequence;
      begin
         Ast.Append (Bad_Elsifs, Bool_Lit ("true"), Bool_Lit ("false"));
         Generate_If_Assign
           (Locals_Bad,
            "X",
            Ast.Make_If_Expression
              (Bool_Lit ("true"), Int_Lit ("1"), Bad_Elsifs, Int_Lit ("2")),
            "if-expr elsif join fail",
            False);
      end;

      Append_Local
        (Locals_Miss, "X", Types.Integer_Type (Types.Signed, Types.Bits_32));
      Generate_If_Assign
        (Locals_Miss,
         "X",
         Ast.Make_If_Expression
           (Name_Ref ("Missing"),
            Int_Lit ("1"),
            Ast.Empty_Elsif_Expression_Sequence,
            Int_Lit ("2")),
         "if-expr missing cond local",
         False);
      Generate_If_Assign
        (Locals_Miss,
         "X",
         Ast.Make_If_Expression
           (Bool_Lit ("true"),
            Name_Ref ("Missing"),
            Ast.Empty_Elsif_Expression_Sequence,
            Int_Lit ("2")),
         "if-expr missing then local",
         False);
      Generate_If_Assign
        (Locals_Miss,
         "X",
         Ast.Make_If_Expression
           (Bool_Lit ("true"),
            Int_Lit ("1"),
            Ast.Empty_Elsif_Expression_Sequence,
            Name_Ref ("Missing")),
         "if-expr missing else local",
         False);
      declare
         Miss_Elsifs : Ast.Elsif_Expression_Sequence :=
           Ast.Empty_Elsif_Expression_Sequence;
      begin
         Ast.Append (Miss_Elsifs, Name_Ref ("Missing"), Int_Lit ("2"));
         Generate_If_Assign
           (Locals_Miss,
            "X",
            Ast.Make_If_Expression
              (Bool_Lit ("true"), Int_Lit ("1"), Miss_Elsifs, Int_Lit ("3")),
            "if-expr missing elsif cond",
            False);
         Miss_Elsifs := Ast.Empty_Elsif_Expression_Sequence;
         Ast.Append (Miss_Elsifs, Bool_Lit ("true"), Name_Ref ("Missing"));
         Generate_If_Assign
           (Locals_Miss,
            "X",
            Ast.Make_If_Expression
              (Bool_Lit ("true"), Int_Lit ("1"), Miss_Elsifs, Int_Lit ("3")),
            "if-expr missing elsif then",
            False);
         Miss_Elsifs := Ast.Empty_Elsif_Expression_Sequence;
         Ast.Append (Miss_Elsifs, Bool_Lit ("true"), Int_Lit ("2"));
         Generate_If_Assign
           (Locals_Miss,
            "X",
            Ast.Make_If_Expression
              (Bool_Lit ("true"),
               Int_Lit ("1"),
               Miss_Elsifs,
               Name_Ref ("Missing")),
            "if-expr missing elsif else",
            False);
      end;
   end Test_If_Expression_Edges;

   procedure Test_If_Expressions (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      Simple_Source : constant String :=
        "module Simple is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true;"
        & ASCII.LF
        & "   X := if F then 1 else 2;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Chain_Source  : constant String :=
        "module Chain is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true;"
        & ASCII.LF
        & "   X := if F then 1 elsif false then 2 elsif true then 3 else 4;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Bool_Source   : constant String :=
        "module BoolIf is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true;"
        & ASCII.LF
        & "   F := if F then true else false;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Simple_Ast    : constant Ast.Module :=
        Support.Must_Parse (Simple_Source, "if-expr simple");
      Simple_Lir    : constant Modules.Module :=
        Support.Must_Generate (Simple_Ast, "if-expr simple");
      Simple_Body   :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions
            (Modules.Get_Subroutine (Simple_Lir, 1));
      Chain_Ast     : constant Ast.Module :=
        Support.Must_Parse (Chain_Source, "if-expr chain");
      Chain_Lir     : constant Modules.Module :=
        Support.Must_Generate (Chain_Ast, "if-expr chain");
      Chain_Body    :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Chain_Lir, 1));
      Bool_Ast      : constant Ast.Module :=
        Support.Must_Parse (Bool_Source, "if-expr bool");
      Bool_Lir      : constant Modules.Module :=
        Support.Must_Generate (Bool_Ast, "if-expr bool");
      Bool_Body     :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Bool_Lir, 1));

      procedure Assert_Bool
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert Bool_Body instruction Index has opcode Expected.

      procedure Assert_Chain
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert Chain_Body instruction Index has opcode Expected.

      procedure Assert_Simple
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert Simple_Body instruction Index has opcode Expected.

      procedure Assert_Bool
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String) is
      begin
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Bool_Body, Index).Operation
            = Expected,
            Message);
      end Assert_Bool;

      procedure Assert_Chain
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String) is
      begin
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Chain_Body, Index).Operation
            = Expected,
            Message);
      end Assert_Chain;

      procedure Assert_Simple
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String) is
      begin
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Simple_Body, Index).Operation
            = Expected,
            Message);
      end Assert_Simple;

   begin
      --  F := true; X := if F then 1 else 2
      Assert_Simple (3, Lovelace.Lir.Opcodes.Local_Get, "simple: get F");
      Assert_Simple
        (4, Lovelace.Lir.Opcodes.If_Result_I32, "simple: if_result");
      Assert_Simple (5, Lovelace.Lir.Opcodes.Constant_I32, "simple: then 1");
      Assert_Simple
        (6, Lovelace.Lir.Opcodes.Else_Result, "simple: else_result");
      Assert_Simple (7, Lovelace.Lir.Opcodes.Constant_I32, "simple: else 2");
      Assert_Simple (8, Lovelace.Lir.Opcodes.End_If_Result, "simple: end");
      Assert_Simple (9, Lovelace.Lir.Opcodes.Local_Set, "simple: set X");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Simple_Body) = 9,
         "simple: nine instructions");

      --  X := if F then 1 elsif false then 2 elsif true then 3 else 4
      Assert_Chain (3, Lovelace.Lir.Opcodes.Local_Get, "chain: get F");
      Assert_Chain (4, Lovelace.Lir.Opcodes.If_Result_I32, "chain: outer if");
      Assert_Chain (5, Lovelace.Lir.Opcodes.Constant_I32, "chain: then 1");
      Assert_Chain (6, Lovelace.Lir.Opcodes.Else_Result, "chain: outer else");
      Assert_Chain
        (7, Lovelace.Lir.Opcodes.Constant_I32, "chain: elsif1 cond");
      Assert_Chain (8, Lovelace.Lir.Opcodes.If_Result_I32, "chain: mid if");
      Assert_Chain
        (9, Lovelace.Lir.Opcodes.Constant_I32, "chain: elsif1 then");
      Assert_Chain (10, Lovelace.Lir.Opcodes.Else_Result, "chain: mid else");
      Assert_Chain
        (11, Lovelace.Lir.Opcodes.Constant_I32, "chain: elsif2 cond");
      Assert_Chain (12, Lovelace.Lir.Opcodes.If_Result_I32, "chain: inner if");
      Assert_Chain
        (13, Lovelace.Lir.Opcodes.Constant_I32, "chain: elsif2 then");
      Assert_Chain (14, Lovelace.Lir.Opcodes.Else_Result, "chain: inner else");
      Assert_Chain
        (15, Lovelace.Lir.Opcodes.Constant_I32, "chain: final else");
      Assert_Chain
        (16, Lovelace.Lir.Opcodes.End_If_Result, "chain: inner end");
      Assert_Chain (17, Lovelace.Lir.Opcodes.End_If_Result, "chain: mid end");
      Assert_Chain
        (18, Lovelace.Lir.Opcodes.End_If_Result, "chain: outer end");
      Assert_Chain (19, Lovelace.Lir.Opcodes.Local_Set, "chain: set X");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Chain_Body) = 19,
         "chain: nineteen instructions");

      --  boolean arms still select If_Result_I32
      Assert_Bool (3, Lovelace.Lir.Opcodes.Local_Get, "bool: get F");
      Assert_Bool (4, Lovelace.Lir.Opcodes.If_Result_I32, "bool: if_result");
      Assert_Bool (5, Lovelace.Lir.Opcodes.Constant_I32, "bool: then true");
      Assert_Bool (6, Lovelace.Lir.Opcodes.Else_Result, "bool: else_result");
      Assert_Bool (7, Lovelace.Lir.Opcodes.Constant_I32, "bool: else false");
      Assert_Bool (8, Lovelace.Lir.Opcodes.End_If_Result, "bool: end");
      Assert_Bool (9, Lovelace.Lir.Opcodes.Local_Set, "bool: set F");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Bool_Body) = 9,
         "bool: nine instructions");
   end Test_If_Expressions;

   procedure Test_If_Statements (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      Chain_Source : constant String :=
        "module Ifs is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true;"
        & ASCII.LF
        & "   if F then"
        & ASCII.LF
        & "      X := 1;"
        & ASCII.LF
        & "   elsif false then"
        & ASCII.LF
        & "      X := 2;"
        & ASCII.LF
        & "   else"
        & ASCII.LF
        & "      X := 3;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Solo_Source  : constant String :=
        "module Solo is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true;"
        & ASCII.LF
        & "   if F then"
        & ASCII.LF
        & "      X := 1;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Else_Source  : constant String :=
        "module ElseOnly is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true;"
        & ASCII.LF
        & "   if F then"
        & ASCII.LF
        & "      X := 1;"
        & ASCII.LF
        & "   else"
        & ASCII.LF
        & "      X := 2;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Elsif_Source : constant String :=
        "module ElsifOnly is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true;"
        & ASCII.LF
        & "   if F then"
        & ASCII.LF
        & "      X := 1;"
        & ASCII.LF
        & "   elsif false then"
        & ASCII.LF
        & "      X := 2;"
        & ASCII.LF
        & "   elsif true then"
        & ASCII.LF
        & "      X := 3;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Chain_Ast    : constant Ast.Module :=
        Support.Must_Parse (Chain_Source, "if chain");
      Chain_Lir    : constant Modules.Module :=
        Support.Must_Generate (Chain_Ast, "if chain");
      Chain_Body   : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Chain_Lir, 1));
      Solo_Ast     : constant Ast.Module :=
        Support.Must_Parse (Solo_Source, "if solo");
      Solo_Lir     : constant Modules.Module :=
        Support.Must_Generate (Solo_Ast, "if solo");
      Solo_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Solo_Lir, 1));
      Else_Ast     : constant Ast.Module :=
        Support.Must_Parse (Else_Source, "if else only");
      Else_Lir     : constant Modules.Module :=
        Support.Must_Generate (Else_Ast, "if else only");
      Else_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Else_Lir, 1));
      Elsif_Ast    : constant Ast.Module :=
        Support.Must_Parse (Elsif_Source, "if elsif only");
      Elsif_Lir    : constant Modules.Module :=
        Support.Must_Generate (Elsif_Ast, "if elsif only");
      Elsif_Body   : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Elsif_Lir, 1));

      procedure Assert_Chain
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert Chain_Body instruction Index has opcode Expected.

      procedure Assert_Else
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert Else_Body instruction Index has opcode Expected.

      procedure Assert_Elsif
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert Elsif_Body instruction Index has opcode Expected.

      procedure Assert_Solo
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert Solo_Body instruction Index has opcode Expected.

      procedure Assert_Chain
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String) is
      begin
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Chain_Body, Index).Operation
            = Expected,
            Message);
      end Assert_Chain;

      procedure Assert_Else
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String) is
      begin
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Else_Body, Index).Operation
            = Expected,
            Message);
      end Assert_Else;

      procedure Assert_Elsif
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String) is
      begin
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Elsif_Body, Index).Operation
            = Expected,
            Message);
      end Assert_Elsif;
      procedure Assert_Solo
        (Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String) is
      begin
         AUnit.Assertions.Assert
           (Lovelace.Lir.Instructions.Element (Solo_Body, Index).Operation
            = Expected,
            Message);
      end Assert_Solo;

   begin
      --  F := true; then if F then X:=1 elsif false then X:=2 else X:=3
      Assert_Chain (3, Lovelace.Lir.Opcodes.Local_Get, "chain: get F");
      Assert_Chain (4, Lovelace.Lir.Opcodes.If_I32, "chain: outer if");
      Assert_Chain (7, Lovelace.Lir.Opcodes.Else_Branch, "chain: outer else");
      Assert_Chain (8, Lovelace.Lir.Opcodes.Constant_I32, "chain: elsif cond");
      Assert_Chain (9, Lovelace.Lir.Opcodes.If_I32, "chain: nested if");
      Assert_Chain
        (12, Lovelace.Lir.Opcodes.Else_Branch, "chain: nested else");
      Assert_Chain (15, Lovelace.Lir.Opcodes.End_If, "chain: nested end");
      Assert_Chain (16, Lovelace.Lir.Opcodes.End_If, "chain: outer end");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Chain_Body) = 16,
         "chain: sixteen instructions");

      --  if without else: get; If_I32; const; set; End_If (after F := true)
      Assert_Solo (3, Lovelace.Lir.Opcodes.Local_Get, "solo: get F");
      Assert_Solo (4, Lovelace.Lir.Opcodes.If_I32, "solo: if");
      Assert_Solo (7, Lovelace.Lir.Opcodes.End_If, "solo: end");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Solo_Body) = 7,
         "solo: seven instructions");

      --  if/else only (no elsif): else arm is a direct statement, not a nested if
      Assert_Else (4, Lovelace.Lir.Opcodes.If_I32, "else-only: if");
      Assert_Else (7, Lovelace.Lir.Opcodes.Else_Branch, "else-only: else");
      Assert_Else (10, Lovelace.Lir.Opcodes.End_If, "else-only: end");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Else_Body) = 10,
         "else-only: ten instructions");

      --  if/elsif/elsif without else: last elsif has no Else_Branch
      Assert_Elsif (4, Lovelace.Lir.Opcodes.If_I32, "elsif-only: outer if");
      Assert_Elsif
        (7, Lovelace.Lir.Opcodes.Else_Branch, "elsif-only: outer else");
      Assert_Elsif (9, Lovelace.Lir.Opcodes.If_I32, "elsif-only: mid if");
      Assert_Elsif
        (12, Lovelace.Lir.Opcodes.Else_Branch, "elsif-only: mid else");
      Assert_Elsif (14, Lovelace.Lir.Opcodes.If_I32, "elsif-only: last if");
      Assert_Elsif (17, Lovelace.Lir.Opcodes.End_If, "elsif-only: last end");
      Assert_Elsif (18, Lovelace.Lir.Opcodes.End_If, "elsif-only: mid end");
      Assert_Elsif (19, Lovelace.Lir.Opcodes.End_If, "elsif-only: outer end");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Elsif_Body) = 19,
         "elsif-only: nineteen instructions");
   end Test_If_Statements;

   procedure Test_Immutable_Parameter_Abi (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module M is"
        & " procedure Scalar(P : integer) is begin end;"
        & " procedure Imm_Scalar(P : immutable integer) is begin end;"
        & " procedure Arr(A : array<integer>) is begin end;"
        & " procedure Imm_Arr(A : immutable array<integer>) is begin end;"
        & " procedure Flag(F : boolean) is begin end;"
        & " procedure Imm_Flag(F : immutable boolean) is begin end;"
        & " procedure Real(X : float) is begin end;"
        & " procedure Imm_Real(X : immutable float) is begin end;"
        & " procedure Sink(A : array<integer>) is begin end;"
        & " procedure Sink(A : immutable array<integer>) is begin end;"
        & " procedure Run() is declare A : array<integer>[1]; begin"
        & " A[0] := 1; M.Sink(A); end;"
        & " procedure Run_Imm(A : immutable array<integer>) is begin"
        & " M.Sink(A); end;"
        & " end.";
      Ast_Module  : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "immutable parameter ABI");
      Lir_Module  : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "immutable parameter ABI");

      function First_Call_Target
        (Subroutine_Index : Positive) return Interfaces.Unsigned_32;
      --  Target_Index of the first Call in Subroutine_Index.

      function Param_Type
        (Subroutine_Index : Positive) return Lovelace.Lir.Types.Value_Type;
      --  First LIR parameter type of Subroutine_Index.

      function First_Call_Target
        (Subroutine_Index : Positive) return Interfaces.Unsigned_32
      is
         Body_Ops : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
           Subroutines.Get_Instructions
             (Modules.Get_Subroutine (Lir_Module, Subroutine_Index));
      begin
         for Index in 1 .. Lovelace.Lir.Instructions.Length (Body_Ops) loop
            declare
               Item : constant Lovelace.Lir.Instructions.Instruction :=
                 Lovelace.Lir.Instructions.Element (Body_Ops, Index);
            begin
               if Item.Operation = Lovelace.Lir.Opcodes.Call then
                  return Item.Target_Index;
               end if;
            end;
         end loop;
         return 0;
      end First_Call_Target;

      function Param_Type
        (Subroutine_Index : Positive) return Lovelace.Lir.Types.Value_Type
      is
         The_Signature : constant Subroutines.Signature :=
           Subroutines.Get_Signature
             (Modules.Get_Subroutine (Lir_Module, Subroutine_Index));
         Parameters    : constant Lovelace.Lir.Types.Parameter_Sequence :=
           The_Signature.Parameters;
         The_Parameter : constant Lovelace.Lir.Types.Parameter :=
           Lovelace.Lir.Types.Element (Parameters, 1);
      begin
         return The_Parameter.The_Type;
      end Param_Type;
   begin
      AUnit.Assertions.Assert
        (Modules.Subroutine_Count (Lir_Module) = 12,
         "immutable ABI: twelve subroutines");
      AUnit.Assertions.Assert
        (Param_Type (1) = Lovelace.Lir.Types.I32, "scalar integer is I32");
      AUnit.Assertions.Assert
        (Param_Type (2) = Lovelace.Lir.Types.I32,
         "immutable integer stays I32");
      AUnit.Assertions.Assert
        (Param_Type (3) = Lovelace.Lir.Types.I64, "array parameter is I64");
      AUnit.Assertions.Assert
        (Param_Type (4) = Lovelace.Lir.Types.I64,
         "immutable array stays I64");
      AUnit.Assertions.Assert
        (Param_Type (5) = Lovelace.Lir.Types.I32, "boolean parameter is I32");
      AUnit.Assertions.Assert
        (Param_Type (6) = Lovelace.Lir.Types.I32,
         "immutable boolean stays I32");
      AUnit.Assertions.Assert
        (Param_Type (7) = Lovelace.Lir.Types.F32, "float parameter is F32");
      AUnit.Assertions.Assert
        (Param_Type (8) = Lovelace.Lir.Types.F32,
         "immutable float stays F32");
      AUnit.Assertions.Assert
        (Param_Type (9) = Param_Type (10),
         "immutable overload keeps the same LIR parameter type");
      AUnit.Assertions.Assert
        (First_Call_Target (11) = 9,
         "mutable actual calls the mutable Sink overload");
      AUnit.Assertions.Assert
        (First_Call_Target (12) = 10,
         "immutable actual calls the immutable Sink overload");
   end Test_Immutable_Parameter_Abi;

   procedure Test_Import_Dependencies (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Program_Source : constant String :=
        "using std.io;"
        & ASCII.LF
        & "using Other;"
        & ASCII.LF
        & "program Hello is"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "end.";
      Module_Source  : constant String :=
        "using Lib.A;" & ASCII.LF & "module Host is end.";
      Empty_Source   : constant String := "program EmptyImports is begin end.";
      Nested_Source  : constant String :=
        "program NestedUsing is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true;"
        & ASCII.LF
        & "   if F then"
        & ASCII.LF
        & "      using Then.Arm;"
        & ASCII.LF
        & "      begin"
        & ASCII.LF
        & "      end;"
        & ASCII.LF
        & "   else"
        & ASCII.LF
        & "      using Else.Arm;"
        & ASCII.LF
        & "      begin"
        & ASCII.LF
        & "      end;"
        & ASCII.LF
        & "end.";
      Program_Ast    : constant Ast.Module :=
        Support.Must_Parse (Program_Source, "program imports");
      Module_Ast     : constant Ast.Module :=
        Support.Must_Parse (Module_Source, "module imports");
      Empty_Ast      : constant Ast.Module :=
        Support.Must_Parse (Empty_Source, "empty imports");
      Nested_Ast     : constant Ast.Module :=
        Support.Must_Parse (Nested_Source, "nested using deps");
      Program_Lir    : constant Modules.Module :=
        Support.Must_Generate (Program_Ast, "program imports");
      Module_Lir     : constant Modules.Module :=
        Support.Must_Generate (Module_Ast, "module imports");
      Empty_Lir      : constant Modules.Module :=
        Support.Must_Generate (Empty_Ast, "empty imports");
      Nested_Lir     : constant Modules.Module :=
        Support.Must_Generate (Nested_Ast, "nested using deps");
   begin
      AUnit.Assertions.Assert
        (Modules.Dependency_Count (Program_Lir) = 2, "program imports: count");
      AUnit.Assertions.Assert
        (Modules.Dependency_Name (Program_Lir, 1) = "std.io",
         "program imports: first");
      AUnit.Assertions.Assert
        (Modules.Dependency_Name (Program_Lir, 2) = "Other",
         "program imports: second");
      AUnit.Assertions.Assert
        (Modules.Subroutine_Count (Program_Lir) = 1,
         "program imports: entrypoint");

      AUnit.Assertions.Assert
        (Modules.Dependency_Count (Module_Lir) = 1, "module imports: count");
      AUnit.Assertions.Assert
        (Modules.Dependency_Name (Module_Lir, 1) = "Lib.A",
         "module imports: first");
      AUnit.Assertions.Assert
        (Modules.Subroutine_Count (Module_Lir) = 0, "module imports: no subs");

      AUnit.Assertions.Assert
        (Modules.Dependency_Count (Empty_Lir) = 0, "empty imports: count");

      AUnit.Assertions.Assert
        (Modules.Dependency_Count (Nested_Lir) = 2, "if-arm using: count");
      AUnit.Assertions.Assert
        (Modules.Dependency_Name (Nested_Lir, 1) = "Then.Arm",
         "if-arm using: then");
      AUnit.Assertions.Assert
        (Modules.Dependency_Name (Nested_Lir, 2) = "Else.Arm",
         "if-arm using: else");
   end Test_Import_Dependencies;

   procedure Test_Internal_Edges (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      package U renames Ada.Strings.Unbounded;
      Origin : constant Source.Source_Span :=
        (First => (Byte_Index => 1, Line => 1, Column => 1),
         Last  => (Byte_Index => 1, Line => 1, Column => 1));

      function Make_Module
        (Name    : String;
         Subs    : Ast.Subroutine_Sequence;
         Usings  : Ast.Using_Sequence := Ast.Empty_Using_Sequence;
         Version : String := "") return Ast.Module;
      --  Build a module AST node for edge-case IR generation.

      function Make_Sub
        (Name        : String;
         Module_Name : String;
         Flags       : Ast.Subroutine_Flags;
         Parameters  : Ast.Parameter_Sequence := Ast.Empty_Parameter_Sequence;
         Sub_Body    : Ast.Block := Ast.Empty_Block;
         Native      : Ast.Native_Binding_Option := (Present => False))
         return Ast.Subroutine;
      --  Build a subroutine AST node for edge-case IR generation.

      function Make_Module
        (Name    : String;
         Subs    : Ast.Subroutine_Sequence;
         Usings  : Ast.Using_Sequence := Ast.Empty_Using_Sequence;
         Version : String := "") return Ast.Module is
      begin
         return
           Ast.Create_Module
             (Name        => Name,
              Name_Span   => Origin,
              Filename    => Source.Absent_Filename,
              Span        => Origin,
              Kind        => Ast.Module_Unit,
              Usings      => Usings,
              Subroutines => Subs,
              Version     => Version);
      end Make_Module;

      function Make_Sub
        (Name        : String;
         Module_Name : String;
         Flags       : Ast.Subroutine_Flags;
         Parameters  : Ast.Parameter_Sequence := Ast.Empty_Parameter_Sequence;
         Sub_Body    : Ast.Block := Ast.Empty_Block;
         Native      : Ast.Native_Binding_Option := (Present => False))
         return Ast.Subroutine is
      begin
         return
           Ast.Create_Subroutine
             (Name         => Name,
              Module_Name  => Module_Name,
              Name_Span    => Origin,
              Filename     => Source.Absent_Filename,
              Span         => Origin,
              Flags        => Flags,
              Return_Types => Ast.From_Single_Return (Types.Unit_Type),
              Parameters   => Parameters,
              The_Body     => Ast.Make_Nested_Block_Statement (Sub_Body),
              Native       => Native);
      end Make_Sub;
   begin
      --  Empty compilation set.
      declare
         Empty_Units : Unit_Graph.Compilation_Set;
         Result      : constant Ir_Gen.Generate_Result :=
           Ir_Gen.Generate (Empty_Units);
      begin
         AUnit.Assertions.Assert (not Result.Ok, "empty units: fail");
         AUnit.Assertions.Assert
           (Result.Error.Code = Ir_Gen.Internal_Error, "empty units: code");
      end;

      --  Version attribute on Generate (single-module wrapper).
      declare
         Versioned : constant Ast.Module :=
           Support.Must_Parse
             ("@version(""1.2.3"") module V is end.", "versioned");
         Lir       : constant Modules.Module :=
           Support.Must_Generate (Versioned, "versioned");
      begin
         AUnit.Assertions.Assert
           (Modules.Module_Version (Lir) = "1.2.3", "version attribute");
      end;

      --  Duplicate usings collapse to one dependency (Seen hit).
      declare
         Usings : Ast.Using_Sequence := Ast.Empty_Using_Sequence;
         Subs   : Ast.Subroutine_Sequence := Ast.Empty_Subroutine_Sequence;
         Dup    : Ast.Module;
         Lir    : Modules.Module;
      begin
         Ast.Append
           (Usings,
            (Module_Name => U.To_Unbounded_String ("Lib"),
             Name_Span   => Origin,
             Filename    => Source.Absent_Filename));
         Ast.Append
           (Usings,
            (Module_Name => U.To_Unbounded_String ("Lib"),
             Name_Span   => Origin,
             Filename    => Source.Absent_Filename));
         Ast.Append (Subs, Make_Sub ("Run", "Host", Ast.Export_Flag));
         Dup := Make_Module ("Host", Subs, Usings);
         Lir := Support.Must_Generate (Dup, "dup usings");
         AUnit.Assertions.Assert
           (Modules.Dependency_Count (Lir) = 1, "dup usings: one dep");
      end;

      --  Both @intrinsic and @native flags.
      declare
         Subs  : Ast.Subroutine_Sequence := Ast.Empty_Subroutine_Sequence;
         Both  : Ast.Module;
         Error : Ir_Gen.Ir_Generator_Error;
      begin
         Ast.Append
           (Subs,
            Make_Sub
              ("Print",
               "Lib",
               Ast.Export_Flag or Ast.Intrinsic_Flag or Ast.Native_Flag,
               Native =>
                 (Present => True,
                  Value   =>
                    (Library       => U.To_Unbounded_String ("lib"),
                     Function_Name => U.To_Unbounded_String ("fn")))));
         Both := Make_Module ("Lib", Subs);
         Error := Support.Must_Fail_Generate (Both, "both flags");
         AUnit.Assertions.Assert
           (Error.Code = Ir_Gen.Internal_Error, "both flags: code");
      end;

      --  Native flag without a binding payload.
      declare
         Subs  : Ast.Subroutine_Sequence := Ast.Empty_Subroutine_Sequence;
         Bad   : Ast.Module;
         Error : Ir_Gen.Ir_Generator_Error;
      begin
         Ast.Append
           (Subs,
            Make_Sub ("Print", "Lib", Ast.Export_Flag or Ast.Native_Flag));
         Bad := Make_Module ("Lib", Subs);
         Error := Support.Must_Fail_Generate (Bad, "native flag no binding");
         AUnit.Assertions.Assert
           (Error.Code = Ir_Gen.Internal_Error,
            "native flag no binding: code");
      end;

      --  Intrinsic flag with a native binding payload.
      declare
         Subs  : Ast.Subroutine_Sequence := Ast.Empty_Subroutine_Sequence;
         Bad   : Ast.Module;
         Error : Ir_Gen.Ir_Generator_Error;
      begin
         Ast.Append
           (Subs,
            Make_Sub
              ("Print",
               "std.io",
               Ast.Export_Flag or Ast.Intrinsic_Flag,
               Native =>
                 (Present => True,
                  Value   =>
                    (Library       => U.To_Unbounded_String ("lib"),
                     Function_Name => U.To_Unbounded_String ("fn")))));
         Bad := Make_Module ("std.io", Subs);
         Error := Support.Must_Fail_Generate (Bad, "intrinsic with native");
         AUnit.Assertions.Assert
           (Error.Code = Ir_Gen.Internal_Error, "intrinsic with native: code");
      end;

      --  Native binding Present without Native_Flag (source path rejects it).
      declare
         Subs  : Ast.Subroutine_Sequence := Ast.Empty_Subroutine_Sequence;
         Bad   : Ast.Module;
         Error : Ir_Gen.Ir_Generator_Error;
      begin
         Ast.Append
           (Subs,
            Make_Sub
              ("Print",
               "Lib",
               Ast.Export_Flag,
               Native =>
                 (Present => True,
                  Value   =>
                    (Library       => U.To_Unbounded_String ("lib"),
                     Function_Name => U.To_Unbounded_String ("fn")))));
         Bad := Make_Module ("Lib", Subs);
         Error := Support.Must_Fail_Generate (Bad, "binding without flag");
         AUnit.Assertions.Assert
           (Error.Code = Ir_Gen.Internal_Error, "binding without flag: code");
      end;

      --  Split_Callee edges and arity / Find_Local misses via hand-built call bodies.
      declare
         Int_Param : Ast.Parameter_Sequence := Ast.Empty_Parameter_Sequence;
         Args      : Ast.Expression_Sequence := Ast.Empty_Expression_Sequence;
         Stmts     : Ast.Statement_Sequence := Ast.Empty_Body;
         Locals    : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
         Run_Block : Ast.Block;
         Run_Subs  : Ast.Subroutine_Sequence := Ast.Empty_Subroutine_Sequence;
         Host      : Ast.Module;

         procedure Assert_Call_Fails (Callee : String; Message : String);
         --  Require Generate to fail for a call to Callee.

         procedure Assert_Call_Fails (Callee : String; Message : String) is
            Call_Args  : Ast.Expression_Sequence :=
              Ast.Empty_Expression_Sequence;
            Call_Stmts : Ast.Statement_Sequence := Ast.Empty_Body;
            Call_Body  : Ast.Block;
            Call_Subs  : Ast.Subroutine_Sequence :=
              Ast.Empty_Subroutine_Sequence;
            Call_Mod   : Ast.Module;
            Error      : Ir_Gen.Ir_Generator_Error;
         begin
            Ast.Append
              (Call_Args,
               (Kind     => Ast.Integer_Literal,
                Lexeme   => U.To_Unbounded_String ("1"),
                Span     => Origin,
                Filename => Source.Absent_Filename,
                others   => <>));
            Ast.Append
              (Call_Stmts,
               Ast.Make_Call_Statement
                 ((Callee_Name => U.To_Unbounded_String (Callee),
                   Name_Span   => Origin,
                   Filename    => Source.Absent_Filename,
                   Arguments   => Call_Args)));
            Call_Body :=
              Ast.Create_Block
                (Usings     => Ast.Empty_Using_Sequence,
                 Locals     => Ast.Empty_Local_Sequence,
                 Statements => Call_Stmts);
            Ast.Append
              (Call_Subs,
               Make_Sub ("Sink", "Host", Ast.Export_Flag, Int_Param));
            Ast.Append
              (Call_Subs,
               Make_Sub
                 ("Run", "Host", Ast.Export_Flag, Sub_Body => Call_Body));
            Call_Mod := Make_Module ("Host", Call_Subs);
            Error := Support.Must_Fail_Generate (Call_Mod, Message);
            AUnit.Assertions.Assert
              (Error.Code = Ir_Gen.Internal_Error, Message & ": code");
         end Assert_Call_Fails;
      begin
         Ast.Append
           (Int_Param,
            (Parameter_Name => U.To_Unbounded_String ("Value"),
             Name_Span      => Origin,
             Filename       => Source.Absent_Filename,
             Parameter_Type =>
               Types.Integer_Type (Types.Signed, Types.Bits_32),
             Immutable      => False));

         Assert_Call_Fails ("NoDot", "split no dot");
         Assert_Call_Fails (".Sink", "split leading dot");
         Assert_Call_Fails ("Host.", "split trailing dot");

         --  Arity mismatch: Sink expects one formal, call passes none.
         declare
            Call_Stmts : Ast.Statement_Sequence := Ast.Empty_Body;
            Call_Body  : Ast.Block;
            Call_Subs  : Ast.Subroutine_Sequence :=
              Ast.Empty_Subroutine_Sequence;
            Call_Mod   : Ast.Module;
            Error      : Ir_Gen.Ir_Generator_Error;
         begin
            Ast.Append
              (Call_Stmts,
               Ast.Make_Call_Statement
                 ((Callee_Name => U.To_Unbounded_String ("Host.Sink"),
                   Name_Span   => Origin,
                   Filename    => Source.Absent_Filename,
                   Arguments   => Ast.Empty_Expression_Sequence)));
            Call_Body :=
              Ast.Create_Block
                (Usings     => Ast.Empty_Using_Sequence,
                 Locals     => Ast.Empty_Local_Sequence,
                 Statements => Call_Stmts);
            Ast.Append
              (Call_Subs,
               Make_Sub ("Sink", "Host", Ast.Export_Flag, Int_Param));
            Ast.Append
              (Call_Subs,
               Make_Sub
                 ("Run", "Host", Ast.Export_Flag, Sub_Body => Call_Body));
            Call_Mod := Make_Module ("Host", Call_Subs);
            Error := Support.Must_Fail_Generate (Call_Mod, "arity mismatch");
            AUnit.Assertions.Assert
              (Error.Code = Ir_Gen.Internal_Error, "arity mismatch: code");
         end;

         --  Find_Local miss on assignment target and on name-reference expression.
         Ast.Append
           (Locals,
            (Parameter_Name => U.To_Unbounded_String ("X"),
             Name_Span      => Origin,
             Filename       => Source.Absent_Filename,
             Parameter_Type =>
               Types.Integer_Type (Types.Signed, Types.Bits_32),
             Size           => (Present => False),
             Size_Group     => 0));
         declare
            Missing_Targets : Ast.Assignment_Target_Sequence :=
              Ast.Empty_Assignment_Target_Sequence;
            Missing_Values  : Ast.Expression_Sequence :=
              Ast.Empty_Expression_Sequence;
         begin
            Ast.Append
              (Missing_Targets,
               (Name      => U.To_Unbounded_String ("Missing"),
                Name_Span => Origin,
                Filename  => Source.Absent_Filename,
                Index     => (Present => False)));
            Ast.Append
              (Missing_Values,
               (Kind     => Ast.Integer_Literal,
                Lexeme   => U.To_Unbounded_String ("1"),
                Span     => Origin,
                Filename => Source.Absent_Filename,
                others   => <>));
            Ast.Append
              (Stmts,
               Ast.Make_Assignment_Statement
                 ((Targets => Missing_Targets, Values => Missing_Values)));
         end;
         Run_Block :=
           Ast.Create_Block
             (Usings     => Ast.Empty_Using_Sequence,
              Locals     => Locals,
              Statements => Stmts);
         Ast.Append
           (Run_Subs,
            Make_Sub ("Run", "Host", Ast.Export_Flag, Sub_Body => Run_Block));
         Host := Make_Module ("Host", Run_Subs);
         declare
            Error : constant Ir_Gen.Ir_Generator_Error :=
              Support.Must_Fail_Generate (Host, "assign missing local");
         begin
            AUnit.Assertions.Assert
              (Error.Code = Ir_Gen.Internal_Error,
               "assign missing local: code");
         end;

         Stmts := Ast.Empty_Body;
         Args := Ast.Empty_Expression_Sequence;
         Run_Subs := Ast.Empty_Subroutine_Sequence;
         Ast.Append
           (Args,
            (Kind     => Ast.Name_Reference,
             Lexeme   => U.To_Unbounded_String ("Missing"),
             Span     => Origin,
             Filename => Source.Absent_Filename,
             others   => <>));
         Ast.Append
           (Stmts,
            Ast.Make_Call_Statement
              ((Callee_Name => U.To_Unbounded_String ("Host.Sink"),
                Name_Span   => Origin,
                Filename    => Source.Absent_Filename,
                Arguments   => Args)));
         Run_Block :=
           Ast.Create_Block
             (Usings     => Ast.Empty_Using_Sequence,
              Locals     => Ast.Empty_Local_Sequence,
              Statements => Stmts);
         Ast.Append
           (Run_Subs, Make_Sub ("Sink", "Host", Ast.Export_Flag, Int_Param));
         Ast.Append
           (Run_Subs,
            Make_Sub ("Run", "Host", Ast.Export_Flag, Sub_Body => Run_Block));
         Host := Make_Module ("Host", Run_Subs);
         declare
            Error : constant Ir_Gen.Ir_Generator_Error :=
              Support.Must_Fail_Generate (Host, "name ref missing local");
         begin
            AUnit.Assertions.Assert
              (Error.Code = Ir_Gen.Internal_Error,
               "name ref missing local: code");
         end;
      end;

      --  Expression/statement lowering: propagate Find_Local misses through Part/Cond/Operand.
      declare
         procedure Fail_Src (Source_Text : String; Message : String);
         --  Parse Source_Text and require Generate Internal_Error.

         procedure Fail_Src (Source_Text : String; Message : String) is
            Error : constant Ir_Gen.Ir_Generator_Error :=
              Support.Must_Fail_Generate
                (Support.Must_Parse (Source_Text, Message), Message);
         begin
            AUnit.Assertions.Assert
              (Error.Code = Ir_Gen.Internal_Error, Message & ": code");
         end Fail_Src;
      begin
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := Missing + 1; end; end.",
            "binary left missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := 1 + Missing; end; end.",
            "binary right missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := 1 between Missing and 2; end; end.",
            "between low missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := Missing between 1 and 2; end; end.",
            "between value missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := 1 between 0 and Missing; end; end.",
            "between high missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := cast<integer>(Missing); end; end.",
            "cast operand missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := -Missing; end; end.",
            "unary minus missing");
         Fail_Src
           ("module Demo is procedure Run() is declare F : boolean; begin "
            & "F := not Missing; end; end.",
            "unary not missing");
         Fail_Src
           ("module Demo is procedure Run() is declare F : boolean; begin "
            & "F := Missing and then true; end; end.",
            "and-then left missing");
         Fail_Src
           ("module Demo is procedure Run() is declare F : boolean; begin "
            & "F := true and then Missing; end; end.",
            "and-then right missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "if Missing then X := 1; end; end.",
            "if cond missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "if true then X := Missing; end; end.",
            "if then missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "if true then X := 1; else X := Missing; end; end.",
            "if else missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "if true then X := 1; elsif Missing then X := 2; end; end.",
            "elsif cond missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "if true then X := 1; elsif false then X := Missing; end; end.",
            "elsif body missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := if Missing then 1 else 2; end; end.",
            "if-expr cond missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := if true then Missing else 2; end; end.",
            "if-expr then missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := if true then 1 else Missing; end; end.",
            "if-expr else missing");
         Fail_Src
           ("module Demo is procedure Run() is declare X : integer; begin "
            & "X := if true then 1 elsif Missing then 2 else 3; end; end.",
            "if-expr elsif cond missing");
         declare
            Unit_Lir : constant Modules.Module :=
              Support.Must_Generate
                (Support.Must_Parse
                   ("module Demo is procedure Run() is declare X : integer; begin "
                    & "X := begin := begin end; end; end; end.",
                    "unit result value expression"),
                 "unit result value expression");
         begin
            AUnit.Assertions.Assert
              (Modules.Subroutine_Count (Unit_Lir) >= 1,
               "unit result value expression");
         end;
      end;

      --  Hand-built assignment arity gap and empty result-assignment values.
      declare
         package U renames Ada.Strings.Unbounded;
         Origin  : constant Source.Source_Span :=
           (First => (Byte_Index => 1, Line => 1, Column => 1),
            Last  => (Byte_Index => 1, Line => 1, Column => 1));
         Targets : Ast.Assignment_Target_Sequence :=
           Ast.Empty_Assignment_Target_Sequence;
         Values  : Ast.Expression_Sequence := Ast.Empty_Expression_Sequence;
         Locals  : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
         Stmts   : Ast.Statement_Sequence := Ast.Empty_Body;
         Block   : Ast.Block;
         Error   : Ir_Gen.Ir_Generator_Error;

         function Host_Run (Run_Block : Ast.Block) return Ast.Module;
         --  Single exported Host.Run wrapping Run_Block.

         function Host_Run (Run_Block : Ast.Block) return Ast.Module is
            Run_Subs : Ast.Subroutine_Sequence :=
              Ast.Empty_Subroutine_Sequence;
         begin
            Ast.Append
              (Run_Subs,
               Ast.Create_Subroutine
                 (Name         => "Run",
                  Module_Name  => "Host",
                  Name_Span    => Origin,
                  Filename     => Source.Absent_Filename,
                  Span         => Origin,
                  Flags        => Ast.Export_Flag,
                  Return_Types => Ast.From_Single_Return (Types.Unit_Type),
                  Parameters   => Ast.Empty_Parameter_Sequence,
                  The_Body     => Ast.Make_Nested_Block_Statement (Run_Block),
                  Native       => (Present => False)));
            return
              Ast.Create_Module
                (Name        => "Host",
                 Name_Span   => Origin,
                 Filename    => Source.Absent_Filename,
                 Span        => Origin,
                 Kind        => Ast.Module_Unit,
                 Usings      => Ast.Empty_Using_Sequence,
                 Subroutines => Run_Subs,
                 Version     => "");
         end Host_Run;
      begin
         Ast.Append
           (Locals,
            (Parameter_Name => U.To_Unbounded_String ("A"),
             Name_Span      => Origin,
             Filename       => Source.Absent_Filename,
             Parameter_Type =>
               Types.Integer_Type (Types.Signed, Types.Bits_32),
             Size           => (Present => False),
             Size_Group     => 0));
         Ast.Append
           (Locals,
            (Parameter_Name => U.To_Unbounded_String ("B"),
             Name_Span      => Origin,
             Filename       => Source.Absent_Filename,
             Parameter_Type =>
               Types.Integer_Type (Types.Signed, Types.Bits_32),
             Size           => (Present => False),
             Size_Group     => 0));
         Ast.Append
           (Targets,
            (Name      => U.To_Unbounded_String ("A"),
             Name_Span => Origin,
             Filename  => Source.Absent_Filename,
             Index     => (Present => False)));
         Ast.Append
           (Targets,
            (Name      => U.To_Unbounded_String ("B"),
             Name_Span => Origin,
             Filename  => Source.Absent_Filename,
             Index     => (Present => False)));
         Ast.Append
           (Values,
            (Kind     => Ast.Integer_Literal,
             Lexeme   => U.To_Unbounded_String ("1"),
             Span     => Origin,
             Filename => Source.Absent_Filename,
             others   => <>));
         Ast.Append
           (Values,
            (Kind     => Ast.Integer_Literal,
             Lexeme   => U.To_Unbounded_String ("2"),
             Span     => Origin,
             Filename => Source.Absent_Filename,
             others   => <>));
         Ast.Append
           (Values,
            (Kind     => Ast.Integer_Literal,
             Lexeme   => U.To_Unbounded_String ("3"),
             Span     => Origin,
             Filename => Source.Absent_Filename,
             others   => <>));
         Ast.Append
           (Stmts,
            Ast.Make_Assignment_Statement
              ((Targets => Targets, Values => Values)));
         Block :=
           Ast.Create_Block
             (Usings     => Ast.Empty_Using_Sequence,
              Locals     => Locals,
              Statements => Stmts);
         Error :=
           Support.Must_Fail_Generate
             (Host_Run (Block), "assignment arity unresolved");
         AUnit.Assertions.Assert
           (Error.Code = Ir_Gen.Internal_Error,
            "assignment arity unresolved: code");

         --  Hand-built between/cast/unary/short-circuit with Missing name refs.
         declare
            function Lit (Text : String) return Ast.Expression
            is (Ast.Make_Integer_Literal
                  (Text, Origin, Source.Absent_Filename));

            function Name_Ref (Text : String) return Ast.Expression
            is (Ast.Make_Name_Reference
                  (Text, Origin, Source.Absent_Filename));

            function Bool_Lit (Text : String) return Ast.Expression
            is (Ast.Make_Boolean_Literal
                  (Text, Origin, Source.Absent_Filename));

            function Assign_To
              (Target : String; Value : Ast.Expression) return Ast.Statement;
            --  X := Value statement.

            procedure Fail_Assign (Value : Ast.Expression; Message : String);
            --  Host.Run with local X := Value; expect Internal_Error.

            function Assign_To
              (Target : String; Value : Ast.Expression) return Ast.Statement
            is
               Assign_Targets : Ast.Assignment_Target_Sequence :=
                 Ast.Empty_Assignment_Target_Sequence;
               Assign_Values  : Ast.Expression_Sequence :=
                 Ast.Empty_Expression_Sequence;
            begin
               Ast.Append
                 (Assign_Targets,
                  (Name      => U.To_Unbounded_String (Target),
                   Name_Span => Origin,
                   Filename  => Source.Absent_Filename,
                   Index     => (Present => False)));
               Ast.Append (Assign_Values, Value);
               return
                 Ast.Make_Assignment_Statement
                   ((Targets => Assign_Targets, Values => Assign_Values));
            end Assign_To;

            procedure Fail_Assign (Value : Ast.Expression; Message : String) is
               Assign_Locals : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
               Assign_Stmts  : Ast.Statement_Sequence := Ast.Empty_Body;
               Assign_Block  : Ast.Block;
            begin
               Ast.Append
                 (Assign_Locals,
                  (Parameter_Name => U.To_Unbounded_String ("X"),
                   Name_Span      => Origin,
                   Filename       => Source.Absent_Filename,
                   Parameter_Type =>
                     Types.Integer_Type (Types.Signed, Types.Bits_32),
                   Size           => (Present => False),
                   Size_Group     => 0));
               Ast.Append (Assign_Stmts, Assign_To ("X", Value));
               Assign_Block :=
                 Ast.Create_Block
                   (Usings     => Ast.Empty_Using_Sequence,
                    Locals     => Assign_Locals,
                    Statements => Assign_Stmts);
               Error :=
                 Support.Must_Fail_Generate (Host_Run (Assign_Block), Message);
               AUnit.Assertions.Assert
                 (Error.Code = Ir_Gen.Internal_Error, Message & ": code");
            end Fail_Assign;
         begin
            Fail_Assign
              (Ast.Make_Between_Expression
                 (Value => Name_Ref ("Missing"),
                  Low   => Lit ("1"),
                  High  => Lit ("2")),
               "hand between value missing");
            Fail_Assign
              (Ast.Make_Between_Expression
                 (Value => Lit ("1"),
                  Low   => Lit ("0"),
                  High  => Name_Ref ("Missing")),
               "hand between high missing");
            Fail_Assign
              (Ast.Make_Cast_Expression
                 (Target_Type =>
                    Types.Integer_Type (Types.Signed, Types.Bits_32),
                  Operand     => Name_Ref ("Missing"),
                  Span        => Origin,
                  Filename    => Source.Absent_Filename),
               "hand cast missing");
            Fail_Assign
              (Ast.Make_Unary_Expression
                 (Operator => Ast.Unary_Minus,
                  Operand  => Name_Ref ("Missing"),
                  Span     => Origin,
                  Filename => Source.Absent_Filename),
               "hand unary missing");
            Fail_Assign
              (Ast.Make_Binary_Expression
                 (Operator => Ast.Logical_And_Then,
                  Left     => Name_Ref ("Missing"),
                  Right    => Bool_Lit ("true")),
               "hand and-then left missing");
            Fail_Assign
              (Ast.Make_Binary_Expression
                 (Operator => Ast.Logical_And_Then,
                  Left     => Bool_Lit ("true"),
                  Right    => Name_Ref ("Missing")),
               "hand and-then right missing");
            Fail_Assign
              (Ast.Make_If_Expression
                 (Condition => Name_Ref ("Missing"),
                  Then_Arm  => Lit ("1"),
                  Elsifs    => Ast.Empty_Elsif_Expression_Sequence,
                  Else_Arm  => Lit ("2")),
               "hand if-expr cond missing");
            Fail_Assign
              (Ast.Make_If_Expression
                 (Condition => Bool_Lit ("true"),
                  Then_Arm  => Name_Ref ("Missing"),
                  Elsifs    => Ast.Empty_Elsif_Expression_Sequence,
                  Else_Arm  => Lit ("2")),
               "hand if-expr then missing");
            Fail_Assign
              (Ast.Make_If_Expression
                 (Condition => Bool_Lit ("true"),
                  Then_Arm  => Lit ("1"),
                  Elsifs    => Ast.Empty_Elsif_Expression_Sequence,
                  Else_Arm  => Name_Ref ("Missing")),
               "hand if-expr else missing");
            Fail_Assign
              (Ast.Make_Loop_Expression
                 (Ast.Make_While_Statement
                    (Condition => Name_Ref ("Missing"),
                     The_Body  =>
                       Ast.Make_Nested_Block_Statement
                         (Ast.Create_Block
                            (Usings     => Ast.Empty_Using_Sequence,
                             Locals     => Ast.Empty_Local_Sequence,
                             Statements => Ast.Empty_Body)))),
               "hand while-expr cond missing");
            Fail_Assign (Lit ("nope"), "hand invalid integer literal");
            Fail_Assign
              (Ast.Make_Index_Expression
                 ("Missing", Lit ("0"), Origin, Source.Absent_Filename),
               "hand missing index name");
            Fail_Assign
              ((Kind     => Ast.Index_Expression,
                Lexeme   => U.To_Unbounded_String ("A"),
                Span     => Origin,
                Filename => Source.Absent_Filename,
                Operand  => null,
                others   => <>),
               "hand index missing INDEX");
         end;

         Stmts := Ast.Empty_Body;
         Ast.Append
           (Stmts,
            Ast.Make_Result_Assignment_Statement
              (Ast.Empty_Expression_Sequence));
         Block :=
           Ast.Create_Block
             (Usings     => Ast.Empty_Using_Sequence,
              Locals     => Ast.Empty_Local_Sequence,
              Statements => Stmts);
         Error :=
           Support.Must_Fail_Generate
             (Host_Run (Block), "empty result values");
         AUnit.Assertions.Assert
           (Error.Code = Ir_Gen.Internal_Error, "empty result values: code");

         --  Result assignment as the subroutine body (no Nested_Block Enter_Yielding).
         declare
            One_Value : Ast.Expression_Sequence :=
              Ast.Empty_Expression_Sequence;
            Run_Subs  : Ast.Subroutine_Sequence :=
              Ast.Empty_Subroutine_Sequence;
            Bare_Mod  : Ast.Module;
         begin
            Ast.Append
              (One_Value,
               (Kind     => Ast.Integer_Literal,
                Lexeme   => U.To_Unbounded_String ("1"),
                Span     => Origin,
                Filename => Source.Absent_Filename,
                others   => <>));
            Ast.Append
              (Run_Subs,
               Ast.Create_Subroutine
                 (Name         => "Run",
                  Module_Name  => "Host",
                  Name_Span    => Origin,
                  Filename     => Source.Absent_Filename,
                  Span         => Origin,
                  Flags        => Ast.Export_Flag,
                  Return_Types => Ast.From_Single_Return (Types.Unit_Type),
                  Parameters   => Ast.Empty_Parameter_Sequence,
                  The_Body     =>
                    Ast.Make_Result_Assignment_Statement (One_Value),
                  Native       => (Present => False)));
            Bare_Mod :=
              Ast.Create_Module
                (Name        => "Host",
                 Name_Span   => Origin,
                 Filename    => Source.Absent_Filename,
                 Span        => Origin,
                 Kind        => Ast.Module_Unit,
                 Usings      => Ast.Empty_Using_Sequence,
                 Subroutines => Run_Subs,
                 Version     => "");
            Error :=
              Support.Must_Fail_Generate
                (Bare_Mod, "bare result without yielding frame");
            AUnit.Assertions.Assert
              (Error.Code = Ir_Gen.Internal_Error,
               "bare result without yielding frame: code");
         end;
      end;
   end Test_Internal_Edges;

   procedure Test_Loop_Statements (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      procedure Assert_Op
        (The_Body : Lovelace.Lir.Instructions.Instruction_Sequence;
         Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String);
      --  Assert The_Body instruction Index has opcode Expected.

      function Body_Of
        (Source_Text : String; Message : String)
         return Lovelace.Lir.Instructions.Instruction_Sequence;
      --  Parse/generate Source_Text and return the first subroutine body.

      procedure Assert_Op
        (The_Body : Lovelace.Lir.Instructions.Instruction_Sequence;
         Index    : Positive;
         Expected : Lovelace.Lir.Opcodes.Opcode;
         Message  : String)
      is
         Item : constant Lovelace.Lir.Instructions.Instruction :=
           Lovelace.Lir.Instructions.Element (The_Body, Index);
      begin
         AUnit.Assertions.Assert (Item.Operation = Expected, Message);
      end Assert_Op;

      function Body_Of
        (Source_Text : String; Message : String)
         return Lovelace.Lir.Instructions.Instruction_Sequence
      is
         Ast_Module : constant Ast.Module :=
           Support.Must_Parse (Source_Text, Message);
         Lir_Module : constant Modules.Module :=
           Support.Must_Generate (Ast_Module, Message);
      begin
         return
           Subroutines.Get_Instructions
             (Modules.Get_Subroutine (Lir_Module, 1));
      end Body_Of;

      While_Source    : constant String :=
        "module W is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true;"
        & ASCII.LF
        & "   while F do"
        & ASCII.LF
        & "      X := 1;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Forever_Source  : constant String :=
        "module Forever is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   forever"
        & ASCII.LF
        & "      X := 1;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Do_Source       : constant String :=
        "module DoW is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := true;"
        & ASCII.LF
        & "   do"
        & ASCII.LF
        & "      X := 1;"
        & ASCII.LF
        & "   while F;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Until_Source    : constant String :=
        "module Until is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   F : boolean;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   F := false;"
        & ASCII.LF
        & "   repeat"
        & ASCII.LF
        & "      X := 1;"
        & ASCII.LF
        & "   until F;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      For_Source      : constant String :=
        "module ForLoop is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   I : integer;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   for I between 1 and 3 do"
        & ASCII.LF
        & "      X := I;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      For_Step_Source : constant String :=
        "module ForStep is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   I : integer;"
        & ASCII.LF
        & "   X : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   for I between 3 and 1 with step -1 do"
        & ASCII.LF
        & "      X := I;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      While_Body      :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Body_Of (While_Source, "while");
      Forever_Body    :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Body_Of (Forever_Source, "forever");
      Do_Body         :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Body_Of (Do_Source, "do-while");
      Until_Body      :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Body_Of (Until_Source, "repeat-until");
      For_Body        :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Body_Of (For_Source, "for");
      For_Step_Body   :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Body_Of (For_Step_Source, "for step");
   begin
      --  F := true; then block / loop / get F / eqz / br_if 1 / const; set X / br 0 / end / end
      Assert_Op (While_Body, 3, Lovelace.Lir.Opcodes.Block, "while: block");
      Assert_Op
        (While_Body, 4, Lovelace.Lir.Opcodes.Begin_Loop, "while: loop");
      Assert_Op (While_Body, 5, Lovelace.Lir.Opcodes.Local_Get, "while: cond");
      Assert_Op (While_Body, 6, Lovelace.Lir.Opcodes.Eqz_I32, "while: eqz");
      Assert_Op (While_Body, 7, Lovelace.Lir.Opcodes.Br_If, "while: br_if");
      Assert_Op (While_Body, 10, Lovelace.Lir.Opcodes.Br, "while: br");
      Assert_Op
        (While_Body, 11, Lovelace.Lir.Opcodes.End_Loop, "while: end_loop");
      Assert_Op
        (While_Body, 12, Lovelace.Lir.Opcodes.End_Block, "while: end_block");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (While_Body) = 12, "while: length");

      Assert_Op
        (Forever_Body, 1, Lovelace.Lir.Opcodes.Begin_Loop, "forever: loop");
      Assert_Op (Forever_Body, 4, Lovelace.Lir.Opcodes.Br, "forever: br");
      Assert_Op
        (Forever_Body, 5, Lovelace.Lir.Opcodes.End_Loop, "forever: end");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Forever_Body) = 5,
         "forever: length");

      --  F := true; block / loop / body / get F / br_if 0 / end / end
      Assert_Op (Do_Body, 3, Lovelace.Lir.Opcodes.Block, "do: block");
      Assert_Op (Do_Body, 4, Lovelace.Lir.Opcodes.Begin_Loop, "do: loop");
      Assert_Op (Do_Body, 8, Lovelace.Lir.Opcodes.Br_If, "do: br_if");
      Assert_Op (Do_Body, 9, Lovelace.Lir.Opcodes.End_Loop, "do: end_loop");
      Assert_Op (Do_Body, 10, Lovelace.Lir.Opcodes.End_Block, "do: end_block");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Do_Body) = 10, "do: length");

      --  F := false; block / loop / body / get F / eqz / br_if 0 / end / end
      Assert_Op (Until_Body, 3, Lovelace.Lir.Opcodes.Block, "until: block");
      Assert_Op (Until_Body, 8, Lovelace.Lir.Opcodes.Eqz_I32, "until: eqz");
      Assert_Op (Until_Body, 9, Lovelace.Lir.Opcodes.Br_If, "until: br_if");
      Assert_Op
        (Until_Body, 11, Lovelace.Lir.Opcodes.End_Block, "until: end_block");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Until_Body) = 11, "until: length");

      --  for temps + INDEX:=FROM + block/loop/range-test/body/INDEX+=STEP/br/end/end
      Assert_Op
        (For_Body, 1, Lovelace.Lir.Opcodes.Constant_I32, "for: from const");
      Assert_Op
        (For_Body, 2, Lovelace.Lir.Opcodes.Local_Set, "for: from temp");
      Assert_Op
        (For_Body, 6, Lovelace.Lir.Opcodes.Local_Set, "for: step temp");
      Assert_Op
        (For_Body, 8, Lovelace.Lir.Opcodes.Local_Set, "for: index init");
      Assert_Op (For_Body, 9, Lovelace.Lir.Opcodes.Block, "for: block");
      Assert_Op (For_Body, 10, Lovelace.Lir.Opcodes.Begin_Loop, "for: loop");
      Assert_Op (For_Body, 27, Lovelace.Lir.Opcodes.Br_If, "for: exit br_if");
      Assert_Op (For_Body, 34, Lovelace.Lir.Opcodes.Br, "for: continue br");
      Assert_Op (For_Body, 35, Lovelace.Lir.Opcodes.End_Loop, "for: end_loop");
      Assert_Op
        (For_Body, 36, Lovelace.Lir.Opcodes.End_Block, "for: end_block");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (For_Body) = 36, "for: length");

      Assert_Op
        (For_Step_Body,
         5,
         Lovelace.Lir.Opcodes.Constant_I32,
         "for-step: step const");
      Assert_Op
        (For_Step_Body,
         6,
         Lovelace.Lir.Opcodes.Local_Set,
         "for-step: step set");
      Assert_Op
        (For_Step_Body, 9, Lovelace.Lir.Opcodes.Block, "for-step: block");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (For_Step_Body) = 36,
         "for-step: length");

      --  Hand-built edges: missing locals in loop condition / for index / body.
      declare
         package U renames Ada.Strings.Unbounded;
         Origin : constant Source.Source_Span :=
           (First => (Byte_Index => 1, Line => 1, Column => 1),
            Last  => (Byte_Index => 1, Line => 1, Column => 1));

         function Lit (Text : String) return Ast.Expression
         is (Ast.Make_Integer_Literal (Text, Origin, Source.Absent_Filename));

         function Name_Ref (Text : String) return Ast.Expression
         is (Ast.Make_Name_Reference (Text, Origin, Source.Absent_Filename));

         function Bool_Lit (Text : String) return Ast.Expression
         is (Ast.Make_Boolean_Literal (Text, Origin, Source.Absent_Filename));

         procedure Assert_Fails (The_Module : Ast.Module; Message : String);
         --  Require Generate failure with Internal_Error.

         function Assign_To
           (Target : String; Value : Ast.Expression) return Ast.Statement;
         --  Assignment Target := Value at Origin.

         procedure Fail_Loop (The_Statement : Ast.Statement; Message : String);
         --  Wrap The_Statement in a Host.Run body with local X and expect IR failure.

         function Make_Module
           (Name : String; Subs : Ast.Subroutine_Sequence) return Ast.Module;
         --  Host-shaped module wrapping Subs.

         function Make_Sub (Run_Block : Ast.Block) return Ast.Subroutine;
         --  Exported Host.Run with Run_Block as body.

         procedure Assert_Fails (The_Module : Ast.Module; Message : String) is
            Error : constant Ir_Gen.Ir_Generator_Error :=
              Support.Must_Fail_Generate (The_Module, Message);
         begin
            AUnit.Assertions.Assert
              (Error.Code = Ir_Gen.Internal_Error, Message & ": code");
         end Assert_Fails;

         function Assign_To
           (Target : String; Value : Ast.Expression) return Ast.Statement
         is
            Targets : Ast.Assignment_Target_Sequence :=
              Ast.Empty_Assignment_Target_Sequence;
            Values  : Ast.Expression_Sequence := Ast.Empty_Expression_Sequence;
         begin
            Ast.Append
              (Targets,
               (Name      => U.To_Unbounded_String (Target),
                Name_Span => Origin,
                Filename  => Source.Absent_Filename,
                Index     => (Present => False)));
            Ast.Append (Values, Value);
            return
              Ast.Make_Assignment_Statement
                ((Targets => Targets, Values => Values));
         end Assign_To;

         procedure Fail_Loop (The_Statement : Ast.Statement; Message : String)
         is
            Locals : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
            Stmts  : Ast.Statement_Sequence := Ast.Empty_Body;
            Subs   : Ast.Subroutine_Sequence := Ast.Empty_Subroutine_Sequence;
            Block  : Ast.Block;
         begin
            Ast.Append
              (Locals,
               (Parameter_Name => U.To_Unbounded_String ("X"),
                Name_Span      => Origin,
                Filename       => Source.Absent_Filename,
                Parameter_Type =>
                  Types.Integer_Type (Types.Signed, Types.Bits_32),
                Size           => (Present => False),
                Size_Group     => 0));
            Ast.Append (Stmts, The_Statement);
            Block :=
              Ast.Create_Block
                (Usings     => Ast.Empty_Using_Sequence,
                 Locals     => Locals,
                 Statements => Stmts);
            Ast.Append (Subs, Make_Sub (Block));
            Assert_Fails (Make_Module ("Host", Subs), Message);
         end Fail_Loop;

         function Make_Module
           (Name : String; Subs : Ast.Subroutine_Sequence) return Ast.Module
         is (Ast.Create_Module
               (Name        => Name,
                Name_Span   => Origin,
                Filename    => Source.Absent_Filename,
                Span        => Origin,
                Kind        => Ast.Module_Unit,
                Usings      => Ast.Empty_Using_Sequence,
                Subroutines => Subs,
                Version     => ""));

         function Make_Sub (Run_Block : Ast.Block) return Ast.Subroutine
         is (Ast.Create_Subroutine
               (Name         => "Run",
                Module_Name  => "Host",
                Name_Span    => Origin,
                Filename     => Source.Absent_Filename,
                Span         => Origin,
                Flags        => Ast.Export_Flag,
                Return_Types => Ast.From_Single_Return (Types.Unit_Type),
                Parameters   => Ast.Empty_Parameter_Sequence,
                The_Body     => Ast.Make_Nested_Block_Statement (Run_Block),
                Native       => (Present => False)));
      begin
         Fail_Loop
           (Ast.Make_While_Statement
              (Name_Ref ("Missing"), Assign_To ("X", Lit ("1"))),
            "while missing cond");
         Fail_Loop
           (Ast.Make_Forever_Statement (Assign_To ("Missing", Lit ("1"))),
            "forever missing target");
         Fail_Loop
           (Ast.Make_Do_While_Statement
              (Assign_To ("Missing", Lit ("1")), Bool_Lit ("true")),
            "do-while missing target");
         Fail_Loop
           (Ast.Make_Repeat_Until_Statement
              (Assign_To ("X", Lit ("1")), Name_Ref ("Missing")),
            "repeat missing cond");
         Fail_Loop
           (Ast.Make_For_Statement
              ((Name      => U.To_Unbounded_String ("Missing"),
                Name_Span => Origin,
                Filename  => Source.Absent_Filename,
                Index     => (Present => False)),
               Lit ("1"),
               Lit ("2"),
               (Present => False),
               Assign_To ("X", Lit ("1"))),
            "for missing index");

         declare
            Locals : Ast.Local_Sequence := Ast.Empty_Local_Sequence;
            Stmts  : Ast.Statement_Sequence := Ast.Empty_Body;
            Subs   : Ast.Subroutine_Sequence := Ast.Empty_Subroutine_Sequence;
            Block  : Ast.Block;
            Host   : Ast.Module;
            Unused : Modules.Module;
            pragma Unreferenced (Unused);
         begin
            Ast.Append
              (Locals,
               (Parameter_Name => U.To_Unbounded_String ("B"),
                Name_Span      => Origin,
                Filename       => Source.Absent_Filename,
                Parameter_Type => Types.Boolean_Type,
                Size           => (Present => False),
                Size_Group     => 0));
            Ast.Append
              (Stmts,
               Ast.Make_For_Statement
                 ((Name      => U.To_Unbounded_String ("B"),
                   Name_Span => Origin,
                   Filename  => Source.Absent_Filename,
                   Index     => (Present => False)),
                  Lit ("0"),
                  Lit ("0"),
                  (Present => False),
                  Assign_To ("B", Bool_Lit ("true"))));
            Block :=
              Ast.Create_Block
                (Usings     => Ast.Empty_Using_Sequence,
                 Locals     => Locals,
                 Statements => Stmts);
            Ast.Append (Subs, Make_Sub (Block));
            Host := Make_Module ("Host", Subs);
            --  Non-integral index maps Storage to I32 (else branch of Integer_Class).
            Unused := Support.Must_Generate (Host, "for boolean index");
         end;
      end;
   end Test_Loop_Statements;

   procedure Test_Module_Procedure_Parameters (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text    : constant String :=
        "module MyModule is procedure Whatever(x : integer; y, z : float<32>) is begin end; end.";
      Ast_Module     : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "module procedure params");
      Lir_Module     : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "module procedure params");
      Lir_Subroutine : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (Lir_Module, 1);
      The_Signature  : constant Subroutines.Signature :=
        Subroutines.Get_Signature (Lir_Subroutine);
      Flags          : constant Subroutines.Subroutine_Flags :=
        Subroutines.Get_Flags (Lir_Subroutine);
      Parameters     : constant Lovelace.Lir.Types.Parameter_Sequence :=
        The_Signature.Parameters;
   begin
      AUnit.Assertions.Assert
        (Modules.Name (Lir_Module) = "MyModule",
         "module procedure params: module name");
      AUnit.Assertions.Assert
        (Modules.Subroutine_Count (Lir_Module) = 1,
         "module procedure params: one sub");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (The_Signature.Name)
         = "MyModule.Whatever",
         "module procedure params: name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (The_Signature.Return_Types) = 0,
         "module procedure params: Unit");
      AUnit.Assertions.Assert
        (not Subroutines.Has_Export (Flags),
         "module procedure params: no export");
      AUnit.Assertions.Assert
        (not Subroutines.Has_Entrypoint (Flags),
         "module procedure params: no entry");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (Parameters) = 3,
         "module procedure params: three");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Lovelace.Lir.Types.Element (Parameters, 1).Name)
         = "x",
         "module procedure params: x name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Element (Parameters, 1).The_Type
         = Lovelace.Lir.Types.I32,
         "module procedure params: x I32");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Lovelace.Lir.Types.Element (Parameters, 2).Name)
         = "y",
         "module procedure params: y name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Element (Parameters, 2).The_Type
         = Lovelace.Lir.Types.F32,
         "module procedure params: y F32");
      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String
           (Lovelace.Lir.Types.Element (Parameters, 3).Name)
         = "z",
         "module procedure params: z name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Element (Parameters, 3).The_Type
         = Lovelace.Lir.Types.F32,
         "module procedure params: z F32");
   end Test_Module_Procedure_Parameters;

   procedure Test_Multi_Assignment (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module Demo is"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   A : integer;"
        & ASCII.LF
        & "   B : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   A, B := 1, 2;"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      The_Ast     : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "multi-assign ir");
      The_Lir     : constant Modules.Module :=
        Support.Must_Generate (The_Ast, "multi-assign ir");
      Run_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (The_Lir, 1));
   begin
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Run_Body) = 4,
         "multi: four instructions");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 1).Operation
         = Lovelace.Lir.Opcodes.Constant_I32
         and then Lovelace.Lir.Instructions.Element (Run_Body, 1).Immediate_I32
                  = 1,
         "multi: const 1");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 2).Operation
         = Lovelace.Lir.Opcodes.Local_Set
         and then Lovelace.Lir.Instructions.Element (Run_Body, 2).Local_Index
                  = 1,
         "multi: set A");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 3).Operation
         = Lovelace.Lir.Opcodes.Constant_I32
         and then Lovelace.Lir.Instructions.Element (Run_Body, 3).Immediate_I32
                  = 2,
         "multi: const 2");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 4).Operation
         = Lovelace.Lir.Opcodes.Local_Set
         and then Lovelace.Lir.Instructions.Element (Run_Body, 4).Local_Index
                  = 2,
         "multi: set B");
   end Test_Multi_Assignment;

   procedure Test_Multi_Returns_And_Call_Expressions
     (The_Test : in out Fixture)
   is
      pragma Unreferenced (The_Test);
      Fun_Source : constant String :=
        "module Math is"
        & ASCII.LF
        & "function Double(X : integer) returns integer is X * 2;"
        & ASCII.LF
        & "function Pair(X : integer) returns integer, integer is X, X + 1;"
        & ASCII.LF
        & "procedure Run() is"
        & ASCII.LF
        & "declare"
        & ASCII.LF
        & "   A : integer;"
        & ASCII.LF
        & "   B : integer;"
        & ASCII.LF
        & "begin"
        & ASCII.LF
        & "   A := Math.Double(3) + 1;"
        & ASCII.LF
        & "   A, B := Math.Pair(7);"
        & ASCII.LF
        & "   A, B := begin := Math.Pair(1); end;"
        & ASCII.LF
        & "   Math.Pair(1);"
        & ASCII.LF
        & "end;"
        & ASCII.LF
        & "end.";
      Fun_Ast    : constant Ast.Module :=
        Support.Must_Parse (Fun_Source, "multi returns");
      Fun_Lir    : constant Modules.Module :=
        Support.Must_Generate (Fun_Ast, "multi returns");
      Double_Sub : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (Fun_Lir, 1);
      Pair_Sub   : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (Fun_Lir, 2);
      Pair_Sig   : constant Subroutines.Signature :=
        Subroutines.Get_Signature (Pair_Sub);
      Pair_Body  : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Pair_Sub);
      Run_Body   : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Fun_Lir, 3));
   begin
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length
           (Subroutines.Get_Instructions (Double_Sub))
         = 3,
         "double: get * const");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (Pair_Sig.Return_Types) = 2
         and then Lovelace.Lir.Types.Element (Pair_Sig.Return_Types, 1)
                  = Lovelace.Lir.Types.I32
         and then Lovelace.Lir.Types.Element (Pair_Sig.Return_Types, 2)
                  = Lovelace.Lir.Types.I32,
         "pair: two I32 returns");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Pair_Body) = 4,
         "pair body: get; get; const 1; add");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Pair_Body, 1).Operation
         = Lovelace.Lir.Opcodes.Local_Get,
         "pair: first X");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Pair_Body, 4).Operation
         = Lovelace.Lir.Opcodes.Add_I32,
         "pair: add");

      --  A := Math.Double(3) + 1; forces Expression_Type on Call_Expression.
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 1).Immediate_I32 = 3,
         "run: double arg");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 2).Operation
         = Lovelace.Lir.Opcodes.Call,
         "run: double call");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 4).Operation
         = Lovelace.Lir.Opcodes.Add_I32,
         "run: add after call");

      --  A, B := Math.Pair(7); -> const 7; call; local_set B; local_set A
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 6).Immediate_I32 = 7,
         "run: const 7");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 7).Operation
         = Lovelace.Lir.Opcodes.Call,
         "run: call for assign");

      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Run_Body) >= 12,
         "run: call-expression, unpack, block unpack, stmt drops");
   end Test_Multi_Returns_And_Call_Expressions;

   procedure Test_Native_Binding (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      package U renames Ada.Strings.Unbounded;
      Native_Source     : constant String :=
        "module Lib is export @native(""libx"", ""print_fn"") procedure print(value : integer); end.";
      Intrinsic_Ok_Src  : constant String :=
        "module std.io is export @intrinsic procedure print(value : integer); end.";
      Intrinsic_Bad_Src : constant String :=
        "module Lib is export @intrinsic procedure print(value : integer); end.";
      Native_Module     : constant Ast.Module :=
        Support.Must_Parse (Native_Source, "native ok");
      Lir_Native        : constant Modules.Module :=
        Support.Must_Generate (Native_Module, "native ok");
      Native_Sub        : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (Lir_Native, 1);
      The_Native        : constant Subroutines.Native_Binding_Option :=
        Subroutines.Native (Native_Sub);
      Intrinsic_Module  : constant Ast.Module :=
        Support.Must_Parse (Intrinsic_Ok_Src, "intrinsic ok");
      Lir_Intrinsic     : constant Modules.Module :=
        Support.Must_Generate (Intrinsic_Module, "intrinsic ok");
      Intrinsic_Sub     : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (Lir_Intrinsic, 1);
      Unknown_Intrinsic : constant Ir_Gen.Ir_Generator_Error :=
        Support.Must_Fail_Generate
          (Support.Must_Parse (Intrinsic_Bad_Src, "intrinsic bad"),
           "intrinsic bad");
   begin
      AUnit.Assertions.Assert
        (Subroutines.Has_Export (Subroutines.Get_Flags (Native_Sub)),
         "native export");
      AUnit.Assertions.Assert
        (Subroutines.Has_Native (Subroutines.Get_Flags (Native_Sub)),
         "native flag");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length
           (Subroutines.Get_Instructions (Native_Sub))
         = 0,
         "native empty body");
      AUnit.Assertions.Assert (The_Native.Present, "binding present");
      AUnit.Assertions.Assert
        (U.To_String (The_Native.Value.Library) = "libx", "library");
      AUnit.Assertions.Assert
        (U.To_String (The_Native.Value.Function_Name) = "print_fn",
         "function");
      AUnit.Assertions.Assert
        (Subroutines.Has_Intrinsic (Subroutines.Get_Flags (Intrinsic_Sub)),
         "intrinsic flag");
      AUnit.Assertions.Assert
        (not Subroutines.Has_Native (Subroutines.Get_Flags (Intrinsic_Sub)),
         "intrinsic not native");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length
           (Subroutines.Get_Instructions (Intrinsic_Sub))
         = 0,
         "intrinsic empty body");
      AUnit.Assertions.Assert
        (Unknown_Intrinsic.Code = Ir_Gen.Unknown_Intrinsic,
         "unknown intrinsic code");
   end Test_Native_Binding;

   procedure Test_Overload_Calls (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "module Calls is"
        & ASCII.LF
        & "procedure Sink(Value : integer) is begin end;"
        & ASCII.LF
        & "procedure Sink(Flag : boolean) is begin end;"
        & ASCII.LF
        & "procedure Run() is begin Calls.Sink(1); Calls.Sink(true); end;"
        & ASCII.LF
        & "end.";
      The_Ast     : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "overload calls");
      The_Lir     : constant Modules.Module :=
        Support.Must_Generate (The_Ast, "overload calls");
      Int_Sink    : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (The_Lir, 1);
      Bool_Sink   : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (The_Lir, 2);
      Run_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (The_Lir, 3));
      Int_Name    : constant String :=
        Ada.Strings.Unbounded.To_String
          (Subroutines.Get_Signature (Int_Sink).Name);
      Bool_Name   : constant String :=
        Ada.Strings.Unbounded.To_String
          (Subroutines.Get_Signature (Bool_Sink).Name);
   begin
      AUnit.Assertions.Assert
        (Modules.Subroutine_Count (The_Lir) = 3, "three subroutines");
      AUnit.Assertions.Assert
        (Int_Name = "Calls.Sink", "integer overload keeps Module.Name");
      AUnit.Assertions.Assert
        (Bool_Name = "Calls.Sink", "boolean overload keeps Module.Name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 2).Target_Index = 1,
         "integer call to first Sink");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 4).Target_Index = 2,
         "boolean call to second Sink");
   end Test_Overload_Calls;

   procedure Test_Parameter_Type_Mapping (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text   : constant String :=
        "module Types is procedure Map("
        & "i8 : signed integer<8>; "
        & "i16 : signed integer<16>; "
        & "i32 : integer; "
        & "i64 : integer<64>; "
        & "u8 : unsigned integer<8>; "
        & "u16 : unsigned integer<16>; "
        & "u32 : unsigned integer; "
        & "u64 : unsigned integer<64>; "
        & "f32 : float; "
        & "f64 : float<64>; "
        & "flag : boolean"
        & ") is begin end; end.";
      Ast_Module    : constant Ast.Module :=
        Support.Must_Parse (Source_Text, "param type mapping");
      Lir_Module    : constant Modules.Module :=
        Support.Must_Generate (Ast_Module, "param type mapping");
      The_Signature : constant Subroutines.Signature :=
        Subroutines.Get_Signature (Modules.Get_Subroutine (Lir_Module, 1));
      Parameters    : constant Lovelace.Lir.Types.Parameter_Sequence :=
        The_Signature.Parameters;

      procedure Assert_Param
        (Index         : Positive;
         Expected_Name : String;
         Expected_Type : Lovelace.Lir.Types.Value_Type);
      --  Assert Parameters (Index) has Expected_Name and Expected_Type.

      procedure Assert_Param
        (Index         : Positive;
         Expected_Name : String;
         Expected_Type : Lovelace.Lir.Types.Value_Type)
      is
         The_Parameter : constant Lovelace.Lir.Types.Parameter :=
           Lovelace.Lir.Types.Element (Parameters, Index);
      begin
         AUnit.Assertions.Assert
           (Ada.Strings.Unbounded.To_String (The_Parameter.Name)
            = Expected_Name,
            "param type mapping: " & Expected_Name & " name");
         AUnit.Assertions.Assert
           (The_Parameter.The_Type = Expected_Type,
            "param type mapping: " & Expected_Name & " type");
      end Assert_Param;
   begin
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (Parameters) = 11,
         "param type mapping: eleven params");
      Assert_Param (1, "i8", Lovelace.Lir.Types.I8);
      Assert_Param (2, "i16", Lovelace.Lir.Types.I16);
      Assert_Param (3, "i32", Lovelace.Lir.Types.I32);
      Assert_Param (4, "i64", Lovelace.Lir.Types.I64);
      Assert_Param (5, "u8", Lovelace.Lir.Types.U8);
      Assert_Param (6, "u16", Lovelace.Lir.Types.U16);
      Assert_Param (7, "u32", Lovelace.Lir.Types.U32);
      Assert_Param (8, "u64", Lovelace.Lir.Types.U64);
      Assert_Param (9, "f32", Lovelace.Lir.Types.F32);
      Assert_Param (10, "f64", Lovelace.Lir.Types.F64);
      Assert_Param (11, "flag", Lovelace.Lir.Types.I32);
   end Test_Parameter_Type_Mapping;

   procedure Test_Same_Unit_Calls (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Success_Source     : constant String :=
        "module Calls is"
        & ASCII.LF
        & "procedure Sink(Value : integer) is begin end;"
        & ASCII.LF
        & "procedure Run() is begin Calls.Sink(42); end;"
        & ASCII.LF
        & "end.";
      Ast_Ok             : constant Ast.Module :=
        Support.Must_Parse (Success_Source, "same-unit call");
      Lir_Ok             : constant Modules.Module :=
        Support.Must_Generate (Ast_Ok, "same-unit call");
      Run_Body           :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Lir_Ok, 2));
      Bool_Source        : constant String :=
        "module Calls is"
        & ASCII.LF
        & "procedure Sink(Flag : boolean) is begin end;"
        & ASCII.LF
        & "procedure Run() is begin Calls.Sink(true); Calls.Sink(false); end;"
        & ASCII.LF
        & "end.";
      Unknown_Source     : constant String :=
        "module Calls is procedure Run() is begin Calls.Missing(42); end; end.";
      Unknown_Error      : constant Ir_Gen.Ir_Generator_Error :=
        Support.Must_Fail_Generate
          (Support.Must_Parse (Unknown_Source, "unknown"), "unknown");
      Unknown_Expr       : constant String :=
        "module Calls is procedure Run() is declare A : integer; begin"
        & " A := Calls.Missing(42) + 1; end; end.";
      Unknown_Expr_Error : constant Ir_Gen.Ir_Generator_Error :=
        Support.Must_Fail_Generate
          (Support.Must_Parse (Unknown_Expr, "unknown expr"), "unknown expr");
      Bool_Ast           : constant Ast.Module :=
        Support.Must_Parse (Bool_Source, "boolean calls");
      Bool_Lir           : constant Modules.Module :=
        Support.Must_Generate (Bool_Ast, "boolean calls");
      Bool_Body          :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Bool_Lir, 2));
   begin
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Run_Body) = 2, "two instructions");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 1).Operation
         = Lovelace.Lir.Opcodes.Constant_I32,
         "const");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 1).Immediate_I32 = 42,
         "const value");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 2).Operation
         = Lovelace.Lir.Opcodes.Call,
         "call");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 2).Target_Index = 1,
         "call target Sink");

      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Bool_Body) = 4,
         "boolean four instructions");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Bool_Body, 1).Immediate_I32 = 1,
         "true to 1");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Bool_Body, 3).Immediate_I32 = 0,
         "false to 0");

      --  Resolve / arity / type failures are Semantics errors; IR only reports an impossible state.
      AUnit.Assertions.Assert
        (Unknown_Error.Code = Ir_Gen.Internal_Error,
         "unresolved call is not an IR decision");
      AUnit.Assertions.Assert
        (Unknown_Expr_Error.Code = Ir_Gen.Internal_Error,
         "unresolved call expression is not an IR decision");
   end Test_Same_Unit_Calls;

   procedure Test_Statement_And_Function_Bodies (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Stmt_Source : constant String :=
        "module Calls is"
        & ASCII.LF
        & "procedure Sink(Value : integer) is begin end;"
        & ASCII.LF
        & "procedure Run() is Calls.Sink(7);"
        & ASCII.LF
        & "end.";
      Stmt_Ast    : constant Ast.Module :=
        Support.Must_Parse (Stmt_Source, "statement body");
      Stmt_Lir    : constant Modules.Module :=
        Support.Must_Generate (Stmt_Ast, "statement body");
      Run_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Stmt_Lir, 2));
      Fun_Source  : constant String :=
        "module Math is function Double(X : integer) returns integer is X * 2; end.";
      Fun_Ast     : constant Ast.Module :=
        Support.Must_Parse (Fun_Source, "function body");
      Fun_Lir     : constant Modules.Module :=
        Support.Must_Generate (Fun_Ast, "function body");
      Fun_Sub     : constant Subroutines.Subroutine :=
        Modules.Get_Subroutine (Fun_Lir, 1);
      Fun_Sig     : constant Subroutines.Signature :=
        Subroutines.Get_Signature (Fun_Sub);
      Fun_Body    : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Fun_Sub);
      Prog_Source : constant String :=
        "program Host is"
        & ASCII.LF
        & "procedure Helper() is begin end;"
        & ASCII.LF
        & "begin Host.Helper(); end.";
      Prog_Ast    : constant Ast.Module :=
        Support.Must_Parse (Prog_Source, "program-local body");
      Prog_Lir    : constant Modules.Module :=
        Support.Must_Generate (Prog_Ast, "program-local body");
      Entry_Body  : constant Lovelace.Lir.Instructions.Instruction_Sequence :=
        Subroutines.Get_Instructions (Modules.Get_Subroutine (Prog_Lir, 1));
   begin
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Run_Body) = 2,
         "statement body: const + call");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 1).Immediate_I32 = 7,
         "statement body: const 7");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Run_Body, 2).Operation
         = Lovelace.Lir.Opcodes.Call,
         "statement body: call");

      AUnit.Assertions.Assert
        (Ada.Strings.Unbounded.To_String (Fun_Sig.Name) = "Math.Double",
         "function: LIR name");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (Fun_Sig.Return_Types) = 1
         and then Lovelace.Lir.Types.Element (Fun_Sig.Return_Types, 1)
                  = Lovelace.Lir.Types.I32,
         "function: return I32");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Types.Length (Fun_Sig.Parameters) = 1,
         "function: one param");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Fun_Body) = 3,
         "function: local_get + const + mul");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Fun_Body, 1).Operation
         = Lovelace.Lir.Opcodes.Local_Get,
         "function: load X");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Fun_Body, 2).Immediate_I32 = 2,
         "function: const 2");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Fun_Body, 3).Operation
         = Lovelace.Lir.Opcodes.Mul_I32,
         "function: mul");

      AUnit.Assertions.Assert
        (Modules.Subroutine_Count (Prog_Lir) = 2,
         "program-local: entry + helper");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Entry_Body) = 1,
         "entrypoint: one call");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Entry_Body, 1).Operation
         = Lovelace.Lir.Opcodes.Call,
         "entrypoint: call");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Element (Entry_Body, 1).Target_Index = 2,
         "entrypoint: call helper");
   end Test_Statement_And_Function_Bodies;

   procedure Test_Value_Yielding_Blocks_Loops (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);

      function Op
        (Body_Seq : Lovelace.Lir.Instructions.Instruction_Sequence;
         Index    : Positive) return Lovelace.Lir.Opcodes.Opcode
      is (Lovelace.Lir.Instructions.Element (Body_Seq, Index).Operation);

      function Local
        (Body_Seq : Lovelace.Lir.Instructions.Instruction_Sequence;
         Index    : Positive) return Interfaces.Unsigned_32
      is (Lovelace.Lir.Instructions.Element (Body_Seq, Index).Local_Index);

      function Imm
        (Body_Seq : Lovelace.Lir.Instructions.Instruction_Sequence;
         Index    : Positive) return Interfaces.Integer_32
      is (Lovelace.Lir.Instructions.Element (Body_Seq, Index).Immediate_I32);

      Expr_Src         : constant String :=
        "module Demo is procedure Run() is declare X : integer; begin "
        & "X := begin := 1; end; end; end.";
      Drop_Src         : constant String :=
        "module Demo is procedure Run() is begin begin := 42; end; end; end.";
      Tup_Src          : constant String :=
        "module Demo is procedure Run() is declare A, B : integer; begin "
        & "A, B := begin := 1, 2; end; end; end.";
      Loop_Src         : constant String :=
        "module Demo is procedure Run() is declare F : boolean; X : integer; begin "
        & "F := true; X := while F do begin := 1; F := false; end; end; end.";
      If_Src           : constant String :=
        "module Demo is procedure Run() is declare X : integer; begin "
        & "X := if true then begin := 1; end else begin := 2; end; end; end.";
      Join_Src         : constant String :=
        "module Demo is procedure Run() is declare X : integer; begin "
        & "X := begin := 1; := 2; end; end; end.";
      Nested_Loop_Src  : constant String :=
        "module Demo is procedure Run() is declare F : boolean; X : integer; begin "
        & "F := true; X := begin := while F do begin := 1; F := false; end; end; "
        & "end; end.";
      Arity_Src        : constant String :=
        "module Demo is procedure Run() is declare X : integer; begin "
        & "X := begin := 1; := 1, 2; end; end; end.";
      Unit_Src         : constant String :=
        "module Demo is procedure Run() is declare X, Y : integer; begin "
        & "X := begin Y := 1; end; end; end.";
      --  Drive Expression_Type arms for unary / binary / between / cast / float.
      Type_Src         : constant String :=
        "module Demo is procedure Run() is declare X, Y : integer; F : boolean; "
        & "R : float; D : float<64>; begin "
        & "X := 3; Y := 1; F := true; "
        & "X := begin := -X; end; "
        & "F := begin := not F; end; "
        & "X := begin := X + Y; end; "
        & "X := begin := X <=> Y; end; "
        & "F := begin := 5 between 1 and 10; end; "
        & "X := begin := cast<integer>(1); end; "
        & "R := begin := cast<float>(1); end; "
        & "D := begin := cast<float<64>>(1); end; end; end.";
      Expr_Lir         : constant Modules.Module :=
        Support.Must_Generate
          (Support.Must_Parse (Expr_Src, "yielding expr"), "yielding expr");
      Drop_Lir         : constant Modules.Module :=
        Support.Must_Generate
          (Support.Must_Parse (Drop_Src, "yielding drop"), "yielding drop");
      Tup_Lir          : constant Modules.Module :=
        Support.Must_Generate
          (Support.Must_Parse (Tup_Src, "yielding tuple"), "yielding tuple");
      Loop_Lir         : constant Modules.Module :=
        Support.Must_Generate
          (Support.Must_Parse (Loop_Src, "yielding loop"), "yielding loop");
      If_Lir           : constant Modules.Module :=
        Support.Must_Generate
          (Support.Must_Parse (If_Src, "yielding if-arm"), "yielding if-arm");
      Join_Lir         : constant Modules.Module :=
        Support.Must_Generate
          (Support.Must_Parse (Join_Src, "yielding multi-site"),
           "yielding multi-site");
      Nested_Loop_Lir  : constant Modules.Module :=
        Support.Must_Generate
          (Support.Must_Parse (Nested_Loop_Src, "yielding nested loop"),
           "yielding nested loop");
      Arity_Err        : constant Ir_Gen.Ir_Generator_Error :=
        Support.Must_Fail_Generate
          (Support.Must_Parse (Arity_Src, "yielding arity mismatch ir"),
           "yielding arity mismatch ir");
      Unit_Lir         : constant Modules.Module :=
        Support.Must_Generate
          (Support.Must_Parse (Unit_Src, "yielding unit expr ir"),
           "yielding unit expr ir");
      Type_Lir         : constant Modules.Module :=
        Support.Must_Generate
          (Support.Must_Parse (Type_Src, "yielding type arms"),
           "yielding type arms");
      Expr_Body        :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Expr_Lir, 1));
      Drop_Body        :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Drop_Lir, 1));
      Tup_Body         :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Tup_Lir, 1));
      Loop_Body        :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Loop_Lir, 1));
      If_Body          :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (If_Lir, 1));
      Join_Body        :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Join_Lir, 1));
      Nested_Loop_Body :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions
            (Modules.Get_Subroutine (Nested_Loop_Lir, 1));
      Expr_Locals      : constant Natural :=
        Lovelace.Lir.Types.Length
          (Subroutines.Get_Locals (Modules.Get_Subroutine (Expr_Lir, 1)));
      Type_Body        :
        constant Lovelace.Lir.Instructions.Instruction_Sequence :=
          Subroutines.Get_Instructions (Modules.Get_Subroutine (Type_Lir, 1));
   begin
      --  X := begin := 1; end;  -> init result; store 1; get result; set X
      AUnit.Assertions.Assert (Expr_Locals = 2, "expr: X + result.1");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Type_Body) > 0,
         "yielding type arms: non-empty body");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Expr_Body) = 6, "expr: 6 ops");
      AUnit.Assertions.Assert
        (Op (Expr_Body, 1) = Lovelace.Lir.Opcodes.Constant_I32
         and then Imm (Expr_Body, 1) = 0,
         "expr: init 0");
      AUnit.Assertions.Assert
        (Op (Expr_Body, 2) = Lovelace.Lir.Opcodes.Local_Set
         and then Local (Expr_Body, 2) = 2,
         "expr: init store result");
      AUnit.Assertions.Assert
        (Op (Expr_Body, 3) = Lovelace.Lir.Opcodes.Constant_I32
         and then Imm (Expr_Body, 3) = 1,
         "expr: := 1");
      AUnit.Assertions.Assert
        (Op (Expr_Body, 4) = Lovelace.Lir.Opcodes.Local_Set
         and then Local (Expr_Body, 4) = 2,
         "expr: store result");
      AUnit.Assertions.Assert
        (Op (Expr_Body, 5) = Lovelace.Lir.Opcodes.Local_Get
         and then Local (Expr_Body, 5) = 2,
         "expr: load result");
      AUnit.Assertions.Assert
        (Op (Expr_Body, 6) = Lovelace.Lir.Opcodes.Local_Set
         and then Local (Expr_Body, 6) = 1,
         "expr: set X");

      --  Statement drop: init + store 42; no final Local_Get of result.
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Drop_Body) = 4, "drop: 4 ops");
      AUnit.Assertions.Assert
        (Op (Drop_Body, 3) = Lovelace.Lir.Opcodes.Constant_I32
         and then Imm (Drop_Body, 3) = 42,
         "drop: := 42");
      AUnit.Assertions.Assert
        (Op (Drop_Body, 4) = Lovelace.Lir.Opcodes.Local_Set, "drop: store");
      declare
         Found_Get : Boolean := False;
      begin
         for Index in 1 .. Lovelace.Lir.Instructions.Length (Drop_Body) loop
            if Op (Drop_Body, Index) = Lovelace.Lir.Opcodes.Local_Get then
               Found_Get := True;
            end if;
         end loop;
         AUnit.Assertions.Assert (not Found_Get, "drop: no Local_Get");
      end;

      --  A, B := begin := 1, 2; end;  -> two result temps; loads; set B then A (LIFO).
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Tup_Body) = 12, "tuple: 12 ops");
      AUnit.Assertions.Assert
        (Op (Tup_Body, 9) = Lovelace.Lir.Opcodes.Local_Get
         and then Local (Tup_Body, 9) = 3,
         "tuple: get result.1");
      AUnit.Assertions.Assert
        (Op (Tup_Body, 10) = Lovelace.Lir.Opcodes.Local_Get
         and then Local (Tup_Body, 10) = 4,
         "tuple: get result.2");
      AUnit.Assertions.Assert
        (Op (Tup_Body, 11) = Lovelace.Lir.Opcodes.Local_Set
         and then Local (Tup_Body, 11) = 2,
         "tuple: set B first (stack top)");
      AUnit.Assertions.Assert
        (Op (Tup_Body, 12) = Lovelace.Lir.Opcodes.Local_Set
         and then Local (Tup_Body, 12) = 1,
         "tuple: set A second");

      --  X := loop := 1; exit; end; -- result temp around loop / exit.
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Loop_Body) >= 6, "loop: ops");
      declare
         Found_Block : Boolean := False;
         Found_Get   : Boolean := False;
      begin
         for Index in 1 .. Lovelace.Lir.Instructions.Length (Loop_Body) loop
            if Op (Loop_Body, Index) = Lovelace.Lir.Opcodes.Block then
               Found_Block := True;
            end if;
            if Op (Loop_Body, Index) = Lovelace.Lir.Opcodes.Local_Get then
               Found_Get := True;
            end if;
         end loop;
         AUnit.Assertions.Assert (Found_Block, "loop: has Block");
         AUnit.Assertions.Assert (Found_Get, "loop: loads result");
      end;

      --  If-expression arms are yielding blocks (exercises Expression_Type).
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (If_Body) >= 8, "if-arm: ops");
      declare
         Found_If : Boolean := False;
      begin
         for Index in 1 .. Lovelace.Lir.Instructions.Length (If_Body) loop
            if Op (If_Body, Index) = Lovelace.Lir.Opcodes.If_Result_I32 then
               Found_If := True;
            end if;
         end loop;
         AUnit.Assertions.Assert (Found_If, "if-arm: valued if");
      end;

      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Join_Body) >= 8, "multi-site: ops");
      AUnit.Assertions.Assert
        (Lovelace.Lir.Instructions.Length (Nested_Loop_Body) >= 8,
         "nested loop: ops");
      AUnit.Assertions.Assert
        (Arity_Err.Code = Ir_Gen.Internal_Error, "arity mismatch ir");
      AUnit.Assertions.Assert
        (Modules.Subroutine_Count (Unit_Lir) >= 1, "unit expr ir");
   end Test_Value_Yielding_Blocks_Loops;

end Lovelace.Compiler.Tests.Ir_Generator;
