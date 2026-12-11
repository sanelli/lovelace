with Interfaces;

with Lovelace.Compiler.Literals;
with Lovelace.Compiler.Types;

package body Lovelace.Compiler.Semantics.Typecheck is

   use type Lovelace_Types.Type_Class;
   use type Types.Signedness;
   use type Types.Integer_Size;
   use type Types.Float_Size;

   function Check_Boolean_Target
     (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Assign_Result;
   --  Assignability when Target is a boolean type.

   function Check_Float_Target
     (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Assign_Result;
   --  Assignability when Target is a float type.

   function Check_Integer_Target
     (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Assign_Result;
   --  Assignability when Target is an integer type.

   function Failure (Detail : String) return Assign_Result;

   function Literal_Fits_Integer
     (Expression : Types.Type_Expression; Value : Interfaces.Integer_32) return Assign_Result;

   function Mismatch
     (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Assign_Result;

   function Type_Failure (Detail : String) return Type_Result;
   --  Failed Type_Result with Detail.

   function Default_Arithmetic_Type return Lovelace_Types.Lovelace_Type;
   --  Signed integer / integer<32> result of arithmetic in this slice.

   function Spaceship_Result_Type return Lovelace_Types.Lovelace_Type;
   --  Signed integer<8> result of `<=>`.

   function Is_Arithmetic_Operand (The_Type : Lovelace_Types.Lovelace_Type) return Boolean;
   --  True for Unknown, integer literals, and signed integer / integer<32>.

   function Check_Integer_Pair
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type; Context : String) return Type_Result;
   --  Shared integer-slice pair check; Context names the operator family in failures.

   function Type_Of_Integer_Literal (Lexeme : String) return Type_Result;
   --  Typecheck an integer literal lexeme (bare or sized/signedness-suffixed).

   function Check_Assignable
     (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Assign_Result is
   begin
      if Target.Class = Lovelace_Types.Unknown_Class or else Source.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True);
      end if;

      case Target.Class is
         when Lovelace_Types.Unknown_Class | Lovelace_Types.Unit_Class | Lovelace_Types.Integer_Literal_Class =>
            return Mismatch (Target, Source);

         when Lovelace_Types.Boolean_Class                                                                    =>
            return Check_Boolean_Target (Target, Source);

         when Lovelace_Types.Integer_Class                                                                    =>
            return Check_Integer_Target (Target, Source);

         when Lovelace_Types.Float_Class                                                                      =>
            return Check_Float_Target (Target, Source);
      end case;
   end Check_Assignable;

   function Check_Between
     (Value : Lovelace_Types.Lovelace_Type; Low : Lovelace_Types.Lovelace_Type; High : Lovelace_Types.Lovelace_Type)
      return Type_Result
   is
      Left_Pair : Type_Result;
   begin
      if Value.Class = Lovelace_Types.Unknown_Class
        or else Low.Class = Lovelace_Types.Unknown_Class
        or else High.Class = Lovelace_Types.Unknown_Class
      then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      Left_Pair := Check_Integer_Pair (Low, Value, "between");
      if not Left_Pair.Ok then
         return Left_Pair;
      end if;

      Left_Pair := Check_Integer_Pair (Value, High, "between");
      if not Left_Pair.Ok then
         return Left_Pair;
      end if;

      return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);
   end Check_Between;

   function Check_Binary_Arithmetic
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result
   is
      Pair : constant Type_Result := Check_Integer_Pair (Left, Right, "arithmetic");
   begin
      if not Pair.Ok then
         return Pair;
      end if;

      if Left.Class = Lovelace_Types.Unknown_Class or else Right.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      return (Ok => True, The_Type => Default_Arithmetic_Type);
   end Check_Binary_Arithmetic;

   function Check_Boolean_Binary
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result is
   begin
      if Left.Class = Lovelace_Types.Unknown_Class or else Right.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if Left.Class /= Lovelace_Types.Boolean_Class then
         return Type_Failure ("boolean operator left operand must be boolean, found " & Lovelace_Types.Image (Left));
      end if;

      if Right.Class /= Lovelace_Types.Boolean_Class then
         return Type_Failure ("boolean operator right operand must be boolean, found " & Lovelace_Types.Image (Right));
      end if;

      return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);
   end Check_Boolean_Binary;

   function Check_Boolean_Target
     (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Assign_Result is
   begin
      if Source.Class = Lovelace_Types.Boolean_Class then
         return (Ok => True);
      end if;
      return Mismatch (Target, Source);
   end Check_Boolean_Target;

   function Check_Comparison
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result
   is
      Pair : constant Type_Result := Check_Integer_Pair (Left, Right, "comparison");
   begin
      if not Pair.Ok then
         return Pair;
      end if;

      if Left.Class = Lovelace_Types.Unknown_Class or else Right.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);
   end Check_Comparison;

   function Check_Equality
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result is
   begin
      if Left.Class = Lovelace_Types.Unknown_Class or else Right.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if Left.Class = Lovelace_Types.Boolean_Class and then Right.Class = Lovelace_Types.Boolean_Class then
         return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);
      end if;

      return Check_Comparison (Left, Right);
   end Check_Equality;

   function Check_Float_Target
     (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Assign_Result is
   begin
      if Source.Class = Lovelace_Types.Float_Class
        and then Source.Expression.Float_Bit_Size = Target.Expression.Float_Bit_Size
      then
         return (Ok => True);
      end if;
      return Mismatch (Target, Source);
   end Check_Float_Target;

   function Check_Integer_Pair
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type; Context : String) return Type_Result is
   begin
      if Left.Class = Lovelace_Types.Unknown_Class or else Right.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if not Is_Arithmetic_Operand (Left) then
         return
           Type_Failure
             (Context & " left operand must be integer or integer<32>, found " & Lovelace_Types.Image (Left));
      end if;

      if not Is_Arithmetic_Operand (Right) then
         return
           Type_Failure
             (Context & " right operand must be integer or integer<32>, found " & Lovelace_Types.Image (Right));
      end if;

      return (Ok => True, The_Type => Default_Arithmetic_Type);
   end Check_Integer_Pair;

   function Check_Integer_Target
     (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Assign_Result is
   begin
      case Source.Class is
         when Lovelace_Types.Integer_Literal_Class =>
            return Literal_Fits_Integer (Target.Expression, Source.Literal_Value);

         when Lovelace_Types.Integer_Class         =>
            if Source.Expression.The_Signedness = Target.Expression.The_Signedness
              and then Source.Expression.Integer_Bit_Size = Target.Expression.Integer_Bit_Size
            then
               return (Ok => True);
            end if;
            return Mismatch (Target, Source);

         when others                               =>
            return Mismatch (Target, Source);
      end case;
   end Check_Integer_Target;

   function Check_Join (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result is
      Left_Accepts_Right : Assign_Result;
      Right_Accepts_Left : Assign_Result;
   begin
      if Left.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Right);
      end if;

      if Right.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Left);
      end if;

      if Left.Class = Lovelace_Types.Integer_Literal_Class and then Right.Class = Lovelace_Types.Integer_Literal_Class
      then
         return (Ok => True, The_Type => Left);
      end if;

      Left_Accepts_Right := Check_Assignable (Left, Right);
      Right_Accepts_Left := Check_Assignable (Right, Left);

      if Left_Accepts_Right.Ok then
         return (Ok => True, The_Type => Left);
      end if;

      if Right_Accepts_Left.Ok then
         return (Ok => True, The_Type => Right);
      end if;

      return
        Type_Failure
          ("if-expression arms have incompatible types "
           & Lovelace_Types.Image (Left)
           & " and "
           & Lovelace_Types.Image (Right));
   end Check_Join;

   function Check_Spaceship
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result
   is
      Pair : constant Type_Result := Check_Integer_Pair (Left, Right, "spaceship");
   begin
      if not Pair.Ok then
         return Pair;
      end if;

      if Left.Class = Lovelace_Types.Unknown_Class or else Right.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      return (Ok => True, The_Type => Spaceship_Result_Type);
   end Check_Spaceship;

   function Check_Unary_Arithmetic (Operand : Lovelace_Types.Lovelace_Type) return Type_Result is
   begin
      if Operand.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if not Is_Arithmetic_Operand (Operand) then
         return
           Type_Failure ("arithmetic operand must be integer or integer<32>, found " & Lovelace_Types.Image (Operand));
      end if;

      return (Ok => True, The_Type => Default_Arithmetic_Type);
   end Check_Unary_Arithmetic;

   function Check_Unary_Not (Operand : Lovelace_Types.Lovelace_Type) return Type_Result is
   begin
      if Operand.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if Operand.Class /= Lovelace_Types.Boolean_Class then
         return Type_Failure ("not operand must be boolean, found " & Lovelace_Types.Image (Operand));
      end if;

      return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);
   end Check_Unary_Not;

   function Default_Arithmetic_Type return Lovelace_Types.Lovelace_Type is
   begin
      return Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_32));
   end Default_Arithmetic_Type;

   function Failure (Detail : String) return Assign_Result is
   begin
      return (Ok => False, Detail => Ada.Strings.Unbounded.To_Unbounded_String (Detail));
   end Failure;

   function Is_Arithmetic_Operand (The_Type : Lovelace_Types.Lovelace_Type) return Boolean is
   begin
      case The_Type.Class is
         when Lovelace_Types.Unknown_Class | Lovelace_Types.Integer_Literal_Class =>
            return True;

         when Lovelace_Types.Integer_Class                                        =>
            return
              The_Type.Expression.The_Signedness = Types.Signed
              and then The_Type.Expression.Integer_Bit_Size = Types.Bits_32;

         when others                                                              =>
            return False;
      end case;
   end Is_Arithmetic_Operand;

   function Is_Assignable (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Boolean
   is
      Outcome : constant Assign_Result := Check_Assignable (Target, Source);
   begin
      return Outcome.Ok;
   end Is_Assignable;

   function Literal_Fits_Integer
     (Expression : Types.Type_Expression; Value : Interfaces.Integer_32) return Assign_Result
   is
      Bits : Natural;
      Low  : Long_Long_Integer;
      High : Long_Long_Integer;
      Wide : constant Long_Long_Integer := Long_Long_Integer (Value);
   begin
      case Expression.Integer_Bit_Size is
         when Types.Bits_8  =>
            Bits := 8;

         when Types.Bits_16 =>
            Bits := 16;

         when Types.Bits_32 =>
            Bits := 32;

         when Types.Bits_64 =>
            return Failure ("a 64-bit integer cannot take an integer literal in this slice");
      end case;

      case Expression.The_Signedness is
         when Types.Signed   =>
            Low := -(2**(Bits - 1));
            High := 2**(Bits - 1) - 1;

         when Types.Unsigned =>
            Low := 0;
            High := 2**Bits - 1;
      end case;

      if Wide < Low then
         return
           Failure
             ((if Expression.The_Signedness = Types.Unsigned
               then "negative literal cannot be assigned to an unsigned integer"
               else "integer literal " & Long_Long_Integer'Image (Wide) & " is below the range of the target"));
      elsif Wide > High then
         return Failure ("integer literal " & Long_Long_Integer'Image (Wide) & " is above the range of the target");
      end if;

      return (Ok => True);
   end Literal_Fits_Integer;

   function Mismatch (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Assign_Result
   is
   begin
      return Failure ("cannot assign " & Lovelace_Types.Image (Source) & " to " & Lovelace_Types.Image (Target));
   end Mismatch;

   function Spaceship_Result_Type return Lovelace_Types.Lovelace_Type is
   begin
      return Lovelace_Types.From_Expression (Types.Integer_Type (Types.Signed, Types.Bits_8));
   end Spaceship_Result_Type;

   function Type_Failure (Detail : String) return Type_Result is
   begin
      return (Ok => False, Detail => Ada.Strings.Unbounded.To_Unbounded_String (Detail));
   end Type_Failure;

   function Type_Of_Integer_Literal (Lexeme : String) return Type_Result is
      Interpreted : constant Literals.Integer_Literal_Results.Result := Literals.Interpret_Integer (Lexeme);
   begin
      case Interpreted.Ok is
         when False =>
            return
              (Ok     => False,
               Detail =>
                 Ada.Strings.Unbounded.To_Unbounded_String
                   ("invalid integer literal: " & Ada.Strings.Unbounded.To_String (Interpreted.Error.Detail)));

         when True  =>
            declare
               Evaluated : constant Literals.Integer_32_Results.Result := Literals.To_Integer_32 (Interpreted.Value);
            begin
               case Evaluated.Ok is
                  when False =>
                     return
                       (Ok     => False,
                        Detail =>
                          Ada.Strings.Unbounded.To_Unbounded_String
                            ("invalid integer literal: " & Ada.Strings.Unbounded.To_String (Evaluated.Error.Detail)));

                  when True  =>
                     --  Trailing signedness/size pins a concrete integer type (disambiguates overloads).
                     --  Bare literals stay Integer_Literal_Class and match by range fit.
                     --  Suffix always starts with s/u when present; size alone is not a grammar form.
                     if Interpreted.Value.Has_Signedness then
                        declare
                           The_Signedness : constant Types.Signedness := Interpreted.Value.The_Signedness;
                           The_Size       : constant Types.Integer_Size :=
                             (if Interpreted.Value.Has_Size then Interpreted.Value.The_Size else Types.Bits_32);
                           Expression     : constant Types.Type_Expression :=
                             Types.Integer_Type (The_Signedness, The_Size);
                           Fit            : constant Assign_Result :=
                             Literal_Fits_Integer (Expression, Evaluated.Value);
                        begin
                           if not Fit.Ok then
                              return (Ok => False, Detail => Fit.Detail);
                           end if;

                           return (Ok => True, The_Type => Lovelace_Types.From_Expression (Expression));
                        end;
                     end if;

                     return (Ok => True, The_Type => Lovelace_Types.Integer_Literal_Type (Evaluated.Value));
               end case;
            end;
      end case;
   end Type_Of_Integer_Literal;

   function Type_Of_Literal (The_Expression : Ast.Expression) return Type_Result is
      Lexeme : constant String := Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
   begin
      case The_Expression.Kind is
         when Ast.Boolean_Literal =>
            return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);

         when Ast.Integer_Literal =>
            return Type_Of_Integer_Literal (Lexeme);

         when Ast.Name_Reference
            | Ast.Unary_Expression
            | Ast.Binary_Expression
            | Ast.Group_Expression
            | Ast.Between_Expression
            | Ast.If_Expression
            | Ast.Cast_Expression =>
            return (Ok => False, Detail => Ada.Strings.Unbounded.To_Unbounded_String ("expression is not a literal"));
      end case;
   end Type_Of_Literal;

end Lovelace.Compiler.Semantics.Typecheck;
