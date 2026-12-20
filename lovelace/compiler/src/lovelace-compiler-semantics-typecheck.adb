with Interfaces;

with Lovelace.Compiler.Literals;
with Lovelace.Compiler.Types;

package body Lovelace.Compiler.Semantics.Typecheck is

   use type Lovelace_Types.Type_Class;
   use type Types.Signedness;
   use type Types.Integer_Size;
   use type Types.Float_Size;
   use type Ast.Binary_Operator;
   use type Interfaces.Integer_32;

   function Check_Array_Target
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result;
   --  Assignability when Target is an array type.

   function Check_Boolean_Target
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result;

   function Check_Cast_From_Literal
     (Source : Lovelace_Types.Lovelace_Type;
      Target : Lovelace_Types.Lovelace_Type) return Type_Result;
   --  Cast when Source is Integer_Literal_Class.
   --  Assignability when Target is a boolean type.

   function Check_Float_Target
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result;
   --  Assignability when Target is a float type.

   function Check_Integer_Target
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result;
   --  Assignability when Target is an integer type.

   function Check_Tuple_Target
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result;
   --  Assignability when Target is a tuple type.

   function Check_Tuple_Join
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Type_Result;
   --  Component-wise join of two tuple types of equal arity.

   function Failure (Detail : String) return Assign_Result;

   function Integer_Bit_Count (Size : Types.Integer_Size) return Natural;
   --  Bit width for a concrete integer size (8/16/32/64).

   function Literal_Fits_Integer
     (Expression : Types.Type_Expression; Value : Interfaces.Integer_32)
      return Assign_Result;

   function Mismatch
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result;

   function Type_Failure (Detail : String) return Type_Result;
   --  Failed Type_Result with Detail.

   function Spaceship_Result_Type return Lovelace_Types.Lovelace_Type;
   --  Signed integer<8> result of `<=>`.

   function Is_Numeric_Operand
     (The_Type : Lovelace_Types.Lovelace_Type) return Boolean;
   --  True for Unknown, integer literals, any Integer_Class, and any Float_Class.

   function Same_Concrete_Numeric
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Boolean;
   --  True when both sides are the same concrete integer or float type.

   function Fit_Literal_Into_Numeric
     (Literal : Lovelace_Types.Lovelace_Type;
      Other   : Lovelace_Types.Lovelace_Type;
      Context : String) return Type_Result;
   --  Resolve an Integer_Literal against a concrete integer or float peer.

   function Resolve_Numeric_Pair
     (Left    : Lovelace_Types.Lovelace_Type;
      Right   : Lovelace_Types.Lovelace_Type;
      Context : String) return Type_Result;
   --  Same-concrete join after Unknown / operand-class gates.

   function Join_Numeric_Operands
     (Left    : Lovelace_Types.Lovelace_Type;
      Right   : Lovelace_Types.Lovelace_Type;
      Context : String) return Type_Result;
   --  Shared same-concrete numeric pair check; Context names the operator family in failures.

   function Type_Of_Integer_Literal (Lexeme : String) return Type_Result;
   --  Typecheck an integer literal lexeme (bare or sized/signedness-suffixed).

   function Check_Array_Target
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result
   is
      Target_Element : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.Array_Element (Target);
      Source_Element : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.Array_Element (Source);
   begin
      if Source.Class = Lovelace_Types.Array_Class
        and then Is_Same_Concrete_Type (Target_Element, Source_Element)
      then
         return (Ok => True);
      end if;
      return Mismatch (Target, Source);
   end Check_Array_Target;

   function Check_Assignable
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result is
   begin
      if Target.Class = Lovelace_Types.Unknown_Class
        or else Source.Class = Lovelace_Types.Unknown_Class
      then
         return (Ok => True);
      end if;

      case Target.Class is
         when Lovelace_Types.Unknown_Class
            | Lovelace_Types.Unit_Class
            | Lovelace_Types.Integer_Literal_Class =>
            return Mismatch (Target, Source);

         when Lovelace_Types.Boolean_Class         =>
            return Check_Boolean_Target (Target, Source);

         when Lovelace_Types.Integer_Class         =>
            return Check_Integer_Target (Target, Source);

         when Lovelace_Types.Float_Class           =>
            return Check_Float_Target (Target, Source);

         when Lovelace_Types.Tuple_Class           =>
            return Check_Tuple_Target (Target, Source);

         when Lovelace_Types.Array_Class           =>
            return Check_Array_Target (Target, Source);
      end case;
   end Check_Assignable;

   function Check_Between
     (Value : Lovelace_Types.Lovelace_Type;
      Low   : Lovelace_Types.Lovelace_Type;
      High  : Lovelace_Types.Lovelace_Type) return Type_Result
   is
      First  : Type_Result;
      Second : Type_Result;
   begin
      if Value.Class = Lovelace_Types.Unknown_Class
        or else Low.Class = Lovelace_Types.Unknown_Class
        or else High.Class = Lovelace_Types.Unknown_Class
      then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      First := Join_Numeric_Operands (Value, Low, "between");
      if not First.Ok then
         return First;
      end if;

      Second := Join_Numeric_Operands (First.The_Type, High, "between");
      if not Second.Ok then
         return Second;
      end if;

      return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);
   end Check_Between;

   function Check_Binary_Arithmetic
     (Left     : Lovelace_Types.Lovelace_Type;
      Right    : Lovelace_Types.Lovelace_Type;
      Operator : Ast.Binary_Operator) return Type_Result
   is
      Joined : constant Type_Result :=
        Join_Numeric_Operands (Left, Right, "arithmetic");
   begin
      if not Joined.Ok then
         return Joined;
      end if;

      if Operator in Ast.Modulo | Ast.Remainder
        and then Joined.The_Type.Class = Lovelace_Types.Float_Class
      then
         return Type_Failure ("mod and rem are not defined for float types");
      end if;

      return Joined;
   end Check_Binary_Arithmetic;

   function Check_Boolean_Binary
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Type_Result is
   begin
      if Left.Class = Lovelace_Types.Unknown_Class
        or else Right.Class = Lovelace_Types.Unknown_Class
      then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if Left.Class /= Lovelace_Types.Boolean_Class then
         return
           Type_Failure
             ("boolean operator left operand must be boolean, found "
              & Lovelace_Types.Image (Left));
      end if;

      if Right.Class /= Lovelace_Types.Boolean_Class then
         return
           Type_Failure
             ("boolean operator right operand must be boolean, found "
              & Lovelace_Types.Image (Right));
      end if;

      return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);
   end Check_Boolean_Binary;

   function Check_Boolean_Target
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result is
   begin
      if Source.Class = Lovelace_Types.Boolean_Class then
         return (Ok => True);
      end if;
      return Mismatch (Target, Source);
   end Check_Boolean_Target;

   function Check_Cast
     (Source : Lovelace_Types.Lovelace_Type;
      Target : Lovelace_Types.Lovelace_Type) return Type_Result is
   begin
      if Source.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Target);
      end if;

      if Target.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if Source.Class = Lovelace_Types.Integer_Literal_Class then
         return Check_Cast_From_Literal (Source, Target);
      end if;

      if Is_Same_Concrete_Type (Source, Target) then
         return (Ok => True, The_Type => Target);
      end if;

      if Lovelace_Types.Is_Numeric (Source)
        and then Lovelace_Types.Is_Numeric (Target)
      then
         return (Ok => True, The_Type => Target);
      end if;

      return
        Type_Failure
          ("cannot cast "
           & Lovelace_Types.Image (Source)
           & " to "
           & Lovelace_Types.Image (Target));
   end Check_Cast;

   function Check_Cast_From_Literal
     (Source : Lovelace_Types.Lovelace_Type;
      Target : Lovelace_Types.Lovelace_Type) return Type_Result is
   begin
      case Target.Class is
         when Lovelace_Types.Integer_Class =>
            declare
               Fit : constant Assign_Result :=
                 Literal_Fits_Integer
                   (Target.Expression, Source.Literal_Value);
            begin
               if not Fit.Ok then
                  return (Ok => False, Detail => Fit.Detail);
               end if;
               return (Ok => True, The_Type => Target);
            end;

         when Lovelace_Types.Float_Class   =>
            return (Ok => True, The_Type => Target);

         when others                       =>
            return
              Type_Failure
                ("cannot cast "
                 & Lovelace_Types.Image (Source)
                 & " to "
                 & Lovelace_Types.Image (Target));
      end case;
   end Check_Cast_From_Literal;

   function Check_Comparison
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Type_Result
   is
      Pair : constant Type_Result :=
        Join_Numeric_Operands (Left, Right, "comparison");
   begin
      if not Pair.Ok then
         return Pair;
      end if;

      if Left.Class = Lovelace_Types.Unknown_Class
        or else Right.Class = Lovelace_Types.Unknown_Class
      then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);
   end Check_Comparison;

   function Check_Equality
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Type_Result is
   begin
      if Left.Class = Lovelace_Types.Unknown_Class
        or else Right.Class = Lovelace_Types.Unknown_Class
      then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if Left.Class = Lovelace_Types.Boolean_Class
        and then Right.Class = Lovelace_Types.Boolean_Class
      then
         return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);
      end if;

      return Check_Comparison (Left, Right);
   end Check_Equality;

   function Check_Float_Target
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result is
   begin
      if Source.Class = Lovelace_Types.Float_Class
        and then Source.Expression.Float_Bit_Size
                 = Target.Expression.Float_Bit_Size
      then
         return (Ok => True);
      end if;
      return Mismatch (Target, Source);
   end Check_Float_Target;

   function Check_Index
     (Index : Lovelace_Types.Lovelace_Type) return Assign_Result is
   begin
      case Index.Class is
         when Lovelace_Types.Unknown_Class         =>
            return (Ok => True);

         when Lovelace_Types.Integer_Literal_Class =>
            case Index.Literal_Value < 0 is
               when True  =>
                  return
                    Failure ("array index literal must be in 0 .. 2^32-1");

               when False =>
                  return (Ok => True);
            end case;

         when Lovelace_Types.Integer_Class         =>
            if Index.Expression.The_Signedness = Types.Unsigned
              and then Index.Expression.Integer_Bit_Size /= Types.Bits_64
            then
               return (Ok => True);
            end if;

         when others                               =>
            null;
      end case;

      return
        Failure
          ("array index must be unsigned integer<8>, unsigned integer<16>,"
           & " unsigned integer<32>, or an integer literal in 0 .. 2^32-1,"
           & " found "
           & Lovelace_Types.Image (Index));
   end Check_Index;

   function Check_Integer_Target
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result is
   begin
      case Source.Class is
         when Lovelace_Types.Integer_Literal_Class =>
            return
              Literal_Fits_Integer (Target.Expression, Source.Literal_Value);

         when Lovelace_Types.Integer_Class         =>
            if Source.Expression.The_Signedness
              = Target.Expression.The_Signedness
              and then Source.Expression.Integer_Bit_Size
                       = Target.Expression.Integer_Bit_Size
            then
               return (Ok => True);
            end if;
            return Mismatch (Target, Source);

         when others                               =>
            return Mismatch (Target, Source);
      end case;
   end Check_Integer_Target;

   function Check_Join
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Type_Result
   is
      Left_Accepts_Right : Assign_Result;
      Right_Accepts_Left : Assign_Result;
   begin
      if Left.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Right);
      end if;

      if Right.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Left);
      end if;

      if Left.Class = Lovelace_Types.Integer_Literal_Class
        and then Right.Class = Lovelace_Types.Integer_Literal_Class
      then
         return (Ok => True, The_Type => Left);
      end if;

      if Left.Class = Lovelace_Types.Tuple_Class
        or else Right.Class = Lovelace_Types.Tuple_Class
      then
         return Check_Tuple_Join (Left, Right);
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
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Type_Result
   is
      Pair : constant Type_Result :=
        Join_Numeric_Operands (Left, Right, "spaceship");
   begin
      if not Pair.Ok then
         return Pair;
      end if;

      if Left.Class = Lovelace_Types.Unknown_Class
        or else Right.Class = Lovelace_Types.Unknown_Class
      then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      return (Ok => True, The_Type => Spaceship_Result_Type);
   end Check_Spaceship;

   function Check_Tuple_Join
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Type_Result
   is
      Left_Count  : constant Natural := Lovelace_Types.Component_Count (Left);
      Right_Count : constant Natural := Lovelace_Types.Component_Count (Right);
      Joined      : Lovelace_Types.Component_Sequence :=
        Lovelace_Types.Empty_Component_Sequence;
      Arm         : Type_Result;
   begin
      if Left.Class /= Lovelace_Types.Tuple_Class
        or else Right.Class /= Lovelace_Types.Tuple_Class
        or else Left_Count /= Right_Count
      then
         return
           Type_Failure
             ("tuple types have incompatible arity or shape "
              & Lovelace_Types.Image (Left)
              & " and "
              & Lovelace_Types.Image (Right));
      end if;
      for Index in 1 .. Left_Count loop
         Arm :=
           Check_Join
             (Lovelace_Types.Component (Left, Index),
              Lovelace_Types.Component (Right, Index));
         if not Arm.Ok then
            return Arm;
         end if;
         Lovelace_Types.Append (Joined, Arm.The_Type);
      end loop;
      return (Ok => True, The_Type => Lovelace_Types.Tuple_Type (Joined));
   end Check_Tuple_Join;

   function Check_Tuple_Target
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result
   is
      Target_Count : constant Natural :=
        Lovelace_Types.Component_Count (Target);
      Source_Count : constant Natural :=
        Lovelace_Types.Component_Count (Source);
      Component_Ok : Assign_Result;
   begin
      if Source.Class /= Lovelace_Types.Tuple_Class
        or else Target_Count /= Source_Count
      then
         return Mismatch (Target, Source);
      end if;
      for Index in 1 .. Target_Count loop
         Component_Ok :=
           Check_Assignable
             (Lovelace_Types.Component (Target, Index),
              Lovelace_Types.Component (Source, Index));
         if not Component_Ok.Ok then
            return Component_Ok;
         end if;
      end loop;
      return (Ok => True);
   end Check_Tuple_Target;

   function Check_Unary_Arithmetic
     (Operand : Lovelace_Types.Lovelace_Type) return Type_Result is
   begin
      if Operand.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if not Is_Numeric_Operand (Operand) then
         return
           Type_Failure
             ("arithmetic operand must be numeric, found "
              & Lovelace_Types.Image (Operand));
      end if;

      return (Ok => True, The_Type => Operand);
   end Check_Unary_Arithmetic;

   function Check_Unary_Not
     (Operand : Lovelace_Types.Lovelace_Type) return Type_Result is
   begin
      if Operand.Class = Lovelace_Types.Unknown_Class then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if Operand.Class /= Lovelace_Types.Boolean_Class then
         return
           Type_Failure
             ("not operand must be boolean, found "
              & Lovelace_Types.Image (Operand));
      end if;

      return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);
   end Check_Unary_Not;

   function Failure (Detail : String) return Assign_Result is
   begin
      return
        (Ok     => False,
         Detail => Ada.Strings.Unbounded.To_Unbounded_String (Detail));
   end Failure;

   function Fit_Literal_Into_Numeric
     (Literal : Lovelace_Types.Lovelace_Type;
      Other   : Lovelace_Types.Lovelace_Type;
      Context : String) return Type_Result is
   begin
      case Other.Class is
         when Lovelace_Types.Integer_Class =>
            declare
               Fit : constant Assign_Result :=
                 Literal_Fits_Integer
                   (Other.Expression, Literal.Literal_Value);
            begin
               if Fit.Ok then
                  return (Ok => True, The_Type => Other);
               end if;
               return (Ok => False, Detail => Fit.Detail);
            end;

         when Lovelace_Types.Float_Class   =>
            return
              Type_Failure
                (Context
                 & " integer literal and float require an explicit cast, found "
                 & Lovelace_Types.Image (Literal)
                 & " and "
                 & Lovelace_Types.Image (Other));

         when others                       =>
            return
              Type_Failure
                (Context
                 & " operands must have the same concrete numeric type, found "
                 & Lovelace_Types.Image (Literal)
                 & " and "
                 & Lovelace_Types.Image (Other));
      end case;
   end Fit_Literal_Into_Numeric;

   function Integer_Bit_Count (Size : Types.Integer_Size) return Natural is
   begin
      case Size is
         when Types.Bits_8  =>
            return 8;

         when Types.Bits_16 =>
            return 16;

         when Types.Bits_32 =>
            return 32;

         when Types.Bits_64 =>
            return 64;
      end case;
   end Integer_Bit_Count;

   function Is_Assignable
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Boolean
   is
      Outcome : constant Assign_Result := Check_Assignable (Target, Source);
   begin
      return Outcome.Ok;
   end Is_Assignable;

   function Is_Numeric_Operand
     (The_Type : Lovelace_Types.Lovelace_Type) return Boolean is
   begin
      case The_Type.Class is
         when Lovelace_Types.Unknown_Class
            | Lovelace_Types.Integer_Literal_Class
            | Lovelace_Types.Integer_Class
            | Lovelace_Types.Float_Class =>
            return True;

         when others                     =>
            return False;
      end case;
   end Is_Numeric_Operand;

   function Is_Same_Concrete_Type
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Boolean is
   begin
      if Left.Class /= Right.Class then
         return False;
      end if;

      case Left.Class is
         when Lovelace_Types.Unknown_Class
            | Lovelace_Types.Unit_Class
            | Lovelace_Types.Boolean_Class
            | Lovelace_Types.Integer_Literal_Class =>
            return True;

         when Lovelace_Types.Integer_Class         =>
            return
              Left.Expression.The_Signedness = Right.Expression.The_Signedness
              and then Left.Expression.Integer_Bit_Size
                       = Right.Expression.Integer_Bit_Size;

         when Lovelace_Types.Float_Class           =>
            return
              Left.Expression.Float_Bit_Size = Right.Expression.Float_Bit_Size;

         when Lovelace_Types.Tuple_Class           =>
            declare
               Count : constant Natural :=
                 Lovelace_Types.Component_Count (Left);
            begin
               if Count /= Lovelace_Types.Component_Count (Right) then
                  return False;
               end if;
               for Index in 1 .. Count loop
                  if not Is_Same_Concrete_Type
                           (Lovelace_Types.Component (Left, Index),
                            Lovelace_Types.Component (Right, Index))
                  then
                     return False;
                  end if;
               end loop;
               return True;
            end;

         when Lovelace_Types.Array_Class           =>
            return
              Is_Same_Concrete_Type
                (Lovelace_Types.Array_Element (Left),
                 Lovelace_Types.Array_Element (Right));
      end case;
   end Is_Same_Concrete_Type;

   function Join_Numeric_Operands
     (Left    : Lovelace_Types.Lovelace_Type;
      Right   : Lovelace_Types.Lovelace_Type;
      Context : String) return Type_Result is
   begin
      if Left.Class = Lovelace_Types.Unknown_Class
        or else Right.Class = Lovelace_Types.Unknown_Class
      then
         return (Ok => True, The_Type => Lovelace_Types.Unknown_Type);
      end if;

      if not Is_Numeric_Operand (Left) then
         return
           Type_Failure
             (Context
              & " left operand must be numeric, found "
              & Lovelace_Types.Image (Left));
      end if;

      if not Is_Numeric_Operand (Right) then
         return
           Type_Failure
             (Context
              & " right operand must be numeric, found "
              & Lovelace_Types.Image (Right));
      end if;

      return Resolve_Numeric_Pair (Left, Right, Context);
   end Join_Numeric_Operands;

   function Literal_Fits_Integer
     (Expression : Types.Type_Expression; Value : Interfaces.Integer_32)
      return Assign_Result
   is
      Bits : constant Natural :=
        Integer_Bit_Count (Expression.Integer_Bit_Size);
      Low  : Long_Long_Integer;
      High : Long_Long_Integer;
      Wide : constant Long_Long_Integer := Long_Long_Integer (Value);
   begin
      --  Host literals are Integer_32; every value fits signed i64, and non-negative fits u64.
      if Bits = 64 then
         if Expression.The_Signedness = Types.Unsigned and then Value < 0 then
            return
              Failure
                ("negative literal cannot be assigned to an unsigned integer");
         end if;
         return (Ok => True);
      end if;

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
               then
                 "negative literal cannot be assigned to an unsigned integer"
               else
                 "integer literal "
                 & Long_Long_Integer'Image (Wide)
                 & " is below the range of the target"));
      elsif Wide > High then
         return
           Failure
             ("integer literal "
              & Long_Long_Integer'Image (Wide)
              & " is above the range of the target");
      end if;

      return (Ok => True);
   end Literal_Fits_Integer;

   function Mismatch
     (Target : Lovelace_Types.Lovelace_Type;
      Source : Lovelace_Types.Lovelace_Type) return Assign_Result is
   begin
      return
        Failure
          ("cannot assign "
           & Lovelace_Types.Image (Source)
           & " to "
           & Lovelace_Types.Image (Target));
   end Mismatch;

   function Resolve_Numeric_Pair
     (Left    : Lovelace_Types.Lovelace_Type;
      Right   : Lovelace_Types.Lovelace_Type;
      Context : String) return Type_Result is
   begin
      if Left.Class = Lovelace_Types.Integer_Literal_Class
        and then Right.Class = Lovelace_Types.Integer_Literal_Class
      then
         return (Ok => True, The_Type => Left);
      end if;

      if Left.Class = Lovelace_Types.Integer_Literal_Class then
         return Fit_Literal_Into_Numeric (Left, Right, Context);
      end if;

      if Right.Class = Lovelace_Types.Integer_Literal_Class then
         return Fit_Literal_Into_Numeric (Right, Left, Context);
      end if;

      if Same_Concrete_Numeric (Left, Right) then
         return (Ok => True, The_Type => Left);
      end if;

      return
        Type_Failure
          (Context
           & " operands must have the same concrete numeric type, found "
           & Lovelace_Types.Image (Left)
           & " and "
           & Lovelace_Types.Image (Right));
   end Resolve_Numeric_Pair;

   function Same_Concrete_Numeric
     (Left  : Lovelace_Types.Lovelace_Type;
      Right : Lovelace_Types.Lovelace_Type) return Boolean is
   begin
      if Left.Class = Lovelace_Types.Integer_Class
        and then Right.Class = Lovelace_Types.Integer_Class
      then
         return
           Left.Expression.The_Signedness = Right.Expression.The_Signedness
           and then Left.Expression.Integer_Bit_Size
                    = Right.Expression.Integer_Bit_Size;
      end if;

      if Left.Class = Lovelace_Types.Float_Class
        and then Right.Class = Lovelace_Types.Float_Class
      then
         return
           Left.Expression.Float_Bit_Size = Right.Expression.Float_Bit_Size;
      end if;

      return False;
   end Same_Concrete_Numeric;

   function Spaceship_Result_Type return Lovelace_Types.Lovelace_Type is
   begin
      return
        Lovelace_Types.From_Expression
          (Types.Integer_Type (Types.Signed, Types.Bits_8));
   end Spaceship_Result_Type;

   function Type_Failure (Detail : String) return Type_Result is
   begin
      return
        (Ok     => False,
         Detail => Ada.Strings.Unbounded.To_Unbounded_String (Detail));
   end Type_Failure;

   function Type_Of_Integer_Literal (Lexeme : String) return Type_Result is
      Interpreted : constant Literals.Integer_Literal_Results.Result :=
        Literals.Interpret_Integer (Lexeme);
   begin
      case Interpreted.Ok is
         when False =>
            return
              (Ok     => False,
               Detail =>
                 Ada.Strings.Unbounded.To_Unbounded_String
                   ("invalid integer literal: "
                    & Ada.Strings.Unbounded.To_String
                        (Interpreted.Error.Detail)));

         when True  =>
            declare
               Evaluated : constant Literals.Integer_32_Results.Result :=
                 Literals.To_Integer_32 (Interpreted.Value);
            begin
               case Evaluated.Ok is
                  when False =>
                     return
                       (Ok     => False,
                        Detail =>
                          Ada.Strings.Unbounded.To_Unbounded_String
                            ("invalid integer literal: "
                             & Ada.Strings.Unbounded.To_String
                                 (Evaluated.Error.Detail)));

                  when True  =>
                     --  Trailing signedness/size pins a concrete integer type (disambiguates overloads).
                     --  Bare literals stay Integer_Literal_Class and match by range fit.
                     --  Suffix always starts with s/u when present; size alone is not a grammar form.
                     if Interpreted.Value.Has_Signedness then
                        declare
                           The_Signedness : constant Types.Signedness :=
                             Interpreted.Value.The_Signedness;
                           The_Size       : constant Types.Integer_Size :=
                             (if Interpreted.Value.Has_Size
                              then Interpreted.Value.The_Size
                              else Types.Bits_32);
                           Expression     : constant Types.Type_Expression :=
                             Types.Integer_Type (The_Signedness, The_Size);
                           Fit            : constant Assign_Result :=
                             Literal_Fits_Integer
                               (Expression, Evaluated.Value);
                        begin
                           if not Fit.Ok then
                              return (Ok => False, Detail => Fit.Detail);
                           end if;

                           return
                             (Ok       => True,
                              The_Type =>
                                Lovelace_Types.From_Expression (Expression));
                        end;
                     end if;

                     return
                       (Ok       => True,
                        The_Type =>
                          Lovelace_Types.Integer_Literal_Type
                            (Evaluated.Value));
               end case;
            end;
      end case;
   end Type_Of_Integer_Literal;

   function Type_Of_Literal
     (The_Expression : Ast.Expression) return Type_Result
   is
      Lexeme : constant String :=
        Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
   begin
      case The_Expression.Kind is
         when Ast.Boolean_Literal  =>
            return (Ok => True, The_Type => Lovelace_Types.Boolean_Type);

         when Ast.Integer_Literal  =>
            return Type_Of_Integer_Literal (Lexeme);

         when Ast.Name_Reference
            | Ast.Unary_Expression
            | Ast.Binary_Expression
            | Ast.Group_Expression
            | Ast.Between_Expression
            | Ast.If_Expression
            | Ast.Cast_Expression
            | Ast.Block_Expression
            | Ast.Loop_Expression
            | Ast.Call_Expression
            | Ast.Index_Expression =>
            return
              (Ok     => False,
               Detail =>
                 Ada.Strings.Unbounded.To_Unbounded_String
                   ("expression is not a literal"));
      end case;
   end Type_Of_Literal;

end Lovelace.Compiler.Semantics.Typecheck;
