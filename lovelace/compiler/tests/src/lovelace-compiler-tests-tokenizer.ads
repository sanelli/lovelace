with AUnit.Test_Fixtures;

--  AUnit fixtures for Lovelace.Compiler.Tokenizer.

package Lovelace.Compiler.Tests.Tokenizer is

   --  Fixture for tokenizer matrix tests.
   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   --  Empty source and whitespace-only source yield no tokens.
   --  @param The_Test Unused fixture.
   procedure Test_Empty_And_Whitespace (The_Test : in out Fixture);

   --  program begin end. is three keywords and Full_Stop, with spans.
   --  @param The_Test Unused fixture.
   procedure Test_Program_Begin_End (The_Test : in out Fixture);

   --  Space, tab, LF, CR, and NBSP between tokens yield the same kinds.
   --  @param The_Test Unused fixture.
   procedure Test_Whitespace_Kinds (The_Test : in out Fixture);

   --  end; and end ; are the same two tokens.
   --  @param The_Test Unused fixture.
   procedure Test_Glued_Punctuation (The_Test : in out Fixture);

   --  Keywords `is`, `function`, `returns`; case and longer identifiers stay identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Is_Function_Returns_Keywords (The_Test : in out Fixture);

   --  Program, Module, and BEGIN are identifiers, not keywords.
   --  @param The_Test Unused fixture.
   procedure Test_Keyword_Case (The_Test : in out Fixture);

   --  programmer, programbegin, modulex, and modules are single identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Keyword_Reservation (The_Test : in out Fixture);

   --  ASCII identifiers name, foo_bar, _x, foo2.
   --  @param The_Test Unused fixture.
   procedure Test_Ascii_Identifiers (The_Test : in out Fixture);

   --  `:=` is Colon_Equals; lone `:` remains Colon; glued `X:=1` splits.
   --  @param The_Test Unused fixture.
   procedure Test_Assign_Punctuation (The_Test : in out Fixture);

   --  Keyword `array` and punctuation `[` `]`; case and longer identifiers stay identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Array_Keyword (The_Test : in out Fixture);

   --  Comparison punct `<=>` `<=` `<>` `>=` and keywords `and` / `between`.
   --  @param The_Test Unused fixture.
   procedure Test_Comparison_Punctuation (The_Test : in out Fixture);

   --  Boolean keywords `or` `not` `then` `else`; case and longer identifiers stay identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Boolean_Keywords (The_Test : in out Fixture);

   --  Keyword `cast`; case and longer identifiers stay identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Cast_Keyword (The_Test : in out Fixture);

   --  Leading ASCII digits form Integer_Literal tokens (2foo is two tokens).
   --  @param The_Test Unused fixture.
   procedure Test_Leading_Digits (The_Test : in out Fixture);

   --  Loop keywords `while` / `for` / `do` / `repeat` / `until` / `forever` / `with` / `step`.
   --  @param The_Test Unused fixture.
   procedure Test_Loop_Keywords (The_Test : in out Fixture);

   --  module is the Module_Keyword token.
   --  @param The_Test Unused fixture.
   procedure Test_Module_Keyword (The_Test : in out Fixture);

   --  export alone and before procedure; Export / exporter are identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Export_Keyword (The_Test : in out Fixture);

   --  Statement keywords `if` / `elsif` (distinct from `#if` / `#elsif`); case and longer ids stay identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_If_Elsif_Keywords (The_Test : in out Fixture);

   --  Keyword `immutable`; case and longer identifiers stay identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Immutable_Keyword (The_Test : in out Fixture);

   --  `import` is an ordinary identifier (not a keyword); Import / importer too.
   --  @param The_Test Unused fixture.
   procedure Test_Import_Identifier (The_Test : in out Fixture);

   --  native alone and before procedure; Native / nativeness are identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Native_Identifier (The_Test : in out Fixture);

   --  declare alone is the keyword; Declare / declared are identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Declare_Keyword (The_Test : in out Fixture);

   --  using alone and using Foo.Bar; Using / usingx are identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Using_Keyword (The_Test : in out Fixture);

   --  Integer (0b/0o/0x) and float (f32/f64, bare . / exp) forms; digit separators; old #base# fails.
   --  @param The_Test Unused fixture.
   procedure Test_Numeric_Literals (The_Test : in out Fixture);

   --  Procedure/type keywords including boolean/true/false; True/Boolean/truehood are identifiers.
   --  @param The_Test Unused fixture.
   procedure Test_Procedure_Type_Tokens (The_Test : in out Fixture);

   --  Unicode cafe and emoji identifiers built via Utf_8.Encode.
   --  @param The_Test Unused fixture.
   procedure Test_Unicode_Identifiers (The_Test : in out Fixture);

   --  @foo is an identifier; @ alone and foo@bar report Unrecognized_Symbol.
   --  @param The_Test Unused fixture.
   procedure Test_At_Prefix (The_Test : in out Fixture);

   --  $ % ^ ~ ' ? alone are Unrecognized_Symbol ($name is System_Variable).
   --  @param The_Test Unused fixture.
   procedure Test_Unrecognized_Identifier_Characters
     (The_Test : in out Fixture);

   --  Newline updates Line and Column.
   --  @param The_Test Unused fixture.
   procedure Test_Newline_Line_Column (The_Test : in out Fixture);

   --  Omitted filename is absent on every token.
   --  @param The_Test Unused fixture.
   procedure Test_Filename_Omitted (The_Test : in out Fixture);

   --  Provided filename is shared across every token.
   --  @param The_Test Unused fixture.
   procedure Test_Filename_Shared_On_Tokens (The_Test : in out Fixture);

   --  Provided filename is shared across every error.
   --  @param The_Test Unused fixture.
   procedure Test_Filename_Shared_On_Errors (The_Test : in out Fixture);

   --  % remains Unrecognized_Symbol; comma is Punctuation; + is Plus.
   --  @param The_Test Unused fixture.
   procedure Test_Unrecognized_Symbols (The_Test : in out Fixture);

   --  program % begin ? end. reports two Unrecognized_Symbol errors.
   --  @param The_Test Unused fixture.
   procedure Test_Multi_Error (The_Test : in out Fixture);

   --  + - * / mod rem punctuation/keywords; $flavor system variable; $ alone fails.
   --  @param The_Test Unused fixture.
   procedure Test_Arithmetic_And_System_Variables (The_Test : in out Fixture);

   --  Invalid UTF-8 is reported and scanning continues.
   --  @param The_Test Unused fixture.
   procedure Test_Invalid_Utf_8 (The_Test : in out Fixture);

   --  Clean begin succeeds (built-in patterns compile).
   --  @param The_Test Unused fixture.
   procedure Test_Clean_Begin (The_Test : in out Fixture);

   --  Nested `{`, unterminated `{`, and stray `}` are tokenizer comment errors.
   --  @param The_Test Unused fixture.
   procedure Test_Comment_Errors (The_Test : in out Fixture);

   --  Invalid UTF-8 inside a brace comment is reported.
   --  @param The_Test Unused fixture.
   procedure Test_Comment_Invalid_Utf_8 (The_Test : in out Fixture);

   --  `{` ... `}` comments are skipped like whitespace; braces inside strings are not comments.
   --  @param The_Test Unused fixture.
   procedure Test_Comments (The_Test : in out Fixture);

   --  Bare # and #pragma are Unrecognized_Symbol; opening " alone is Unterminated_String_Literal.
   --  @param The_Test Unused fixture.
   procedure Test_Directive_And_String_Errors (The_Test : in out Fixture);

   --  #if #elsif #else #end, string literals, Equals; hex integer with 0x prefix.
   --  @param The_Test Unused fixture.
   procedure Test_Directives_And_Strings (The_Test : in out Fixture);

end Lovelace.Compiler.Tests.Tokenizer;
