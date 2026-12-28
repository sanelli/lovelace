with AUnit.Assertions;

with Lovelace.Common.Source;
with Lovelace.Compiler.Tests.Support;
with Lovelace.Compiler.Tokens;
with Lovelace.Compiler.Tokenizer;

package body Lovelace.Compiler.Tests.Tokenizer is

   package Source renames Lovelace.Common.Source;
   package Compiler_Tokenizer renames Lovelace.Compiler.Tokenizer;

   procedure Assert_Program_Begin_End
     (Source_Text : String;
      Token_List  : Tokens.Token_Sequence;
      Message     : String);

   procedure Assert_Program_Begin_End
     (Source_Text : String;
      Token_List  : Tokens.Token_Sequence;
      Message     : String) is
   begin
      Support.Assert_Token_Count (Token_List, 4, Message);
      Support.Assert_Keyword
        (Source_Text,
         Token_List,
         1,
         Tokens.Program_Keyword,
         Message & " program");
      Support.Assert_Keyword
        (Source_Text, Token_List, 2, Tokens.Begin_Keyword, Message & " begin");
      Support.Assert_Keyword
        (Source_Text, Token_List, 3, Tokens.End_Keyword, Message & " end");
      Support.Assert_Punctuation
        (Token_List, 4, Tokens.Full_Stop, Message & " full stop");
   end Assert_Program_Begin_End;

   procedure Test_Arithmetic_And_System_Variables (The_Test : in out Fixture)
   is
      pragma Unreferenced (The_Test);
      Ops          : constant String := "1 + 2 - 3 * 4 / 5 mod 6 rem 7";
      Ops_Tokens   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Ops, "arithmetic ops");
      Sys          : constant String := "$flavor $other";
      Sys_Tokens   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Sys, "system vars");
      Signed_Lit   : constant String := "-8 + -3";
      Signed_Toks  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Signed_Lit, "signed vs minus");
      Glued        : constant String := "1+2*3";
      Glued_Toks   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Glued, "glued arithmetic");
      Dollar_Alone : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("$", "dollar alone");
      Mod_Case     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Mod", "Mod ident");
      Remx         : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("remx", "remx");
   begin
      Support.Assert_Token_Count (Ops_Tokens, 13, "arithmetic ops");
      Support.Assert_Integer_Literal (Ops, Ops_Tokens, 1, "1", "1");
      Support.Assert_Punctuation (Ops_Tokens, 2, Tokens.Plus, "+");
      Support.Assert_Integer_Literal (Ops, Ops_Tokens, 3, "2", "2");
      Support.Assert_Punctuation (Ops_Tokens, 4, Tokens.Minus, "-");
      Support.Assert_Integer_Literal (Ops, Ops_Tokens, 5, "3", "3");
      Support.Assert_Punctuation (Ops_Tokens, 6, Tokens.Star, "*");
      Support.Assert_Integer_Literal (Ops, Ops_Tokens, 7, "4", "4");
      Support.Assert_Punctuation (Ops_Tokens, 8, Tokens.Slash, "/");
      Support.Assert_Integer_Literal (Ops, Ops_Tokens, 9, "5", "5");
      Support.Assert_Keyword (Ops, Ops_Tokens, 10, Tokens.Mod_Keyword, "mod");
      Support.Assert_Integer_Literal (Ops, Ops_Tokens, 11, "6", "6");
      Support.Assert_Keyword (Ops, Ops_Tokens, 12, Tokens.Rem_Keyword, "rem");
      Support.Assert_Integer_Literal (Ops, Ops_Tokens, 13, "7", "7");

      Support.Assert_Token_Count (Sys_Tokens, 2, "system vars");
      Support.Assert_System_Variable
        (Sys, Sys_Tokens, 1, "$flavor", "$flavor");
      Support.Assert_System_Variable (Sys, Sys_Tokens, 2, "$other", "$other");

      Support.Assert_Token_Count (Signed_Toks, 3, "signed vs minus");
      Support.Assert_Integer_Literal
        (Signed_Lit, Signed_Toks, 1, "-8", "-8 literal");
      Support.Assert_Punctuation (Signed_Toks, 2, Tokens.Plus, "+ between");
      Support.Assert_Integer_Literal
        (Signed_Lit, Signed_Toks, 3, "-3", "-3 literal");

      Support.Assert_Token_Count (Glued_Toks, 5, "glued arithmetic");
      Support.Assert_Integer_Literal (Glued, Glued_Toks, 1, "1", "glued 1");
      Support.Assert_Punctuation (Glued_Toks, 2, Tokens.Plus, "glued +");
      Support.Assert_Integer_Literal (Glued, Glued_Toks, 3, "2", "glued 2");
      Support.Assert_Punctuation (Glued_Toks, 4, Tokens.Star, "glued *");
      Support.Assert_Integer_Literal (Glued, Glued_Toks, 5, "3", "glued 3");

      Support.Assert_Error_Count (Dollar_Alone, 1, "dollar alone");
      Support.Assert_Error_Code
        (Dollar_Alone,
         1,
         Compiler_Tokenizer.Unrecognized_Symbol,
         "dollar alone");
      Support.Assert_Identifier ("Mod", Mod_Case, 1, "Mod", "Mod identifier");
      Support.Assert_Identifier ("remx", Remx, 1, "remx", "remx identifier");
   end Test_Arithmetic_And_System_Variables;

   procedure Test_Array_Keyword (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Phrase        : constant String := "array<integer>[10]";
      Phrase_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Phrase, "array phrase");
      Index_Plus    : constant String := "A[0]+2";
      Index_Tokens  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Index_Plus, "index plus");
      Array_Case    : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Array", "Array ident");
      Arrayx        : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("arrayx", "arrayx");
      Arrays        : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("arrays", "arrays");
   begin
      Support.Assert_Token_Count (Phrase_Tokens, 7, "array phrase");
      Support.Assert_Keyword
        (Phrase, Phrase_Tokens, 1, Tokens.Array_Keyword, "array");
      Support.Assert_Punctuation
        (Phrase_Tokens, 2, Tokens.Less_Than, "array <");
      Support.Assert_Keyword
        (Phrase, Phrase_Tokens, 3, Tokens.Integer_Keyword, "array integer");
      Support.Assert_Punctuation
        (Phrase_Tokens, 4, Tokens.Greater_Than, "array >");
      Support.Assert_Punctuation
        (Phrase_Tokens, 5, Tokens.Left_Bracket, "array [");
      Support.Assert_Integer_Literal
        (Phrase, Phrase_Tokens, 6, "10", "array 10");
      Support.Assert_Punctuation
        (Phrase_Tokens, 7, Tokens.Right_Bracket, "array ]");
      Support.Assert_Token_Count (Index_Tokens, 6, "index plus");
      Support.Assert_Identifier (Index_Plus, Index_Tokens, 1, "A", "index A");
      Support.Assert_Punctuation
        (Index_Tokens, 2, Tokens.Left_Bracket, "index [");
      Support.Assert_Integer_Literal
        (Index_Plus, Index_Tokens, 3, "0", "index 0");
      Support.Assert_Punctuation
        (Index_Tokens, 4, Tokens.Right_Bracket, "index ]");
      Support.Assert_Punctuation (Index_Tokens, 5, Tokens.Plus, "index +");
      Support.Assert_Integer_Literal
        (Index_Plus, Index_Tokens, 6, "2", "index 2");
      Support.Assert_Identifier
        ("Array", Array_Case, 1, "Array", "Array identifier");
      Support.Assert_Identifier
        ("arrayx", Arrayx, 1, "arrayx", "arrayx identifier");
      Support.Assert_Identifier
        ("arrays", Arrays, 1, "arrays", "arrays identifier");
   end Test_Array_Keyword;

   procedure Test_Ascii_Identifiers (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Names      : constant String := "name foo_bar _x foo2";
      Token_List : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Names, "ascii identifiers");
   begin
      Support.Assert_Token_Count (Token_List, 4, "ascii identifiers");
      Support.Assert_Identifier (Names, Token_List, 1, "name", "name");
      Support.Assert_Identifier (Names, Token_List, 2, "foo_bar", "foo_bar");
      Support.Assert_Identifier (Names, Token_List, 3, "_x", "_x");
      Support.Assert_Identifier (Names, Token_List, 4, "foo2", "foo2");
   end Test_Ascii_Identifiers;

   procedure Test_Assign_Punctuation (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Assign_Alone  : constant String := ":=";
      Colon_Alone   : constant String := ":";
      Spaced        : constant String := "X := 1";
      Glued         : constant String := "X:=1";
      Type_Colon    : constant String := "X : integer";
      Assign_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Assign_Alone, ":=");
      Colon_Tokens  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Colon_Alone, ":");
      Spaced_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Spaced, "X := 1");
      Glued_Tokens  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Glued, "X:=1");
      Type_Tokens   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Type_Colon, "X : integer");
   begin
      Support.Assert_Token_Count (Assign_Tokens, 1, ":=");
      Support.Assert_Punctuation
        (Assign_Tokens, 1, Tokens.Colon_Equals, ":= alone");
      Support.Assert_Token_Count (Colon_Tokens, 1, ":");
      Support.Assert_Punctuation (Colon_Tokens, 1, Tokens.Colon, ": alone");
      Support.Assert_Token_Count (Spaced_Tokens, 3, "X := 1");
      Support.Assert_Identifier (Spaced, Spaced_Tokens, 1, "X", "X spaced");
      Support.Assert_Punctuation
        (Spaced_Tokens, 2, Tokens.Colon_Equals, ":= spaced");
      Support.Assert_Token_Count (Glued_Tokens, 3, "X:=1");
      Support.Assert_Identifier (Glued, Glued_Tokens, 1, "X", "X glued");
      Support.Assert_Punctuation
        (Glued_Tokens, 2, Tokens.Colon_Equals, ":= glued");
      Support.Assert_Token_Count (Type_Tokens, 3, "X : integer");
      Support.Assert_Punctuation (Type_Tokens, 2, Tokens.Colon, "type colon");
   end Test_Assign_Punctuation;

   procedure Test_At_Prefix (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      At_Foo        : constant String := "@foo";
      Foo_At_Bar    : constant String := "foo@bar";
      At_Digit      : constant String := "@2";
      At_Foo_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (At_Foo, "@foo");
      At_Alone      : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("@", "@ alone");
      Foo_At_Errors : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail (Foo_At_Bar, "foo@bar");
      At_Digit_Err  : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail (At_Digit, "@2");
   begin
      Support.Assert_Token_Count (At_Foo_Tokens, 1, "@foo");
      Support.Assert_Identifier
        (At_Foo, At_Foo_Tokens, 1, "@foo", "@foo lexeme");
      Support.Assert_Error_Count (At_Alone, 1, "@ alone");
      Support.Assert_Error_Code
        (At_Alone, 1, Compiler_Tokenizer.Unrecognized_Symbol, "@ alone code");
      Support.Assert_Error_Count (Foo_At_Errors, 1, "foo@bar");
      Support.Assert_Error_Code
        (Foo_At_Errors,
         1,
         Compiler_Tokenizer.Unrecognized_Symbol,
         "foo@bar @");
      --  `@` then ASCII digit: `@` alone is empty truncation / unrecognized; digit is its own literal.
      Support.Assert_Error_Count (At_Digit_Err, 1, "@2");
      Support.Assert_Error_Code
        (At_Digit_Err, 1, Compiler_Tokenizer.Unrecognized_Symbol, "@2 @");
   end Test_At_Prefix;

   procedure Test_Boolean_Keywords (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Phrase     : constant String := "not true and then false or else true";
      Phrase_Tok : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Phrase, "boolean phrase");
      Or_Case    : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Or", "Or ident");
      Not_Case   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Not", "Not ident");
      Then_Case  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Then", "Then ident");
      Else_Case  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Else", "Else ident");
      Ortho      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("ortho", "ortho");
      Nothing    : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("nothing", "nothing");
      Thenx      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("thenx", "thenx");
      Elsewhere  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("elsewhere", "elsewhere");
   begin
      Support.Assert_Token_Count (Phrase_Tok, 8, "boolean phrase");
      Support.Assert_Keyword
        (Phrase, Phrase_Tok, 1, Tokens.Not_Keyword, "not");
      Support.Assert_Keyword
        (Phrase, Phrase_Tok, 2, Tokens.True_Keyword, "true");
      Support.Assert_Keyword
        (Phrase, Phrase_Tok, 3, Tokens.And_Keyword, "and");
      Support.Assert_Keyword
        (Phrase, Phrase_Tok, 4, Tokens.Then_Keyword, "then");
      Support.Assert_Keyword
        (Phrase, Phrase_Tok, 5, Tokens.False_Keyword, "false");
      Support.Assert_Keyword (Phrase, Phrase_Tok, 6, Tokens.Or_Keyword, "or");
      Support.Assert_Keyword
        (Phrase, Phrase_Tok, 7, Tokens.Else_Keyword, "else");
      Support.Assert_Keyword
        (Phrase, Phrase_Tok, 8, Tokens.True_Keyword, "true trailing");

      Support.Assert_Identifier ("Or", Or_Case, 1, "Or", "Or identifier");
      Support.Assert_Identifier ("Not", Not_Case, 1, "Not", "Not identifier");
      Support.Assert_Identifier
        ("Then", Then_Case, 1, "Then", "Then identifier");
      Support.Assert_Identifier
        ("Else", Else_Case, 1, "Else", "Else identifier");
      Support.Assert_Identifier
        ("ortho", Ortho, 1, "ortho", "ortho identifier");
      Support.Assert_Identifier
        ("nothing", Nothing, 1, "nothing", "nothing identifier");
      Support.Assert_Identifier
        ("thenx", Thenx, 1, "thenx", "thenx identifier");
      Support.Assert_Identifier
        ("elsewhere", Elsewhere, 1, "elsewhere", "elsewhere identifier");
   end Test_Boolean_Keywords;

   procedure Test_Cast_Keyword (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Phrase    : constant String := "cast X";
      Tokens_P  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Phrase, "cast phrase");
      Cast_Case : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Cast", "Cast ident");
      Castx     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("castx", "castx");
   begin
      Support.Assert_Token_Count (Tokens_P, 2, "cast phrase");
      Support.Assert_Keyword
        (Phrase, Tokens_P, 1, Tokens.Cast_Keyword, "cast");
      Support.Assert_Identifier (Phrase, Tokens_P, 2, "X", "X");
      Support.Assert_Identifier
        ("Cast", Cast_Case, 1, "Cast", "Cast identifier");
      Support.Assert_Identifier
        ("castx", Castx, 1, "castx", "castx identifier");
   end Test_Cast_Keyword;

   procedure Test_Clean_Begin (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String := "begin";
      Token_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Source_Text, "begin");
   begin
      Support.Assert_Token_Count (Token_List, 1, "begin");
      Support.Assert_Keyword
        (Source_Text, Token_List, 1, Tokens.Begin_Keyword, "begin");
   end Test_Clean_Begin;

   procedure Test_Comment_Errors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Nested       : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("{ outer { nest }", "nested");
      Unterminated : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("{ never closed", "unterminated");
      Stray        : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("}", "stray");
      Stray_After  : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("end }", "stray after");
   begin
      Support.Assert_Error_Count (Nested, 1, "nested");
      Support.Assert_Error_Code
        (Nested, 1, Compiler_Tokenizer.Nested_Comment, "nested code");
      Support.Assert_Error_Count (Unterminated, 1, "unterminated");
      Support.Assert_Error_Code
        (Unterminated,
         1,
         Compiler_Tokenizer.Unterminated_Comment,
         "unterminated code");
      Support.Assert_Error_Count (Stray, 1, "stray");
      Support.Assert_Error_Code
        (Stray, 1, Compiler_Tokenizer.Stray_Comment_Closer, "stray code");
      Support.Assert_Error_Count (Stray_After, 1, "stray after");
      Support.Assert_Error_Code
        (Stray_After,
         1,
         Compiler_Tokenizer.Stray_Comment_Closer,
         "stray after code");
   end Test_Comment_Errors;

   procedure Test_Comment_Invalid_Utf_8 (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      --  Invalid UTF-8 inside `{ ... }` takes Skip_Length = 0 then Report_Invalid_Utf_8.
      Errors : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail
          ("{" & Character'Val (16#FF#) & "}", "bad utf-8 in comment");
   begin
      Support.Assert_Error_Count (Errors, 1, "bad utf-8 in comment");
      Support.Assert_Error_Code
        (Errors,
         1,
         Compiler_Tokenizer.Invalid_Utf_8,
         "bad utf-8 in comment code");
   end Test_Comment_Invalid_Utf_8;

   procedure Test_Comments (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Spaced      : constant String := "program { c } begin end.";
      Glued       : constant String := "program{c}begin end.";
      Empty_C     : constant String := "program {} begin end.";
      Multiline   : constant String :=
        "program { line1" & ASCII.LF & "line2 } begin end.";
      In_String   : constant String := """{not a comment}""";
      Spaced_List : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Spaced, "spaced comment");
      Glued_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Glued, "glued comment");
      Empty_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Empty_C, "empty comment");
      Multi_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Multiline, "multiline comment");
      String_List : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (In_String, "braces in string");
   begin
      Assert_Program_Begin_End (Spaced, Spaced_List, "spaced comment");
      Assert_Program_Begin_End (Glued, Glued_List, "glued comment");
      Assert_Program_Begin_End (Empty_C, Empty_List, "empty comment");
      Assert_Program_Begin_End (Multiline, Multi_List, "multiline comment");
      Support.Assert_Token_Count (String_List, 1, "braces in string");
      Support.Assert_String_Literal
        (In_String, String_List, 1, """{not a comment}""", "string lexeme");
   end Test_Comments;

   procedure Test_Comparison_Punctuation (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Ops         : constant String := "1 < 2 <= 3 > 4 >= 5 = 6 <> 7 <=> 8";
      Ops_Tokens  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Ops, "comparison ops");
      Glued       : constant String := "a<=>b<=c<>d>=e";
      Glued_Toks  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Glued, "glued comparison");
      Between_Src : constant String := "x between y and z";
      Between_Tok : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Between_Src, "between and");
      And_Case    : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("And", "And ident");
      Between_X   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("betweenx", "betweenx");
   begin
      Support.Assert_Token_Count (Ops_Tokens, 15, "comparison ops");
      Support.Assert_Punctuation (Ops_Tokens, 2, Tokens.Less_Than, "<");
      Support.Assert_Punctuation (Ops_Tokens, 4, Tokens.Less_Equal, "<=");
      Support.Assert_Punctuation (Ops_Tokens, 6, Tokens.Greater_Than, ">");
      Support.Assert_Punctuation (Ops_Tokens, 8, Tokens.Greater_Equal, ">=");
      Support.Assert_Punctuation (Ops_Tokens, 10, Tokens.Equals, "=");
      Support.Assert_Punctuation (Ops_Tokens, 12, Tokens.Not_Equals, "<>");
      Support.Assert_Punctuation (Ops_Tokens, 14, Tokens.Spaceship, "<=>");

      Support.Assert_Token_Count (Glued_Toks, 9, "glued comparison");
      Support.Assert_Punctuation
        (Glued_Toks, 2, Tokens.Spaceship, "glued <=>");
      Support.Assert_Punctuation
        (Glued_Toks, 4, Tokens.Less_Equal, "glued <=");
      Support.Assert_Punctuation
        (Glued_Toks, 6, Tokens.Not_Equals, "glued <>");
      Support.Assert_Punctuation
        (Glued_Toks, 8, Tokens.Greater_Equal, "glued >=");

      Support.Assert_Token_Count (Between_Tok, 5, "between and");
      Support.Assert_Keyword
        (Between_Src, Between_Tok, 2, Tokens.Between_Keyword, "between");
      Support.Assert_Keyword
        (Between_Src, Between_Tok, 4, Tokens.And_Keyword, "and");
      Support.Assert_Identifier ("And", And_Case, 1, "And", "And identifier");
      Support.Assert_Identifier
        ("betweenx", Between_X, 1, "betweenx", "betweenx identifier");
   end Test_Comparison_Punctuation;

   procedure Test_Declare_Keyword (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Alone        : constant String := "declare";
      Declare_Case : constant String := "Declare";
      Declared     : constant String := "declared";
      Alone_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Alone, "declare");
      Case_Tokens  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Declare_Case, "Declare");
      Long_Tokens  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Declared, "declared");
   begin
      Support.Assert_Token_Count (Alone_Tokens, 1, "declare");
      Support.Assert_Keyword
        (Alone, Alone_Tokens, 1, Tokens.Declare_Keyword, "declare keyword");
      Support.Assert_Token_Count (Case_Tokens, 1, "Declare");
      Support.Assert_Identifier
        (Declare_Case, Case_Tokens, 1, "Declare", "Declare");
      Support.Assert_Token_Count (Long_Tokens, 1, "declared");
      Support.Assert_Identifier
        (Declared, Long_Tokens, 1, "declared", "declared");
   end Test_Declare_Keyword;

   procedure Test_Directive_And_String_Errors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Bare_Hash   : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("#", "bare hash");
      Pragma_Text : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("#pragma", "pragma");
      Quote       : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("""", "quote");
      Open_String : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("""hello", "open string");
   begin
      Support.Assert_Error_Count (Bare_Hash, 1, "bare hash");
      Support.Assert_Error_Code
        (Bare_Hash, 1, Compiler_Tokenizer.Unrecognized_Symbol, "bare hash");
      Support.Assert_Error_Count (Pragma_Text, 1, "pragma");
      Support.Assert_Error_Code
        (Pragma_Text, 1, Compiler_Tokenizer.Unrecognized_Symbol, "pragma");
      Support.Assert_Error_Count (Quote, 1, "quote");
      Support.Assert_Error_Code
        (Quote, 1, Compiler_Tokenizer.Unterminated_String_Literal, "quote");
      Support.Assert_Error_Count (Open_String, 1, "open string");
      Support.Assert_Error_Code
        (Open_String,
         1,
         Compiler_Tokenizer.Unterminated_String_Literal,
         "open string");

      --  The unterminated string stops at the first LF or CR.
      declare
         Open_Lf  : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
           Support.Must_Fail
             ("""abc" & ASCII.LF & "end", "open string before LF");
         Open_Cr  : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
           Support.Must_Fail
             ("""abc" & ASCII.CR & "end", "open string before CR");
         --  Quote immediately followed by a line break (Skip_Length stays on the quote byte).
         Quote_Lf : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
           Support.Must_Fail ("""" & ASCII.LF, "quote then LF");
         Quote_Cr : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
           Support.Must_Fail ("""" & ASCII.CR, "quote then CR");
      begin
         Support.Assert_Error_Count (Open_Lf, 1, "open string LF");
         Support.Assert_Error_Code
           (Open_Lf,
            1,
            Compiler_Tokenizer.Unterminated_String_Literal,
            "open string LF code");
         Support.Assert_Error_Count (Open_Cr, 1, "open string CR");
         Support.Assert_Error_Code
           (Open_Cr,
            1,
            Compiler_Tokenizer.Unterminated_String_Literal,
            "open string CR code");
         Support.Assert_Error_Count (Quote_Lf, 1, "quote then LF");
         Support.Assert_Error_Code
           (Quote_Lf,
            1,
            Compiler_Tokenizer.Unterminated_String_Literal,
            "quote then LF code");
         Support.Assert_Error_Count (Quote_Cr, 1, "quote then CR");
         Support.Assert_Error_Code
           (Quote_Cr,
            1,
            Compiler_Tokenizer.Unterminated_String_Literal,
            "quote then CR code");
      end;
   end Test_Directive_And_String_Errors;

   procedure Test_Directives_And_Strings (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "#if #elsif #else #end ""wasi"" = 0xFFs32";
      Token_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Source_Text, "directives strings");
   begin
      Support.Assert_Token_Count (Token_List, 7, "directives strings");
      Support.Assert_Directive
        (Source_Text, Token_List, 1, Tokens.If_Directive, "#if");
      Support.Assert_Directive
        (Source_Text, Token_List, 2, Tokens.Elsif_Directive, "#elsif");
      Support.Assert_Directive
        (Source_Text, Token_List, 3, Tokens.Else_Directive, "#else");
      Support.Assert_Directive
        (Source_Text, Token_List, 4, Tokens.End_Directive, "#end");
      Support.Assert_String_Literal
        (Source_Text, Token_List, 5, """wasi""", "string");
      Support.Assert_Punctuation (Token_List, 6, Tokens.Equals, "equals");
      Support.Assert_Integer_Literal
        (Source_Text, Token_List, 7, "0xFFs32", "hex integer");
   end Test_Directives_And_Strings;

   procedure Test_Empty_And_Whitespace (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Nbsp        : constant String :=
        Support.To_Utf_8 (Wide_Wide_Character'Val (16#00A0#));
      Ogham       : constant String :=
        Support.To_Utf_8 (Wide_Wide_Character'Val (16#1680#));
      Em_Quad     : constant String :=
        Support.To_Utf_8 (Wide_Wide_Character'Val (16#2001#));
      Ideographic : constant String :=
        Support.To_Utf_8 (Wide_Wide_Character'Val (16#3000#));
      Empty_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("", "empty");
      Spaces      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("   ", "ascii spaces");
      Tabs        : constant Tokens.Token_Sequence :=
        Support.Must_Succeed
          (String'(1 => ASCII.HT, 2 => ASCII.LF, 3 => ASCII.CR), "ascii ws");
      Unicode     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Nbsp & " ", "nbsp");
      Wide_Empty  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed
          (Ogham & Em_Quad & Ideographic, "wide unicode ws empty");
   begin
      Support.Assert_Token_Count (Empty_List, 0, "empty");
      Support.Assert_Token_Count (Spaces, 0, "ascii spaces");
      Support.Assert_Token_Count (Tabs, 0, "ascii ws");
      Support.Assert_Token_Count (Unicode, 0, "nbsp");
      Support.Assert_Token_Count (Wide_Empty, 0, "wide unicode ws empty");
   end Test_Empty_And_Whitespace;

   procedure Test_Export_Keyword (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Alone            : constant String := "export";
      Before_Procedure : constant String := "export procedure";
      Export_Case      : constant String := "Export";
      Exporter         : constant String := "exporter";
      Alone_Tokens     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Alone, "export");
      Pair_Tokens      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Before_Procedure, "export procedure");
      Case_Tokens      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Export_Case, "Export");
      Exporter_Tokens  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Exporter, "exporter");
   begin
      Support.Assert_Token_Count (Alone_Tokens, 1, "export");
      Support.Assert_Keyword
        (Alone, Alone_Tokens, 1, Tokens.Export_Keyword, "export keyword");
      Support.Assert_Token_Count (Pair_Tokens, 2, "export procedure");
      Support.Assert_Keyword
        (Before_Procedure,
         Pair_Tokens,
         1,
         Tokens.Export_Keyword,
         "export before procedure");
      Support.Assert_Keyword
        (Before_Procedure,
         Pair_Tokens,
         2,
         Tokens.Procedure_Keyword,
         "procedure after export");
      Support.Assert_Token_Count (Case_Tokens, 1, "Export");
      Support.Assert_Identifier
        (Export_Case, Case_Tokens, 1, "Export", "Export");
      Support.Assert_Token_Count (Exporter_Tokens, 1, "exporter");
      Support.Assert_Identifier
        (Exporter, Exporter_Tokens, 1, "exporter", "exporter");
   end Test_Export_Keyword;

   procedure Test_Filename_Omitted (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Token_List : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("begin", "omitted filename");
      Item       : constant Tokens.Token := Tokens.Element (Token_List, 1);
   begin
      AUnit.Assertions.Assert
        (not Item.Filename.Present, "omitted filename is absent");
   end Test_Filename_Omitted;

   procedure Test_Filename_Shared_On_Errors (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Errors : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("%?", "src.love", "filename on errors");
      First  : Compiler_Tokenizer.Tokenizer_Error;
      Second : Compiler_Tokenizer.Tokenizer_Error;
   begin
      Support.Assert_Error_Count (Errors, 2, "filename on errors");
      First := Compiler_Tokenizer.Element (Errors, 1);
      Second := Compiler_Tokenizer.Element (Errors, 2);
      AUnit.Assertions.Assert
        (First.Filename.Present, "first error has filename");
      AUnit.Assertions.Assert
        (Source.Same_Storage (First.Filename, Second.Filename),
         "errors share filename storage");
   end Test_Filename_Shared_On_Errors;

   procedure Test_Filename_Shared_On_Tokens (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Token_List : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("begin end", "unit.love", "filename on tokens");
      First      : constant Tokens.Token := Tokens.Element (Token_List, 1);
      Second     : constant Tokens.Token := Tokens.Element (Token_List, 2);
   begin
      Support.Assert_Token_Count (Token_List, 2, "filename on tokens");
      AUnit.Assertions.Assert
        (First.Filename.Present, "first token has filename");
      AUnit.Assertions.Assert
        (Source.Same_Storage (First.Filename, Second.Filename),
         "tokens share filename storage");
   end Test_Filename_Shared_On_Tokens;

   procedure Test_Glued_Punctuation (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Glued         : constant String := "end;";
      Spaced        : constant String := "end ;";
      Glued_Tokens  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Glued, "end;");
      Spaced_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Spaced, "end ;");
   begin
      Support.Assert_Token_Count (Glued_Tokens, 2, "end;");
      Support.Assert_Keyword
        (Glued, Glued_Tokens, 1, Tokens.End_Keyword, "end; keyword");
      Support.Assert_Punctuation
        (Glued_Tokens, 2, Tokens.Semicolon, "end; semicolon");
      Support.Assert_Token_Count (Spaced_Tokens, 2, "end ;");
      Support.Assert_Keyword
        (Spaced, Spaced_Tokens, 1, Tokens.End_Keyword, "end ; keyword");
      Support.Assert_Punctuation
        (Spaced_Tokens, 2, Tokens.Semicolon, "end ; semicolon");
   end Test_Glued_Punctuation;

   procedure Test_If_Elsif_Keywords (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Phrase     : constant String := "if Flag then X elsif Other else Y";
      Phrase_Tok : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Phrase, "if elsif phrase");
      If_Case    : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("If", "If ident");
      Elsif_Case : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Elsif", "Elsif ident");
      Iff        : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("iff", "iff");
      Elsifx     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("elsifx", "elsifx");
      Directives : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("#if #elsif", "directives");
   begin
      Support.Assert_Token_Count (Phrase_Tok, 8, "if elsif phrase");
      Support.Assert_Keyword (Phrase, Phrase_Tok, 1, Tokens.If_Keyword, "if");
      Support.Assert_Identifier (Phrase, Phrase_Tok, 2, "Flag", "Flag");
      Support.Assert_Keyword
        (Phrase, Phrase_Tok, 3, Tokens.Then_Keyword, "then");
      Support.Assert_Identifier (Phrase, Phrase_Tok, 4, "X", "X");
      Support.Assert_Keyword
        (Phrase, Phrase_Tok, 5, Tokens.Elsif_Keyword, "elsif");
      Support.Assert_Identifier (Phrase, Phrase_Tok, 6, "Other", "Other");
      Support.Assert_Keyword
        (Phrase, Phrase_Tok, 7, Tokens.Else_Keyword, "else");
      Support.Assert_Identifier (Phrase, Phrase_Tok, 8, "Y", "Y");

      Support.Assert_Identifier ("If", If_Case, 1, "If", "If identifier");
      Support.Assert_Identifier
        ("Elsif", Elsif_Case, 1, "Elsif", "Elsif identifier");
      Support.Assert_Identifier ("iff", Iff, 1, "iff", "iff identifier");
      Support.Assert_Identifier
        ("elsifx", Elsifx, 1, "elsifx", "elsifx identifier");

      Support.Assert_Token_Count (Directives, 2, "directives");
      Support.Assert_Directive
        ("#if #elsif", Directives, 1, Tokens.If_Directive, "#if");
      Support.Assert_Directive
        ("#if #elsif", Directives, 2, Tokens.Elsif_Directive, "#elsif");
   end Test_If_Elsif_Keywords;

   procedure Test_Immutable_Keyword (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Phrase        : constant String := "P : immutable integer";
      Phrase_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Phrase, "immutable phrase");
      Case_Tokens   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Immutable", "Immutable ident");
      Longer        : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("immutablex", "immutablex");
   begin
      Support.Assert_Token_Count (Phrase_Tokens, 4, "immutable phrase");
      Support.Assert_Identifier (Phrase, Phrase_Tokens, 1, "P", "immutable P");
      Support.Assert_Punctuation
        (Phrase_Tokens, 2, Tokens.Colon, "immutable colon");
      Support.Assert_Keyword
        (Phrase, Phrase_Tokens, 3, Tokens.Immutable_Keyword, "immutable");
      Support.Assert_Keyword
        (Phrase, Phrase_Tokens, 4, Tokens.Integer_Keyword, "immutable integer");
      Support.Assert_Identifier
        ("Immutable", Case_Tokens, 1, "Immutable", "Immutable identifier");
      Support.Assert_Identifier
        ("immutablex", Longer, 1, "immutablex", "immutablex identifier");
   end Test_Immutable_Keyword;

   procedure Test_Import_Identifier (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Alone            : constant String := "import";
      Qualified        : constant String := "import Foo.Bar;";
      Import_Case      : constant String := "Import";
      Importer         : constant String := "importer";
      Alone_Tokens     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Alone, "import");
      Qualified_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Qualified, "import Foo.Bar;");
      Case_Tokens      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Import_Case, "Import");
      Importer_Tokens  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Importer, "importer");
   begin
      Support.Assert_Token_Count (Alone_Tokens, 1, "import");
      Support.Assert_Identifier
        (Alone, Alone_Tokens, 1, "import", "import identifier");
      Support.Assert_Token_Count (Qualified_Tokens, 5, "import Foo.Bar;");
      Support.Assert_Identifier
        (Qualified, Qualified_Tokens, 1, "import", "import before name");
      Support.Assert_Identifier (Qualified, Qualified_Tokens, 2, "Foo", "Foo");
      Support.Assert_Punctuation
        (Qualified_Tokens, 3, Tokens.Full_Stop, "dot");
      Support.Assert_Identifier (Qualified, Qualified_Tokens, 4, "Bar", "Bar");
      Support.Assert_Punctuation
        (Qualified_Tokens, 5, Tokens.Semicolon, "semicolon");
      Support.Assert_Token_Count (Case_Tokens, 1, "Import");
      Support.Assert_Identifier
        (Import_Case, Case_Tokens, 1, "Import", "Import");
      Support.Assert_Token_Count (Importer_Tokens, 1, "importer");
      Support.Assert_Identifier
        (Importer, Importer_Tokens, 1, "importer", "importer");
   end Test_Import_Identifier;

   procedure Test_Invalid_Utf_8 (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Broken    : constant String := Character'Val (16#FF#) & "%";
      Truncated : constant String := Character'Val (16#C2#) & "";
      --  Lead byte of a 2-byte sequence with no continuation (Length > Remaining).
      Errors    : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail (Broken, "invalid utf-8");
      Trunc_Err : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail (Truncated, "truncated utf-8");
   begin
      Support.Assert_Error_Count (Errors, 2, "invalid then percent");
      Support.Assert_Error_Code
        (Errors, 1, Compiler_Tokenizer.Invalid_Utf_8, "invalid utf-8");
      Support.Assert_Error_Code
        (Errors,
         2,
         Compiler_Tokenizer.Unrecognized_Symbol,
         "percent after invalid");
      Support.Assert_Error_Count (Trunc_Err, 1, "truncated utf-8");
      Support.Assert_Error_Code
        (Trunc_Err, 1, Compiler_Tokenizer.Invalid_Utf_8, "truncated utf-8 code");
   end Test_Invalid_Utf_8;

   procedure Test_Is_Function_Returns_Keywords (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Phrase   : constant String := "is function returns";
      Tokens_P : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Phrase, "is function returns");
      Is_Case  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Is", "Is ident");
      Fun_Case : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Function", "Function ident");
      Ret_Case : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("Returns", "Returns ident");
      Isx      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("isx", "isx");
      Funx     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("functionx", "functionx");
      Retx     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("returnsx", "returnsx");
   begin
      Support.Assert_Token_Count (Tokens_P, 3, "is function returns");
      Support.Assert_Keyword (Phrase, Tokens_P, 1, Tokens.Is_Keyword, "is");
      Support.Assert_Keyword
        (Phrase, Tokens_P, 2, Tokens.Function_Keyword, "function");
      Support.Assert_Keyword
        (Phrase, Tokens_P, 3, Tokens.Returns_Keyword, "returns");
      Support.Assert_Identifier ("Is", Is_Case, 1, "Is", "Is identifier");
      Support.Assert_Identifier
        ("Function", Fun_Case, 1, "Function", "Function identifier");
      Support.Assert_Identifier
        ("Returns", Ret_Case, 1, "Returns", "Returns identifier");
      Support.Assert_Identifier ("isx", Isx, 1, "isx", "isx identifier");
      Support.Assert_Identifier
        ("functionx", Funx, 1, "functionx", "functionx identifier");
      Support.Assert_Identifier
        ("returnsx", Retx, 1, "returnsx", "returnsx identifier");
   end Test_Is_Function_Returns_Keywords;

   procedure Test_Keyword_Case (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Program_Ident  : constant String := "Program";
      Module_Ident   : constant String := "Module";
      Begin_Ident    : constant String := "BEGIN";
      Program_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Program_Ident, "Program");
      Module_Tokens  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Module_Ident, "Module");
      Begin_Tokens   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Begin_Ident, "BEGIN");
   begin
      Support.Assert_Token_Count (Program_Tokens, 1, "Program");
      Support.Assert_Identifier
        (Program_Ident, Program_Tokens, 1, "Program", "Program");
      Support.Assert_Token_Count (Module_Tokens, 1, "Module");
      Support.Assert_Identifier
        (Module_Ident, Module_Tokens, 1, "Module", "Module");
      Support.Assert_Token_Count (Begin_Tokens, 1, "BEGIN");
      Support.Assert_Identifier
        (Begin_Ident, Begin_Tokens, 1, "BEGIN", "BEGIN");
   end Test_Keyword_Case;

   procedure Test_Keyword_Reservation (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Programmer        : constant String := "programmer";
      Glued             : constant String := "programbegin";
      Module_X          : constant String := "modulex";
      Modules           : constant String := "modules";
      Programmer_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Programmer, "programmer");
      Glued_Tokens      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Glued, "programbegin");
      Module_X_Tokens   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Module_X, "modulex");
      Modules_Tokens    : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Modules, "modules");
   begin
      Support.Assert_Token_Count (Programmer_Tokens, 1, "programmer");
      Support.Assert_Identifier
        (Programmer, Programmer_Tokens, 1, "programmer", "programmer");
      Support.Assert_Token_Count (Glued_Tokens, 1, "programbegin");
      Support.Assert_Identifier
        (Glued, Glued_Tokens, 1, "programbegin", "programbegin");
      Support.Assert_Token_Count (Module_X_Tokens, 1, "modulex");
      Support.Assert_Identifier
        (Module_X, Module_X_Tokens, 1, "modulex", "modulex");
      Support.Assert_Token_Count (Modules_Tokens, 1, "modules");
      Support.Assert_Identifier
        (Modules, Modules_Tokens, 1, "modules", "modules");
   end Test_Keyword_Reservation;

   procedure Test_Leading_Digits (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Two_Source     : constant String := "2";
      Two_Foo_Source : constant String := "2foo";
      Two_Tokens     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Two_Source, "2");
      Two_Foo_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Two_Foo_Source, "2foo");
   begin
      Support.Assert_Token_Count (Two_Tokens, 1, "2");
      Support.Assert_Integer_Literal (Two_Source, Two_Tokens, 1, "2", "2");
      Support.Assert_Token_Count (Two_Foo_Tokens, 2, "2foo");
      Support.Assert_Integer_Literal
        (Two_Foo_Source, Two_Foo_Tokens, 1, "2", "2foo digit");
      Support.Assert_Identifier
        (Two_Foo_Source, Two_Foo_Tokens, 2, "foo", "2foo ident");
   end Test_Leading_Digits;

   procedure Test_Loop_Keywords (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Phrase     : constant String :=
        "while for do repeat until forever with step";
      Tokens_P   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Phrase, "loop keywords");
      While_Case : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("While", "While ident");
      Foreverx   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed ("foreverx", "foreverx");
   begin
      Support.Assert_Token_Count (Tokens_P, 8, "loop keywords");
      Support.Assert_Keyword
        (Phrase, Tokens_P, 1, Tokens.While_Keyword, "while");
      Support.Assert_Keyword (Phrase, Tokens_P, 2, Tokens.For_Keyword, "for");
      Support.Assert_Keyword (Phrase, Tokens_P, 3, Tokens.Do_Keyword, "do");
      Support.Assert_Keyword
        (Phrase, Tokens_P, 4, Tokens.Repeat_Keyword, "repeat");
      Support.Assert_Keyword
        (Phrase, Tokens_P, 5, Tokens.Until_Keyword, "until");
      Support.Assert_Keyword
        (Phrase, Tokens_P, 6, Tokens.Forever_Keyword, "forever");
      Support.Assert_Keyword
        (Phrase, Tokens_P, 7, Tokens.With_Keyword, "with");
      Support.Assert_Keyword
        (Phrase, Tokens_P, 8, Tokens.Step_Keyword, "step");
      Support.Assert_Identifier
        ("While", While_Case, 1, "While", "While identifier");
      Support.Assert_Identifier
        ("foreverx", Foreverx, 1, "foreverx", "foreverx identifier");
   end Test_Loop_Keywords;

   procedure Test_Module_Keyword (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String := "module";
      Token_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Source_Text, "module keyword");
   begin
      Support.Assert_Token_Count (Token_List, 1, "module keyword");
      Support.Assert_Keyword
        (Source_Text, Token_List, 1, Tokens.Module_Keyword, "module keyword");
   end Test_Module_Keyword;

   procedure Test_Multi_Error (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Errors : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("program % begin ? end.", "multi-error");
   begin
      Support.Assert_Error_Count (Errors, 2, "multi-error");
      Support.Assert_Error_Code
        (Errors, 1, Compiler_Tokenizer.Unrecognized_Symbol, "percent");
      Support.Assert_Error_Code
        (Errors, 2, Compiler_Tokenizer.Unrecognized_Symbol, "question");
   end Test_Multi_Error;

   procedure Test_Native_Identifier (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Alone            : constant String := "native";
      Before_Procedure : constant String := "native procedure";
      Native_Case      : constant String := "Native";
      Nativeness       : constant String := "nativeness";
      Alone_Tokens     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Alone, "native");
      Pair_Tokens      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Before_Procedure, "native procedure");
      Case_Tokens      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Native_Case, "Native");
      Long_Tokens      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Nativeness, "nativeness");
   begin
      Support.Assert_Token_Count (Alone_Tokens, 1, "native");
      Support.Assert_Identifier
        (Alone, Alone_Tokens, 1, "native", "native identifier");
      Support.Assert_Token_Count (Pair_Tokens, 2, "native procedure");
      Support.Assert_Identifier
        (Before_Procedure,
         Pair_Tokens,
         1,
         "native",
         "native before procedure");
      Support.Assert_Keyword
        (Before_Procedure,
         Pair_Tokens,
         2,
         Tokens.Procedure_Keyword,
         "procedure after native");
      Support.Assert_Token_Count (Case_Tokens, 1, "Native");
      Support.Assert_Identifier
        (Native_Case, Case_Tokens, 1, "Native", "Native");
      Support.Assert_Token_Count (Long_Tokens, 1, "nativeness");
      Support.Assert_Identifier
        (Nativeness, Long_Tokens, 1, "nativeness", "nativeness");
   end Test_Native_Identifier;

   procedure Test_Newline_Line_Column (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String := "end" & ASCII.LF & "begin";
      Token_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Source_Text, "newline");
   begin
      Support.Assert_Token_Count (Token_List, 2, "newline");
      Support.Assert_Keyword
        (Source_Text, Token_List, 1, Tokens.End_Keyword, "end");
      Support.Assert_First_Position (Token_List, 1, 1, 1, "end position");
      Support.Assert_Keyword
        (Source_Text, Token_List, 2, Tokens.Begin_Keyword, "begin");
      Support.Assert_First_Position
        (Token_List, 2, 2, 1, "begin after newline");
   end Test_Newline_Line_Column;

   procedure Test_Numeric_Literals (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Mixed        : constant String :=
        "10 -8u64 0xFF 0b1010 0o755 0xf 1.5 7. 3.4E3 1e3 7f32 2.3f64";
      Mixed_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Mixed, "mixed literals");
      Signed_Alone : constant String := "-8u64";
      Signed_Toks  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Signed_Alone, "leading signed");
      Obsolete     : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("#16#FF", "obsolete based");
      Separators   : constant String :=
        "1_000 1'000_000 0b0110_0011 0xF_F 1_000.000_001 1_000E12";
      Sep_Tokens   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Separators, "digit separators");
      Trailing_Sep : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("1'", "trailing apostrophe separator");
      Mixed_Seps   : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("1'_0", "mixed adjacent separators");
   begin
      --  After a primary, `-8u64` is binary Minus + `8u64` (not a glued signed literal).
      Support.Assert_Token_Count (Mixed_Tokens, 13, "mixed literals");
      Support.Assert_Integer_Literal (Mixed, Mixed_Tokens, 1, "10", "10");
      Support.Assert_Punctuation
        (Mixed_Tokens, 2, Tokens.Minus, "minus before 8u64");
      Support.Assert_Integer_Literal (Mixed, Mixed_Tokens, 3, "8u64", "8u64");
      Support.Assert_Integer_Literal (Mixed, Mixed_Tokens, 4, "0xFF", "0xFF");
      Support.Assert_Integer_Literal
        (Mixed, Mixed_Tokens, 5, "0b1010", "0b1010");
      Support.Assert_Integer_Literal
        (Mixed, Mixed_Tokens, 6, "0o755", "0o755");
      Support.Assert_Integer_Literal
        (Mixed, Mixed_Tokens, 7, "0xf", "0xf hex");
      Support.Assert_Float_Literal (Mixed, Mixed_Tokens, 8, "1.5", "1.5");
      Support.Assert_Float_Literal (Mixed, Mixed_Tokens, 9, "7.", "7.");
      Support.Assert_Float_Literal (Mixed, Mixed_Tokens, 10, "3.4E3", "3.4E3");
      Support.Assert_Float_Literal (Mixed, Mixed_Tokens, 11, "1e3", "1e3");
      Support.Assert_Float_Literal (Mixed, Mixed_Tokens, 12, "7f32", "7f32");
      Support.Assert_Float_Literal
        (Mixed, Mixed_Tokens, 13, "2.3f64", "2.3f64");
      Support.Assert_Token_Count (Signed_Toks, 1, "leading signed");
      Support.Assert_Integer_Literal
        (Signed_Alone, Signed_Toks, 1, "-8u64", "-8u64 alone");
      Support.Assert_Error_Code
        (Obsolete,
         1,
         Compiler_Tokenizer.Unrecognized_Symbol,
         "obsolete based");

      Support.Assert_Token_Count (Sep_Tokens, 6, "digit separators");
      Support.Assert_Integer_Literal
        (Separators, Sep_Tokens, 1, "1_000", "1_000");
      Support.Assert_Integer_Literal
        (Separators, Sep_Tokens, 2, "1'000_000", "1'000_000");
      Support.Assert_Integer_Literal
        (Separators, Sep_Tokens, 3, "0b0110_0011", "0b0110_0011");
      Support.Assert_Integer_Literal
        (Separators, Sep_Tokens, 4, "0xF_F", "0xF_F");
      Support.Assert_Float_Literal
        (Separators, Sep_Tokens, 5, "1_000.000_001", "1_000.000_001");
      Support.Assert_Float_Literal
        (Separators, Sep_Tokens, 6, "1_000E12", "1_000E12");

      Support.Assert_Error_Code
        (Trailing_Sep,
         1,
         Compiler_Tokenizer.Unrecognized_Symbol,
         "trailing '");
      Support.Assert_Error_Code
        (Mixed_Seps, 1, Compiler_Tokenizer.Unrecognized_Symbol, "1'_0");

      --  Invalid separator placement does not form one integer/float lexeme of that spelling.
      declare
         Leading        : constant Tokens.Token_Sequence :=
           Support.Must_Succeed ("_1", "leading _");
         Trailing_Under : constant Tokens.Token_Sequence :=
           Support.Must_Succeed ("1_", "trailing _");
         After_Prefix   : constant Tokens.Token_Sequence :=
           Support.Must_Succeed ("0x_FF", "sep after 0x");
         Doubled        : constant Tokens.Token_Sequence :=
           Support.Must_Succeed ("1__0", "doubled _");
      begin
         Support.Assert_Token_Count (Leading, 1, "leading _ count");
         Support.Assert_Identifier
           ("_1", Leading, 1, "_1", "leading _ is identifier");
         Support.Assert_Token_Count (Trailing_Under, 2, "trailing _ splits");
         Support.Assert_Integer_Literal
           ("1_", Trailing_Under, 1, "1", "trailing _ keeps 1");
         Support.Assert_Token_Count (After_Prefix, 2, "0x_FF splits");
         Support.Assert_Integer_Literal
           ("0x_FF", After_Prefix, 1, "0", "0x_FF keeps 0");
         Support.Assert_Token_Count (Doubled, 2, "1__0 splits");
         Support.Assert_Integer_Literal
           ("1__0", Doubled, 1, "1", "1__0 keeps 1");
      end;
   end Test_Numeric_Literals;

   procedure Test_Procedure_Type_Tokens (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String :=
        "procedure integer float signed unsigned boolean true false ( ) , : < >";
      Token_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Source_Text, "proc type tokens");
      True_Ident  : constant String := "True";
      Bool_Ident  : constant String := "Boolean";
      Truehood    : constant String := "truehood";
      True_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (True_Ident, "True");
      Bool_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Bool_Ident, "Boolean");
      Hood_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Truehood, "truehood");
   begin
      Support.Assert_Token_Count (Token_List, 14, "proc type tokens");
      Support.Assert_Keyword
        (Source_Text, Token_List, 1, Tokens.Procedure_Keyword, "procedure");
      Support.Assert_Keyword
        (Source_Text, Token_List, 2, Tokens.Integer_Keyword, "integer");
      Support.Assert_Keyword
        (Source_Text, Token_List, 3, Tokens.Float_Keyword, "float");
      Support.Assert_Keyword
        (Source_Text, Token_List, 4, Tokens.Signed_Keyword, "signed");
      Support.Assert_Keyword
        (Source_Text, Token_List, 5, Tokens.Unsigned_Keyword, "unsigned");
      Support.Assert_Keyword
        (Source_Text, Token_List, 6, Tokens.Boolean_Keyword, "boolean");
      Support.Assert_Keyword
        (Source_Text, Token_List, 7, Tokens.True_Keyword, "true");
      Support.Assert_Keyword
        (Source_Text, Token_List, 8, Tokens.False_Keyword, "false");
      Support.Assert_Punctuation (Token_List, 9, Tokens.Left_Parenthesis, "(");
      Support.Assert_Punctuation
        (Token_List, 10, Tokens.Right_Parenthesis, ")");
      Support.Assert_Punctuation (Token_List, 11, Tokens.Comma, ",");
      Support.Assert_Punctuation (Token_List, 12, Tokens.Colon, ":");
      Support.Assert_Punctuation (Token_List, 13, Tokens.Less_Than, "<");
      Support.Assert_Punctuation (Token_List, 14, Tokens.Greater_Than, ">");
      Support.Assert_Identifier (True_Ident, True_Tokens, 1, "True", "True");
      Support.Assert_Identifier
        (Bool_Ident, Bool_Tokens, 1, "Boolean", "Boolean");
      Support.Assert_Identifier
        (Truehood, Hood_Tokens, 1, "truehood", "truehood");
   end Test_Procedure_Type_Tokens;

   procedure Test_Program_Begin_End (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Source_Text : constant String := "program begin end.";
      Token_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Source_Text, "program begin end.");
   begin
      Assert_Program_Begin_End (Source_Text, Token_List, "program begin end.");
      Support.Assert_First_Position (Token_List, 1, 1, 1, "program");
      Support.Assert_First_Position (Token_List, 2, 1, 9, "begin");
      Support.Assert_First_Position (Token_List, 3, 1, 15, "end");
      Support.Assert_First_Position (Token_List, 4, 1, 18, "full stop");
   end Test_Program_Begin_End;

   procedure Test_Unicode_Identifiers (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Cafe          : constant String :=
        "caf" & Support.To_Utf_8 (Wide_Wide_Character'Val (16#00E9#));
      Rocket        : constant String :=
        Support.To_Utf_8 (Wide_Wide_Character'Val (16#1F680#)) & "go";
      Cafe_Tokens   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Cafe, "cafe");
      Rocket_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Rocket, "emoji");
      Cafe_Token    : constant Tokens.Token := Tokens.Element (Cafe_Tokens, 1);
   begin
      Support.Assert_Token_Count (Cafe_Tokens, 1, "cafe");
      Support.Assert_Identifier (Cafe, Cafe_Tokens, 1, Cafe, "cafe lexeme");
      AUnit.Assertions.Assert
        (Cafe_Token.Span.Last.Byte_Index = Cafe'Length,
         "cafe byte span covers UTF-8");
      Support.Assert_Token_Count (Rocket_Tokens, 1, "emoji");
      Support.Assert_Identifier
        (Rocket, Rocket_Tokens, 1, Rocket, "emoji lexeme");
   end Test_Unicode_Identifiers;

   procedure Test_Unrecognized_Identifier_Characters
     (The_Test : in out Fixture)
   is
      pragma Unreferenced (The_Test);
      Symbols : constant String := "$%^~'?";
   begin
      for Index in Symbols'Range loop
         declare
            Errors : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
              Support.Must_Fail
                (String'(1 => Symbols (Index)),
                 "symbol" & Natural'Image (Index));
         begin
            Support.Assert_Error_Count (Errors, 1, "one symbol");
            Support.Assert_Error_Code
              (Errors,
               1,
               Compiler_Tokenizer.Unrecognized_Symbol,
               "symbol code");
         end;
      end loop;

      --  C0 and C1 controls match the identifier regex but are not identifier scalars.
      declare
         Controls : constant array (1 .. 3) of String (1 .. 2) :=
           [1 => ASCII.SOH & " ",
            2 => ASCII.DEL & " ",
            3 => Support.To_Utf_8 (Wide_Wide_Character'Val (16#0080#))];
      begin
         for Index in Controls'Range loop
            declare
               Errors : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
                 Support.Must_Fail
                   (Controls (Index), "control" & Natural'Image (Index));
            begin
               Support.Assert_Error_Count (Errors, 1, "one control");
               Support.Assert_Error_Code
                 (Errors,
                  1,
                  Compiler_Tokenizer.Unrecognized_Symbol,
                  "control code");
            end;
         end loop;
      end;

      --  A format character splits an identifier and is itself unrecognized when it starts a token.
      declare
         Zero_Width_No_Break : constant String :=
           Support.To_Utf_8 (Wide_Wide_Character'Val (16#FEFF#));
         Split_Source        : constant String :=
           "a" & Zero_Width_No_Break & "b";
         Split_Errors        :
           constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
             Support.Must_Fail
               (Split_Source, "format character in identifier");
      begin
         Support.Assert_Error_Count
           (Split_Errors, 1, "format character in identifier");
         Support.Assert_Error_Code
           (Split_Errors,
            1,
            Compiler_Tokenizer.Unrecognized_Symbol,
            "format character in identifier code");
      end;
   end Test_Unrecognized_Identifier_Characters;

   procedure Test_Unrecognized_Symbols (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Percent    : constant Compiler_Tokenizer.Tokenizer_Error_Sequence :=
        Support.Must_Fail ("%", "percent");
      Plus_Text  : constant String := "+";
      Plus_List  : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Plus_Text, "plus");
      Comma_Text : constant String := ",";
      Comma_List : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Comma_Text, "comma");
   begin
      Support.Assert_Error_Count (Percent, 1, "percent");
      Support.Assert_Error_Code
        (Percent, 1, Compiler_Tokenizer.Unrecognized_Symbol, "percent");
      Support.Assert_Token_Count (Plus_List, 1, "plus");
      Support.Assert_Punctuation (Plus_List, 1, Tokens.Plus, "plus punct");
      Support.Assert_Token_Count (Comma_List, 1, "comma");
      Support.Assert_Punctuation (Comma_List, 1, Tokens.Comma, "comma punct");
   end Test_Unrecognized_Symbols;

   procedure Test_Using_Keyword (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Alone            : constant String := "using";
      Qualified        : constant String := "using Foo.Bar;";
      Using_Case       : constant String := "Using";
      Usingx           : constant String := "usingx";
      Alone_Tokens     : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Alone, "using");
      Qualified_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Qualified, "using Foo.Bar;");
      Case_Tokens      : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Using_Case, "Using");
      Usingx_Tokens    : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Usingx, "usingx");
   begin
      Support.Assert_Token_Count (Alone_Tokens, 1, "using");
      Support.Assert_Keyword
        (Alone, Alone_Tokens, 1, Tokens.Using_Keyword, "using keyword");
      Support.Assert_Token_Count (Qualified_Tokens, 5, "using Foo.Bar;");
      Support.Assert_Keyword
        (Qualified,
         Qualified_Tokens,
         1,
         Tokens.Using_Keyword,
         "using before name");
      Support.Assert_Identifier (Qualified, Qualified_Tokens, 2, "Foo", "Foo");
      Support.Assert_Punctuation
        (Qualified_Tokens, 3, Tokens.Full_Stop, "dot");
      Support.Assert_Identifier (Qualified, Qualified_Tokens, 4, "Bar", "Bar");
      Support.Assert_Punctuation
        (Qualified_Tokens, 5, Tokens.Semicolon, "semicolon");
      Support.Assert_Token_Count (Case_Tokens, 1, "Using");
      Support.Assert_Identifier (Using_Case, Case_Tokens, 1, "Using", "Using");
      Support.Assert_Token_Count (Usingx_Tokens, 1, "usingx");
      Support.Assert_Identifier (Usingx, Usingx_Tokens, 1, "usingx", "usingx");
   end Test_Using_Keyword;

   procedure Test_Whitespace_Kinds (The_Test : in out Fixture) is
      pragma Unreferenced (The_Test);
      Nbsp            : constant String :=
        Support.To_Utf_8 (Wide_Wide_Character'Val (16#00A0#));
      Ogham           : constant String :=
        Support.To_Utf_8 (Wide_Wide_Character'Val (16#1680#));
      Em_Quad         : constant String :=
        Support.To_Utf_8 (Wide_Wide_Character'Val (16#2001#));
      Ideographic     : constant String :=
        Support.To_Utf_8 (Wide_Wide_Character'Val (16#3000#));
      Spaced          : constant String := "program begin end.";
      Tabbed          : constant String :=
        "program" & ASCII.HT & "begin" & ASCII.HT & "end.";
      Newlined        : constant String :=
        "program" & ASCII.LF & "begin" & ASCII.CR & "end.";
      Mixed           : constant String := "program " & Nbsp & "begin   end.";
      Wide_Spaced     : constant String :=
        "program" & Ogham & "begin" & Em_Quad & "end" & Ideographic & ".";
      Spaced_Tokens   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Spaced, "spaces");
      Tabbed_Tokens   : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Tabbed, "tabs");
      Newlined_Tokens : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Newlined, "newlines");
      Mixed_Tokens    : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Mixed, "mixed");
      Wide_Ws         : constant Tokens.Token_Sequence :=
        Support.Must_Succeed (Wide_Spaced, "wide unicode ws");
   begin
      Assert_Program_Begin_End (Spaced, Spaced_Tokens, "spaces");
      Assert_Program_Begin_End (Tabbed, Tabbed_Tokens, "tabs");
      Assert_Program_Begin_End (Newlined, Newlined_Tokens, "newlines");
      Assert_Program_Begin_End (Mixed, Mixed_Tokens, "mixed");
      Assert_Program_Begin_End (Wide_Spaced, Wide_Ws, "wide unicode ws");
      --  CR LF is one line break: the next token starts at line 2 column 1.
      declare
         Crlf        : constant String :=
           "end" & ASCII.CR & ASCII.LF & "begin";
         Crlf_Tokens : constant Tokens.Token_Sequence :=
           Support.Must_Succeed (Crlf, "crlf");
      begin
         Support.Assert_Token_Count (Crlf_Tokens, 2, "crlf");
         Support.Assert_First_Position
           (Crlf_Tokens, 1, 1, 1, "crlf end position");
         Support.Assert_First_Position
           (Crlf_Tokens, 2, 2, 1, "crlf begin after pair");
      end;
   end Test_Whitespace_Kinds;

end Lovelace.Compiler.Tests.Tokenizer;
