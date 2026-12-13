with Lovelace.Compiler.Semantics.Definite_Assignment;
with Lovelace.Compiler.Semantics.Environment;
with Lovelace.Compiler.Semantics.Lovelace_Types;
with Lovelace.Compiler.Semantics.Resolve;
with Lovelace.Compiler.Semantics.Typecheck;
with Lovelace.Compiler.Semantics.Unused;

package body Lovelace.Compiler.Semantics is

   use type Environment.Entity_Kind;
   use type Lovelace_Types.Type_Class;

   package Id_Vectors is new
     Ada.Containers.Vectors (Index_Type => Positive, Element_Type => Positive);

   --  Mutable state threaded through one Analyze run.
   type Context is record
      Units      : Unit_Graph.Compilation_Set;
      Unit_Index : Positive := 1;
      Scope      : Environment.Scope_Stack;
      Assigned   : Definite_Assignment.Tracker;
      Usage      : Unused.Tracker;
      Result     : Analysis_Result;
   end record;

   procedure Add_Error
     (The_Context : in out Context;
      Code        : Semantics_Error_Code;
      Span        : Source.Source_Span;
      Detail      : String);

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

   procedure Analyze_Boolean_Condition
     (The_Context    : in out Context;
      The_Expression : Ast.Expression;
      Label          : String);
   --  Analyze and require a boolean condition; Label prefixes Type_Mismatch detail.

   procedure Analyze_Call
     (The_Context : in out Context; The_Call : Ast.Call_Statement);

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
   --  Typecheck an ordinary function's expression body against its Return_Type.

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

   procedure Analyze_Loop_Statement
     (The_Context : in out Context; The_Statement : Ast.Statement);
   --  Loop DA / types per roadmap step 19 locked table.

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

   procedure Analyze_Assignment
     (The_Context : in out Context; The_Assignment : Ast.Assignment_Statement)
   is
      procedure Analyze_Pair (Index : Positive);
      --  Typecheck and DA-mark one Targets(Index) := Values(Index) pair in order.

      procedure Analyze_Pair (Index : Positive) is
         The_Target  : constant Ast.Assignment_Target :=
           Ast.Element (The_Assignment.Targets, Index);
         The_Value   : constant Ast.Expression :=
           Ast.Element (The_Assignment.Values, Index);
         Target_Name : constant String :=
           Ada.Strings.Unbounded.To_String (The_Target.Name);
         Value_Type  : Lovelace_Types.Lovelace_Type;
         Target      : Environment.Lookup_Result;
         Check       : Typecheck.Assign_Result;
      begin
         --  Right-hand side is evaluated (and counted as reads) before the store.
         Analyze_Expression (The_Context, The_Value, Value_Type);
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

         Check :=
           Typecheck.Check_Assignable (Target.Value.Value_Type, Value_Type);
         if not Check.Ok then
            Add_Error
              (The_Context,
               Type_Mismatch,
               The_Value.Span,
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
      end Analyze_Pair;
   begin
      for Index in 1 .. Ast.Length (The_Assignment.Targets) loop
         Analyze_Pair (Index);
      end loop;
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
                Used             => False));
         end;
      end loop;

      for Index in 1 .. Ast.Length (Block_Locals) loop
         declare
            The_Local : constant Ast.Local_Variable :=
              Ast.Element (Block_Locals, Index);
            Id        : Positive;
            Dummy     : Positive;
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
                Used             => False));
         end;
      end loop;

      for Index in 1 .. Ast.Length (Body_Items) loop
         Analyze_Statement (The_Context, Ast.Element (Body_Items, Index));
      end loop;

      for Index in 1 .. Natural (Local_Ids.Length) loop
         Unused.End_Of_Life (The_Context.Usage, Local_Ids.Element (Index));
      end loop;

      Emit_Unused_Usings (The_Context);
      Environment.Pop_Scope (The_Context.Scope);
   end Analyze_Block;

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
     (The_Context : in out Context; The_Call : Ast.Call_Statement)
   is
      Callee_Text    : constant String :=
        Ada.Strings.Unbounded.To_String (The_Call.Callee_Name);
      Actual_Count   : constant Natural := Ast.Length (The_Call.Arguments);
      Actual_Types   : Resolve.Actual_Type_Sequence;
      Resolved       : Resolve.Resolve_Result;
      Unknown_Actual : Boolean := False;
   begin
      --  Actuals are analysed first so resolve can select an overload by type.
      for Index in 1 .. Actual_Count loop
         declare
            Actual_Type : Lovelace_Types.Lovelace_Type;
         begin
            Analyze_Expression
              (The_Context,
               Ast.Element (The_Call.Arguments, Index),
               Actual_Type);
            if Actual_Type.Class = Lovelace_Types.Unknown_Class then
               Unknown_Actual := True;
            end if;
            Actual_Types.Append (Actual_Type);
         end;
      end loop;

      Resolved :=
        Resolve.Resolve_Call
          (The_Context.Units,
           The_Context.Unit_Index,
           The_Context.Scope,
           Callee_Text,
           Actual_Types);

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
            --  Value-yielding block/loop analysis lands in step 20 semantics.
            The_Type := Lovelace_Types.Unknown_Type;
      end case;
   end Analyze_Expression;

   procedure Analyze_Expression_Body
     (The_Context : in out Context; The_Subroutine : Ast.Subroutine)
   is
      Expected  : constant Lovelace_Types.Lovelace_Type :=
        Lovelace_Types.From_Expression (Ast.Return_Type (The_Subroutine));
      Body_Expr : constant Ast.Expression :=
        Ast.Expression_Body (The_Subroutine);
      Body_Type : Lovelace_Types.Lovelace_Type;
      Check     : Typecheck.Assign_Result;
   begin
      Analyze_Expression (The_Context, Body_Expr, Body_Type);
      Check := Typecheck.Check_Assignable (Expected, Body_Type);
      if not Check.Ok then
         Add_Error
           (The_Context,
            Type_Mismatch,
            Body_Expr.Span,
            "function '"
            & Ast.Name (The_Subroutine)
            & "' body: "
            & Ada.Strings.Unbounded.To_String (Check.Detail));
      end if;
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
         Analyze_Statement (The_Context, Ast.Loop_Body (The_Statement));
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
            Analyze_Statement (The_Context, Ast.Loop_Body (The_Statement));
            Definite_Assignment.Restore (The_Context.Assigned, Pre);

         when Ast.Do_While_Loop     =>
            Analyze_Statement (The_Context, Ast.Loop_Body (The_Statement));
            Analyze_Boolean_Condition
              (The_Context,
               Ast.Loop_Condition (The_Statement),
               "do/while condition");

         when Ast.Repeat_Until_Loop =>
            Analyze_Statement (The_Context, Ast.Loop_Body (The_Statement));
            Analyze_Boolean_Condition
              (The_Context,
               Ast.Loop_Condition (The_Statement),
               "until condition");

         when Ast.Forever_Loop      =>
            Pre := Definite_Assignment.Snapshot (The_Context.Assigned);
            Analyze_Statement (The_Context, Ast.Loop_Body (The_Statement));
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

   procedure Analyze_Statement
     (The_Context : in out Context; The_Statement : Ast.Statement) is
   begin
      case Ast.Kind (The_Statement) is
         when Ast.Call              =>
            Analyze_Call (The_Context, Ast.Call_Of (The_Statement));

         when Ast.Assignment        =>
            Analyze_Assignment
              (The_Context, Ast.Assignment_Of (The_Statement));

         when Ast.Result_Assignment =>
            --  Result-assignment analysis lands in step 20 semantics.
            null;

         when Ast.Nested_Block      =>
            Analyze_Block (The_Context, Ast.Block_Of (The_Statement));

         when Ast.If_Statement      =>
            Analyze_If_Statement (The_Context, The_Statement);

         when Ast.Loop_Statement    =>
            Analyze_Loop_Statement (The_Context, The_Statement);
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
                Used             => False));
         end;
      end loop;

      --  Ordinary functions typecheck the expression body; procedures / intrinsic / native
      --  walk the statement body (empty Nested_Block when there is no statement body).
      if Ast.Has_Expression_Body (The_Subroutine) then
         Analyze_Expression_Body (The_Context, The_Subroutine);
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
                Used             => False));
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
                  Lovelace_Types.From_Expression
                    (Ast.Return_Type (The_Subroutine)),
                Variable_Id      => 0,
                Unit_Index       => Unit_Index,
                Subroutine_Index => Index,
                Used             => False));
         end;
      end loop;

      for Index in 1 .. Ast.Subroutine_Count (The_Module) loop
         Analyze_Subroutine (The_Context, Index);
      end loop;

      Emit_Unused_Usings (The_Context);
   end Analyze_Unit;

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

   function Succeeded (Result : Analysis_Result) return Boolean is
   begin
      return Result.Errors.Is_Empty;
   end Succeeded;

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

end Lovelace.Compiler.Semantics;
