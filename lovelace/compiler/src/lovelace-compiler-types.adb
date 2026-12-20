package body Lovelace.Compiler.Types is

   function Same_Array_Element
     (Left : Type_Expression; Right : Type_Expression) return Boolean;
   --  True when two array expressions have equal element types.

   overriding
   function "="
     (Left : Type_Expression; Right : Type_Expression) return Boolean is
   begin
      if Left.Kind /= Right.Kind then
         return False;
      end if;

      case Left.Kind is
         when Unit | Boolean_Kind =>
            return True;

         when Integer_Kind        =>
            return
              Left.The_Signedness = Right.The_Signedness
              and then Left.Integer_Bit_Size = Right.Integer_Bit_Size;

         when Float_Kind          =>
            return Left.Float_Bit_Size = Right.Float_Bit_Size;

         when Array_Kind          =>
            return Same_Array_Element (Left, Right);
      end case;
   end "=";

   function Array_Element (The_Type : Type_Expression) return Type_Expression
   is
   begin
      if The_Type.Kind /= Array_Kind or else The_Type.Element = null then
         return Unit_Type;
      end if;
      return The_Type.Element.all;
   end Array_Element;

   function Array_Type (Element_Type : Type_Expression) return Type_Expression
   is
   begin
      return
        (Kind             => Array_Kind,
         The_Signedness   => Signed,
         Integer_Bit_Size => Bits_32,
         Float_Bit_Size   => Bits_32,
         Element          => new Type_Expression'(Element_Type));
   end Array_Type;

   function Boolean_Type return Type_Expression is
   begin
      return
        (Kind             => Boolean_Kind,
         The_Signedness   => Signed,
         Integer_Bit_Size => Bits_32,
         Float_Bit_Size   => Bits_32,
         Element          => null);
   end Boolean_Type;

   function Float_Type (The_Size : Float_Size) return Type_Expression is
   begin
      return
        (Kind             => Float_Kind,
         The_Signedness   => Signed,
         Integer_Bit_Size => Bits_32,
         Float_Bit_Size   => The_Size,
         Element          => null);
   end Float_Type;

   function Integer_Type
     (The_Signedness : Signedness; The_Size : Integer_Size)
      return Type_Expression is
   begin
      return
        (Kind             => Integer_Kind,
         The_Signedness   => The_Signedness,
         Integer_Bit_Size => The_Size,
         Float_Bit_Size   => Bits_32,
         Element          => null);
   end Integer_Type;

   function Same_Array_Element
     (Left : Type_Expression; Right : Type_Expression) return Boolean is
   begin
      if Left.Element = null or else Right.Element = null then
         return Left.Element = Right.Element;
      end if;
      return Left.Element.all = Right.Element.all;
   end Same_Array_Element;

   function Unit_Type return Type_Expression is
   begin
      return
        (Kind             => Unit,
         The_Signedness   => Signed,
         Integer_Bit_Size => Bits_32,
         Float_Bit_Size   => Bits_32,
         Element          => null);
   end Unit_Type;

end Lovelace.Compiler.Types;
