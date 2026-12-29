with Ada.Containers.Indefinite_Vectors;

with Lovelace.Common.Source;

--  Token kinds and sequences for the Lovelace lexer.

package Lovelace.Compiler.Tokens is

   package Source renames Lovelace.Common.Source;

   --  Which token class was recognized.
   --  @enum Keyword Reserved word.
   --  @enum Identifier User-defined name.
   --  @enum Punctuation Separator or terminator.
   --  @enum Integer_Literal Integral numeric literal lexeme.
   --  @enum Float_Literal Floating-point numeric literal lexeme.
   --  @enum Directive Language directive introducer such as `#if`.
   --  @enum String_Literal Double-quoted UTF-8 string lexeme (including quotes).
   --  @enum System_Variable `$` + name (directive / host configuration; not a user identifier).
   type Token_Kind is
     (Keyword,
      Identifier,
      Punctuation,
      Integer_Literal,
      Float_Literal,
      Directive,
      String_Literal,
      System_Variable);

   --  Which keyword was matched (case-sensitive).
   --  @enum Program_Keyword program
   --  @enum Module_Keyword module
   --  @enum Begin_Keyword begin
   --  @enum End_Keyword end
   --  @enum Export_Keyword export
   --  @enum Procedure_Keyword procedure
   --  @enum Integer_Keyword integer
   --  @enum Float_Keyword float
   --  @enum Signed_Keyword signed
   --  @enum Unsigned_Keyword unsigned
   --  @enum Boolean_Keyword boolean
   --  @enum True_Keyword true
   --  @enum False_Keyword false
   --  @enum Declare_Keyword declare
   --  @enum Using_Keyword using
   --  @enum Mod_Keyword mod
   --  @enum Rem_Keyword rem
   --  @enum And_Keyword and (also the connector in `between ... and ...`)
   --  @enum Between_Keyword between
   --  @enum Or_Keyword or
   --  @enum Not_Keyword not
   --  @enum If_Keyword if (statement form; distinct from directive `#if`)
   --  @enum Elsif_Keyword elsif (statement form; distinct from directive `#elsif`)
   --  @enum Then_Keyword then (`if` ... `then`, and second word of `and then`)
   --  @enum Else_Keyword else (`if` ... `else`, and second word of `or else`; distinct from directive `#else`)
   --  @enum Cast_Keyword cast (`cast<TYPE>(EXPRESSION)`)
   --  @enum Is_Keyword is (unit / ordinary subroutine introducer)
   --  @enum Function_Keyword function
   --  @enum Returns_Keyword returns (function return type clause)
   --  @enum While_Keyword while (`while` ... `do`, and second word of `do`/`while`)
   --  @enum For_Keyword for (`for INDEX between ...`)
   --  @enum Do_Keyword do (`while` ... `do`, and `do`/`while`)
   --  @enum Repeat_Keyword repeat (`repeat`/`until`)
   --  @enum Until_Keyword until (`repeat`/`until`)
   --  @enum Forever_Keyword forever
   --  @enum With_Keyword with (`with step` on `for`)
   --  @enum Step_Keyword step (`with step` on `for`)
   --  @enum Array_Keyword array (`array<T>` / `array<T>[SIZE]`)
   --  @enum Immutable_Keyword immutable (parameter qualifier; later record methods)
   --  Note: `import` and `native` are ordinary identifiers (not keywords).
   type Keyword_Subtype is
     (Program_Keyword,
      Module_Keyword,
      Begin_Keyword,
      End_Keyword,
      Export_Keyword,
      Procedure_Keyword,
      Integer_Keyword,
      Float_Keyword,
      Signed_Keyword,
      Unsigned_Keyword,
      Boolean_Keyword,
      True_Keyword,
      False_Keyword,
      Declare_Keyword,
      Using_Keyword,
      Mod_Keyword,
      Rem_Keyword,
      And_Keyword,
      Between_Keyword,
      Or_Keyword,
      Not_Keyword,
      If_Keyword,
      Elsif_Keyword,
      Then_Keyword,
      Else_Keyword,
      Cast_Keyword,
      Is_Keyword,
      Function_Keyword,
      Returns_Keyword,
      While_Keyword,
      For_Keyword,
      Do_Keyword,
      Repeat_Keyword,
      Until_Keyword,
      Forever_Keyword,
      With_Keyword,
      Step_Keyword,
      Array_Keyword,
      Immutable_Keyword);

   --  Which punctuation token was matched.
   --  @enum Semicolon ;
   --  @enum Full_Stop .
   --  @enum Left_Parenthesis (
   --  @enum Right_Parenthesis )
   --  @enum Comma ,
   --  @enum Colon_Equals :=
   --  @enum Colon :
   --  @enum Spaceship <=>
   --  @enum Less_Equal <=
   --  @enum Not_Equals <>
   --  @enum Less_Than <
   --  @enum Greater_Equal >=
   --  @enum Greater_Than >
   --  @enum Equals =
   --  @enum Plus +
   --  @enum Minus -
   --  @enum Star *
   --  @enum Slash /
   --  @enum Left_Bracket [
   --  @enum Right_Bracket ]
   type Punctuation_Subtype is
     (Semicolon,
      Full_Stop,
      Left_Parenthesis,
      Right_Parenthesis,
      Comma,
      Colon_Equals,
      Colon,
      Spaceship,
      Less_Equal,
      Not_Equals,
      Less_Than,
      Greater_Equal,
      Greater_Than,
      Equals,
      Plus,
      Minus,
      Star,
      Slash,
      Left_Bracket,
      Right_Bracket);

   --  Which directive token was matched.
   --  @enum If_Directive #if
   --  @enum Elsif_Directive #elsif
   --  @enum Else_Directive #else
   --  @enum End_Directive #end
   type Directive_Subtype is
     (If_Directive, Elsif_Directive, Else_Directive, End_Directive);

   --  One lexical token with kind-specific subtype fields.
   --  @disc Kind Selects which variant field is present.
   --  @field Span Source extent of the token lexeme.
   --  @field Filename Optional shared filename from tokenization.
   --  @field Keyword_Value Keyword subtype when Kind is Keyword.
   --  @field Punctuation_Value Punctuation subtype when Kind is Punctuation.
   --  @field Directive_Value Directive subtype when Kind is Directive.
   type Token (Kind : Token_Kind) is record
      Span     : Source.Source_Span;
      Filename : Source.Filename_Option;
      case Kind is
         when Keyword =>
            Keyword_Value : Keyword_Subtype;

         when Punctuation =>
            Punctuation_Value : Punctuation_Subtype;

         when Directive =>
            Directive_Value : Directive_Subtype;

         when Identifier
            | Integer_Literal
            | Float_Literal
            | String_Literal
            | System_Variable
         =>
            null;
      end case;
   end record;

   --  Ordered list of tokens from one Tokenize call.
   type Token_Sequence is private;

   --  UTF-8 lexeme bytes for The_Token within Source_Text.
   --  @param Source_Text Original tokenized UTF-8 string.
   --  @param The_Token Token whose Span selects the slice.
   --  @return Source_Text (First.Byte_Index .. Last.Byte_Index).
   function Lexeme (Source_Text : String; The_Token : Token) return String;

   --  Empty token sequence.
   --  @return Sequence with no elements.
   function Empty_Sequence return Token_Sequence;

   --  Append a token to the end of Sequence.
   --  @param Sequence Sequence to extend.
   --  @param Item Token to append.
   procedure Append (Sequence : in out Token_Sequence; Item : Token);

   --  Number of tokens in Sequence.
   --  @param Sequence Token list.
   --  @return Element count.
   function Length (Sequence : Token_Sequence) return Natural;

   --  Token at Index (1 .. Length (Sequence)).
   --  @param Sequence Token list.
   --  @param Index 1-based index.
   --  @return Token at Index.
   function Element (Sequence : Token_Sequence; Index : Positive) return Token;

private

   package Token_Vectors is new
     Ada.Containers.Indefinite_Vectors
       (Index_Type   => Positive,
        Element_Type => Token);

   type Token_Sequence is record
      Items : Token_Vectors.Vector;
   end record;

end Lovelace.Compiler.Tokens;
