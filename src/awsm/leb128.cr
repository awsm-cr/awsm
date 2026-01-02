module Awsm
  # LEB128 (Little Endian Base 128) encoding and decoding
  #
  # Used extensively in WebAssembly binary format for encoding integers.
  # Unsigned LEB128 is used for indices, sizes, and unsigned values.
  # Signed LEB128 is used for signed integer constants.
  module LEB128
    extend self

    # Decode an unsigned LEB128-encoded integer from IO
    def read_unsigned(io : IO) : UInt64
      result = 0_u64
      shift = 0

      loop do
        byte = io.read_byte
        raise IO::EOFError.new("Unexpected end of stream while reading unsigned LEB128") if byte.nil?

        result |= ((byte & 0x7F).to_u64 << shift)
        break if (byte & 0x80) == 0

        shift += 7
        raise "LEB128 value too large" if shift >= 64
      end

      result
    end

    # Decode a signed LEB128-encoded integer from IO
    def read_signed(io : IO) : Int64
      result = 0_i64
      shift = 0
      byte : UInt8 = 0

      loop do
        b = io.read_byte
        raise IO::EOFError.new("Unexpected end of stream while reading signed LEB128") if b.nil?
        byte = b

        result |= ((byte & 0x7F).to_i64 << shift)
        shift += 7

        break if (byte & 0x80) == 0
        raise "LEB128 value too large" if shift >= 64
      end

      # Sign extend if needed
      if shift < 64 && (byte & 0x40) != 0
        result |= (~0_i64 << shift)
      end

      result
    end

    # Decode unsigned LEB128 as UInt32
    def read_u32(io : IO) : UInt32
      value = read_unsigned(io)
      raise "LEB128 value exceeds UInt32 range" if value > UInt32::MAX
      value.to_u32
    end

    # Decode unsigned LEB128 as UInt64
    def read_u64(io : IO) : UInt64
      read_unsigned(io)
    end

    # Decode signed LEB128 as Int32
    def read_i32(io : IO) : Int32
      value = read_signed(io)
      raise "LEB128 value exceeds Int32 range" if value < Int32::MIN || value > Int32::MAX
      value.to_i32
    end

    # Decode signed LEB128 as Int64
    def read_i64(io : IO) : Int64
      read_signed(io)
    end

    # Encode an unsigned integer as LEB128
    def write_unsigned(io : IO, value : UInt64) : Nil
      loop do
        byte = (value & 0x7F).to_u8
        value >>= 7

        if value != 0
          byte |= 0x80
        end

        io.write_byte(byte)
        break if value == 0
      end
    end

    # Encode a signed integer as LEB128
    def write_signed(io : IO, value : Int64) : Nil
      loop do
        byte = (value & 0x7F).to_u8
        value >>= 7

        # Check if we need more bytes
        if (value == 0 && (byte & 0x40) == 0) || (value == -1 && (byte & 0x40) != 0)
          io.write_byte(byte)
          break
        else
          io.write_byte(byte | 0x80)
        end
      end
    end

    # Write UInt32 as unsigned LEB128
    def write_u32(io : IO, value : UInt32) : Nil
      write_unsigned(io, value.to_u64)
    end

    # Write UInt64 as unsigned LEB128
    def write_u64(io : IO, value : UInt64) : Nil
      write_unsigned(io, value)
    end

    # Write Int32 as signed LEB128
    def write_i32(io : IO, value : Int32) : Nil
      write_signed(io, value.to_i64)
    end

    # Write Int64 as signed LEB128
    def write_i64(io : IO, value : Int64) : Nil
      write_signed(io, value)
    end
  end
end
