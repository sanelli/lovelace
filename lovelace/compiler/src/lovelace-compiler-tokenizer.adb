with Lovelace.Common.Option;
with Lovelace.Common.Regex;
with Lovelace.Common.Utf_8;

package body Lovelace.Compiler.Tokenizer is

   use type Tokens.Keyword_Subtype;
   use type Tokens.Punctuation_Subtype;
   use type Tokens.Token_Kind;

   subtype Code_Point is Lovelace.Common.Utf_8.Code_Point;

   type Scalar_Range is record
      Low  : Code_Point;
      High : Code_Point;
   end record;

   type Scalar_Range_List is array (Positive range <>) of Scalar_Range;

   type Keyword_Entry is record
      Lexeme : Ada.Strings.Unbounded.Unbounded_String;
      Value  : Tokens.Keyword_Subtype;
   end record;

   type Keyword_Entry_List is array (Positive range <>) of Keyword_Entry;

   type Punctuation_Entry is record
      Lexeme : Ada.Strings.Unbounded.Unbounded_String;
      Value  : Tokens.Punctuation_Subtype;
   end record;

   type Punctuation_Entry_List is
     array (Positive range <>) of Punctuation_Entry;

   type Directive_Entry is record
      Lexeme : Ada.Strings.Unbounded.Unbounded_String;
      Value  : Tokens.Directive_Subtype;
   end record;

   type Directive_Entry_List is array (Positive range <>) of Directive_Entry;

   type Scan_Class is record
      The_Engine : Lovelace.Common.Regex.Engine;
      Kind       : Tokens.Token_Kind;
   end record;

   package Keyword_Options is new
     Lovelace.Common.Option (Element_Type => Tokens.Keyword_Subtype);

   package Punctuation_Options is new
     Lovelace.Common.Option (Element_Type => Tokens.Punctuation_Subtype);

   package Directive_Options is new
     Lovelace.Common.Option (Element_Type => Tokens.Directive_Subtype);

   package Scan_Class_Vectors is new
     Ada.Containers.Vectors
       (Index_Type   => Positive,
        Element_Type => Scan_Class);

   --  Unicode space and line/paragraph separators skipped between tokens.
   Whitespace_Ranges : constant Scalar_Range_List :=
     [Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#0009#),
         High => Wide_Wide_Character'Val (16#000D#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#0020#),
         High => Wide_Wide_Character'Val (16#0020#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#0085#),
         High => Wide_Wide_Character'Val (16#0085#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#00A0#),
         High => Wide_Wide_Character'Val (16#00A0#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#1680#),
         High => Wide_Wide_Character'Val (16#1680#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#2000#),
         High => Wide_Wide_Character'Val (16#200A#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#2028#),
         High => Wide_Wide_Character'Val (16#2029#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#202F#),
         High => Wide_Wide_Character'Val (16#202F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#205F#),
         High => Wide_Wide_Character'Val (16#205F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#3000#),
         High => Wide_Wide_Character'Val (16#3000#))];

   --  Unicode punctuation blocks excluded from identifiers.
   Punctuation_Ranges : constant Scalar_Range_List :=
     [Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#2000#),
         High => Wide_Wide_Character'Val (16#206F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#2E00#),
         High => Wide_Wide_Character'Val (16#2E7F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#3000#),
         High => Wide_Wide_Character'Val (16#303F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#FE30#),
         High => Wide_Wide_Character'Val (16#FE4F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#FE50#),
         High => Wide_Wide_Character'Val (16#FE6F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#FF00#),
         High => Wide_Wide_Character'Val (16#FFEF#))];

   --  Unicode Other_Format (Cf) excluded from identifiers.
   Other_Format_Ranges : constant Scalar_Range_List :=
     [Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#00AD#),
         High => Wide_Wide_Character'Val (16#00AD#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#0600#),
         High => Wide_Wide_Character'Val (16#0605#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#061C#),
         High => Wide_Wide_Character'Val (16#061C#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#06DD#),
         High => Wide_Wide_Character'Val (16#06DD#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#070F#),
         High => Wide_Wide_Character'Val (16#070F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#0890#),
         High => Wide_Wide_Character'Val (16#0891#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#08E2#),
         High => Wide_Wide_Character'Val (16#08E2#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#180E#),
         High => Wide_Wide_Character'Val (16#180E#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#200B#),
         High => Wide_Wide_Character'Val (16#200F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#202A#),
         High => Wide_Wide_Character'Val (16#202E#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#2060#),
         High => Wide_Wide_Character'Val (16#2064#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#2066#),
         High => Wide_Wide_Character'Val (16#206F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#FEFF#),
         High => Wide_Wide_Character'Val (16#FEFF#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#FFF9#),
         High => Wide_Wide_Character'Val (16#FFFB#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#110BD#),
         High => Wide_Wide_Character'Val (16#110BD#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#110CD#),
         High => Wide_Wide_Character'Val (16#110CD#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#13430#),
         High => Wide_Wide_Character'Val (16#1343F#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#1BCA0#),
         High => Wide_Wide_Character'Val (16#1BCA3#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#1D173#),
         High => Wide_Wide_Character'Val (16#1D17A#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#E0001#),
         High => Wide_Wide_Character'Val (16#E0001#)),
      Scalar_Range'
        (Low  => Wide_Wide_Character'Val (16#E0020#),
         High => Wide_Wide_Character'Val (16#E007F#))];

   --  ASCII graphic punctuation excluded from identifiers (not letters, digits, or underscore).
   Ascii_Punctuation : constant String := "!""#$%&'()*+,-./:;<=>?@[\]^`{|}~";

   --  Exact lexemes classified as keywords after an identifier match.
   Keyword_Table : constant Keyword_Entry_List :=
     [Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("program"),
         Value  => Tokens.Program_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("module"),
         Value  => Tokens.Module_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("begin"),
         Value  => Tokens.Begin_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("end"),
         Value  => Tokens.End_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("export"),
         Value  => Tokens.Export_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("procedure"),
         Value  => Tokens.Procedure_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("integer"),
         Value  => Tokens.Integer_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("float"),
         Value  => Tokens.Float_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("signed"),
         Value  => Tokens.Signed_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("unsigned"),
         Value  => Tokens.Unsigned_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("boolean"),
         Value  => Tokens.Boolean_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("true"),
         Value  => Tokens.True_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("false"),
         Value  => Tokens.False_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("declare"),
         Value  => Tokens.Declare_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("using"),
         Value  => Tokens.Using_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("mod"),
         Value  => Tokens.Mod_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("rem"),
         Value  => Tokens.Rem_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("and"),
         Value  => Tokens.And_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("between"),
         Value  => Tokens.Between_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("or"),
         Value  => Tokens.Or_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("not"),
         Value  => Tokens.Not_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("if"),
         Value  => Tokens.If_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("elsif"),
         Value  => Tokens.Elsif_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("then"),
         Value  => Tokens.Then_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("else"),
         Value  => Tokens.Else_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("cast"),
         Value  => Tokens.Cast_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("is"),
         Value  => Tokens.Is_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("function"),
         Value  => Tokens.Function_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("returns"),
         Value  => Tokens.Returns_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("while"),
         Value  => Tokens.While_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("for"),
         Value  => Tokens.For_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("do"),
         Value  => Tokens.Do_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("repeat"),
         Value  => Tokens.Repeat_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("until"),
         Value  => Tokens.Until_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("forever"),
         Value  => Tokens.Forever_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("with"),
         Value  => Tokens.With_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("step"),
         Value  => Tokens.Step_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("array"),
         Value  => Tokens.Array_Keyword),
      Keyword_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("immutable"),
         Value  => Tokens.Immutable_Keyword)];

   --  Exact lexemes classified as punctuation tokens (longer forms before prefixes for match order).
   Punctuation_Table : constant Punctuation_Entry_List :=
     [Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String (";"),
         Value  => Tokens.Semicolon),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("."),
         Value  => Tokens.Full_Stop),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("("),
         Value  => Tokens.Left_Parenthesis),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String (")"),
         Value  => Tokens.Right_Parenthesis),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String (","),
         Value  => Tokens.Comma),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String (":="),
         Value  => Tokens.Colon_Equals),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String (":"),
         Value  => Tokens.Colon),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("<=>"),
         Value  => Tokens.Spaceship),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("<="),
         Value  => Tokens.Less_Equal),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("<>"),
         Value  => Tokens.Not_Equals),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("<"),
         Value  => Tokens.Less_Than),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String (">="),
         Value  => Tokens.Greater_Equal),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String (">"),
         Value  => Tokens.Greater_Than),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("="),
         Value  => Tokens.Equals),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("+"),
         Value  => Tokens.Plus),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("-"),
         Value  => Tokens.Minus),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("*"),
         Value  => Tokens.Star),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("/"),
         Value  => Tokens.Slash),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("["),
         Value  => Tokens.Left_Bracket),
      Punctuation_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("]"),
         Value  => Tokens.Right_Bracket)];

   --  Exact lexemes classified as directive tokens (longest match prefers #elsif over #else).
   Directive_Table : constant Directive_Entry_List :=
     [Directive_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("#elsif"),
         Value  => Tokens.Elsif_Directive),
      Directive_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("#else"),
         Value  => Tokens.Else_Directive),
      Directive_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("#end"),
         Value  => Tokens.End_Directive),
      Directive_Entry'
        (Lexeme => Ada.Strings.Unbounded.To_Unbounded_String ("#if"),
         Value  => Tokens.If_Directive)];

   Patterns_Ready    : Boolean := False;
   Whitespace_Engine : Lovelace.Common.Regex.Engine;
   Scan_Classes      : Scan_Class_Vectors.Vector;

   function Ascii_Punctuation_Class return String;
   function Compile_Cached
     (Pattern : String) return Lovelace.Common.Regex.Regex_Result;
   function Directive_Pattern return String;
   function Ensure_Patterns
     (Filename : Source.Filename_Option) return Tokenizer_Error_Sequence;
   function Escape_Regex_Lexeme (Lexeme : String) return String;
   function Failure_Result
     (Errors : Tokenizer_Error_Sequence) return Tokenize_Result;
   function Float_Literal_Pattern return String;
   function Format_Scalar (Point : Code_Point) return String;
   function Hex_Digit (Value : Natural) return Character;
   function Identifier_Pattern return String;
   function Integer_Literal_Pattern return String;
   function Is_Excluded_Punctuation (Point : Code_Point) return Boolean;
   function Is_Identifier_Continue (Point : Code_Point) return Boolean;
   function Is_Crlf_Pair
     (Source_Text : String;
      Position    : Positive;
      Point       : Code_Point;
      Length      : Natural;
      Remaining   : Natural) return Boolean;
   function Is_Identifier_First (Point : Code_Point) return Boolean;
   function Is_In_Ranges
     (Point : Code_Point; Ranges : Scalar_Range_List) return Boolean;
   function Is_Line_Break (Point : Code_Point) return Boolean;
   function Is_Valid_Identifier_Char
     (Point : Code_Point; At_Start : Boolean) return Boolean;
   function Lookup_Directive (Lexeme : String) return Directive_Options.Option;
   function Lookup_Keyword (Lexeme : String) return Keyword_Options.Option;
   function Lookup_Punctuation
     (Lexeme : String) return Punctuation_Options.Option;
   function Make_Span
     (Source_Text : String;
      Position    : Positive;
      Byte_Count  : Natural;
      Line        : Positive;
      Column      : Positive) return Source.Source_Span;
   procedure Must_Register_Scan_Class
     (Pattern : String; Kind : Tokens.Token_Kind);
   --  Compile Pattern into Scan_Classes; raise if the fixed built-in pattern fails.
   function Negated_Class (Exclusions : String) return String;
   function Punctuation_Pattern return String;
   function Scalar_To_Class (Point : Code_Point) return String;
   procedure Scan_Token
     (Token_List      : in out Tokens.Token_Sequence;
      Errors          : in out Tokenizer_Error_Sequence;
      Source_Text     : String;
      Position        : in out Positive;
      Line            : in out Positive;
      Column          : in out Positive;
      After_Delimiter : in out Boolean;
      After_Primary   : in out Boolean;
      Filename        : Source.Filename_Option);
   --  Scan one non-whitespace, non-comment token or report its error.
   procedure Skip_Comment
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option);
   --  Consume a brace-delimited comment (no token). Nested open brace and EOF are errors.
   function String_Literal_Pattern return String;
   function Success_Result
     (Token_List : Tokens.Token_Sequence) return Tokenize_Result;
   function System_Variable_Pattern return String;
   function Tokenize_Core
     (Source_Text : String; Filename : Source.Filename_Option)
      return Tokenize_Result;
   function Truncate_Identifier_Length
     (Source_Text : String; From : Positive; Max_Length : Natural)
      return Natural;
   function Unicode_Ranges_To_Class (Ranges : Scalar_Range_List) return String;
   function Whitespace_Pattern return String;
   procedure Advance_Bytes
     (Source_Text   : String;
      Byte_Count    : Natural;
      Position      : in out Positive;
      Line          : in out Positive;
      Column        : in out Positive;
      Last_Position : out Source.Source_Position);
   procedure Append_Error
     (Errors   : in out Tokenizer_Error_Sequence;
      Code     : Tokenizer_Error_Code;
      First    : Source.Source_Position;
      Last     : Source.Source_Position;
      Filename : Source.Filename_Option;
      Detail   : String);
   procedure Append_Lexeme_Token
     (Token_List  : in out Tokens.Token_Sequence;
      Source_Text : String;
      Position    : Positive;
      Line        : Positive;
      Column      : Positive;
      Consumed    : Natural;
      Kind        : Tokens.Token_Kind;
      Filename    : Source.Filename_Option);
   --  Append a span-only token (integer/float/string literal).

   procedure Append_Matched
     (Token_List   : in out Tokens.Token_Sequence;
      Errors       : in out Tokenizer_Error_Sequence;
      Source_Text  : String;
      Position     : in out Positive;
      Line         : in out Positive;
      Column       : in out Positive;
      Match_Length : Natural;
      Kind         : Tokens.Token_Kind;
      Filename     : Source.Filename_Option);

   function Better_Scan_Candidate
     (Candidate_Length : Natural;
      Match_Length     : Natural;
      Candidate_Kind   : Tokens.Token_Kind) return Boolean;
   --  True when Candidate should replace the current longest match.

   function Reject_At_Identifier
     (Candidate        : Scan_Class;
      Candidate_Length : Natural;
      Source_Text      : String;
      Position         : Positive;
      After_Delimiter  : Boolean) return Boolean;
   --  Drop @-identifiers that are not after a delimiter.

   function Reject_Signed_Literal_After_Primary
     (Candidate        : Scan_Class;
      Candidate_Length : Natural;
      Source_Text      : String;
      Position         : Positive;
      After_Primary    : Boolean) return Boolean;
   --  After a primary, prefer binary +/- punctuation over signed numeric literals.

   function Token_Ends_Primary (The_Token : Tokens.Token) return Boolean;
   --  True when The_Token can end a primary expression (blocks glued signed literals).

   function Truncation_Byte_Ok
     (Point           : Code_Point;
      Length          : Natural;
      Valid           : Boolean;
      After_At_Prefix : Boolean;
      Consumed        : Natural) return Boolean;
   --  True when a decoded UTF-8 scalar may extend an identifier truncation.

   procedure Longest_Scan_Match
     (Source_Text     : String;
      Position        : Positive;
      After_Delimiter : Boolean;
      After_Primary   : Boolean;
      Match_Length    : out Natural;
      Kind            : out Tokens.Token_Kind);
   procedure Report_Invalid_Utf_8
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option);
   procedure Report_Nested_Comment
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option);
   procedure Report_Stray_Comment_Closer
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option);
   procedure Report_Unrecognized_Symbol
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option);
   procedure Report_Unterminated_Comment
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : Positive;
      Line        : Positive;
      Column      : Positive;
      Filename    : Source.Filename_Option);
   procedure Report_Unterminated_String
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option);

   procedure Advance_Bytes
     (Source_Text   : String;
      Byte_Count    : Natural;
      Position      : in out Positive;
      Line          : in out Positive;
      Column        : in out Positive;
      Last_Position : out Source.Source_Position)
   is
      Remaining : Natural := Byte_Count;
      Point     : Code_Point;
      Length    : Natural;
      Valid     : Boolean;
   begin
      Last_Position :=
        (Byte_Index => Position, Line => Line, Column => Column);

      while Remaining > 0 and then Position <= Source_Text'Last loop
         Lovelace.Common.Utf_8.Decode
           (Source => Source_Text,
            Index  => Position,
            Point  => Point,
            Length => Length,
            Valid  => Valid);

         --  Byte_Count may end mid-scalar; Decode validates against Source'Last only.
         pragma Annotate
           (Xcov, Exempt_On, "Advance_Bytes mid-scalar split is defensive");
         if Valid and then Length > Remaining then
            exit;
         end if;
         pragma Annotate (Xcov, Exempt_Off);

         if not Valid or else Length = 0 then
            --  Error-recovery callers (Report_Invalid_Utf_8) ask to skip one bad byte.
            Last_Position :=
              (Byte_Index => Position, Line => Line, Column => Column);
            Position := Position + 1;
            Remaining := Remaining - 1;
            Column := Column + 1;
         elsif Is_Crlf_Pair (Source_Text, Position, Point, Length, Remaining)
         then
            Last_Position :=
              (Byte_Index => Position + 1, Line => Line, Column => Column);
            Position := Position + 2;
            Remaining := Remaining - 2;
            Line := Line + 1;
            Column := 1;
         elsif Is_Line_Break (Point) then
            Last_Position :=
              (Byte_Index => Position + Length - 1,
               Line       => Line,
               Column     => Column);
            Position := Position + Length;
            Remaining := Remaining - Length;
            Line := Line + 1;
            Column := 1;
         else
            Last_Position :=
              (Byte_Index => Position + Length - 1,
               Line       => Line,
               Column     => Column);
            Position := Position + Length;
            Remaining := Remaining - Length;
            Column := Column + 1;
         end if;
      end loop;
   end Advance_Bytes;

   procedure Append_Error
     (Errors   : in out Tokenizer_Error_Sequence;
      Code     : Tokenizer_Error_Code;
      First    : Source.Source_Position;
      Last     : Source.Source_Position;
      Filename : Source.Filename_Option;
      Detail   : String) is
   begin
      Errors.Items.Append
        (Tokenizer_Error'
           (Code     => Code,
            Span     => (First => First, Last => Last),
            Filename => Filename,
            Detail   => Ada.Strings.Unbounded.To_Unbounded_String (Detail)));
   end Append_Error;

   procedure Append_Lexeme_Token
     (Token_List  : in out Tokens.Token_Sequence;
      Source_Text : String;
      Position    : Positive;
      Line        : Positive;
      Column      : Positive;
      Consumed    : Natural;
      Kind        : Tokens.Token_Kind;
      Filename    : Source.Filename_Option)
   is
      Token_Span : constant Source.Source_Span :=
        Make_Span
          (Source_Text => Source_Text,
           Position    => Position,
           Byte_Count  => Consumed,
           Line        => Line,
           Column      => Column);
   begin
      case Kind is
         when Tokens.Integer_Literal =>
            Tokens.Append
              (Token_List,
               Tokens.Token'
                 (Kind     => Tokens.Integer_Literal,
                  Span     => Token_Span,
                  Filename => Filename));

         when Tokens.Float_Literal   =>
            Tokens.Append
              (Token_List,
               Tokens.Token'
                 (Kind     => Tokens.Float_Literal,
                  Span     => Token_Span,
                  Filename => Filename));

         when Tokens.String_Literal  =>
            Tokens.Append
              (Token_List,
               Tokens.Token'
                 (Kind     => Tokens.String_Literal,
                  Span     => Token_Span,
                  Filename => Filename));

         when Tokens.System_Variable =>
            Tokens.Append
              (Token_List,
               Tokens.Token'
                 (Kind     => Tokens.System_Variable,
                  Span     => Token_Span,
                  Filename => Filename));

         when others                 =>
            raise Program_Error
              with "Append_Lexeme_Token expects a lexeme kind";
      end case;
   end Append_Lexeme_Token;

   procedure Append_Matched
     (Token_List   : in out Tokens.Token_Sequence;
      Errors       : in out Tokenizer_Error_Sequence;
      Source_Text  : String;
      Position     : in out Positive;
      Line         : in out Positive;
      Column       : in out Positive;
      Match_Length : Natural;
      Kind         : Tokens.Token_Kind;
      Filename     : Source.Filename_Option)
   is
      Consumed          : Natural := Match_Length;
      Token_Span        : Source.Source_Span;
      Keyword_Found     : Keyword_Options.Option;
      Punctuation_Found : Punctuation_Options.Option;
      Directive_Found   : Directive_Options.Option;
      Last_Position     : Source.Source_Position;

      procedure Append_Directive_Token;
      procedure Append_Id_Or_Keyword;
      procedure Append_Punctuation_Token;

      procedure Append_Directive_Token is
      begin
         Directive_Found :=
           Lookup_Directive
             (Source_Text (Position .. Position + Consumed - 1));
         case Directive_Found.Present is
            when False =>
               --  Directive_Pattern is built from Directive_Table; a miss is a bug.
               raise Program_Error with "directive match without table entry";

            when True  =>
               Token_Span :=
                 Make_Span
                   (Source_Text => Source_Text,
                    Position    => Position,
                    Byte_Count  => Consumed,
                    Line        => Line,
                    Column      => Column);
               Tokens.Append
                 (Token_List,
                  Tokens.Token'
                    (Kind            => Tokens.Directive,
                     Span            => Token_Span,
                     Filename        => Filename,
                     Directive_Value => Directive_Found.Value));
         end case;
      end Append_Directive_Token;

      procedure Append_Id_Or_Keyword is
      begin
         Consumed :=
           Truncate_Identifier_Length (Source_Text, Position, Match_Length);
         if Consumed = 0 then
            Report_Unrecognized_Symbol
              (Errors, Source_Text, Position, Line, Column, Filename);
            return;
         end if;

         Token_Span :=
           Make_Span
             (Source_Text => Source_Text,
              Position    => Position,
              Byte_Count  => Consumed,
              Line        => Line,
              Column      => Column);
         Keyword_Found :=
           Lookup_Keyword (Source_Text (Position .. Position + Consumed - 1));
         case Keyword_Found.Present is
            when True  =>
               Tokens.Append
                 (Token_List,
                  Tokens.Token'
                    (Kind          => Tokens.Keyword,
                     Span          => Token_Span,
                     Filename      => Filename,
                     Keyword_Value => Keyword_Found.Value));

            when False =>
               Tokens.Append
                 (Token_List,
                  Tokens.Token'
                    (Kind     => Tokens.Identifier,
                     Span     => Token_Span,
                     Filename => Filename));
         end case;
      end Append_Id_Or_Keyword;

      procedure Append_Punctuation_Token is
      begin
         Punctuation_Found :=
           Lookup_Punctuation
             (Source_Text (Position .. Position + Consumed - 1));
         case Punctuation_Found.Present is
            when False =>
               --  Punctuation_Pattern is built from Punctuation_Table; a miss is a bug.
               raise Program_Error
                 with "punctuation match without table entry";

            when True  =>
               Token_Span :=
                 Make_Span
                   (Source_Text => Source_Text,
                    Position    => Position,
                    Byte_Count  => Consumed,
                    Line        => Line,
                    Column      => Column);
               Tokens.Append
                 (Token_List,
                  Tokens.Token'
                    (Kind              => Tokens.Punctuation,
                     Span              => Token_Span,
                     Filename          => Filename,
                     Punctuation_Value => Punctuation_Found.Value));
         end case;
      end Append_Punctuation_Token;
   begin
      case Kind is
         when Tokens.Identifier | Tokens.Keyword =>
            Append_Id_Or_Keyword;
            if Consumed = 0 then
               return;
            end if;

         when Tokens.Integer_Literal
            | Tokens.Float_Literal
            | Tokens.String_Literal
            | Tokens.System_Variable             =>
            Append_Lexeme_Token
              (Token_List,
               Source_Text,
               Position,
               Line,
               Column,
               Consumed,
               Kind,
               Filename);

         when Tokens.Directive                   =>
            Append_Directive_Token;
         --  Lookup miss raises; Consumed stays Match_Length on success.

         when Tokens.Punctuation                 =>
            Append_Punctuation_Token;
      end case;

      Advance_Bytes
        (Source_Text   => Source_Text,
         Byte_Count    => Consumed,
         Position      => Position,
         Line          => Line,
         Column        => Column,
         Last_Position => Last_Position);
   end Append_Matched;

   function Ascii_Punctuation_Class return String is
      Result : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
   begin
      for Index in Ascii_Punctuation'Range loop
         Ada.Strings.Unbounded.Append
           (Result,
            Scalar_To_Class
              (Wide_Wide_Character'Val
                 (Character'Pos (Ascii_Punctuation (Index)))));
      end loop;
      return Ada.Strings.Unbounded.To_String (Result);
   end Ascii_Punctuation_Class;

   function Better_Scan_Candidate
     (Candidate_Length : Natural;
      Match_Length     : Natural;
      Candidate_Kind   : Tokens.Token_Kind) return Boolean is
   begin
      return
        Candidate_Length > Match_Length
        or else (Candidate_Length = Match_Length
                 and then Candidate_Length > 0
                 and then Candidate_Kind = Tokens.Punctuation);
   end Better_Scan_Candidate;

   function Compile_Cached
     (Pattern : String) return Lovelace.Common.Regex.Regex_Result is
   begin
      return Lovelace.Common.Regex.Compile (Pattern);
   end Compile_Cached;

   function Directive_Pattern return String is
      Result : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
   begin
      for Index in Directive_Table'Range loop
         if Index > Directive_Table'First then
            Ada.Strings.Unbounded.Append (Result, '|');
         end if;
         Ada.Strings.Unbounded.Append
           (Result,
            Escape_Regex_Lexeme
              (Ada.Strings.Unbounded.To_String
                 (Directive_Table (Index).Lexeme)));
      end loop;
      return Ada.Strings.Unbounded.To_String (Result);
   end Directive_Pattern;

   function Element
     (Errors : Tokenizer_Error_Sequence; Index : Positive)
      return Tokenizer_Error is
   begin
      return Errors.Items.Element (Index);
   end Element;

   function Empty_Error_Sequence return Tokenizer_Error_Sequence is
   begin
      return (Items => Error_Vectors.Empty_Vector);
   end Empty_Error_Sequence;

   function Ensure_Patterns
     (Filename : Source.Filename_Option) return Tokenizer_Error_Sequence
   is
      pragma Unreferenced (Filename);
      Compile_Result : Lovelace.Common.Regex.Regex_Result;
   begin
      if Patterns_Ready then
         return Empty_Error_Sequence;
      end if;

      Scan_Classes.Clear;

      Compile_Result := Compile_Cached (Whitespace_Pattern);
      case Compile_Result.Ok is
         when False =>
            raise Program_Error with "whitespace pattern failed to compile";

         when True  =>
            Whitespace_Engine := Compile_Result.Value;
      end case;

      --  Float before integer so 1.0 / 7. / 7f32 / 1e3 win longest-match over integer forms.
      --  Signed literals win over unary +/- unless After_Primary (then binary +/- wins).
      Must_Register_Scan_Class (Float_Literal_Pattern, Tokens.Float_Literal);
      Must_Register_Scan_Class
        (Integer_Literal_Pattern, Tokens.Integer_Literal);
      --  Directives before identifiers so #if is not unrecognized.
      Must_Register_Scan_Class (Directive_Pattern, Tokens.Directive);
      Must_Register_Scan_Class (String_Literal_Pattern, Tokens.String_Literal);
      Must_Register_Scan_Class
        (System_Variable_Pattern, Tokens.System_Variable);
      Must_Register_Scan_Class (Identifier_Pattern, Tokens.Identifier);
      Must_Register_Scan_Class (Punctuation_Pattern, Tokens.Punctuation);

      Patterns_Ready := True;
      return Empty_Error_Sequence;
   end Ensure_Patterns;

   function Escape_Regex_Lexeme (Lexeme : String) return String is
      Result            : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
      Current_Character : Character;
   begin
      for Index in Lexeme'Range loop
         Current_Character := Lexeme (Index);
         case Current_Character is
            when '\'
               | '|'
               | '('
               | ')'
               | '['
               | ']'
               | '*'
               | '+'
               | '?'
               | '.'
               | '^'
               | '$'
               | '{'
               | '}'    =>
               Ada.Strings.Unbounded.Append (Result, '\');

            when others =>
               null;
         end case;
         Ada.Strings.Unbounded.Append (Result, Current_Character);
      end loop;
      return Ada.Strings.Unbounded.To_String (Result);
   end Escape_Regex_Lexeme;

   function Failure_Result
     (Errors : Tokenizer_Error_Sequence) return Tokenize_Result is
   begin
      return (Ok => False, Errors => Errors);
   end Failure_Result;

   function Float_Literal_Pattern return String is
      --  Digit runs with `_` / `'` only between runs (no leading/trailing/doubled).
      Dec : constant String := "[0-9]+([_'][0-9]+)*";
   begin
      --  Form 1: digits . [digits] [exp] [f32|f64]
      --  Form 2: digits exp [f32|f64]
      --  Form 3: digits f32|f64 (width required when no . / exp)
      return
        "[+-]?("
        & Dec
        & "\.("
        & Dec
        & ")?([eE][+-]?"
        & Dec
        & ")?([fF](32|64))?|"
        & Dec
        & "[eE][+-]?"
        & Dec
        & "([fF](32|64))?|"
        & Dec
        & "[fF](32|64))";
   end Float_Literal_Pattern;

   function Format_Scalar (Point : Code_Point) return String is
      Image : String (1 .. 8);
      Value : Natural := Natural (Wide_Wide_Character'Pos (Point));
   begin
      if Wide_Wide_Character'Pos (Point)
         in Wide_Wide_Character'Pos (Wide_Wide_Character'Val (16#20#))
          .. Wide_Wide_Character'Pos (Wide_Wide_Character'Val (16#7E#))
      then
         return
           String'(1 .. 1 => Character'Val (Wide_Wide_Character'Pos (Point)));
      end if;

      for Index in reverse Image'Range loop
         Image (Index) := Hex_Digit (Value mod 16);
         Value := Value / 16;
      end loop;
      return "\u{" & Image & "}";
   end Format_Scalar;

   function Hex_Digit (Value : Natural) return Character is
   begin
      if Value < 10 then
         return Character'Val (Character'Pos ('0') + Value);
      else
         return Character'Val (Character'Pos ('A') + Value - 10);
      end if;
   end Hex_Digit;

   function Identifier_Pattern return String is
      Shared_Exclusions : constant String :=
        Unicode_Ranges_To_Class (Whitespace_Ranges)
        & Unicode_Ranges_To_Class (Punctuation_Ranges)
        & Ascii_Punctuation_Class
        & Scalar_To_Class (Wide_Wide_Character'Val (Character'Pos ('@')));
      First_Exclusions  : constant String := Shared_Exclusions & "0-9";
   begin
      return
        "(@)?"
        & Negated_Class (First_Exclusions)
        & Negated_Class (Shared_Exclusions)
        & "*";
   end Identifier_Pattern;

   function Integer_Literal_Pattern return String is
      --  Digit runs allow `_` / `'` only between digit groups (no leading/trailing/doubled).
      Bin : constant String := "[01]+([_'][01]+)*";
      Oct : constant String := "[0-7]+([_'][0-7]+)*";
      Hex : constant String := "[0-9A-Fa-f]+([_'][0-9A-Fa-f]+)*";
      Dec : constant String := "[0-9]+([_'][0-9]+)*";
   begin
      return
        "[+-]?(0[bB]"
        & Bin
        & "|0[oO]"
        & Oct
        & "|0[xX]"
        & Hex
        & "|"
        & Dec
        & ")([su](8|16|32|64)?)?";
   end Integer_Literal_Pattern;

   function Is_Crlf_Pair
     (Source_Text : String;
      Position    : Positive;
      Point       : Code_Point;
      Length      : Natural;
      Remaining   : Natural) return Boolean is
   begin
      return
        Point = Wide_Wide_Character'Val (16#000D#)
        and then Length = 1
        and then Remaining >= 2
        and then Position + 1 <= Source_Text'Last
        and then Source_Text (Position + 1) = Character'Val (16#0A#);
   end Is_Crlf_Pair;

   function Is_Excluded_Punctuation (Point : Code_Point) return Boolean is
   begin
      if Point = '_' then
         return False;
      end if;

      if Wide_Wide_Character'Pos (Point)
         in Wide_Wide_Character'Pos (Wide_Wide_Character'Val (16#21#))
          .. Wide_Wide_Character'Pos (Wide_Wide_Character'Val (16#7E#))
      then
         for Index in Ascii_Punctuation'Range loop
            if Wide_Wide_Character'Val
                 (Character'Pos (Ascii_Punctuation (Index)))
              = Point
            then
               return True;
            end if;
         end loop;
      end if;

      return Is_In_Ranges (Point, Punctuation_Ranges);
   end Is_Excluded_Punctuation;

   function Is_Identifier_Continue (Point : Code_Point) return Boolean is
      Value : constant Natural := Wide_Wide_Character'Pos (Point);
   begin
      if Value <= 16#1F# or else Value in 16#7F# .. 16#9F# then
         return False;
      end if;

      if Is_In_Ranges (Point, Whitespace_Ranges) then
         return False;
      end if;

      if Is_In_Ranges (Point, Other_Format_Ranges) then
         return False;
      end if;

      if Point = Wide_Wide_Character'Val (Character'Pos ('@')) then
         return False;
      end if;

      return not Is_Excluded_Punctuation (Point);
   end Is_Identifier_Continue;

   function Is_Identifier_First (Point : Code_Point) return Boolean is
   begin
      if not Is_Identifier_Continue (Point) then
         return False;
      end if;

      if Wide_Wide_Character'Pos (Point)
        >= Wide_Wide_Character'Pos (Wide_Wide_Character'Val (16#30#))
        and then Wide_Wide_Character'Pos (Point)
                 <= Wide_Wide_Character'Pos (Wide_Wide_Character'Val (16#39#))
      then
         return False;
      end if;

      return True;
   end Is_Identifier_First;

   function Is_In_Ranges
     (Point : Code_Point; Ranges : Scalar_Range_List) return Boolean is
   begin
      for Index in Ranges'Range loop
         if Point in Ranges (Index).Low .. Ranges (Index).High then
            return True;
         end if;
      end loop;
      return False;
   end Is_In_Ranges;

   function Is_Line_Break (Point : Code_Point) return Boolean is
   begin
      return
        Point = Wide_Wide_Character'Val (16#000A#)
        or else Point = Wide_Wide_Character'Val (16#000D#);
   end Is_Line_Break;

   function Is_Valid_Identifier_Char
     (Point : Code_Point; At_Start : Boolean) return Boolean is
   begin
      if At_Start then
         return Is_Identifier_First (Point);
      end if;
      return Is_Identifier_Continue (Point);
   end Is_Valid_Identifier_Char;

   function Length (Errors : Tokenizer_Error_Sequence) return Natural is
   begin
      return Natural (Errors.Items.Length);
   end Length;

   procedure Longest_Scan_Match
     (Source_Text     : String;
      Position        : Positive;
      After_Delimiter : Boolean;
      After_Primary   : Boolean;
      Match_Length    : out Natural;
      Kind            : out Tokens.Token_Kind)
   is
      Candidate_Length : Natural;
      Candidate        : Scan_Class;
   begin
      Match_Length := 0;
      Kind := Tokens.Identifier;

      for Index in 1 .. Natural (Scan_Classes.Length) loop
         Candidate := Scan_Classes.Element (Index);
         Candidate_Length :=
           Lovelace.Common.Regex.Match_Prefix
             (Candidate.The_Engine, Source_Text, Position);
         if Reject_At_Identifier
              (Candidate,
               Candidate_Length,
               Source_Text,
               Position,
               After_Delimiter)
         then
            Candidate_Length := 0;
         end if;
         if Reject_Signed_Literal_After_Primary
              (Candidate,
               Candidate_Length,
               Source_Text,
               Position,
               After_Primary)
         then
            Candidate_Length := 0;
         end if;
         if Better_Scan_Candidate
              (Candidate_Length, Match_Length, Candidate.Kind)
         then
            Match_Length := Candidate_Length;
            Kind := Candidate.Kind;
         end if;
      end loop;
   end Longest_Scan_Match;

   function Lookup_Directive (Lexeme : String) return Directive_Options.Option
   is
   begin
      for Index in Directive_Table'Range loop
         if Ada.Strings.Unbounded.To_String (Directive_Table (Index).Lexeme)
           = Lexeme
         then
            return
              Directive_Options.From_Value (Directive_Table (Index).Value);
         end if;
      end loop;
      return Directive_Options.None;
   end Lookup_Directive;

   function Lookup_Keyword (Lexeme : String) return Keyword_Options.Option is
   begin
      for Index in Keyword_Table'Range loop
         if Ada.Strings.Unbounded.To_String (Keyword_Table (Index).Lexeme)
           = Lexeme
         then
            return Keyword_Options.From_Value (Keyword_Table (Index).Value);
         end if;
      end loop;
      return Keyword_Options.None;
   end Lookup_Keyword;

   function Lookup_Punctuation
     (Lexeme : String) return Punctuation_Options.Option is
   begin
      for Index in Punctuation_Table'Range loop
         if Ada.Strings.Unbounded.To_String (Punctuation_Table (Index).Lexeme)
           = Lexeme
         then
            return
              Punctuation_Options.From_Value (Punctuation_Table (Index).Value);
         end if;
      end loop;
      return Punctuation_Options.None;
   end Lookup_Punctuation;

   function Make_Span
     (Source_Text : String;
      Position    : Positive;
      Byte_Count  : Natural;
      Line        : Positive;
      Column      : Positive) return Source.Source_Span
   is
      Dummy_Position : Positive := Position;
      Dummy_Line     : Positive := Line;
      Dummy_Column   : Positive := Column;
      Last_Position  : Source.Source_Position;
   begin
      Advance_Bytes
        (Source_Text   => Source_Text,
         Byte_Count    => Byte_Count,
         Position      => Dummy_Position,
         Line          => Dummy_Line,
         Column        => Dummy_Column,
         Last_Position => Last_Position);
      return
        (First => (Byte_Index => Position, Line => Line, Column => Column),
         Last  => Last_Position);
   end Make_Span;

   procedure Must_Register_Scan_Class
     (Pattern : String; Kind : Tokens.Token_Kind)
   is
      Compile_Result : constant Lovelace.Common.Regex.Regex_Result :=
        Compile_Cached (Pattern);
   begin
      case Compile_Result.Ok is
         when False =>
            raise Program_Error with "built-in scan pattern failed to compile";

         when True  =>
            Scan_Classes.Append
              (Scan_Class'(The_Engine => Compile_Result.Value, Kind => Kind));
      end case;
   end Must_Register_Scan_Class;

   function Negated_Class (Exclusions : String) return String is
   begin
      return "[^" & Exclusions & "]";
   end Negated_Class;

   function Punctuation_Pattern return String is
      Result : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
   begin
      for Index in Punctuation_Table'Range loop
         if Index > Punctuation_Table'First then
            Ada.Strings.Unbounded.Append (Result, '|');
         end if;
         Ada.Strings.Unbounded.Append
           (Result,
            Escape_Regex_Lexeme
              (Ada.Strings.Unbounded.To_String
                 (Punctuation_Table (Index).Lexeme)));
      end loop;
      return Ada.Strings.Unbounded.To_String (Result);
   end Punctuation_Pattern;

   function Reject_At_Identifier
     (Candidate        : Scan_Class;
      Candidate_Length : Natural;
      Source_Text      : String;
      Position         : Positive;
      After_Delimiter  : Boolean) return Boolean is
   begin
      return
        Candidate.Kind = Tokens.Identifier
        and then Candidate_Length > 0
        and then Source_Text (Position) = '@'
        and then not After_Delimiter;
   end Reject_At_Identifier;

   function Reject_Signed_Literal_After_Primary
     (Candidate        : Scan_Class;
      Candidate_Length : Natural;
      Source_Text      : String;
      Position         : Positive;
      After_Primary    : Boolean) return Boolean is
   begin
      if not After_Primary or else Candidate_Length = 0 then
         return False;
      end if;
      if Candidate.Kind /= Tokens.Integer_Literal
        and then Candidate.Kind /= Tokens.Float_Literal
      then
         return False;
      end if;
      return Source_Text (Position) = '+' or else Source_Text (Position) = '-';
   end Reject_Signed_Literal_After_Primary;

   procedure Report_Invalid_Utf_8
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option)
   is
      First_Position : constant Source.Source_Position :=
        (Byte_Index => Position, Line => Line, Column => Column);
      Last_Position  : Source.Source_Position;
   begin
      --  Sequence_Length is 0 for invalid UTF-8; Advance_Bytes skips one raw byte.
      Append_Error
        (Errors   => Errors,
         Code     => Invalid_Utf_8,
         First    => First_Position,
         Last     => First_Position,
         Filename => Filename,
         Detail   => "invalid UTF-8 sequence");

      Advance_Bytes
        (Source_Text   => Source_Text,
         Byte_Count    => 1,
         Position      => Position,
         Line          => Line,
         Column        => Column,
         Last_Position => Last_Position);
   end Report_Invalid_Utf_8;

   procedure Report_Nested_Comment
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option)
   is
      First_Position : constant Source.Source_Position :=
        (Byte_Index => Position, Line => Line, Column => Column);
      Last_Position  : Source.Source_Position;
   begin
      Append_Error
        (Errors   => Errors,
         Code     => Nested_Comment,
         First    => First_Position,
         Last     => First_Position,
         Filename => Filename,
         Detail   => "nested comments are not allowed");

      Advance_Bytes
        (Source_Text   => Source_Text,
         Byte_Count    => 1,
         Position      => Position,
         Line          => Line,
         Column        => Column,
         Last_Position => Last_Position);
   end Report_Nested_Comment;

   procedure Report_Stray_Comment_Closer
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option)
   is
      First_Position : constant Source.Source_Position :=
        (Byte_Index => Position, Line => Line, Column => Column);
      Last_Position  : Source.Source_Position;
   begin
      Append_Error
        (Errors   => Errors,
         Code     => Stray_Comment_Closer,
         First    => First_Position,
         Last     => First_Position,
         Filename => Filename,
         Detail   => "stray comment closer '}'");

      Advance_Bytes
        (Source_Text   => Source_Text,
         Byte_Count    => 1,
         Position      => Position,
         Line          => Line,
         Column        => Column,
         Last_Position => Last_Position);
   end Report_Stray_Comment_Closer;

   procedure Report_Unrecognized_Symbol
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option)
   is
      Decode_Result  : constant Lovelace.Common.Utf_8.Decode_Results.Result :=
        Lovelace.Common.Utf_8.Decode (Source_Text, Position);
      First_Position : constant Source.Source_Position :=
        (Byte_Index => Position, Line => Line, Column => Column);
      Last_Position  : Source.Source_Position;
      Skip_Length    : Natural;
   begin
      case Decode_Result.Ok is
         when False =>
            Report_Invalid_Utf_8
              (Errors, Source_Text, Position, Line, Column, Filename);
            return;

         when True  =>
            Append_Error
              (Errors   => Errors,
               Code     => Unrecognized_Symbol,
               First    => First_Position,
               Last     => First_Position,
               Filename => Filename,
               Detail   =>
                 "unrecognized symbol '"
                 & Format_Scalar (Decode_Result.Value)
                 & "'");
            --  Decode succeeded, so Sequence_Length is positive.
            Skip_Length :=
              Lovelace.Common.Utf_8.Sequence_Length (Source_Text, Position);
            Advance_Bytes
              (Source_Text   => Source_Text,
               Byte_Count    => Skip_Length,
               Position      => Position,
               Line          => Line,
               Column        => Column,
               Last_Position => Last_Position);
      end case;
   end Report_Unrecognized_Symbol;

   procedure Report_Unterminated_Comment
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : Positive;
      Line        : Positive;
      Column      : Positive;
      Filename    : Source.Filename_Option)
   is
      pragma Unreferenced (Source_Text);
      First_Position : constant Source.Source_Position :=
        (Byte_Index => Position, Line => Line, Column => Column);
   begin
      Append_Error
        (Errors   => Errors,
         Code     => Unterminated_Comment,
         First    => First_Position,
         Last     => First_Position,
         Filename => Filename,
         Detail   => "unterminated comment");
   end Report_Unterminated_Comment;

   procedure Report_Unterminated_String
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option)
   is
      First_Position : constant Source.Source_Position :=
        (Byte_Index => Position, Line => Line, Column => Column);
      Last_Position  : Source.Source_Position;
      Skip_Length    : Natural := 0;
      Index          : Positive := Position;
   begin
      while Index <= Source_Text'Last loop
         exit when
           Source_Text (Index) = ASCII.LF
           or else Source_Text (Index) = ASCII.CR;
         Skip_Length := Skip_Length + 1;
         Index := Index + 1;
      end loop;

      --  At least the opening quote is consumed.
      Skip_Length := Natural'Max (1, Skip_Length);

      Append_Error
        (Errors   => Errors,
         Code     => Unterminated_String_Literal,
         First    => First_Position,
         Last     => First_Position,
         Filename => Filename,
         Detail   => "unterminated string literal");

      Advance_Bytes
        (Source_Text   => Source_Text,
         Byte_Count    => Skip_Length,
         Position      => Position,
         Line          => Line,
         Column        => Column,
         Last_Position => Last_Position);
   end Report_Unterminated_String;

   function Scalar_To_Class (Point : Code_Point) return String is
      Hex   : String (1 .. 6);
      Value : Natural := Natural (Wide_Wide_Character'Pos (Point));
   begin
      for Index in reverse Hex'Range loop
         Hex (Index) := Hex_Digit (Value mod 16);
         Value := Value / 16;
      end loop;
      return "\u{" & Hex & "}";
   end Scalar_To_Class;

   procedure Scan_Token
     (Token_List      : in out Tokens.Token_Sequence;
      Errors          : in out Tokenizer_Error_Sequence;
      Source_Text     : String;
      Position        : in out Positive;
      Line            : in out Positive;
      Column          : in out Positive;
      After_Delimiter : in out Boolean;
      After_Primary   : in out Boolean;
      Filename        : Source.Filename_Option)
   is
      Match_Length : Natural;
      Kind         : Tokens.Token_Kind;
   begin
      Longest_Scan_Match
        (Source_Text     => Source_Text,
         Position        => Position,
         After_Delimiter => After_Delimiter,
         After_Primary   => After_Primary,
         Match_Length    => Match_Length,
         Kind            => Kind);
      if Match_Length = 0 then
         if Position <= Source_Text'Last and then Source_Text (Position) = '"'
         then
            Report_Unterminated_String
              (Errors, Source_Text, Position, Line, Column, Filename);
         else
            Report_Unrecognized_Symbol
              (Errors, Source_Text, Position, Line, Column, Filename);
         end if;
         After_Delimiter := False;
         After_Primary := False;
      else
         Append_Matched
           (Token_List   => Token_List,
            Errors       => Errors,
            Source_Text  => Source_Text,
            Position     => Position,
            Line         => Line,
            Column       => Column,
            Match_Length => Match_Length,
            Kind         => Kind,
            Filename     => Filename);
         After_Delimiter :=
           Kind = Tokens.Punctuation
           or else Kind = Tokens.Directive
           or else Kind = Tokens.String_Literal;
         if Tokens.Length (Token_List) > 0 then
            After_Primary :=
              Token_Ends_Primary
                (Tokens.Element (Token_List, Tokens.Length (Token_List)));
         else
            After_Primary := False;
         end if;
      end if;
   end Scan_Token;

   procedure Skip_Comment
     (Errors      : in out Tokenizer_Error_Sequence;
      Source_Text : String;
      Position    : in out Positive;
      Line        : in out Positive;
      Column      : in out Positive;
      Filename    : Source.Filename_Option)
   is
      Open_Byte     : constant Positive := Position;
      Open_Line     : constant Positive := Line;
      Open_Column   : constant Positive := Column;
      Last_Position : Source.Source_Position;
      Skip_Length   : Natural;
   begin
      --  Consume opening `{`.
      Advance_Bytes
        (Source_Text   => Source_Text,
         Byte_Count    => 1,
         Position      => Position,
         Line          => Line,
         Column        => Column,
         Last_Position => Last_Position);

      while Position <= Source_Text'Last loop
         if Source_Text (Position) = '{' then
            Report_Nested_Comment
              (Errors, Source_Text, Position, Line, Column, Filename);
         elsif Source_Text (Position) = '}' then
            Advance_Bytes
              (Source_Text   => Source_Text,
               Byte_Count    => 1,
               Position      => Position,
               Line          => Line,
               Column        => Column,
               Last_Position => Last_Position);
            return;
         else
            Skip_Length :=
              Lovelace.Common.Utf_8.Sequence_Length (Source_Text, Position);
            if Skip_Length = 0 then
               Report_Invalid_Utf_8
                 (Errors, Source_Text, Position, Line, Column, Filename);
            else
               Advance_Bytes
                 (Source_Text   => Source_Text,
                  Byte_Count    => Skip_Length,
                  Position      => Position,
                  Line          => Line,
                  Column        => Column,
                  Last_Position => Last_Position);
            end if;
         end if;
      end loop;

      Report_Unterminated_Comment
        (Errors      => Errors,
         Source_Text => Source_Text,
         Position    => Open_Byte,
         Line        => Open_Line,
         Column      => Open_Column,
         Filename    => Filename);
   end Skip_Comment;

   function String_Literal_Pattern return String is
   begin
      --  Double-quoted UTF-8 bytes with no escapes; Lexeme includes both quotes.
      return """[^""]*""";
   end String_Literal_Pattern;

   function Success_Result
     (Token_List : Tokens.Token_Sequence) return Tokenize_Result is
   begin
      return (Ok => True, Tokens => Token_List);
   end Success_Result;

   --  `$` + identifier-shaped name (not a user identifier; `$` alone does not match).
   function System_Variable_Pattern return String is
      Shared_Exclusions : constant String :=
        Unicode_Ranges_To_Class (Whitespace_Ranges)
        & Unicode_Ranges_To_Class (Punctuation_Ranges)
        & Ascii_Punctuation_Class
        & Scalar_To_Class (Wide_Wide_Character'Val (Character'Pos ('@')));
      First_Exclusions  : constant String := Shared_Exclusions & "0-9";
   begin
      return
        "\$"
        & Negated_Class (First_Exclusions)
        & Negated_Class (Shared_Exclusions)
        & "*";
   end System_Variable_Pattern;

   function Token_Ends_Primary (The_Token : Tokens.Token) return Boolean is
   begin
      case The_Token.Kind is
         when Tokens.Integer_Literal | Tokens.Float_Literal | Tokens.Identifier
         =>
            return True;

         when Tokens.Keyword
         =>
            return
              The_Token.Keyword_Value = Tokens.True_Keyword
              or else The_Token.Keyword_Value = Tokens.False_Keyword;

         when Tokens.Punctuation
         =>
            return
              The_Token.Punctuation_Value = Tokens.Right_Parenthesis
              or else The_Token.Punctuation_Value = Tokens.Right_Bracket;

         when others
         =>
            return False;
      end case;
   end Token_Ends_Primary;

   function Tokenize (Source_Text : String) return Tokenize_Result is
   begin
      return Tokenize (Source_Text => Source_Text, Filename => "");
   end Tokenize;

   function Tokenize
     (Source_Text : String; Filename : String) return Tokenize_Result
   is
      File_Option   : Source.Filename_Option;
      Shared_Holder : Source.Shared_Filename;
      Ignored       : Tokenizer_Error_Sequence;
      pragma Unreferenced (Ignored);
   begin
      if Filename'Length = 0 then
         File_Option := Source.Absent_Filename;
      else
         Shared_Holder := Source.From_Utf_8 (Filename);
         File_Option := Source.Some_Filename (Shared_Holder);
      end if;

      --  Built-in patterns raise Program_Error if they fail to compile.
      Ignored := Ensure_Patterns (File_Option);
      return Tokenize_Core (Source_Text, File_Option);
   end Tokenize;

   function Tokenize_Core
     (Source_Text : String; Filename : Source.Filename_Option)
      return Tokenize_Result
   is
      Token_List        : Tokens.Token_Sequence := Tokens.Empty_Sequence;
      Errors            : Tokenizer_Error_Sequence := Empty_Error_Sequence;
      Position          : Positive := 1;
      Line              : Positive := 1;
      Column            : Positive := 1;
      Whitespace_Length : Natural;
      Last_Position     : Source.Source_Position;
      Start_Position    : Positive;
      After_Delimiter   : Boolean := True;
      After_Primary     : Boolean := False;
   begin
      if Source_Text'Length = 0 then
         return Success_Result (Token_List);
      end if;

      while Position <= Source_Text'Last loop
         Start_Position := Position;
         Whitespace_Length :=
           Lovelace.Common.Regex.Match_Prefix
             (Whitespace_Engine, Source_Text, Position);
         if Whitespace_Length > 0 then
            Advance_Bytes
              (Source_Text   => Source_Text,
               Byte_Count    => Whitespace_Length,
               Position      => Position,
               Line          => Line,
               Column        => Column,
               Last_Position => Last_Position);
            After_Delimiter := True;
         --  After_Primary is sticky across whitespace so `1 +2` still prefers binary +.
         elsif Source_Text (Position) = '}' then
            Report_Stray_Comment_Closer
              (Errors, Source_Text, Position, Line, Column, Filename);
            After_Delimiter := True;
         elsif Source_Text (Position) = '{' then
            Skip_Comment
              (Errors, Source_Text, Position, Line, Column, Filename);
            After_Delimiter := True;
         else
            Scan_Token
              (Token_List      => Token_List,
               Errors          => Errors,
               Source_Text     => Source_Text,
               Position        => Position,
               Line            => Line,
               Column          => Column,
               After_Delimiter => After_Delimiter,
               After_Primary   => After_Primary,
               Filename        => Filename);
         end if;

         if Position = Start_Position then
            Position := Position + 1;
         end if;
      end loop;

      if Length (Errors) > 0 then
         return Failure_Result (Errors);
      end if;

      return Success_Result (Token_List);
   end Tokenize_Core;

   function Truncate_Identifier_Length
     (Source_Text : String; From : Positive; Max_Length : Natural)
      return Natural
   is
      Index           : Positive := From;
      Limit           : constant Positive := From + Max_Length - 1;
      Consumed        : Natural := 0;
      After_At_Prefix : Boolean := False;
      Stopped         : Boolean := False;
      Point           : Code_Point;
      Length          : Natural;
      Valid           : Boolean;
   begin
      --  Match_Length is always > 0 when Truncate is called; regex never yields a lone '@'.
      if Source_Text (From) = '@' then
         After_At_Prefix := True;
         Index := From + 1;
         Consumed := 1;
      end if;

      while not Stopped and then Index <= Limit loop
         Lovelace.Common.Utf_8.Decode
           (Source => Source_Text,
            Index  => Index,
            Point  => Point,
            Length => Length,
            Valid  => Valid);

         if not Truncation_Byte_Ok
                  (Point, Length, Valid, After_At_Prefix, Consumed)
         then
            Stopped := True;
         else
            After_At_Prefix := False;
            Consumed := Consumed + Length;
            Index := Index + Length;
         end if;
      end loop;

      return Consumed;
   end Truncate_Identifier_Length;

   function Truncation_Byte_Ok
     (Point           : Code_Point;
      Length          : Natural;
      Valid           : Boolean;
      After_At_Prefix : Boolean;
      Consumed        : Natural) return Boolean is
   begin
      return
        Valid
        and then Length > 0
        and then Is_Valid_Identifier_Char
                   (Point, After_At_Prefix or else Consumed = 0);
   end Truncation_Byte_Ok;

   function Unicode_Ranges_To_Class (Ranges : Scalar_Range_List) return String
   is
      Result : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
   begin
      for Index in Ranges'Range loop
         if Ranges (Index).Low = Ranges (Index).High then
            Ada.Strings.Unbounded.Append
              (Result, Scalar_To_Class (Ranges (Index).Low));
         else
            Ada.Strings.Unbounded.Append
              (Result,
               Scalar_To_Class (Ranges (Index).Low)
               & "-"
               & Scalar_To_Class (Ranges (Index).High));
         end if;
      end loop;
      return Ada.Strings.Unbounded.To_String (Result);
   end Unicode_Ranges_To_Class;

   function Whitespace_Pattern return String is
   begin
      return "[" & Unicode_Ranges_To_Class (Whitespace_Ranges) & "]+";
   end Whitespace_Pattern;

end Lovelace.Compiler.Tokenizer;
