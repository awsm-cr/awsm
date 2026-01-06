require "json"

module Awsm::Binary
  # Binary reader for WASM binary format
  #
  # Provides convenient methods for reading WASM data types from a binary stream,
  # with position tracking for error reporting.
  class Reader
    getter io : IO
    getter position : Int64
    getter filename : String?

    def initialize(@io : IO, @filename : String? = nil)
      @position = 0_i64
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "filename", @filename
        json.field "position", @position
      end
    end

    # Read a single byte
    def read_byte : UInt8
      byte = @io.read_byte
      raise Error::UnexpectedEnd.new("byte") if byte.nil?
      @position += 1
      byte
    end

    # Read exactly n bytes
    def read_bytes(n : Int32) : Bytes
      bytes = Bytes.new(n)

      offset = 0
      while offset < n
        # Read into the remaining slice
        read_n = @io.read(bytes[offset, n - offset])

        # `IO#read` returns 0 at EOF for many IOs; treat as short read/EOF
        break if read_n == 0

        offset += read_n
      end

      raise Error::UnexpectedEnd.new("bytes") if offset != n
      @position += n
      bytes
    end

    # Read a UInt32 in little-endian format
    def read_u32_le : UInt32
      bytes = read_bytes(4)
      IO::ByteFormat::LittleEndian.decode(UInt32, bytes)
    end

    # Read a UInt64 in little-endian format
    def read_u64_le : UInt64
      bytes = read_bytes(8)
      IO::ByteFormat::LittleEndian.decode(UInt64, bytes)
    end

    # Read a Float32 in little-endian format
    def read_f32_le : Float32
      bytes = read_bytes(4)
      IO::ByteFormat::LittleEndian.decode(Float32, bytes)
    end

    # Read a Float64 in little-endian format
    def read_f64_le : Float64
      bytes = read_bytes(8)
      IO::ByteFormat::LittleEndian.decode(Float64, bytes)
    end

    # Read unsigned LEB128-encoded integer
    def read_unsigned_leb128 : UInt64
      LEB128.read_unsigned(@io).tap { |_| update_position }
    end

    # Read signed LEB128-encoded integer
    def read_signed_leb128 : Int64
      LEB128.read_signed(@io).tap { |_| update_position }
    end

    # Read unsigned LEB128 as UInt32
    def read_u32 : UInt32
      LEB128.read_u32(@io).tap { |_| update_position }
    end

    # Read unsigned LEB128 as UInt64
    def read_u64 : UInt64
      LEB128.read_u64(@io).tap { |_| update_position }
    end

    # Read signed LEB128 as Int32
    def read_i32 : Int32
      LEB128.read_i32(@io).tap { |_| update_position }
    end

    # Read signed LEB128 as Int64
    def read_i64 : Int64
      LEB128.read_i64(@io).tap { |_| update_position }
    end

    # Read a UTF-8 encoded string
    # Format: length (u32) followed by UTF-8 bytes
    def read_name : String
      length = read_u32
      bytes = read_bytes(length.to_i32)
      String.new(bytes)
    rescue ex : ArgumentError
      raise Error::ParseError.new("Invalid UTF-8 in name: #{ex.message}")
    end

    # Read a value type
    def read_value_type : Types::ValueType
      byte = read_byte
      Types::ValueType.from_byte(byte)
    end

    # Read a result type (vector of value types)
    def read_result_type : Types::ResultType
      count = read_u32
      types = Array(Types::ValueType).new(count.to_i32)
      count.times do
        types << read_value_type
      end
      Types::ResultType.new(types)
    end

    # Read a function type
    def read_func_type : Types::FuncType
      tag = read_byte
      raise Error::ParseError.new("Invalid function type tag: 0x#{tag.to_s(16)}") unless tag == 0x60

      params = read_result_type
      results = read_result_type
      Types::FuncType.new(params, results)
    end

    # Read limits
    def read_limits : Types::Limits
      flags = read_byte
      case flags
      when 0x00
        min = read_u32
        Types::Limits.new(min)
      when 0x01
        min = read_u32
        max = read_u32
        Types::Limits.new(min, max)
      else
        raise Error::ParseError.new("Invalid limits flags: 0x#{flags.to_s(16)}")
      end
    end

    # Read memory type
    def read_mem_type : Types::MemType
      limits = read_limits
      Types::MemType.new(limits)
    end

    # Read table type
    def read_table_type : Types::TableType
      elem_type = read_value_type
      limits = read_limits
      Types::TableType.new(limits, elem_type)
    end

    # Read global type
    def read_global_type : Types::GlobalType
      value_type = read_value_type
      mutability = read_byte
      case mutability
      when 0x00
        Types::GlobalType.new(value_type, false)
      when 0x01
        Types::GlobalType.new(value_type, true)
      else
        raise Error::ParseError.new("Invalid mutability: 0x#{mutability.to_s(16)}")
      end
    end

    # Read a vector (length-prefixed array)
    def read_vector(&block : -> T) : Array(T) forall T
      count = read_u32
      Array(T).new(count.to_i32) { yield }
    end

    # Check if we've reached the end of input
    #
    # Some IO wrappers used during binary parsing (e.g. size-limited section readers)
    # may not support `#peek`. In that case, treat EOF as unknown/false and rely on
    # higher-level bounds checks and section sizing.
    def eof? : Bool
      if @io.responds_to?(:peek)
        @io.peek.try(&.empty?) || false
      else
        false
      end
    end

    # Skip n bytes
    def skip(n : Int32) : Nil
      read_bytes(n)
      nil
    end

    private def update_position
      # LEB128 reading updates the IO position but not our position tracker.
      # We need to sync them, but only if the underlying IO supports `#pos` AND
      # calling it is safe (some IO wrappers define `#pos` but raise at runtime).
      begin
        if @io.responds_to?(:pos)
          @position = @io.pos.to_i64
        end
      rescue
        # If the IO doesn't support pos (or can't report it), we can't track accurately.
        # This is fine for most cases as we mainly use position for error reporting.
      end
    end
  end
end
