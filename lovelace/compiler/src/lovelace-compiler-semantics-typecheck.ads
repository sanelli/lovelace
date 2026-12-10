with Ada.Strings.Unbounded;

with Lovelace.Compiler.Ast;
with Lovelace.Compiler.Semantics.Lovelace_Types;

--  Typechecker API shared by `:=` and call actuals against formals.

package Lovelace.Compiler.Semantics.Typecheck is

   package Lovelace_Types renames Lovelace.Compiler.Semantics.Lovelace_Types;

   --  Outcome of a type query that can fail with a message.
   --  @disc Ok True when the query succeeded.
   --  @field The_Type Computed type when Ok is True.
   --  @field Detail Explanation when Ok is False.
   type Type_Result (Ok : Boolean := True) is record
      case Ok is
         when True =>
            The_Type : Lovelace_Types.Lovelace_Type;

         when False =>
            Detail : Ada.Strings.Unbounded.Unbounded_String;
      end case;
   end record;

   --  Outcome of an assignability check.
   --  @disc Ok True when the source may be stored into the target.
   --  @field Detail Explanation when Ok is False.
   type Assign_Result (Ok : Boolean := True) is record
      case Ok is
         when True =>
            null;

         when False =>
            Detail : Ada.Strings.Unbounded.Unbounded_String;
      end case;
   end record;

   --  Type of a literal expression (integer or boolean literal).
   --  Bare integer literals are Integer_Literal_Class (match targets by range).
   --  Integer lexemes with a signedness and/or size suffix (`1s8`, `255u8`, `2s`) are
   --  typed as that concrete Integer_Class when the value fits (else failure).
   --  @param The_Expression Expression with Kind Integer_Literal or Boolean_Literal.
   --  @return Literal type, or failure when the lexeme is not a valid literal.
   function Type_Of_Literal (The_Expression : Ast.Expression) return Type_Result;

   --  Result type of unary `+` / `-` when Operand is arithmetic-compatible.
   --  Accepted operands: Unknown (cascades), Integer_Literal_Class, or signed integer / integer<32>.
   --  @param Operand Type of the unary operand.
   --  @return Signed integer (32-bit) or Unknown, or failure when Operand is not allowed.
   function Check_Unary_Arithmetic (Operand : Lovelace_Types.Lovelace_Type) return Type_Result;

   --  Result type of binary `+` `-` `*` `/` `mod` `rem` when both operands are arithmetic-compatible.
   --  @param Left Type of the left operand.
   --  @param Right Type of the right operand.
   --  @return Signed integer (32-bit) or Unknown, or failure naming the bad operand.
   function Check_Binary_Arithmetic
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result;

   --  Result type of relational `<` `>` `<=` `>=` `=` `<>` on the integer slice -> `boolean`.
   --  Integer relational ops only; boolean `=` / `<>` go through Check_Equality.
   --  @param Left Type of the left operand.
   --  @param Right Type of the right operand.
   --  @return Boolean or Unknown, or failure naming the bad operand.
   function Check_Comparison
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result;

   --  Result type of `=` / `<>` when both operands are boolean or both are integer-slice -> `boolean`.
   --  @param Left Type of the left operand.
   --  @param Right Type of the right operand.
   --  @return Boolean or Unknown, or failure naming the bad operand.
   function Check_Equality
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result;

   --  Join type of two if-expression value arms (mutual assignability + literal range-fit).
   --  Unknown cascades; two Integer_Literal arms stay Integer_Literal; otherwise the arm that can
   --  accept the other (Check_Assignable) wins; incompatible arms fail with Type_Mismatch detail.
   --  @param Left Type of one value arm.
   --  @param Right Type of the other value arm.
   --  @return Joined type, or failure when the arms are incompatible.
   function Check_Join (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result;

   --  Result type of eager/short-circuit `and` / `or` when both operands are boolean -> `boolean`.
   --  @param Left Type of the left operand.
   --  @param Right Type of the right operand.
   --  @return Boolean or Unknown, or failure naming the bad operand.
   function Check_Boolean_Binary
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result;

   --  Result type of unary `not` when Operand is boolean -> `boolean`.
   --  @param Operand Type of the operand.
   --  @return Boolean or Unknown, or failure when Operand is not boolean.
   function Check_Unary_Not (Operand : Lovelace_Types.Lovelace_Type) return Type_Result;

   --  Result type of `Value between Low and High` -> `boolean` (all three integer-slice operands).
   --  @param Value Type of the subject.
   --  @param Low Type of the lower bound.
   --  @param High Type of the upper bound.
   --  @return Boolean or Unknown, or failure naming the bad operand.
   function Check_Between
     (Value : Lovelace_Types.Lovelace_Type; Low : Lovelace_Types.Lovelace_Type; High : Lovelace_Types.Lovelace_Type)
      return Type_Result;

   --  Result type of `<=>` -> `signed integer<8>` when both operands are integer-slice.
   --  @param Left Type of the left operand.
   --  @param Right Type of the right operand.
   --  @return Signed integer<8> or Unknown, or failure naming the bad operand.
   function Check_Spaceship
     (Left : Lovelace_Types.Lovelace_Type; Right : Lovelace_Types.Lovelace_Type) return Type_Result;

   --  Check whether a value of type Source may be stored into Target.
   --  Rules: identical concrete types; Unknown on either side; unsuffixed integer literal into a
   --  signed/unsigned integer of at most 32 bits when the value fits.
   --  @param Target Expected type (variable or formal).
   --  @param Source Type of the right-hand side or actual.
   --  @return Ok, or a failure explaining the mismatch.
   function Check_Assignable
     (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Assign_Result;

   --  Boolean form of Check_Assignable.
   --  @param Target Expected type.
   --  @param Source Source type.
   --  @return True iff assignable.
   function Is_Assignable (Target : Lovelace_Types.Lovelace_Type; Source : Lovelace_Types.Lovelace_Type) return Boolean;

end Lovelace.Compiler.Semantics.Typecheck;
