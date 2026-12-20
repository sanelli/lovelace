package body Lovelace.Compiler.Backend.Model is

   procedure Append (Sequence : in out Core_Parameter_Sequence; The_Type : Core_Value_Type) is
   begin
      Sequence.Items.Append (The_Type);
   end Append;

   procedure Append (Sequence : in out Core_Local_Sequence; The_Type : Core_Value_Type) is
   begin
      Sequence.Items.Append (The_Type);
   end Append;

   procedure Append (Sequence : in out Instruction_Sequence; Item : Core_Instruction) is
   begin
      Sequence.Items.Append (Item);
   end Append;

   procedure Append_Dependency (The_Model : in out Component_Model; Name : String; Version : String) is
   begin
      The_Model.Dependencies.Append
        (Dependency'
           (Name    => Ada.Strings.Unbounded.To_Unbounded_String (Name),
            Version => Ada.Strings.Unbounded.To_Unbounded_String (Version)));
   end Append_Dependency;

   procedure Append_Export (The_Model : in out Component_Model; The_Export : Lifted_Export) is
   begin
      The_Model.Exports.Append (The_Export);
   end Append_Export;

   procedure Append_Function (The_Model : in out Component_Model; The_Function : Core_Function) is
   begin
      The_Model.Functions.Append (The_Function);
   end Append_Function;

   procedure Append_Global (The_Model : in out Component_Model; The_Global : Core_Global) is
   begin
      The_Model.Globals.Append (The_Global);
   end Append_Global;

   function Create (Name : String; Version : String := Default_Module_Version) return Component_Model is
   begin
      return
        (Module_Name_Value      => Ada.Strings.Unbounded.To_Unbounded_String (Name),
         Module_Version_Value   => Ada.Strings.Unbounded.To_Unbounded_String (Version),
         Functions              => Function_Vectors.Empty_Vector,
         Exports                => Export_Vectors.Empty_Vector,
         Dependencies           => Dependency_Vectors.Empty_Vector,
         Globals                => Global_Vectors.Empty_Vector,
         Wasi_Stdout_Enabled    => False,
         Guest_Memory_Enabled   => False,
         Guest_Memory_Shared    => False,
         Guest_Memory_Has_Max   => False,
         Guest_Memory_Min_Pages => 1,
         Guest_Memory_Max_Pages => 0);
   end Create;

   function Dependency_Count (The_Model : Component_Model) return Natural is
   begin
      return Natural (The_Model.Dependencies.Length);
   end Dependency_Count;

   function Element (Sequence : Core_Parameter_Sequence; Index : Positive) return Core_Value_Type is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Element (Sequence : Core_Local_Sequence; Index : Positive) return Core_Value_Type is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Element (Sequence : Instruction_Sequence; Index : Positive) return Core_Instruction is
   begin
      return Sequence.Items.Element (Index);
   end Element;

   function Empty_Instructions return Instruction_Sequence is
   begin
      return (Items => Instruction_Vectors.Empty_Vector);
   end Empty_Instructions;

   function Empty_Locals return Core_Local_Sequence is
   begin
      return (Items => Core_Parameter_Vectors.Empty_Vector);
   end Empty_Locals;

   function Empty_Parameters return Core_Parameter_Sequence is
   begin
      return (Items => Core_Parameter_Vectors.Empty_Vector);
   end Empty_Parameters;

   procedure Enable_Guest_Memory
     (The_Model     : in out Component_Model;
      Minimum_Pages : Interfaces.Unsigned_64 := 1;
      Shared        : Boolean := False;
      Has_Maximum   : Boolean := False;
      Maximum_Pages : Interfaces.Unsigned_64 := 0) is
   begin
      The_Model.Guest_Memory_Enabled := True;
      The_Model.Guest_Memory_Min_Pages := Minimum_Pages;
      The_Model.Guest_Memory_Shared := Shared;
      The_Model.Guest_Memory_Has_Max := Has_Maximum;
      The_Model.Guest_Memory_Max_Pages := Maximum_Pages;
   end Enable_Guest_Memory;

   procedure Enable_Wasi_Stdout (The_Model : in out Component_Model) is
   begin
      The_Model.Wasi_Stdout_Enabled := True;
   end Enable_Wasi_Stdout;

   function Export_Count (The_Model : Component_Model) return Natural is
   begin
      return Natural (The_Model.Exports.Length);
   end Export_Count;

   function Function_Count (The_Model : Component_Model) return Natural is
   begin
      return Natural (The_Model.Functions.Length);
   end Function_Count;

   function Get_Dependency (The_Model : Component_Model; Index : Positive) return Dependency is
   begin
      return The_Model.Dependencies.Element (Index);
   end Get_Dependency;

   function Get_Export (The_Model : Component_Model; Index : Positive) return Lifted_Export is
   begin
      return The_Model.Exports.Element (Index);
   end Get_Export;

   function Get_Function (The_Model : Component_Model; Index : Positive) return Core_Function is
   begin
      return The_Model.Functions.Element (Index);
   end Get_Function;

   function Get_Global (The_Model : Component_Model; Index : Positive) return Core_Global is
   begin
      return The_Model.Globals.Element (Index);
   end Get_Global;

   function Global_Count (The_Model : Component_Model) return Natural is
   begin
      return Natural (The_Model.Globals.Length);
   end Global_Count;

   function Has_Guest_Memory (The_Model : Component_Model) return Boolean is
   begin
      return The_Model.Guest_Memory_Enabled;
   end Has_Guest_Memory;

   function Has_Run_Export (The_Model : Component_Model) return Boolean is
   begin
      for Index in 1 .. Export_Count (The_Model) loop
         declare
            The_Export : constant Lifted_Export := Get_Export (The_Model, Index);
         begin
            if The_Export.Returns_Result then
               return True;
            end if;
         end;
      end loop;

      return False;
   end Has_Run_Export;

   function Has_Wasi_Stdout (The_Model : Component_Model) return Boolean is
   begin
      return The_Model.Wasi_Stdout_Enabled;
   end Has_Wasi_Stdout;

   function Length (Sequence : Core_Parameter_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Length (Sequence : Core_Local_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Length (Sequence : Instruction_Sequence) return Natural is
   begin
      return Natural (Sequence.Items.Length);
   end Length;

   function Memory_Has_Maximum (The_Model : Component_Model) return Boolean is
   begin
      return The_Model.Guest_Memory_Has_Max;
   end Memory_Has_Maximum;

   function Memory_Is_Shared (The_Model : Component_Model) return Boolean is
   begin
      return The_Model.Guest_Memory_Shared;
   end Memory_Is_Shared;

   function Memory_Maximum_Pages (The_Model : Component_Model) return Interfaces.Unsigned_64 is
   begin
      return The_Model.Guest_Memory_Max_Pages;
   end Memory_Maximum_Pages;

   function Memory_Minimum_Pages (The_Model : Component_Model) return Interfaces.Unsigned_64 is
   begin
      return The_Model.Guest_Memory_Min_Pages;
   end Memory_Minimum_Pages;

   function Module_Name (The_Model : Component_Model) return String is
   begin
      return Ada.Strings.Unbounded.To_String (The_Model.Module_Name_Value);
   end Module_Name;

   function Module_Version (The_Model : Component_Model) return String is
   begin
      return Ada.Strings.Unbounded.To_String (The_Model.Module_Version_Value);
   end Module_Version;

end Lovelace.Compiler.Backend.Model;
