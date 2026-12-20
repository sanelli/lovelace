with Ada.Containers.Vectors;
with Interfaces;

with Lovelace.Compiler.Types;

--  Semantic type model (Lovelace_Type) shared by assignment and call checking.
--  Distinct from the syntactic Types.Type_Expression: it adds literal, unknown, and tuple classes.

package Lovelace.Compiler.Semantics.Lovelace_Types is

   --  Hierarchy of type classes.
   --  Integer_Literal_Class values are integral but not yet bound to a width.
   --  @enum Unknown_Class Result of an earlier error; assignable both ways to avoid cascades.
   --  @enum Unit_Class No value.
   --  @enum Boolean_Class Boolean.
   --  @enum Integer_Class Signed or unsigned integer with a bit size.
   --  @enum Float_Class Floating-point with a bit size.
   --  @enum Integer_Literal_Class An integer literal with a known value.
   --  @enum Tuple_Class Ordered product of n >= 2 component Lovelace_Types.
   --  @enum Array_Class Array of one element type (`array<T>`).
   type Type_Class is
     (Unknown_Class,
      Unit_Class,
      Boolean_Class,
      Integer_Class,
      Float_Class,
      Integer_Literal_Class,
      Tuple_Class,
      Array_Class);

   --  Linked list of tuple components (mutually recursive with Lovelace_Type).
   type Component_Node;
   type Component_Node_Access is access Component_Node;

   --  One semantic type.
   --  @field Class Which class of type this is.
   --  @field Expression Concrete shape for Unit/Boolean/Integer/Float/Array classes.
   --  @field Literal_Value Value when Class is Integer_Literal_Class.
   --  @field Components Head of component list when Class is Tuple_Class (null otherwise).
   type Lovelace_Type is record
      Class         : Type_Class := Unknown_Class;
      Expression    : Types.Type_Expression := Types.Unit_Type;
      Literal_Value : Interfaces.Integer_32 := 0;
      Components    : Component_Node_Access := null;
   end record;

   type Component_Node is record
      Value : Lovelace_Type;
      Next  : Component_Node_Access := null;
   end record;

   --  Ordered list of Lovelace_Type used to build Tuple_Class values.
   type Component_Sequence is private;

   --  Empty component sequence.
   --  @return Sequence with length 0.
   function Empty_Component_Sequence return Component_Sequence;

   --  Append Component to Sequence.
   --  @param Sequence Sequence to extend.
   --  @param Component Component type to append.
   procedure Append
     (Sequence : in out Component_Sequence; Component : Lovelace_Type);

   --  Number of components in Sequence.
   --  @param Sequence Component list.
   --  @return Length.
   function Length (Sequence : Component_Sequence) return Natural;

   --  Component at Index (1-based).
   --  @param Sequence Component list.
   --  @param Index 1-based index.
   --  @return Component type.
   function Element
     (Sequence : Component_Sequence; Index : Positive) return Lovelace_Type;

   --  Build a Tuple_Class type from Components (Length must be >= 2).
   --  @param Components Ordered component types.
   --  @return Tuple type, or Unknown_Type when Length < 2.
   function Tuple_Type (Components : Component_Sequence) return Lovelace_Type;

   --  Component count when The_Type is Tuple_Class; otherwise 0.
   --  @param The_Type Type to query.
   --  @return Number of tuple components.
   function Component_Count (The_Type : Lovelace_Type) return Natural;

   --  Tuple component at Index when The_Type is Tuple_Class.
   --  @param The_Type Tuple type.
   --  @param Index 1-based component index.
   --  @return Component type (Unknown_Type if not a tuple / out of range).
   function Component
     (The_Type : Lovelace_Type; Index : Positive) return Lovelace_Type;

   --  Element type when The_Type is Array_Class.
   --  @param The_Type Array type.
   --  @return Element Lovelace_Type (Unknown_Type if not an array).
   function Array_Element (The_Type : Lovelace_Type) return Lovelace_Type;

   --  The unknown (error) type.
   --  @return Type with Class Unknown_Class.
   function Unknown_Type return Lovelace_Type;

   --  The boolean type.
   --  @return Type with Class Boolean_Class.
   function Boolean_Type return Lovelace_Type;

   --  Type of an integer literal with Value.
   --  @param Value Evaluated literal value.
   --  @return Type with Class Integer_Literal_Class.
   function Integer_Literal_Type
     (Value : Interfaces.Integer_32) return Lovelace_Type;

   --  Lift a syntactic type expression into the semantic model.
   --  @param Expression Frontend type expression.
   --  @return Matching semantic type.
   function From_Expression
     (Expression : Types.Type_Expression) return Lovelace_Type;

   --  True for integer and integer-literal types.
   --  @param The_Type Type to query.
   --  @return True iff integral.
   function Is_Integral (The_Type : Lovelace_Type) return Boolean;

   --  True for integral and float types.
   --  @param The_Type Type to query.
   --  @return True iff numeric.
   function Is_Numeric (The_Type : Lovelace_Type) return Boolean;

   --  Human-readable spelling for diagnostics (for example "unsigned integer<8>").
   --  @param The_Type Type to describe.
   --  @return UTF-8 description.
   function Image (The_Type : Lovelace_Type) return String;

private

   package Component_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Lovelace_Type);

   type Component_Sequence is record
      Items : Component_Vectors.Vector;
   end record;

end Lovelace.Compiler.Semantics.Lovelace_Types;
