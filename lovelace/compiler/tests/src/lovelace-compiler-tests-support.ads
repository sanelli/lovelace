with Lovelace.Compiler.Ast;
with Lovelace.Compiler.Flavor;
with Lovelace.Compiler.Ir_Generator;
with Lovelace.Compiler.Parser;
with Lovelace.Compiler.Tokens;
with Lovelace.Compiler.Tokenizer;
with Lovelace.Lir.Modules;

--  Shared assertions for Tokenize, Parse, and Generate tests.

package Lovelace.Compiler.Tests.Support is

   --  Encode one Unicode scalar as UTF-8 bytes.
   --  @param Point Unicode scalar.
   --  @return UTF-8 byte string.
   function To_Utf_8 (Point : Wide_Wide_Character) return String;

   --  Require Tokenize success and return the token sequence.
   --  @param Source_Text UTF-8 input.
   --  @param Message Assertion message on failure.
   --  @return Token sequence.
   function Must_Succeed (Source_Text : String; Message : String) return Tokens.Token_Sequence;

   --  Require Tokenize success with Filename and return the token sequence.
   --  @param Source_Text UTF-8 input.
   --  @param Filename Shared filename label.
   --  @param Message Assertion message on failure.
   --  @return Token sequence.
   function Must_Succeed (Source_Text : String; Filename : String; Message : String) return Tokens.Token_Sequence;

   --  Require Tokenize failure and return the error sequence.
   --  @param Source_Text UTF-8 input.
   --  @param Message Assertion message on unexpected success.
   --  @return Error sequence.
   function Must_Fail (Source_Text : String; Message : String) return Tokenizer.Tokenizer_Error_Sequence;

   --  Require Tokenize failure with Filename and return the error sequence.
   --  @param Source_Text UTF-8 input.
   --  @param Filename Shared filename label.
   --  @param Message Assertion message on unexpected success.
   --  @return Error sequence.
   function Must_Fail
     (Source_Text : String; Filename : String; Message : String) return Tokenizer.Tokenizer_Error_Sequence;

   --  Assert token count.
   --  @param Token_List Token sequence.
   --  @param Expected_Length Expected Length (Token_List).
   --  @param Message Assertion message.
   procedure Assert_Token_Count (Token_List : Tokens.Token_Sequence; Expected_Length : Natural; Message : String);

   --  Assert error count.
   --  @param Errors Error sequence.
   --  @param Expected_Length Expected Length (Errors).
   --  @param Message Assertion message.
   procedure Assert_Error_Count
     (Errors : Tokenizer.Tokenizer_Error_Sequence; Expected_Length : Natural; Message : String);

   --  Assert token Kind, lexeme, and keyword subtype.
   --  @param Source_Text Original UTF-8 source.
   --  @param Token_List Token sequence.
   --  @param Index 1-based token index.
   --  @param Value Expected keyword subtype.
   --  @param Message Assertion message.
   procedure Assert_Keyword
     (Source_Text : String;
      Token_List  : Tokens.Token_Sequence;
      Index       : Positive;
      Value       : Tokens.Keyword_Subtype;
      Message     : String);

   --  Assert token Kind Identifier and lexeme.
   --  @param Source_Text Original UTF-8 source.
   --  @param Token_List Token sequence.
   --  @param Index 1-based token index.
   --  @param Expected_Lexeme Expected lexeme bytes.
   --  @param Message Assertion message.
   procedure Assert_Identifier
     (Source_Text     : String;
      Token_List      : Tokens.Token_Sequence;
      Index           : Positive;
      Expected_Lexeme : String;
      Message         : String);

   --  Assert token Kind Punctuation and subtype.
   --  @param Token_List Token sequence.
   --  @param Index 1-based token index.
   --  @param Value Expected punctuation subtype.
   --  @param Message Assertion message.
   procedure Assert_Punctuation
     (Token_List : Tokens.Token_Sequence; Index : Positive; Value : Tokens.Punctuation_Subtype; Message : String);

   --  Assert token Kind Directive and subtype.
   --  @param Source_Text Original UTF-8 source.
   --  @param Token_List Token sequence.
   --  @param Index 1-based token index.
   --  @param Value Expected directive subtype.
   --  @param Message Assertion message.
   procedure Assert_Directive
     (Source_Text : String;
      Token_List  : Tokens.Token_Sequence;
      Index       : Positive;
      Value       : Tokens.Directive_Subtype;
      Message     : String);

   --  Assert String_Literal kind and lexeme (including quotes).
   --  @param Source_Text Original UTF-8 source.
   --  @param Token_List Token sequence.
   --  @param Index 1-based token index.
   --  @param Expected_Lexeme Expected lexeme bytes including quotes.
   --  @param Message Assertion message.
   procedure Assert_String_Literal
     (Source_Text     : String;
      Token_List      : Tokens.Token_Sequence;
      Index           : Positive;
      Expected_Lexeme : String;
      Message         : String);

   --  Assert token Kind System_Variable and lexeme (including leading `$`).
   --  @param Source_Text Original UTF-8 source.
   --  @param Token_List Token sequence.
   --  @param Index 1-based token index.
   --  @param Expected_Lexeme Expected lexeme bytes.
   --  @param Message Assertion message.
   procedure Assert_System_Variable
     (Source_Text     : String;
      Token_List      : Tokens.Token_Sequence;
      Index           : Positive;
      Expected_Lexeme : String;
      Message         : String);

   --  Assert Integer_Literal kind and lexeme.
   --  @param Source_Text Original UTF-8 source.
   --  @param Token_List Token sequence.
   --  @param Index 1-based token index.
   --  @param Expected_Lexeme Expected lexeme bytes.
   --  @param Message Assertion message.
   procedure Assert_Integer_Literal
     (Source_Text     : String;
      Token_List      : Tokens.Token_Sequence;
      Index           : Positive;
      Expected_Lexeme : String;
      Message         : String);

   --  Assert Float_Literal kind and lexeme.
   --  @param Source_Text Original UTF-8 source.
   --  @param Token_List Token sequence.
   --  @param Index 1-based token index.
   --  @param Expected_Lexeme Expected lexeme bytes.
   --  @param Message Assertion message.
   procedure Assert_Float_Literal
     (Source_Text     : String;
      Token_List      : Tokens.Token_Sequence;
      Index           : Positive;
      Expected_Lexeme : String;
      Message         : String);

   --  Assert token span line and column (first position).
   --  @param Token_List Token sequence.
   --  @param Index 1-based token index.
   --  @param Line Expected first line.
   --  @param Column Expected first column.
   --  @param Message Assertion message.
   procedure Assert_First_Position
     (Token_List : Tokens.Token_Sequence; Index : Positive; Line : Positive; Column : Positive; Message : String);

   --  Assert tokenizer error code at Index.
   --  @param Errors Error sequence.
   --  @param Index 1-based error index.
   --  @param Code Expected error code.
   --  @param Message Assertion message.
   procedure Assert_Error_Code
     (Errors  : Tokenizer.Tokenizer_Error_Sequence;
      Index   : Positive;
      Code    : Tokenizer.Tokenizer_Error_Code;
      Message : String);

   --  Assert parser error code at Index.
   --  @param Errors Parser error list.
   --  @param Index 1-based error index.
   --  @param Code Expected error code.
   --  @param Message Assertion message.
   procedure Assert_Parser_Error_Code
     (Errors : Parser.Parser_Error_Sequence; Index : Positive; Code : Parser.Parser_Error_Code; Message : String);

   --  Assert parser error count.
   --  @param Errors Parser error list.
   --  @param Expected_Length Expected Length (Errors).
   --  @param Message Assertion message.
   procedure Assert_Parser_Error_Count
     (Errors : Parser.Parser_Error_Sequence; Expected_Length : Natural; Message : String);

   --  Tokenize then Parse Source_Text; require success and return the module.
   --  @param Source_Text UTF-8 Lovelace source.
   --  @param Message Assertion message on failure.
   --  @param Active_Flavor Flavor for `#if` selection (default wasi).
   --  @return Parsed module.
   function Must_Parse
     (Source_Text : String; Message : String; Active_Flavor : Flavor.Flavor := Flavor.Default) return Ast.Module;

   --  Tokenize with Filename then Parse Source_Text; require success and return the module.
   --  @param Source_Text UTF-8 Lovelace source.
   --  @param Filename Shared filename label for tokens and AST.
   --  @param Message Assertion message on failure.
   --  @param Active_Flavor Flavor for `#if` selection (default wasi).
   --  @return Parsed module.
   function Must_Parse
     (Source_Text : String; Filename : String; Message : String; Active_Flavor : Flavor.Flavor := Flavor.Default)
      return Ast.Module;

   --  Require Generate failure and return the error.
   --  @param The_Module Frontend AST module.
   --  @param Message Assertion message on unexpected success.
   --  @return IR Generator error payload.
   function Must_Fail_Generate (The_Module : Ast.Module; Message : String) return Ir_Generator.Ir_Generator_Error;

   --  Tokenize then Parse Source_Text; require parse failure and return errors.
   --  @param Source_Text UTF-8 Lovelace source (must tokenize successfully).
   --  @param Message Assertion message on unexpected success.
   --  @param Active_Flavor Flavor for `#if` selection (default wasi).
   --  @return Parser error sequence.
   function Must_Fail_Parse
     (Source_Text : String; Message : String; Active_Flavor : Flavor.Flavor := Flavor.Default)
      return Parser.Parser_Error_Sequence;

   --  Require Generate success and return the LIR module.
   --  @param The_Module Frontend AST module.
   --  @param Message Assertion message on failure.
   --  @return Generated LIR module.
   function Must_Generate (The_Module : Ast.Module; Message : String) return Lovelace.Lir.Modules.Module;

end Lovelace.Compiler.Tests.Support;
