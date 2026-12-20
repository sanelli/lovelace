with Interfaces;

--  LEB128 encoders for WASM / component binary emission.

package Lovelace.Compiler.Backend.Leb128 is

   --  Append unsigned LEB128 encoding of Value to Sequence.
   --  @param Sequence Byte buffer to extend.
   --  @param Value Unsigned value to encode.
   procedure Append_Unsigned (Sequence : in out Byte_Sequence; Value : Interfaces.Unsigned_32);

   --  Append unsigned LEB128 encoding of a 64-bit Value to Sequence.
   --  @param Sequence Byte buffer to extend.
   --  @param Value Unsigned 64-bit value to encode.
   procedure Append_Unsigned_64 (Sequence : in out Byte_Sequence; Value : Interfaces.Unsigned_64);

   --  Append signed LEB128 encoding of Value to Sequence.
   --  @param Sequence Byte buffer to extend.
   --  @param Value Signed value to encode.
   procedure Append_Signed (Sequence : in out Byte_Sequence; Value : Interfaces.Integer_32);

end Lovelace.Compiler.Backend.Leb128;
