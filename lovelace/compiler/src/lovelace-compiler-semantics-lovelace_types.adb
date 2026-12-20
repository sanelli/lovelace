with Ada.Strings.Unbounded;

package body Lovelace.Compiler.Semantics.Lovelace_Types is

   use type Types.Signedness;
   use type Types.Integer_Size;
   use type Types.Float_Size;
   use type Types.Type_Kind;
   use type Types.Type_Expression_Access;

   function Array_Image (The_Type : Lovelace_Type) return String;
   --  Image for Array_Class (`array<T>`).

   function Bits_Image (Size : Types.Integer_Size) return String;

   function Integer_Class_Image (The_Type : Lovelace_Type) return String;
   --  Image for Integer_Class (signedness + optional bit-size suffix).

   function Tuple_Image (The_Type : Lovelace_Type) return String;
   --  Image for Tuple_Class component sequence.

   procedure Append
     (Sequence : in out Component_Sequence; Component : Lovelace_Type) is
   begin
      Sequence.Items.Append (Component);
   end Append;

   function Array_Element (The_Type : Lovelace_Type) return Lovelace_Type is
   begin
      if The_Type.Class /= Array_Class then
         return Unknown_Type;
      end if;
      return From_Expression (Types.Array_Element (The_Type.Expression));
   end Array_Element;

   function Array_Image (The_Type : Lovelace_Type) return String is
   begin
      return "array<" & Image (Array_Element (The_Type)) & ">";
   end Array_Image;

   function Bits_Image (Size : Types.Integer_Size) return String is
   begin
      case Size is
         when Types.Bits_8  =>
            return "8";

         when Types.Bits_16 =>
            return "16";

         when Types.Bits_32 =>
            return "32";

         when Types.Bits_64 =>
            return "64";
      end case;
   end Bits_Image;

   function Boolean_Type return Lovelace_Type is
   begin
      return
        (Class         => Boolean_Class,
         Expression    => Types.Boolean_Type,
         Literal_Value => 0,
         Components    => null);
   end Boolean_Type;

   function Component
     (The_Type : Lovelace_Type; Index : Positive) return Lovelace_Type
   is
      Cursor : Component_Node_Access := The_Type.Components;
      Step   : Positive := 1;
   begin
      if The_Type.Class /= Tuple_Class or else Cursor = null then
         return Unknown_Type;
      end if;
      while Cursor /= null loop
         if Step = Index then
            return Cursor.Value;
         end if;
         Cursor := Cursor.Next;
         Step := Step + 1;
      end loop;
      return Unknown_Type;
   end Component;

   function Component_Count (The_Type : Lovelace_Type) return Natural is
      Cursor : Component_Node_Access := The_Type.Components;
      Count  : Natural := 0;
   begin
      if The_Type.Class /= Tuple_Class then
         return 0;
      end if;
      while Cursor /= null loop
         Count := Count + 1;
         Cursor := Cursor.Next;
      end loop;
      return Count;
   end Component_Count;

   function Element
     (Sequence : Component_Sequence; Index : Positive) return Lovelace_Type is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Empty_Component_Sequence return Component_Sequence is
   begin
      return (Items => Component_Vectors.Empty_Vector);
   end Empty_Component_Sequence;

   function From_Expression
     (Expression : Types.Type_Expression) return Lovelace_Type is
   begin
      case Expression.Kind is
         when Types.Unit         =>
            return
              (Class         => Unit_Class,
               Expression    => Expression,
               Literal_Value => 0,
               Components    => null);

         when Types.Boolean_Kind =>
            return
              (Class         => Boolean_Class,
               Expression    => Expression,
               Literal_Value => 0,
               Components    => null);

         when Types.Integer_Kind =>
            return
              (Class         => Integer_Class,
               Expression    => Expression,
               Literal_Value => 0,
               Components    => null);

         when Types.Float_Kind   =>
            return
              (Class         => Float_Class,
               Expression    => Expression,
               Literal_Value => 0,
               Components    => null);

         when Types.Array_Kind   =>
            if Expression.Element = null then
               return Unknown_Type;
            end if;
            return
              (Class         => Array_Class,
               Expression    => Expression,
               Literal_Value => 0,
               Components    => null);
      end case;
   end From_Expression;

   function Image (The_Type : Lovelace_Type) return String is
   begin
      case The_Type.Class is
         when Unknown_Class         =>
            return "<unknown>";

         when Unit_Class            =>
            return "unit";

         when Boolean_Class         =>
            return "boolean";

         when Integer_Literal_Class =>
            return
              "integer literal "
              & Interfaces.Integer_32'Image (The_Type.Literal_Value);

         when Integer_Class         =>
            return Integer_Class_Image (The_Type);

         when Float_Class           =>
            return
              (if The_Type.Expression.Float_Bit_Size = Types.Bits_64
               then "float<64>"
               else "float<32>");

         when Tuple_Class           =>
            return Tuple_Image (The_Type);

         when Array_Class           =>
            return Array_Image (The_Type);
      end case;
   end Image;

   function Integer_Class_Image (The_Type : Lovelace_Type) return String is
      Sign     : constant String :=
        (if The_Type.Expression.The_Signedness = Types.Unsigned
         then "unsigned "
         else "");
      Bit_Text : constant String :=
        Bits_Image (The_Type.Expression.Integer_Bit_Size);
      Size     : constant String :=
        (if The_Type.Expression.Integer_Bit_Size = Types.Bits_32
         then ""
         else "<" & Bit_Text & ">");
   begin
      return Sign & "integer" & Size;
   end Integer_Class_Image;

   function Integer_Literal_Type
     (Value : Interfaces.Integer_32) return Lovelace_Type is
   begin
      return
        (Class         => Integer_Literal_Class,
         Expression    => Types.Integer_Type (Types.Signed, Types.Bits_32),
         Literal_Value => Value,
         Components    => null);
   end Integer_Literal_Type;

   function Is_Integral (The_Type : Lovelace_Type) return Boolean is
   begin
      return The_Type.Class in Integer_Class | Integer_Literal_Class;
   end Is_Integral;

   function Is_Numeric (The_Type : Lovelace_Type) return Boolean is
   begin
      return Is_Integral (The_Type) or else The_Type.Class = Float_Class;
   end Is_Numeric;

   function Length (Sequence : Component_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Tuple_Image (The_Type : Lovelace_Type) return String is
      Count  : constant Natural := Component_Count (The_Type);
      Buffer : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.To_Unbounded_String ("(");
   begin
      for Index in 1 .. Count loop
         if Index > 1 then
            Ada.Strings.Unbounded.Append (Buffer, ", ");
         end if;
         Ada.Strings.Unbounded.Append
           (Buffer, Image (Component (The_Type, Index)));
      end loop;
      Ada.Strings.Unbounded.Append (Buffer, ")");
      return Ada.Strings.Unbounded.To_String (Buffer);
   end Tuple_Image;

   function Tuple_Type (Components : Component_Sequence) return Lovelace_Type
   is
      Head    : Component_Node_Access := null;
      Tail    : Component_Node_Access := null;
      Current : Component_Node_Access;
   begin
      if Length (Components) < 2 then
         return Unknown_Type;
      end if;
      for Index in 1 .. Length (Components) loop
         Current :=
           new Component_Node'
             (Value => Element (Components, Index), Next => null);
         if Head = null then
            Head := Current;
         else
            Tail.Next := Current;
         end if;
         Tail := Current;
      end loop;
      return
        (Class         => Tuple_Class,
         Expression    => Types.Unit_Type,
         Literal_Value => 0,
         Components    => Head);
   end Tuple_Type;

   function Unknown_Type return Lovelace_Type is
   begin
      return
        (Class         => Unknown_Class,
         Expression    => Types.Unit_Type,
         Literal_Value => 0,
         Components    => null);
   end Unknown_Type;

end Lovelace.Compiler.Semantics.Lovelace_Types;
