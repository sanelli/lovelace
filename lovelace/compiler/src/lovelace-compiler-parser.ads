with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;

with Lovelace.Common.Source;
with Lovelace.Compiler.Ast;
with Lovelace.Compiler.Flavor;
with Lovelace.Compiler.Tokens;

--  Parse a token sequence for one minimal Lovelace compilation unit into an AST.
--  Recursive-descent (LL(k)); consumes one token at a time.

package Lovelace.Compiler.Parser is

   package Source renames Lovelace.Common.Source;

   --  Parser problem (expandable in later work).
   --  @enum Internal_Error Compiler bug in the parser.
   --  @enum Unexpected_End_Of_Input Fewer tokens than the grammar requires.
   --  @enum Unexpected_Token Wrong token kind or subtype at the cursor.
   --  @enum Unexpected_Trailing Extra tokens after a complete unit.
   --  @enum Name_Clash Duplicate or conflicting procedure/parameter name.
   --  @enum Invalid_Flavor_Condition `#if`/`#elsif` flavor string is not wasi/native/web.
   --  @enum Invalid_Module_Version `@version("...")` string is not a valid module version.
   --  @enum Export_On_Program_Local `export` on a program-local subroutine.
   --  @enum Assignment_Arity_Mismatch Multi-assignment LHS count differs from RHS count.
   --  @enum Illegal_Array_Declaration Sized parameter, nested array element, or empty `[]` form.
   --  @enum Immutable_On_Non_Method `immutable` on a subroutine that is not a record method.
   type Parser_Error_Code is
     (Internal_Error,
      Unexpected_End_Of_Input,
      Unexpected_Token,
      Unexpected_Trailing,
      Name_Clash,
      Invalid_Flavor_Condition,
      Invalid_Module_Version,
      Export_On_Program_Local,
      Assignment_Arity_Mismatch,
      Illegal_Array_Declaration,
      Immutable_On_Non_Method);

   --  One located parser diagnostic.
   --  @field Code Predefined parser error code.
   --  @field Span Source extent of the problem.
   --  @field Filename Optional shared filename from a related token.
   --  @field Detail UTF-8 message describing what was expected or found.
   type Parser_Error is record
      Code     : Parser_Error_Code;
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option;
      Detail   : Ada.Strings.Unbounded.Unbounded_String;
   end record;

   --  Ordered list of parser errors from one Parse call.
   type Parser_Error_Sequence is private;

   --  Module AST on success, or every collected error on failure.
   --  @disc Ok True when The_Module is present; False when Errors is present.
   --  @field The_Module Parsed compilation-unit module when Ok is True.
   --  @field Errors Error sequence when Ok is False.
   type Parse_Result (Ok : Boolean := True) is record
      case Ok is
         when True =>
            The_Module : Ast.Module;

         when False =>
            Errors : Parser_Error_Sequence;
      end case;
   end record;

   --  Parse Token_List for Source_Text into a compilation-unit AST.
   --  Accepts optional leading using declarations, then program_unit
   --  (program identifier is { program_local_subroutine } block .) or module_unit
   --  (module qualified_identifier is { module_declaration } end.). Ordinary
   --  procedures are `procedure NAME ( ... ) is statement`; ordinary functions are
   --  `function NAME ( ... ) returns type_name is expression ;`; `@intrinsic` /
   --  `@native` subroutines are signature-only. Recursive descent. Flavor `#if`
   --  arms are selected using Active_Flavor; inactive arms are parsed for syntax
   --  but omitted from the AST.
   --  @param Source_Text Original UTF-8 source (for identifier lexemes).
   --  @param Token_List Tokens from a successful Tokenize of Source_Text.
   --  @param Active_Flavor Flavor used to select #if $flavor = "wasi"|"native"|"web" arms.
   --  @return Module AST, or a single located error.
   function Parse
     (Source_Text   : String;
      Token_List    : Tokens.Token_Sequence;
      Active_Flavor : Flavor.Flavor) return Parse_Result;

   --  Empty error sequence.
   --  @return Sequence with no elements.
   function Empty_Error_Sequence return Parser_Error_Sequence;

   --  Number of errors in Errors.
   --  @param Errors Error list.
   --  @return Element count.
   function Length (Errors : Parser_Error_Sequence) return Natural;

   --  Error at Index (1 .. Length (Errors)).
   --  @param Errors Error list.
   --  @param Index 1-based index.
   --  @return Error at Index.
   function Element
     (Errors : Parser_Error_Sequence; Index : Positive) return Parser_Error;

private

   package Error_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Parser_Error);

   type Parser_Error_Sequence is record
      Items : Error_Vectors.Vector;
   end record;

end Lovelace.Compiler.Parser;
