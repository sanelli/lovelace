with Interfaces;

with Lovelace.Compiler.Literals;
with Lovelace.Compiler.Semantics.Definite_Assignment;
with Lovelace.Compiler.Semantics.Environment;
with Lovelace.Compiler.Semantics.Lovelace_Types;
with Lovelace.Compiler.Semantics.Resolve;
with Lovelace.Compiler.Semantics.Typecheck;
with Lovelace.Compiler.Semantics.Unused;
with Lovelace.Compiler.Types;

package body Lovelace.Compiler.Semantics is

   use type Ast.Binary_Operator;
   use type Ast.Expression_Kind;
   use type Ast.Loop_Kind;
   use type Ast.Statement_Kind;
   use type Ast.Unary_Operator;
   use type Environment.Entity_Kind;
   use type Interfaces.Integer_64;
   use type Lovelace_Types.Type_Class;
   use type Types.Type_Kind;

   package Id_Vectors is new
     Ada.Containers.Vectors (Index_Type => Positive, Element_Type => Positive);

   --  Bare `:=` sites seen so far in the innermost block / loop construct.
   --  @field Saw True once the construct has at least one result assignment.
   --  @field Arity Value count of the first site (every later site must match).
   --  @field Joined Running join of the site types (scalar for arity 1, tuple otherwise).
   --  @field First_Span Span of the first site's first value (anchor for result warnings).
   type Result_State is record
      Saw        : Boolean := False;
      Arity      : Natural := 0;
      Joined     : Lovelace_Types.Lovelace_Type;
      First_Span : Source.Source_Span :=
        (First => (Byte_Index => 1, Line => 1, Column => 1),
         Last  => (Byte_Index => 1, Line => 1, Column => 1));
   end record;

   --  Mutable state threaded through one Analyze run.
   --  @field Block_Loop_Depth Enclosing nested blocks / loops (stmt or expr); bare `:=` needs > 0.
   --  @field Results Result sites of the innermost block / loop construct.
   type Context is record
      Units            : Unit_Graph.Compilation_Set;
      Unit_Index       : Positive := 1;
      Scope            : Environment.Scope_Stack;
      Assigned         : Definite_Assignment.Tracker;
      Usage            : Unused.Tracker;
      Result           : Analysis_Result;
      Block_Loop_Depth : Natural := 0;
      Results          : Result_State;
   end record;

   function Actual_Is_Immutable
     (The_Context    : Context;
      The_Expression : Ast.Expression) return Boolean;
   --  True when The_Expression is a name (optionally parenthesized) of an immutable entity.

   procedure Add_Error
     (The_Context : in out Context;
      Code        : Semantics_Error_Code;
      Span        : Source.Source_Span;
      Detail      : String);

   procedure Analyze_Array_Size
     (The_Context : in out Context; Size : Ast.Expression);
   --  Typecheck SIZE, require an integral type, and reject foldable out-of-range values.

   procedure Analyze_Assignment
     (The_Context : in out Context; The_Assignment : Ast.Assignment_Statement);

   procedure Analyze_Between_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);
   --  Typecheck `X between Y and Z`.

   procedure Analyze_Binary_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);
   --  Typecheck a binary arithmetic or comparison expression.

   procedure Analyze_Block
     (The_Context : in out Context; The_Block : Ast.Block);

   procedure Analyze_Block_Construct
     (The_Context : in out Context;
      The_Block   : Ast.Block;
      Finished    : out Result_State);
   --  Analyze a nested block (statement or expression) as one result construct.

   procedure Analyze_Block_Locals
     (The_Context : in out Context;
      Locals      : Ast.Local_Sequence;
      Local_Ids   : in out Id_Vectors.Vector);
   --  Bind locals, analyze array SIZE in declaration order, and mark arrays assigned.

   procedure Analyze_Boolean_Condition
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      Label          : String);
   --  Analyze and require a boolean condition; Label prefixes Type_Mismatch detail.

   procedure Analyze_Call
     (The_Context : in out Context;
      The_Call    : Ast.Call_Statement;
      Resolved    : out Resolve.Resolve_Result);
   --  Type actuals and resolve; emit errors on resolve failure.

   procedure Analyze_Call_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);
   --  Resolve a call expression and publish its declared return type.

   procedure Analyze_Call_Or_Index_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);
   --  Dispatch a valued call or VARIABLE[INDEX] expression.

   procedure Analyze_Cast_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);
   --  Typecheck `cast<TYPE>(EXPRESSION)` and warn on same-type no-ops.

   procedure Analyze_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);

   procedure Analyze_Expression_Body
     (The_Context : in out Context; The_Subroutine : Ast.Subroutine);
   --  Typecheck an ordinary function's expression body against Return_Types.

   procedure Analyze_If_Condition
     (The_Context : in out Context; The_Expression : Ast.Expression);
   --  Analyze and require a boolean condition for `if` / `elsif`.

   procedure Analyze_If_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);
   --  Type-join value arms and DA-isolate each condition/arm from Pre; restore Pre afterward.

   procedure Analyze_If_Statement
     (The_Context : in out Context; The_Statement : Ast.Statement);
   --  Path-sensitive DA join across then / elsif / else arms.

   procedure Analyze_Index_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);
   --  Typecheck `VARIABLE[INDEX]` and publish the element type.

   procedure Analyze_Indexed_Target
     (The_Context : in out Context;
      The_Target  : Ast.Assignment_Target;
      Element     : out Lovelace_Types.Lovelace_Type;
      Found       : out Boolean);
   --  Resolve an indexed assignment target and typecheck INDEX.

   procedure Analyze_Loop_Body
     (The_Context : in out Context; The_Body : Ast.Statement);
   --  A Nested_Block loop body belongs to the loop construct (no construct of its own).

   procedure Analyze_Loop_Construct
     (The_Context   : in out Context;
      The_Statement : Ast.Statement;
      Finished      : out Result_State);
   --  Analyze a loop as one result construct; warn Forever_With_Result when applicable.

   procedure Analyze_Loop_Statement
     (The_Context : in out Context; The_Statement : Ast.Statement);
   --  Loop DA / types per roadmap step 19 locked table.

   procedure Analyze_Result_Assignment
     (The_Context : in out Context; Values : Ast.Expression_Sequence);
   --  Legality (LV00038), per-site typing, and arity / type join into Results.

   procedure Analyze_Yielding_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);
   --  Block / loop expression: joined result type, or unit when it has no bare `:=`.

   procedure Enter_Result_Construct
     (The_Context : in out Context; Saved : out Result_State);
   --  Enter a block / loop construct: depth + 1, fresh Results (enclosing state into Saved).

   procedure Leave_Result_Construct
     (The_Context : in out Context;
      Saved       : Result_State;
      Finished    : out Result_State);
   --  Leave a construct: depth - 1, its Results into Finished, enclosing state restored.

   procedure Warn_Unused_Result
     (The_Context : in out Context; Finished : Result_State);
   --  Statement-context construct with bare `:=` drops its values (LV00040).

   procedure Analyze_Name_Reference
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);
   --  Resolve a name, note unused/DA, and publish its Lovelace_Type.

   procedure Analyze_Statement
     (The_Context : in out Context; The_Statement : Ast.Statement);

   procedure Analyze_Subroutine
     (The_Context : in out Context; Subroutine_Index : Positive);

   procedure Analyze_Unary_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type);
   --  Typecheck unary `+` / `-` / `not`.

   procedure Analyze_Unit
     (The_Context : in out Context; Unit_Index : Positive);

   procedure Apply_Type_Outcome
     (The_Context : in out Context;
      Span        : Source.Source_Span;
      Outcome     : Typecheck.Type_Result;
      The_Type    : out Lovelace_Types.Lovelace_Type);
   --  Publish Outcome into The_Type or record Type_Mismatch.

   function Type_From_Return_Types
     (Return_Types : Ast.Type_Expression_Sequence)
      return Lovelace_Types.Lovelace_Type;
   --  Empty -> unit; length 1 -> scalar; length >= 2 -> Tuple_Class.

   function Typecheck_Binary_Op
     (Operator : Ast.Binary_Operator;
      Left     : Lovelace_Types.Lovelace_Type;
      Right    : Lovelace_Types.Lovelace_Type) return Typecheck.Type_Result;
   --  Dispatch arithmetic / comparison / spaceship typecheck.

   function Unit_At
     (Units : Unit_Graph.Compilation_Set; Index : Positive)
      return Unit_Graph.Loaded_Unit;
   --  Wrapper so call sites are not dotted (gnatcov call coverage).

   procedure Emit_Unused_Usings (The_Context : in out Context);

   procedure Reject_Array_Value
     (The_Context : in out Context;
      The_Type    : Lovelace_Types.Lovelace_Type;
      Span        : Source.Source_Span;
      Detail      : String);
   --  Arrays are illegal as function results, if-expression values, and bare `:=`.

   type Fold_Result is record
      Ok    : Boolean := False;
      Value : Interfaces.Integer_64 := 0;
   end record;

   function Same_Size_Group
     (Left : Ast.Local_Variable; Right : Ast.Local_Variable) return Boolean;
   --  True when two locals share one declaration-group SIZE id.

   function Try_Fold_Binary
     (The_Expression : Ast.Expression) return Fold_Result;
   --  Fold `+` `-` `*` `/` when both operands fold and the divisor is non-zero.

   function Try_Fold_Integer
     (The_Expression : Ast.Expression) return Fold_Result;
   --  Fold a compile-time integer expression when every leaf is a literal.

   function Try_Fold_Literal
     (The_Expression : Ast.Expression) return Fold_Result;
   --  Fold an integer literal lexeme; fail when the lexeme is not Integer_32.

   function Try_Fold_Unary
     (The_Expression : Ast.Expression) return Fold_Result;
   --  Fold unary `+` / `-` over a foldable operand.

   function Actual_Is_Immutable
     (The_Context    : Context;
      The_Expression : Ast.Expression) return Boolean
   is
      Inner  : Ast.Expression := The_Expression;
      Entity : Environment.Lookup_Result;

      function Entity_Immutable
        (The_Entity : Environment.Entity) return Boolean;
      --  True when the looked-up entity is immutable.

      function Entity_Immutable
        (The_Entity : Environment.Entity) return Boolean is
      begin
         return The_Entity.Is_Immutable;
      end Entity_Immutable;
   begin
      while Inner.Kind = Ast.Group_Expression loop
         Inner := Inner.Operand.all;
      end loop;

      case Inner.Kind is
         when Ast.Name_Reference =>
            Entity :=
              Environment.Lookup_Variable
                (The_Context.Scope,
                 Ada.Strings.Unbounded.To_String (Inner.Lexeme));
            case Entity.Found is
               when True  =>
                  return Entity_Immutable (Entity.Value);

               when False =>
                  return False;
            end case;

         when others             =>
            return False;
      end case;
   end Actual_Is_Immutable;

   procedure Add_Error
     (The_Context : in out Context;
      Code        : Semantics_Error_Code;
      Span        : Source.Source_Span;
      Detail      : String)
   is
      Item : constant Diagnostic :=
        (Code       => Code,
         Span       => Span,
         Detail     => Ada.Strings.Unbounded.To_Unbounded_String (Detail),
         Unit_Index => The_Context.Unit_Index);
   begin
      if Is_Warning (Code) then
         The_Context.Result.Warnings.Append (Item);
      else
         The_Context.Result.Errors.Append (Item);
      end if;
   end Add_Error;

   function Analyze (Units : Unit_Graph.Compilation_Set) return Analysis_Result
   is
      The_Context : Context;
   begin
      The_Context.Units := Units;
      for Unit_Index in 1 .. Natural (Units.Length) loop
         Analyze_Unit (The_Context, Unit_Index);
      end loop;
      return The_Context.Result;
   end Analyze;

   function Analyze (The_Module : Ast.Module) return Analysis_Result is
      Units : Unit_Graph.Compilation_Set;
   begin
      Units.Append
        (Unit_Graph.Loaded_Unit'
           (The_Module  => The_Module,
            Source_Path => Ada.Strings.Unbounded.Null_Unbounded_String,
            Source_Text => Ada.Strings.Unbounded.Null_Unbounded_String,
            Version     => Ada.Strings.Unbounded.Null_Unbounded_String));
      return Analyze (Units);
   end Analyze;

   procedure Analyze_Array_Size
     (The_Context : in out Context; Size : Ast.Expression)
   is
      Size_Type : Lovelace_Types.Lovelace_Type;
      Folded    : Fold_Result;
      Maximum   : constant Interfaces.Integer_64 := 4_294_967_295;
   begin
      Analyze_Expression (The_Context, Size, Size_Type);
      Folded := Try_Fold_Integer (Size);
      case Lovelace_Types.Is_Integral (Size_Type)
        or else Size_Type.Class = Lovelace_Types.Unknown_Class
      is
         when True  =>
            null;

         when False =>
            Add_Error
              (The_Context,
               Type_Mismatch,
               Size.Span,
               "array size must be integral, found "
               & Lovelace_Types.Image (Size_Type));
            return;
      end case;

      case Folded.Ok is
         when False =>
            null;

         when True  =>
            if Folded.Value < 0 or else Folded.Value > Maximum then
               Add_Error
                 (The_Context,
                  Invalid_Array_Length,
                  Size.Span,
                  "array size must be in 0 .. 2^32-1");
            end if;
      end case;
   end Analyze_Array_Size;

   procedure Analyze_Assignment
     (The_Context : in out Context; The_Assignment : Ast.Assignment_Statement)
   is
      Target_Count : constant Natural := Ast.Length (The_Assignment.Targets);

      procedure Analyze_Pair (Index : Positive);
      --  Typecheck and DA-mark one Targets(Index) := Values(Index) pair in order.

      procedure Analyze_Unpack;
      --  `T1, ..., Tn := E` (n >= 2): E must be a tuple of n components, stored left to right.

      procedure Store_Target
        (Index      : Positive;
         Value_Type : Lovelace_Types.Lovelace_Type;
         Value_Span : Source.Source_Span);
      --  Typecheck Value_Type into Targets(Index), then DA-mark and note the store.

      procedure Analyze_Pair (Index : Positive) is
         The_Target : constant Ast.Assignment_Target :=
           Ast.Element (The_Assignment.Targets, Index);
         The_Value  : constant Ast.Expression :=
           Ast.Element (The_Assignment.Values, Index);
         Value_Type : Lovelace_Types.Lovelace_Type;
         Element    : Lovelace_Types.Lovelace_Type;
         Found      : Boolean;
      begin
         case The_Target.Index.Present is
            when True  =>
               Analyze_Indexed_Target
                 (The_Context, The_Target, Element, Found);

            when False =>
               null;
         end case;

         --  Right-hand side is evaluated (and counted as reads) before the store.
         Analyze_Expression (The_Context, The_Value, Value_Type);
         Store_Target (Index, Value_Type, The_Value.Span);
      end Analyze_Pair;

      procedure Analyze_Unpack is
         The_Value   : constant Ast.Expression :=
           Ast.Element (The_Assignment.Values, 1);
         Value_Type  : Lovelace_Types.Lovelace_Type;
         Value_Count : Natural;
         Unpacks     : Boolean;
         Element     : Lovelace_Types.Lovelace_Type;
         Found       : Boolean;
      begin
         for Index in 1 .. Target_Count loop
            declare
               The_Target : constant Ast.Assignment_Target :=
                 Ast.Element (The_Assignment.Targets, Index);
            begin
               case The_Target.Index.Present is
                  when True  =>
                     Analyze_Indexed_Target
                       (The_Context, The_Target, Element, Found);

                  when False =>
                     null;
               end case;
            end;
         end loop;

         Analyze_Expression (The_Context, The_Value, Value_Type);
         Value_Count :=
           (if Value_Type.Class = Lovelace_Types.Tuple_Class
            then Lovelace_Types.Component_Count (Value_Type)
            else 1);
         Unpacks :=
           Value_Type.Class = Lovelace_Types.Tuple_Class
           and then Value_Count = Target_Count;
         if not Unpacks
           and then Value_Type.Class /= Lovelace_Types.Unknown_Class
         then
            Add_Error
              (The_Context,
               Assignment_Arity_Mismatch,
               The_Value.Span,
               "assignment arity mismatch:"
               & Natural'Image (Target_Count)
               & " left-hand side(s) and a right-hand side of"
               & Natural'Image (Value_Count)
               & " value(s)");
         end if;

         --  Stores still happen after a mismatch so one error does not cascade into DA errors.
         for Index in 1 .. Target_Count loop
            Store_Target
              (Index,
               (if Unpacks
                then Lovelace_Types.Component (Value_Type, Index)
                else Lovelace_Types.Unknown_Type),
               The_Value.Span);
         end loop;
      end Analyze_Unpack;

      procedure Store_Target
        (Index      : Positive;
         Value_Type : Lovelace_Types.Lovelace_Type;
         Value_Span : Source.Source_Span)
      is
         The_Target  : constant Ast.Assignment_Target :=
           Ast.Element (The_Assignment.Targets, Index);
         Target_Name : constant String :=
           Ada.Strings.Unbounded.To_String (The_Target.Name);
         Target      : Environment.Lookup_Result;
         Check       : Typecheck.Assign_Result;

         function Entity_Immutable
           (The_Entity : Environment.Entity) return Boolean;
         --  True when the target binding is immutable.

         function Entity_Parameter
           (The_Entity : Environment.Entity) return Boolean;
         --  True when the target binding is a subroutine parameter.

         function Entity_Immutable
           (The_Entity : Environment.Entity) return Boolean is
         begin
            return The_Entity.Is_Immutable;
         end Entity_Immutable;

         function Entity_Parameter
           (The_Entity : Environment.Entity) return Boolean is
         begin
            return The_Entity.Kind = Environment.Parameter_Entity;
         end Entity_Parameter;
      begin
         Target :=
           Environment.Lookup_Variable (The_Context.Scope, Target_Name);
         if not Target.Found then
            Add_Error
              (The_Context,
               Unresolved_Name,
               The_Target.Name_Span,
               "'"
               & Target_Name
               & "' does not name a visible local or parameter");
            return;
         end if;

         case The_Target.Index.Present is
            when True  =>
               if Entity_Immutable (Target.Value) then
                  Add_Error
                    (The_Context,
                     Store_To_Immutable,
                     The_Target.Name_Span,
                     "immutable array parameter '"
                     & Target_Name
                     & "' cannot be stored into; the contents cannot be mutated");
                  Unused.Note_Read
                    (The_Context.Usage, Target.Value.Variable_Id);
                  return;
               end if;

               if Target.Value.Value_Type.Class = Lovelace_Types.Array_Class
               then
                  Check :=
                    Typecheck.Check_Assignable
                      (Lovelace_Types.Array_Element (Target.Value.Value_Type),
                       Value_Type);
                  case Check.Ok is
                     when True  =>
                        null;

                     when False =>
                        Add_Error
                          (The_Context,
                           Type_Mismatch,
                           Value_Span,
                           "assignment to '"
                           & Target_Name
                           & "[...]': "
                           & Ada.Strings.Unbounded.To_String (Check.Detail));
                  end case;
               end if;
               Unused.Note_Read (The_Context.Usage, Target.Value.Variable_Id);
               return;

            when False =>
               null;
         end case;

         if Target.Value.Value_Type.Class = Lovelace_Types.Array_Class then
            Add_Error
              (The_Context,
               Whole_Array_Assignment,
               The_Target.Name_Span,
               "whole-array assignment to '"
               & Target_Name
               & "' is not allowed");
            Unused.Note_Read (The_Context.Usage, Target.Value.Variable_Id);
            return;
         end if;

         if Entity_Parameter (Target.Value) then
            Add_Error
              (The_Context,
               Assign_To_Parameter,
               The_Target.Name_Span,
               "parameter '"
               & Target_Name
               & "' cannot be assigned; the binding cannot be mutated");
            Unused.Note_Read (The_Context.Usage, Target.Value.Variable_Id);
            return;
         end if;

         Check :=
           Typecheck.Check_Assignable (Target.Value.Value_Type, Value_Type);
         if not Check.Ok then
            Add_Error
              (The_Context,
               Type_Mismatch,
               Value_Span,
               "assignment to '"
               & Target_Name
               & "': "
               & Ada.Strings.Unbounded.To_String (Check.Detail));
         end if;

         --  Assigned even after a mismatch so one error does not cascade into DA errors.
         Definite_Assignment.Mark_Assigned
           (The_Context.Assigned, Target.Value.Variable_Id);
         Unused.Note_Store
           (The_Context.Usage, Target.Value.Variable_Id, The_Target.Name_Span);
      end Store_Target;
   begin
      --  The parser only admits unequal counts as n targets with one right-hand side.
      if Target_Count = Ast.Length (The_Assignment.Values) then
         for Index in 1 .. Target_Count loop
            Analyze_Pair (Index);
         end loop;
      else
         Analyze_Unpack;
      end if;
   end Analyze_Assignment;

   procedure Analyze_Between_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type)
   is
      Value_Type : Lovelace_Types.Lovelace_Type;
      Low_Type   : Lovelace_Types.Lovelace_Type;
      High_Type  : Lovelace_Types.Lovelace_Type;
   begin
      Analyze_Expression (The_Context, The_Expression.Left.all, Value_Type);
      Analyze_Expression (The_Context, The_Expression.Operand.all, Low_Type);
      Analyze_Expression (The_Context, The_Expression.Right.all, High_Type);
      Apply_Type_Outcome
        (The_Context,
         The_Expression.Span,
         Typecheck.Check_Between (Value_Type, Low_Type, High_Type),
         The_Type);
   end Analyze_Between_Expression;

   procedure Analyze_Binary_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type)
   is
      Left_Type  : Lovelace_Types.Lovelace_Type;
      Right_Type : Lovelace_Types.Lovelace_Type;
   begin
      Analyze_Expression (The_Context, The_Expression.Left.all, Left_Type);
      Analyze_Expression (The_Context, The_Expression.Right.all, Right_Type);
      Apply_Type_Outcome
        (The_Context,
         The_Expression.Span,
         Typecheck_Binary_Op (The_Expression.Binary_Op, Left_Type, Right_Type),
         The_Type);
   end Analyze_Binary_Expression;

   procedure Analyze_Block
     (The_Context : in out Context; The_Block : Ast.Block)
   is
      Block_Usings : constant Ast.Using_Sequence := Ast.Usings (The_Block);
      Block_Locals : constant Ast.Local_Sequence := Ast.Locals (The_Block);
      Body_Items   : constant Ast.Statement_Sequence :=
        Ast.Statements (The_Block);
      Local_Ids    : Id_Vectors.Vector;
   begin
      Environment.Push_Scope (The_Context.Scope);

      for Index in 1 .. Ast.Length (Block_Usings) loop
         declare
            The_Using : constant Ast.Using_Declaration :=
              Ast.Element (Block_Usings, Index);
         begin
            Environment.Declare_Entity
              (The_Context.Scope,
               (Kind             => Environment.Module_Entity,
                Name             => The_Using.Module_Name,
                Span             => The_Using.Name_Span,
                Value_Type       => Lovelace_Types.Unknown_Type,
                Variable_Id      => 0,
                Unit_Index       => 0,
                Subroutine_Index => 0,
                Used             => False,
                Is_Immutable     => False));
         end;
      end loop;

      Analyze_Block_Locals (The_Context, Block_Locals, Local_Ids);

      for Index in 1 .. Ast.Length (Body_Items) loop
         Analyze_Statement (The_Context, Ast.Element (Body_Items, Index));
      end loop;

      for Index in 1 .. Natural (Local_Ids.Length) loop
         Unused.End_Of_Life (The_Context.Usage, Local_Ids.Element (Index));
      end loop;

      Emit_Unused_Usings (The_Context);
      Environment.Pop_Scope (The_Context.Scope);
   end Analyze_Block;

   procedure Analyze_Block_Construct
     (The_Context : in out Context;
      The_Block   : Ast.Block;
      Finished    : out Result_State)
   is
      Saved : Result_State;
   begin
      Enter_Result_Construct (The_Context, Saved);
      Analyze_Block (The_Context, The_Block);
      Leave_Result_Construct (The_Context, Saved, Finished);
   end Analyze_Block_Construct;

   procedure Analyze_Block_Locals
     (The_Context : in out Context;
      Locals      : Ast.Local_Sequence;
      Local_Ids   : in out Id_Vectors.Vector)
   is
      procedure Bind_Local (The_Local : Ast.Local_Variable; Id : out Positive);

      procedure Bind_Local (The_Local : Ast.Local_Variable; Id : out Positive)
      is
         Dummy : Positive;
      begin
         Definite_Assignment.Declare_Variable
           (The_Context.Assigned, Assigned => False, Id => Id);
         Unused.Declare_Variable
           (The_Context.Usage,
            Ada.Strings.Unbounded.To_String (The_Local.Parameter_Name),
            The_Local.Name_Span,
            Is_Parameter => False,
            Id           => Dummy);
         Local_Ids.Append (Id);
         Environment.Declare_Entity
           (The_Context.Scope,
            (Kind             => Environment.Local_Entity,
             Name             => The_Local.Parameter_Name,
             Span             => The_Local.Name_Span,
             Value_Type       =>
               Lovelace_Types.From_Expression (The_Local.Parameter_Type),
             Variable_Id      => Id,
             Unit_Index       => 0,
             Subroutine_Index => 0,
             Used             => False,
             Is_Immutable     => False));
      end Bind_Local;

      Index : Positive := 1;
   begin
      while Index <= Ast.Length (Locals) loop
         declare
            The_Local : constant Ast.Local_Variable :=
              Ast.Element (Locals, Index);
            Id        : Positive;
            Group_End : Positive := Index;
         begin
            Bind_Local (The_Local, Id);

            if The_Local.Parameter_Type.Kind = Types.Array_Kind then
               case The_Local.Size.Present is
                  when False =>
                     Add_Error
                       (The_Context,
                        Unsized_Array_Local,
                        The_Local.Name_Span,
                        "unsized array local '"
                        & Ada.Strings.Unbounded.To_String
                            (The_Local.Parameter_Name)
                        & "' is not supported yet");
                     Definite_Assignment.Mark_Assigned
                       (The_Context.Assigned, Id);

                  when True  =>
                     while Group_End < Ast.Length (Locals)
                       and then Same_Size_Group
                                  (The_Local,
                                   Ast.Element (Locals, Group_End + 1))
                     loop
                        Group_End := Group_End + 1;
                        declare
                           Next_Local : constant Ast.Local_Variable :=
                             Ast.Element (Locals, Group_End);
                           Next_Id    : Positive;
                        begin
                           Bind_Local (Next_Local, Next_Id);
                        end;
                     end loop;

                     Analyze_Array_Size (The_Context, The_Local.Size.Value);

                     for Slot in Index .. Group_End loop
                        Definite_Assignment.Mark_Assigned
                          (The_Context.Assigned, Local_Ids.Element (Slot));
                     end loop;
                     Index := Group_End;
               end case;
            end if;
         end;
         Index := Index + 1;
      end loop;
   end Analyze_Block_Locals;

   procedure Analyze_Boolean_Condition
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      Label          : String)
   is
      Cond_Type : Lovelace_Types.Lovelace_Type;
      Check     : Typecheck.Assign_Result;
   begin
      Analyze_Expression (The_Context, The_Expression, Cond_Type);
      Check :=
        Typecheck.Check_Assignable (Lovelace_Types.Boolean_Type, Cond_Type);
      if not Check.Ok then
         Add_Error
           (The_Context,
            Type_Mismatch,
            The_Expression.Span,
            Label & ": " & Ada.Strings.Unbounded.To_String (Check.Detail));
      end if;
   end Analyze_Boolean_Condition;

   procedure Analyze_Call
     (The_Context : in out Context;
      The_Call    : Ast.Call_Statement;
      Resolved    : out Resolve.Resolve_Result)
   is
      Callee_Text       : constant String :=
        Ada.Strings.Unbounded.To_String (The_Call.Callee_Name);
      Actual_Count      : constant Natural := Ast.Length (The_Call.Arguments);
      Actual_Types      : Resolve.Actual_Type_Sequence;
      Actual_Immutables : Resolve.Actual_Immutable_Sequence;
      Unknown_Actual    : Boolean := False;

      function Argument_Count return Natural;
      --  Number of actuals on The_Call.

      function Argument_Count return Natural is
      begin
         return Actual_Count;
      end Argument_Count;
   begin
      --  Actuals are analysed first so resolve can select an overload by type.
      for Index in 1 .. Argument_Count loop
         declare
            Actual_Type : Lovelace_Types.Lovelace_Type;
            The_Actual  : constant Ast.Expression :=
              Ast.Element (The_Call.Arguments, Index);
         begin
            Analyze_Expression (The_Context, The_Actual, Actual_Type);
            if Actual_Type.Class = Lovelace_Types.Unknown_Class then
               Unknown_Actual := True;
            end if;
            Actual_Types.Append (Actual_Type);
            Actual_Immutables.Append
              (Actual_Is_Immutable (The_Context, The_Actual));
         end;
      end loop;

      Resolved :=
        Resolve.Resolve_Call
          (The_Context.Units,
           The_Context.Unit_Index,
           The_Context.Scope,
           Callee_Text,
           Actual_Types,
           Actual_Immutables);

      --  Unknown actuals already have a diagnostic; Unknown matches every formal
      --  so resolve would otherwise cascade Ambiguous_Call / Unresolved_Call.
      case Resolved.Ok is
         when False =>
            if not Unknown_Actual then
               Add_Error
                 (The_Context,
                  Resolved.Code,
                  The_Call.Name_Span,
                  Ada.Strings.Unbounded.To_String (Resolved.Detail));
            end if;

         when True  =>
            null;
      end case;
   end Analyze_Call;

   procedure Analyze_Call_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type)
   is
      The_Call : constant Ast.Call_Statement := Ast.Call_Of (The_Expression);
      Resolved : Resolve.Resolve_Result;
   begin
      The_Type := Lovelace_Types.Unknown_Type;
      Analyze_Call (The_Context, The_Call, Resolved);
      case Resolved.Ok is
         when False =>
            null;

         when True  =>
            The_Type :=
              Type_From_Return_Types
                (Ast.Return_Types (Resolved.Callee.The_Subroutine));
      end case;
   end Analyze_Call_Expression;

   procedure Analyze_Call_Or_Index_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type) is
   begin
      if The_Expression.Kind = Ast.Call_Expression then
         Analyze_Call_Expression (The_Context, The_Expression, The_Type);
      else
         Analyze_Index_Expression (The_Context, The_Expression, The_Type);
      end if;
   end Analyze_Call_Or_Index_Expression;

   procedure Analyze_Cast_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type)
   is
      Operand_Type : Lovelace_Types.Lovelace_Type;
      Target_Type  : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (The_Expression.Target_Type);
      Outcome      : Typecheck.Type_Result;
   begin
      Analyze_Expression
        (The_Context, The_Expression.Operand.all, Operand_Type);
      Outcome := Typecheck.Check_Cast (Operand_Type, Target_Type);
      Apply_Type_Outcome (The_Context, The_Expression.Span, Outcome, The_Type);
      if Outcome.Ok
        and then Typecheck.Is_Same_Concrete_Type (Operand_Type, Target_Type)
      then
         Add_Error
           (The_Context,
            Redundant_Cast,
            The_Expression.Span,
            "cast from "
            & Lovelace_Types.Image (Operand_Type)
            & " to "
            & Lovelace_Types.Image (Target_Type)
            & " is redundant");
      end if;
   end Analyze_Cast_Expression;

   procedure Analyze_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type) is
   begin
      The_Type := Lovelace_Types.Unknown_Type;

      case The_Expression.Kind is
         when Ast.Integer_Literal | Ast.Boolean_Literal  =>
            Apply_Type_Outcome
              (The_Context,
               The_Expression.Span,
               Typecheck.Type_Of_Literal (The_Expression),
               The_Type);

         when Ast.Name_Reference                         =>
            Analyze_Name_Reference (The_Context, The_Expression, The_Type);

         when Ast.Group_Expression                       =>
            Analyze_Expression
              (The_Context, The_Expression.Operand.all, The_Type);

         when Ast.Unary_Expression                       =>
            Analyze_Unary_Expression (The_Context, The_Expression, The_Type);

         when Ast.Binary_Expression                      =>
            Analyze_Binary_Expression (The_Context, The_Expression, The_Type);

         when Ast.Between_Expression                     =>
            Analyze_Between_Expression (The_Context, The_Expression, The_Type);

         when Ast.If_Expression                          =>
            Analyze_If_Expression (The_Context, The_Expression, The_Type);

         when Ast.Cast_Expression                        =>
            Analyze_Cast_Expression (The_Context, The_Expression, The_Type);

         when Ast.Block_Expression | Ast.Loop_Expression =>
            Analyze_Yielding_Expression
              (The_Context, The_Expression, The_Type);

         when Ast.Call_Expression | Ast.Index_Expression =>
            Analyze_Call_Or_Index_Expression
              (The_Context, The_Expression, The_Type);
      end case;
   end Analyze_Expression;

   procedure Analyze_Expression_Body
     (The_Context : in out Context; The_Subroutine : Ast.Subroutine)
   is
      Expected     : constant Lovelace_Types.Lovelace_Type :=
        Type_From_Return_Types (Ast.Return_Types (The_Subroutine));
      Bodies       : constant Ast.Expression_Sequence :=
        Ast.Body_Expressions (The_Subroutine);
      Body_Arity   : constant Natural := Ast.Body_Arity (The_Subroutine);
      Return_Arity : constant Natural := Ast.Return_Arity (The_Subroutine);
      Body_Type    : Lovelace_Types.Lovelace_Type;
      Check        : Typecheck.Assign_Result;
      First_Span   : Source.Source_Span;
      First_Body   : Ast.Expression;
   begin
      if Body_Arity = 0 then
         return;
      end if;

      First_Body := Ast.Element (Bodies, 1);
      First_Span := First_Body.Span;

      Reject_Array_Value
        (The_Context,
         Expected,
         First_Span,
         "function '"
         & Ast.Name (The_Subroutine)
         & "' cannot return an array");
      if Expected.Class = Lovelace_Types.Tuple_Class then
         for Component_Index in 1 .. Lovelace_Types.Component_Count (Expected)
         loop
            Reject_Array_Value
              (The_Context,
               Lovelace_Types.Component (Expected, Component_Index),
               First_Span,
               "function '"
               & Ast.Name (The_Subroutine)
               & "' cannot return an array");
         end loop;
      end if;

      if Body_Arity = 1 then
         Analyze_Expression (The_Context, First_Body, Body_Type);
      else
         declare
            Components : Lovelace_Types.Component_Sequence :=
              Lovelace_Types.Empty_Component_Sequence;
            Value_Type : Lovelace_Types.Lovelace_Type;
         begin
            if Body_Arity /= Return_Arity then
               Add_Error
                 (The_Context,
                  Result_Arity_Mismatch,
                  First_Span,
                  "function '"
                  & Ast.Name (The_Subroutine)
                  & "' body has"
                  & Natural'Image (Body_Arity)
                  & " expression(s) but returns"
                  & Natural'Image (Return_Arity)
                  & " value(s)");
               return;
            end if;

            for Index in 1 .. Body_Arity loop
               Analyze_Expression
                 (The_Context, Ast.Element (Bodies, Index), Value_Type);
               Lovelace_Types.Append (Components, Value_Type);
            end loop;
            Body_Type := Lovelace_Types.Tuple_Type (Components);
         end;
      end if;

      Check := Typecheck.Check_Assignable (Expected, Body_Type);
      case Check.Ok is
         when True  =>
            null;

         when False =>
            Add_Error
              (The_Context,
               Type_Mismatch,
               First_Span,
               "function '"
               & Ast.Name (The_Subroutine)
               & "' body: "
               & Ada.Strings.Unbounded.To_String (Check.Detail));
      end case;
   end Analyze_Expression_Body;

   procedure Analyze_If_Condition
     (The_Context : in out Context; The_Expression : Ast.Expression) is
   begin
      Analyze_Boolean_Condition (The_Context, The_Expression, "if condition");
   end Analyze_If_Condition;

   procedure Analyze_If_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type)
   is
      Pre      : Definite_Assignment.Tracker;
      Join     : Lovelace_Types.Lovelace_Type;
      Arm_Type : Lovelace_Types.Lovelace_Type;
      Elsifs   : constant Ast.Elsif_Expression_Sequence :=
        The_Expression.Elsifs;

      procedure Analyze_Value_Arm (Arm : Ast.Expression);
      --  Restore Pre, analyze Arm, and join into Join.

      procedure Analyze_Value_Arm (Arm : Ast.Expression) is
      begin
         Definite_Assignment.Restore (The_Context.Assigned, Pre);
         Analyze_Expression (The_Context, Arm, Arm_Type);
         Apply_Type_Outcome
           (The_Context,
            The_Expression.Span,
            Typecheck.Check_Join (Join, Arm_Type),
            Join);
      end Analyze_Value_Arm;

   begin
      The_Type := Lovelace_Types.Unknown_Type;
      Pre := Definite_Assignment.Snapshot (The_Context.Assigned);

      Analyze_If_Condition (The_Context, The_Expression.Left.all);

      Definite_Assignment.Restore (The_Context.Assigned, Pre);
      Analyze_Expression (The_Context, The_Expression.Operand.all, Join);

      for Index in 1 .. Ast.Length (Elsifs) loop
         Definite_Assignment.Restore (The_Context.Assigned, Pre);
         Analyze_If_Condition
           (The_Context, Ast.Elsif_Expression_Condition (Elsifs, Index));
         Analyze_Value_Arm (Ast.Elsif_Expression_Then (Elsifs, Index));
      end loop;

      Analyze_Value_Arm (The_Expression.Right.all);

      Definite_Assignment.Restore (The_Context.Assigned, Pre);
      Reject_Array_Value
        (The_Context,
         Join,
         The_Expression.Span,
         "if expression cannot yield an array");
      The_Type := Join;
   end Analyze_If_Expression;

   procedure Analyze_If_Statement
     (The_Context : in out Context; The_Statement : Ast.Statement)
   is
      Pre    : Definite_Assignment.Tracker;
      Join   : Definite_Assignment.Tracker;
      Post   : Definite_Assignment.Tracker;
      Elsifs : constant Ast.Elsif_Sequence := Ast.Elsifs (The_Statement);
   begin
      Analyze_If_Condition (The_Context, Ast.If_Condition (The_Statement));

      Pre := Definite_Assignment.Snapshot (The_Context.Assigned);
      Analyze_Statement (The_Context, Ast.Then_Body (The_Statement));
      Join := Definite_Assignment.Snapshot (The_Context.Assigned);

      for Index in 1 .. Ast.Length (Elsifs) loop
         Definite_Assignment.Restore (The_Context.Assigned, Pre);
         Analyze_If_Condition
           (The_Context, Ast.Elsif_Condition (Elsifs, Index));
         Analyze_Statement (The_Context, Ast.Elsif_Body (Elsifs, Index));
         Post := Definite_Assignment.Snapshot (The_Context.Assigned);
         Definite_Assignment.Intersect (Join, Post);
      end loop;

      if Ast.Has_Else (The_Statement) then
         Definite_Assignment.Restore (The_Context.Assigned, Pre);
         Analyze_Statement (The_Context, Ast.Else_Body (The_Statement));
         Post := Definite_Assignment.Snapshot (The_Context.Assigned);
         Definite_Assignment.Intersect (Join, Post);
      else
         Definite_Assignment.Intersect (Join, Pre);
      end if;

      Definite_Assignment.Restore (The_Context.Assigned, Join);
   end Analyze_If_Statement;

   procedure Analyze_Index_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type)
   is
      Name       : constant String :=
        Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
      Entity     : constant Environment.Lookup_Result :=
        Environment.Lookup_Variable (The_Context.Scope, Name);
      Index_Type : Lovelace_Types.Lovelace_Type;
      Check      : Typecheck.Assign_Result;
   begin
      The_Type := Lovelace_Types.Unknown_Type;
      if not Entity.Found then
         Add_Error
           (The_Context,
            Unresolved_Name,
            The_Expression.Span,
            "'" & Name & "' does not name a visible local or parameter");
         Analyze_Expression
           (The_Context, The_Expression.Operand.all, Index_Type);
         return;
      end if;

      Unused.Note_Read (The_Context.Usage, Entity.Value.Variable_Id);
      if not Definite_Assignment.Is_Assigned
               (The_Context.Assigned, Entity.Value.Variable_Id)
      then
         Add_Error
           (The_Context,
            Use_Before_Assignment,
            The_Expression.Span,
            "local '" & Name & "' is read before it is assigned");
      end if;

      if Entity.Value.Value_Type.Class /= Lovelace_Types.Array_Class
        and then Entity.Value.Value_Type.Class /= Lovelace_Types.Unknown_Class
      then
         Add_Error
           (The_Context,
            Type_Mismatch,
            The_Expression.Span,
            "'" & Name & "' is not an array and cannot be indexed");
      end if;

      Analyze_Expression (The_Context, The_Expression.Operand.all, Index_Type);
      Check := Typecheck.Check_Index (Index_Type);
      declare
         Index_Node : constant Ast.Expression := The_Expression.Operand.all;
         Folded     : constant Fold_Result := Try_Fold_Integer (Index_Node);
         Maximum    : constant Interfaces.Integer_64 := 4_294_967_295;
      begin
         case Check.Ok is
            when True  =>
               case Folded.Ok is
                  when False =>
                     null;

                  when True  =>
                     if Folded.Value < 0 or else Folded.Value > Maximum then
                        Add_Error
                          (The_Context,
                           Type_Mismatch,
                           Index_Node.Span,
                           "array index must be in 0 .. 2^32-1");
                     end if;
               end case;

            when False =>
               Add_Error
                 (The_Context,
                  Type_Mismatch,
                  Index_Node.Span,
                  Ada.Strings.Unbounded.To_String (Check.Detail));
         end case;
      end;

      if Entity.Value.Value_Type.Class = Lovelace_Types.Array_Class then
         The_Type := Lovelace_Types.Array_Element (Entity.Value.Value_Type);
      end if;
   end Analyze_Index_Expression;

   procedure Analyze_Indexed_Target
     (The_Context : in out Context;
      The_Target  : Ast.Assignment_Target;
      Element     : out Lovelace_Types.Lovelace_Type;
      Found       : out Boolean)
   is
      Index_Expr : constant Ast.Expression := The_Target.Index.Value;
      Indexed    : constant Ast.Expression :=
        Ast.Make_Index_Expression
          (Name     => Ada.Strings.Unbounded.To_String (The_Target.Name),
           Index    => Index_Expr,
           Span     => The_Target.Name_Span,
           Filename => The_Target.Filename);
   begin
      Analyze_Index_Expression (The_Context, Indexed, Element);
      Found := True;
   end Analyze_Indexed_Target;

   procedure Analyze_Loop_Body
     (The_Context : in out Context; The_Body : Ast.Statement) is
   begin
      case Ast.Kind (The_Body) is
         when Ast.Nested_Block =>
            Analyze_Block (The_Context, Ast.Block_Of (The_Body));

         when others           =>
            Analyze_Statement (The_Context, The_Body);
      end case;
   end Analyze_Loop_Body;

   procedure Analyze_Loop_Construct
     (The_Context   : in out Context;
      The_Statement : Ast.Statement;
      Finished      : out Result_State)
   is
      Saved : Result_State;
   begin
      Enter_Result_Construct (The_Context, Saved);
      Analyze_Loop_Statement (The_Context, The_Statement);
      Leave_Result_Construct (The_Context, Saved, Finished);
      if Finished.Saw
        and then Ast.Loop_Kind_Of (The_Statement) = Ast.Forever_Loop
      then
         Add_Error
           (The_Context,
            Forever_With_Result,
            Finished.First_Span,
            "forever loop never completes, so its result assignment is never yielded");
      end if;
   end Analyze_Loop_Construct;

   procedure Analyze_Loop_Statement
     (The_Context : in out Context; The_Statement : Ast.Statement)
   is
      Pre : Definite_Assignment.Tracker;

      procedure Analyze_For_Loop;
      --  Bounds/step at Pre; body with INDEX marked assigned; restore Pre afterward.

      procedure Analyze_For_Loop is
         Index      : constant Ast.Assignment_Target :=
           Ast.For_Index (The_Statement);
         Index_Name : constant String :=
           Ada.Strings.Unbounded.To_String (Index.Name);
         Target     : constant Environment.Lookup_Result :=
           Environment.Lookup_Variable (The_Context.Scope, Index_Name);
         Bound_Type : Lovelace_Types.Lovelace_Type;
         Step_Opt   : constant Ast.Expression_Option :=
           Ast.For_Step (The_Statement);

         procedure Check_Bound
           (The_Expression : Ast.Expression; Label : String);
         --  Analyze The_Expression and require assignability to INDEX when found.

         function Entity_Parameter
           (The_Entity : Environment.Entity) return Boolean;
         --  True when INDEX resolved to a subroutine parameter.

         procedure Resolve_Index;
         --  Diagnose missing / non-integral for INDEX.

         procedure Check_Bound
           (The_Expression : Ast.Expression; Label : String)
         is
            Check : Typecheck.Assign_Result;
         begin
            Analyze_Expression (The_Context, The_Expression, Bound_Type);
            case Target.Found is
               when False =>
                  null;

               when True  =>
                  Check :=
                    Typecheck.Check_Assignable
                      (Target.Value.Value_Type, Bound_Type);
                  case Check.Ok is
                     when False =>
                        Add_Error
                          (The_Context,
                           Type_Mismatch,
                           The_Expression.Span,
                           Label
                           & Ada.Strings.Unbounded.To_String (Check.Detail));

                     when True  =>
                        null;
                  end case;
            end case;
         end Check_Bound;

         function Entity_Parameter
           (The_Entity : Environment.Entity) return Boolean is
         begin
            return The_Entity.Kind = Environment.Parameter_Entity;
         end Entity_Parameter;

         procedure Resolve_Index is
         begin
            case Target.Found is
               when False =>
                  Add_Error
                    (The_Context,
                     Unresolved_Name,
                     Index.Name_Span,
                     "'"
                     & Index_Name
                     & "' does not name a visible local or parameter");

               when True  =>
                  if Entity_Parameter (Target.Value) then
                     Add_Error
                       (The_Context,
                        Assign_To_Parameter,
                        Index.Name_Span,
                        "parameter '"
                        & Index_Name
                        & "' cannot be assigned; the binding cannot be mutated");
                  end if;

                  if Target.Value.Value_Type.Class
                    /= Lovelace_Types.Integer_Class
                    and then Target.Value.Value_Type.Class
                             /= Lovelace_Types.Unknown_Class
                  then
                     Add_Error
                       (The_Context,
                        Type_Mismatch,
                        Index.Name_Span,
                        "for index '"
                        & Index_Name
                        & "' must have a concrete integral type");
                  end if;
            end case;
         end Resolve_Index;
      begin
         Resolve_Index;
         Check_Bound (Ast.For_From (The_Statement), "for from: ");
         Check_Bound (Ast.For_To (The_Statement), "for to: ");
         case Step_Opt.Present is
            when False =>
               null;

            when True  =>
               Check_Bound (Step_Opt.Value, "for step: ");
         end case;

         Pre := Definite_Assignment.Snapshot (The_Context.Assigned);
         case Target.Found is
            when False =>
               null;

            when True  =>
               Definite_Assignment.Mark_Assigned
                 (The_Context.Assigned, Target.Value.Variable_Id);
         end case;
         Analyze_Loop_Body (The_Context, Ast.Loop_Body (The_Statement));
         Definite_Assignment.Restore (The_Context.Assigned, Pre);
      end Analyze_For_Loop;

   begin
      case Ast.Loop_Kind_Of (The_Statement) is
         when Ast.While_Loop        =>
            Analyze_Boolean_Condition
              (The_Context,
               Ast.Loop_Condition (The_Statement),
               "while condition");
            Pre := Definite_Assignment.Snapshot (The_Context.Assigned);
            Analyze_Loop_Body (The_Context, Ast.Loop_Body (The_Statement));
            Definite_Assignment.Restore (The_Context.Assigned, Pre);

         when Ast.Do_While_Loop     =>
            Analyze_Loop_Body (The_Context, Ast.Loop_Body (The_Statement));
            Analyze_Boolean_Condition
              (The_Context,
               Ast.Loop_Condition (The_Statement),
               "do/while condition");

         when Ast.Repeat_Until_Loop =>
            Analyze_Loop_Body (The_Context, Ast.Loop_Body (The_Statement));
            Analyze_Boolean_Condition
              (The_Context,
               Ast.Loop_Condition (The_Statement),
               "until condition");

         when Ast.Forever_Loop      =>
            Pre := Definite_Assignment.Snapshot (The_Context.Assigned);
            Analyze_Loop_Body (The_Context, Ast.Loop_Body (The_Statement));
            Definite_Assignment.Restore (The_Context.Assigned, Pre);

         when Ast.For_Loop          =>
            Analyze_For_Loop;
      end case;
   end Analyze_Loop_Statement;

   procedure Analyze_Name_Reference
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type)
   is
      Name   : constant String :=
        Ada.Strings.Unbounded.To_String (The_Expression.Lexeme);
      Entity : constant Environment.Lookup_Result :=
        Environment.Lookup_Variable (The_Context.Scope, Name);
   begin
      The_Type := Lovelace_Types.Unknown_Type;
      if not Entity.Found then
         Add_Error
           (The_Context,
            Unresolved_Name,
            The_Expression.Span,
            "'" & Name & "' does not name a visible local or parameter");
         return;
      end if;

      Unused.Note_Read (The_Context.Usage, Entity.Value.Variable_Id);
      if not Definite_Assignment.Is_Assigned
               (The_Context.Assigned, Entity.Value.Variable_Id)
      then
         Add_Error
           (The_Context,
            Use_Before_Assignment,
            The_Expression.Span,
            "local '" & Name & "' is read before it is assigned");
      end if;
      The_Type := Entity.Value.Value_Type;
   end Analyze_Name_Reference;

   procedure Analyze_Result_Assignment
     (The_Context : in out Context; Values : Ast.Expression_Sequence)
   is
      Count       : constant Natural := Ast.Length (Values);
      First_Value : constant Ast.Expression := Ast.Element (Values, 1);
      Components  : Lovelace_Types.Component_Sequence :=
        Lovelace_Types.Empty_Component_Sequence;
      Value_Type  : Lovelace_Types.Lovelace_Type;
      Site_Type   : Lovelace_Types.Lovelace_Type;
      Joined      : Typecheck.Type_Result;
   begin
      for Index in 1 .. Count loop
         declare
            The_Value : constant Ast.Expression := Ast.Element (Values, Index);
         begin
            Analyze_Expression (The_Context, The_Value, Value_Type);
            Reject_Array_Value
              (The_Context,
               Value_Type,
               The_Value.Span,
               "bare ':=' cannot yield an array");
            Lovelace_Types.Append (Components, Value_Type);
         end;
      end loop;
      Site_Type :=
        (if Count = 1
         then Lovelace_Types.Element (Components, 1)
         else Lovelace_Types.Tuple_Type (Components));

      if The_Context.Block_Loop_Depth = 0 then
         Add_Error
           (The_Context,
            Illegal_Result_Assignment,
            First_Value.Span,
            "bare ':=' is only allowed inside a nested block or loop body");
         return;
      end if;

      if not The_Context.Results.Saw then
         The_Context.Results :=
           (Saw        => True,
            Arity      => Count,
            Joined     => Site_Type,
            First_Span => First_Value.Span);
      elsif The_Context.Results.Arity /= Count then
         Add_Error
           (The_Context,
            Result_Arity_Mismatch,
            First_Value.Span,
            "result assignment has"
            & Natural'Image (Count)
            & " value(s) but an earlier one in the same block or loop has"
            & Natural'Image (The_Context.Results.Arity));
      else
         Joined :=
           Typecheck.Check_Join (The_Context.Results.Joined, Site_Type);
         case Joined.Ok is
            when True  =>
               The_Context.Results.Joined := Joined.The_Type;

            when False =>
               Add_Error
                 (The_Context,
                  Type_Mismatch,
                  First_Value.Span,
                  "result assignment: "
                  & Ada.Strings.Unbounded.To_String (Joined.Detail));
         end case;
      end if;
   end Analyze_Result_Assignment;

   procedure Analyze_Statement
     (The_Context : in out Context; The_Statement : Ast.Statement) is
   begin
      case Ast.Kind (The_Statement) is
         when Ast.Call              =>
            declare
               The_Call : constant Ast.Call_Statement :=
                 Ast.Call_Of (The_Statement);
               Resolved : Resolve.Resolve_Result;
            begin
               Analyze_Call (The_Context, The_Call, Resolved);
               case Resolved.Ok is
                  when False =>
                     null;

                  when True  =>
                     if Ast.Return_Arity (Resolved.Callee.The_Subroutine) >= 1
                     then
                        Add_Error
                          (The_Context,
                           Unused_Result,
                           The_Call.Name_Span,
                           "call of valued function '"
                           & Ast.Name (Resolved.Callee.The_Subroutine)
                           & "' discards its result value(s)");
                     end if;
               end case;
            end;

         when Ast.Assignment        =>
            Analyze_Assignment
              (The_Context, Ast.Assignment_Of (The_Statement));

         when Ast.Result_Assignment =>
            Analyze_Result_Assignment
              (The_Context, Ast.Result_Values (The_Statement));

         when Ast.Nested_Block      =>
            declare
               Finished : Result_State;
            begin
               Analyze_Block_Construct
                 (The_Context, Ast.Block_Of (The_Statement), Finished);
               Warn_Unused_Result (The_Context, Finished);
            end;

         when Ast.If_Statement      =>
            Analyze_If_Statement (The_Context, The_Statement);

         when Ast.Loop_Statement    =>
            declare
               Finished : Result_State;
            begin
               Analyze_Loop_Construct (The_Context, The_Statement, Finished);
               Warn_Unused_Result (The_Context, Finished);
            end;
      end case;
   end Analyze_Statement;

   procedure Analyze_Subroutine
     (The_Context : in out Context; Subroutine_Index : Positive)
   is
      Loaded_Unit    : constant Unit_Graph.Loaded_Unit :=
        Unit_At (The_Context.Units, The_Context.Unit_Index);
      The_Module     : constant Ast.Module := Loaded_Unit.The_Module;
      The_Subroutine : constant Ast.Subroutine :=
        Ast.Get_Subroutine (The_Module, Subroutine_Index);
      Formals        : constant Ast.Parameter_Sequence :=
        Ast.Parameters (The_Subroutine);
      Errors_Before  : constant Natural :=
        Natural (The_Context.Result.Errors.Length);
   begin
      Definite_Assignment.Reset (The_Context.Assigned);
      Unused.Reset (The_Context.Usage);
      The_Context.Block_Loop_Depth := 0;
      The_Context.Results := (others => <>);
      Environment.Push_Scope (The_Context.Scope);

      for Index in 1 .. Ast.Length (Formals) loop
         declare
            Formal : constant Ast.Parameter := Ast.Element (Formals, Index);
            Id     : Positive;
            Dummy  : Positive;
         begin
            Definite_Assignment.Declare_Variable
              (The_Context.Assigned, Assigned => True, Id => Id);
            Unused.Declare_Variable
              (The_Context.Usage,
               Ada.Strings.Unbounded.To_String (Formal.Parameter_Name),
               Formal.Name_Span,
               Is_Parameter => True,
               Id           => Dummy);
            Environment.Declare_Entity
              (The_Context.Scope,
               (Kind             => Environment.Parameter_Entity,
                Name             => Formal.Parameter_Name,
                Span             => Formal.Name_Span,
                Value_Type       =>
                  Lovelace_Types.From_Expression (Formal.Parameter_Type),
                Variable_Id      => Id,
                Unit_Index       => 0,
                Subroutine_Index => 0,
                Used             => False,
                Is_Immutable     => Formal.Immutable));
         end;
      end loop;

      --  Ordinary functions typecheck the expression body; procedures / intrinsic / native
      --  walk the statement body (empty Nested_Block when there is no statement body).
      --  A body block is the top level, not a nested block, so bare `:=` stays illegal there.
      if Ast.Has_Expression_Body (The_Subroutine) then
         Analyze_Expression_Body (The_Context, The_Subroutine);
      elsif Ast.Kind (Ast.Get_Body_Statement (The_Subroutine))
        = Ast.Nested_Block
      then
         Analyze_Block (The_Context, Ast.Get_Body (The_Subroutine));
      else
         Analyze_Statement
           (The_Context, Ast.Get_Body_Statement (The_Subroutine));
      end if;
      Environment.Pop_Scope (The_Context.Scope);

      --  Unused warnings only run once resolve / DA / types were clean for this subroutine.
      if Natural (The_Context.Result.Errors.Length) = Errors_Before then
         Unused.Collect_Warnings
           (The_Context.Usage,
            The_Context.Unit_Index,
            The_Context.Result.Warnings);
      end if;
   end Analyze_Subroutine;

   procedure Analyze_Unary_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type)
   is
      Operand_Type : Lovelace_Types.Lovelace_Type;
   begin
      Analyze_Expression
        (The_Context, The_Expression.Operand.all, Operand_Type);
      case The_Expression.Unary_Op is
         when Ast.Unary_Plus | Ast.Unary_Minus =>
            Apply_Type_Outcome
              (The_Context,
               The_Expression.Span,
               Typecheck.Check_Unary_Arithmetic (Operand_Type),
               The_Type);

         when Ast.Unary_Not                    =>
            Apply_Type_Outcome
              (The_Context,
               The_Expression.Span,
               Typecheck.Check_Unary_Not (Operand_Type),
               The_Type);
      end case;
   end Analyze_Unary_Expression;

   procedure Analyze_Unit (The_Context : in out Context; Unit_Index : Positive)
   is
      Loaded_Unit : constant Unit_Graph.Loaded_Unit :=
        Unit_At (The_Context.Units, Unit_Index);
      The_Module  : constant Ast.Module := Loaded_Unit.The_Module;
      Empty_Scope : Environment.Scope_Stack;
   begin
      The_Context.Unit_Index := Unit_Index;
      The_Context.Scope := Empty_Scope;
      Environment.Push_Scope (The_Context.Scope);

      for Index in 1 .. Ast.Using_Count (The_Module) loop
         declare
            The_Using : constant Ast.Using_Declaration :=
              Ast.Get_Using (The_Module, Index);
         begin
            Environment.Declare_Entity
              (The_Context.Scope,
               (Kind             => Environment.Module_Entity,
                Name             => The_Using.Module_Name,
                Span             => The_Using.Name_Span,
                Value_Type       => Lovelace_Types.Unknown_Type,
                Variable_Id      => 0,
                Unit_Index       => 0,
                Subroutine_Index => 0,
                Used             => False,
                Is_Immutable     => False));
         end;
      end loop;

      for Index in 1 .. Ast.Subroutine_Count (The_Module) loop
         declare
            The_Subroutine : constant Ast.Subroutine :=
              Ast.Get_Subroutine (The_Module, Index);
         begin
            Environment.Declare_Entity
              (The_Context.Scope,
               (Kind             => Environment.Subroutine_Entity,
                Name             =>
                  Ada.Strings.Unbounded.To_Unbounded_String
                    (Ast.Name (The_Subroutine)),
                Span             => Ast.Name_Span (The_Subroutine),
                Value_Type       =>
                  Type_From_Return_Types (Ast.Return_Types (The_Subroutine)),
                Variable_Id      => 0,
                Unit_Index       => Unit_Index,
                Subroutine_Index => Index,
                Used             => False,
                Is_Immutable     => False));
         end;
      end loop;

      for Index in 1 .. Ast.Subroutine_Count (The_Module) loop
         Analyze_Subroutine (The_Context, Index);
      end loop;

      Emit_Unused_Usings (The_Context);
   end Analyze_Unit;

   procedure Analyze_Yielding_Expression
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      The_Type       : out Lovelace_Types.Lovelace_Type)
   is
      Finished : Result_State;
   begin
      case The_Expression.Kind is
         when Ast.Block_Expression =>
            Analyze_Block_Construct
              (The_Context, Ast.Block_Of (The_Expression), Finished);

         when others               =>
            Analyze_Loop_Construct
              (The_Context, Ast.Loop_Of (The_Expression), Finished);
      end case;
      The_Type :=
        (if Finished.Saw
         then Finished.Joined
         else Lovelace_Types.From_Expression (Types.Unit_Type));
   end Analyze_Yielding_Expression;

   procedure Apply_Type_Outcome
     (The_Context : in out Context;
      Span        : Source.Source_Span;
      Outcome     : Typecheck.Type_Result;
      The_Type    : out Lovelace_Types.Lovelace_Type) is
   begin
      case Outcome.Ok is
         when True  =>
            The_Type := Outcome.The_Type;

         when False =>
            Add_Error
              (The_Context,
               Type_Mismatch,
               Span,
               Ada.Strings.Unbounded.To_String (Outcome.Detail));
            The_Type := Lovelace_Types.Unknown_Type;
      end case;
   end Apply_Type_Outcome;

   procedure Emit_Unused_Usings (The_Context : in out Context) is
   begin
      for Index in 1 .. Environment.Innermost_Length (The_Context.Scope) loop
         declare
            Binding : constant Environment.Entity :=
              Environment.Innermost_Element (The_Context.Scope, Index);
         begin
            if Binding.Kind = Environment.Module_Entity
              and then not Binding.Used
            then
               Add_Error
                 (The_Context,
                  Unused_Using,
                  Binding.Span,
                  "using '"
                  & Ada.Strings.Unbounded.To_String (Binding.Name)
                  & "' is unused");
            end if;
         end;
      end loop;
   end Emit_Unused_Usings;

   procedure Enter_Result_Construct
     (The_Context : in out Context; Saved : out Result_State) is
   begin
      Saved := The_Context.Results;
      The_Context.Results := (others => <>);
      The_Context.Block_Loop_Depth := The_Context.Block_Loop_Depth + 1;
   end Enter_Result_Construct;

   function Is_Warning (Code : Semantics_Error_Code) return Boolean is
   begin
      case Code is
         when Unused_Variable
            | Unused_Assignment
            | Unused_Using
            | Redundant_Cast
            | Unused_Result
            | Forever_With_Result =>
            return True;

         when others              =>
            return False;
      end case;
   end Is_Warning;

   procedure Leave_Result_Construct
     (The_Context : in out Context;
      Saved       : Result_State;
      Finished    : out Result_State) is
   begin
      Finished := The_Context.Results;
      The_Context.Results := Saved;
      The_Context.Block_Loop_Depth := The_Context.Block_Loop_Depth - 1;
   end Leave_Result_Construct;

   procedure Reject_Array_Value
     (The_Context : in out Context;
      The_Type    : Lovelace_Types.Lovelace_Type;
      Span        : Source.Source_Span;
      Detail      : String) is
   begin
      if The_Type.Class = Lovelace_Types.Array_Class then
         Add_Error (The_Context, Type_Mismatch, Span, Detail);
      end if;
   end Reject_Array_Value;

   function Same_Size_Group
     (Left : Ast.Local_Variable; Right : Ast.Local_Variable) return Boolean is
   begin
      return Left.Size_Group > 0 and then Left.Size_Group = Right.Size_Group;
   end Same_Size_Group;

   function Succeeded (Result : Analysis_Result) return Boolean is
   begin
      return Result.Errors.Is_Empty;
   end Succeeded;

   function Try_Fold_Binary
     (The_Expression : Ast.Expression) return Fold_Result
   is
      Left_Fold  : constant Fold_Result :=
        Try_Fold_Integer (The_Expression.Left.all);
      Right_Fold : constant Fold_Result :=
        Try_Fold_Integer (The_Expression.Right.all);
   begin
      case Left_Fold.Ok and then Right_Fold.Ok is
         when False =>
            return (Ok => False, Value => 0);

         when True  =>
            case The_Expression.Binary_Op is
               when Ast.Add      =>
                  return
                    (Ok => True, Value => Left_Fold.Value + Right_Fold.Value);

               when Ast.Subtract =>
                  return
                    (Ok => True, Value => Left_Fold.Value - Right_Fold.Value);

               when Ast.Multiply =>
                  return
                    (Ok => True, Value => Left_Fold.Value * Right_Fold.Value);

               when Ast.Divide   =>
                  if Right_Fold.Value = 0 then
                     return (Ok => False, Value => 0);
                  end if;
                  return
                    (Ok => True, Value => Left_Fold.Value / Right_Fold.Value);

               when others       =>
                  return (Ok => False, Value => 0);
            end case;
      end case;
   end Try_Fold_Binary;

   function Try_Fold_Integer
     (The_Expression : Ast.Expression) return Fold_Result is
   begin
      case The_Expression.Kind is
         when Ast.Integer_Literal   =>
            return Try_Fold_Literal (The_Expression);

         when Ast.Group_Expression  =>
            return Try_Fold_Integer (The_Expression.Operand.all);

         when Ast.Unary_Expression  =>
            return Try_Fold_Unary (The_Expression);

         when Ast.Binary_Expression =>
            return Try_Fold_Binary (The_Expression);

         when others                =>
            return (Ok => False, Value => 0);
      end case;
   end Try_Fold_Integer;

   function Try_Fold_Literal
     (The_Expression : Ast.Expression) return Fold_Result
   is
      Evaluated : constant Literals.Integer_32_Results.Result :=
        Literals.To_Integer_32
          (Ada.Strings.Unbounded.To_String (The_Expression.Lexeme));
   begin
      case Evaluated.Ok is
         when False =>
            return (Ok => False, Value => 0);

         when True  =>
            return
              (Ok => True, Value => Interfaces.Integer_64 (Evaluated.Value));
      end case;
   end Try_Fold_Literal;

   function Try_Fold_Unary (The_Expression : Ast.Expression) return Fold_Result
   is
      Operand : constant Fold_Result :=
        Try_Fold_Integer (The_Expression.Operand.all);
   begin
      case Operand.Ok is
         when False =>
            return Operand;

         when True  =>
            case The_Expression.Unary_Op is
               when Ast.Unary_Plus  =>
                  return Operand;

               when Ast.Unary_Minus =>
                  return (Ok => True, Value => -Operand.Value);

               when Ast.Unary_Not   =>
                  return (Ok => False, Value => 0);
            end case;
      end case;
   end Try_Fold_Unary;

   function Type_From_Return_Types
     (Return_Types : Ast.Type_Expression_Sequence)
      return Lovelace_Types.Lovelace_Type
   is
      Count : constant Natural := Ast.Length (Return_Types);
   begin
      if Count = 0 then
         return Lovelace_Types.From_Expression (Types.Unit_Type);
      elsif Count = 1 then
         return Lovelace_Types.From_Expression (Ast.Element (Return_Types, 1));
      else
         declare
            Components : Lovelace_Types.Component_Sequence :=
              Lovelace_Types.Empty_Component_Sequence;
         begin
            for Index in 1 .. Count loop
               Lovelace_Types.Append
                 (Components,
                  Lovelace_Types.From_Expression
                    (Ast.Element (Return_Types, Index)));
            end loop;
            return Lovelace_Types.Tuple_Type (Components);
         end;
      end if;
   end Type_From_Return_Types;

   function Typecheck_Binary_Op
     (Operator : Ast.Binary_Operator;
      Left     : Lovelace_Types.Lovelace_Type;
      Right    : Lovelace_Types.Lovelace_Type) return Typecheck.Type_Result is
   begin
      case Operator is
         when Ast.Add
            | Ast.Subtract
            | Ast.Multiply
            | Ast.Divide
            | Ast.Modulo
            | Ast.Remainder                                               =>
            return Typecheck.Check_Binary_Arithmetic (Left, Right, Operator);

         when Ast.Spaceship                                               =>
            return Typecheck.Check_Spaceship (Left, Right);

         when Ast.Equal | Ast.Not_Equal                                   =>
            return Typecheck.Check_Equality (Left, Right);

         when Ast.Less | Ast.Less_Equal | Ast.Greater | Ast.Greater_Equal =>
            return Typecheck.Check_Comparison (Left, Right);

         when Ast.Logical_And
            | Ast.Logical_Or
            | Ast.Logical_And_Then
            | Ast.Logical_Or_Else                                         =>
            return Typecheck.Check_Boolean_Binary (Left, Right);
      end case;
   end Typecheck_Binary_Op;

   function Unit_At
     (Units : Unit_Graph.Compilation_Set; Index : Positive)
      return Unit_Graph.Loaded_Unit is
   begin
      return Units.Element (Index);
   end Unit_At;

   procedure Warn_Unused_Result
     (The_Context : in out Context; Finished : Result_State) is
   begin
      if Finished.Saw then
         Add_Error
           (The_Context,
            Unused_Result,
            Finished.First_Span,
            "block or loop used as a statement drops its result value(s)");
      end if;
   end Warn_Unused_Result;

end Lovelace.Compiler.Semantics;
