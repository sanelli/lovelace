--  Stable Lovelace compiler diagnostic codes (LV##### labels).

package Lovelace.Compiler.Error_Codes is

   --  User-facing compiler diagnostic kinds (map to LV##### labels).
   --  @enum Internal_Error Compiler bug or impossible state (LV00001).
   --  @enum Unrecognized_Symbol Tokenizer: valid scalar that does not start a token (LV00002).
   --  @enum Invalid_Utf_8 Tokenizer: bytes that are not valid UTF-8 (LV00003).
   --  @enum Unexpected_End_Of_Input Parser: fewer tokens than the grammar requires (LV00004).
   --  @enum Unexpected_Token Parser: wrong token kind at the cursor (LV00005).
   --  @enum Unexpected_Trailing Parser: extra tokens after a complete unit (LV00006).
   --  @enum Unsupported_Type Backend: LIR signature type this slice cannot lower (LV00007).
   --  @enum Invalid_Module Backend or LIR validate failure surfaced to the user (LV00008).
   --  @enum Program_Name_Filename_Mismatch Compilation-unit name differs from .love basename (LV00009).
   --  @enum Source_File_Io Source file missing or unreadable (LV00010).
   --  @enum Name_Clash Parser: duplicate or conflicting procedure/parameter name (LV00011).
   --  @enum Invalid_Flavor_Condition Parser: `#if`/`#elsif` flavor string is not wasi/native/web (LV00012).
   --  @enum Unterminated_String_Literal Tokenizer: opening `"` without a matching closer (LV00013).
   --  @enum Unresolved_Call Semantics: call target subroutine does not exist (LV00014).
   --  @enum Invalid_Arguments IR Generator: call arity or argument/formal mismatch (LV00015).
   --  @enum Unknown_Module Unit graph: import name has no candidate .love on the search roots (LV00016).
   --  @enum Call_Without_Using IR Generator/Semantics: callee module prefix is not brought in by a using (LV00017).
   --  @enum Not_Exported IR Generator/Semantics: used procedure exists but lacks Export_Flag (LV00018).
   --  @enum Circular_Import Unit graph: using cycle among compilation units (LV00019).
   --  @enum Ambiguous_Module_Path Unit graph: two or more distinct .love files match one using (LV00020).
   --  @enum Unknown_Native_Binding Retired: old native(target, key) closed wasi set (LV00021); no longer emitted.
   --  @enum Unterminated_Comment Tokenizer: opening `{` without a matching `}` (LV00022).
   --  @enum Nested_Comment Tokenizer: `{` inside an already open `{` ... `}` comment (LV00023).
   --  @enum Stray_Comment_Closer Tokenizer: `}` outside a comment (LV00024).
   --  @enum Unknown_Intrinsic IR Generator: `@intrinsic` signature not in the closed intrinsic table (LV00025).
   --  @enum Use_Before_Assignment Semantics: read of a local that is not definitely assigned (LV00026).
   --  @enum Type_Mismatch Semantics: assignment or call actual is not assignable to the expected type (LV00027).
   --  @enum Unused_Variable Warning: local is never read (LV00028).
   --  @enum Unused_Assignment Warning: a store whose value is never read before overwrite/end (LV00029).
   --  @enum Invalid_Warning_Suppression CLI/compile: `--no-warnings` entry is unknown or not a warning (LV00030).
   --  @enum Unresolved_Name Semantics: identifier does not name a visible local or parameter (LV00031).
   --  @enum Unused_Using Warning: a `using M;` was never required for call resolve (LV00032).
   --  @enum Ambiguous_Call Semantics: two or more overloads match a call equally (LV00033).
   --  @enum Invalid_Module_Version Parser/unit graph/CLI: module version string is not
   --  MAJOR.MINOR.BUILD[-preview[.N]] (LV00034).
   --  @enum Redundant_Cast Warning: cast operand already has the target concrete type (LV00035).
   --  @enum Export_On_Program_Local Parser: `export` on a program-local subroutine (LV00036).
   --  @enum Assignment_Arity_Mismatch LHS count /= RHS count, or single RHS not a tuple of LHS arity (LV00037).
   --  @enum Illegal_Result_Assignment Semantics: bare `:=` outside a value-yielding block/loop (LV00038).
   --  @enum Result_Arity_Mismatch Semantics: bare-`:=` arity clash, or multi-expr body vs returns (LV00039).
   --  @enum Unused_Result Warning: statement drops block/loop or valued-function results (LV00040).
   --  @enum Forever_With_Result Warning: `forever` contains bare `:=` (never yields) (LV00041).
   --  @enum Illegal_Array_Declaration Parser: sized parameter, nested array element, or empty `[]` (LV00042).
   --  @enum Whole_Array_Assignment Semantics: `ARRAY := EXPR` is not a valid assignment (LV00043).
   --  @enum Invalid_Array_Length Semantics: foldable SIZE is negative or greater than 2^32-1 (LV00044).
   --  @enum Assign_To_Parameter Semantics: `P := EXPR`, multi-assign / unpack onto `P`, or
   --  `for P between ...` when `P` is a parameter (LV00045).
   --  @enum Store_To_Immutable Semantics: `X[Y] := Z` when `X` is an immutable array parameter (LV00046).
   --  @enum Immutable_On_Non_Method Parser: `immutable` on a subroutine that is not a record method (LV00047).
   --  @enum Immutable_Actual_To_Mutable Semantics: immutable actual passed to a non-immutable formal (LV00048).
   --  @enum Unsized_Array_Local Temporary: local declare of unsized `array<T>` (LV90001).
   type Error_Code is
     (Internal_Error,
      Unrecognized_Symbol,
      Invalid_Utf_8,
      Unexpected_End_Of_Input,
      Unexpected_Token,
      Unexpected_Trailing,
      Unsupported_Type,
      Invalid_Module,
      Program_Name_Filename_Mismatch,
      Source_File_Io,
      Name_Clash,
      Invalid_Flavor_Condition,
      Unterminated_String_Literal,
      Unresolved_Call,
      Invalid_Arguments,
      Unknown_Module,
      Call_Without_Using,
      Not_Exported,
      Circular_Import,
      Ambiguous_Module_Path,
      Unknown_Native_Binding,
      Unterminated_Comment,
      Nested_Comment,
      Stray_Comment_Closer,
      Unknown_Intrinsic,
      Use_Before_Assignment,
      Type_Mismatch,
      Unused_Variable,
      Unused_Assignment,
      Invalid_Warning_Suppression,
      Unresolved_Name,
      Unused_Using,
      Ambiguous_Call,
      Invalid_Module_Version,
      Redundant_Cast,
      Export_On_Program_Local,
      Assignment_Arity_Mismatch,
      Illegal_Result_Assignment,
      Result_Arity_Mismatch,
      Unused_Result,
      Forever_With_Result,
      Illegal_Array_Declaration,
      Whole_Array_Assignment,
      Invalid_Array_Length,
      Assign_To_Parameter,
      Store_To_Immutable,
      Immutable_On_Non_Method,
      Immutable_Actual_To_Mutable,
      Unsized_Array_Local);

   --  Diagnostic severity for Code (warnings include Unused_Variable / Unused_Assignment /
   --  Unused_Using / Redundant_Cast / Unused_Result / Forever_With_Result).
   --  @enum Error Fatal or hard diagnostic (default for almost all codes).
   --  @enum Warning Non-fatal; may be promoted or suppressed by the build CLI.
   type Severity is (Error, Warning);

   --  Default severity for Code before promote/suppress policy.
   --  @param Code Diagnostic kind.
   --  @return Error or Warning.
   function Default_Severity (Code : Error_Code) return Severity;

   --  Canonical LV##### label for Code.
   --  @param Code Diagnostic kind.
   --  @return Five-digit LV label such as LV00001.
   function Label (Code : Error_Code) return String;

   --  Resolve Text as a canonical LV##### label.
   --  @param Text Label such as LV00028 (case-sensitive).
   --  @param Code Filled when Text matches a known label.
   --  @return True when Text is a known label.
   function Try_From_Label
     (Text : String; Code : out Error_Code) return Boolean;

end Lovelace.Compiler.Error_Codes;
