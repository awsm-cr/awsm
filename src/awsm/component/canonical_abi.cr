require "json"
require "./component_ast"
require "./binary/type_decoder"

module Awsm::Component
  # Canonical ABI (Application Binary Interface) implementation for Component Model.
  #
  # The Canonical ABI defines how component values are represented in linear memory
  # and how they are converted between component and core representations. This is
  # essential for:
  # - Passing rich types (strings, lists, records) across component boundaries
  # - Converting between flat core values (i32, i64, f32, f64) and component values
  # - Managing memory allocation for dynamic data structures
  #
  # ## Key Concepts
  #
  # ### Lifting
  #
  # **Lifting** converts flat core values from linear memory to rich component values.
  # For example, a string in memory (pointer + length) is lifted to a Crystal `String`.
  #
  # ### Lowering
  #
  # **Lowering** converts rich component values to flat core values in linear memory.
  # For example, a Crystal `String` is lowered to a pointer and length pair in memory.
  #
  # ### String Encodings
  #
  # The Canonical ABI supports multiple string encodings:
  # - **UTF-8**: Standard UTF-8 encoding (most common)
  # - **UTF-16**: 16-bit Unicode encoding
  # - **Compact UTF-16**: Optimized UTF-16 for mostly-ASCII text
  #
  # ### Memory Layout
  #
  # Component types have specific size and alignment requirements:
  # - Primitives: 1-8 bytes (bool=1, u32=4, f64=8, etc.)
  # - Strings/Lists: 8 bytes (pointer + length)
  # - Records: Sum of field sizes with padding for alignment
  # - Variants: Discriminant + largest case payload
  #
  # ## Usage
  #
  # ```
  # # Calculate type size
  # size = CanonicalABI.size(PrimitiveType::String) # => 8 (ptr + len)
  #
  # # Lift a string from memory
  # options = CanonicalABI::Options.new(encoding: Encoding::UTF8)
  # lifter = CanonicalABI::Lifter.new(memory, options)
  # str = lifter.lift_string(ptr: 0x1000, len: 13)
  #
  # # Lower a string to memory
  # lowerer = CanonicalABI::Lowerer.new(memory, options)
  # ptr, len = lowerer.lower_string("Hello, world!")
  # ```
  #
  # See the [Canonical ABI specification](https://github.com/WebAssembly/component-model/blob/main/design/mvp/CanonicalABI.md)
  # for detailed semantics.
  class CanonicalABI
    # String encoding options
    enum Encoding
      UTF8
      UTF16
      CompactUTF16
    end

    # ABI options for canonical functions
    struct Options
      property encoding : Encoding
      property memory : UInt32?
      property realloc : UInt32?
      property post_return : UInt32?

      def initialize(
        @encoding = Encoding::UTF8,
        @memory = nil,
        @realloc = nil,
        @post_return = nil,
      )
      end
    end

    # Calculate the size of a component type in bytes
    def self.size(type : Binary::ComponentType) : Int32
      case type
      when Binary::PrimitiveType::Bool
        1
      when Binary::PrimitiveType::S8, Binary::PrimitiveType::U8
        1
      when Binary::PrimitiveType::S16, Binary::PrimitiveType::U16
        2
      when Binary::PrimitiveType::S32, Binary::PrimitiveType::U32
        4
      when Binary::PrimitiveType::S64, Binary::PrimitiveType::U64
        8
      when Binary::PrimitiveType::F32
        4
      when Binary::PrimitiveType::F64
        8
      when Binary::PrimitiveType::Char
        4 # UTF-32 code point
      when Binary::PrimitiveType::String
        8 # pointer + length
      when Binary::ListType
        8 # pointer + length
      when Binary::RecordType
        size_record(type)
      when Binary::VariantType
        size_variant(type)
      when Binary::TupleType
        size_tuple(type)
      when Binary::FlagsType
        size_flags(type)
      when Binary::EnumType
        size_enum(type)
      when Binary::OptionType
        size_option(type)
      when Binary::ResultType
        size_result(type)
      when Binary::OwnType, Binary::BorrowType
        4 # Resource handle (i32)
      else
        raise "Unsupported type for size calculation"
      end
    end

    # Calculate alignment of a component type
    def self.alignment(type : Binary::ComponentType) : Int32
      case type
      when Binary::PrimitiveType::Bool
        1
      when Binary::PrimitiveType::S8, Binary::PrimitiveType::U8
        1
      when Binary::PrimitiveType::S16, Binary::PrimitiveType::U16
        2
      when Binary::PrimitiveType::S32, Binary::PrimitiveType::U32
        4
      when Binary::PrimitiveType::S64, Binary::PrimitiveType::U64
        8
      when Binary::PrimitiveType::F32
        4
      when Binary::PrimitiveType::F64
        8
      when Binary::PrimitiveType::Char
        4
      when Binary::PrimitiveType::String
        4 # Pointer alignment
      when Binary::ListType
        4 # Pointer alignment
      when Binary::RecordType
        alignment_record(type)
      when Binary::VariantType
        alignment_variant(type)
      when Binary::TupleType
        alignment_tuple(type)
      when Binary::FlagsType
        alignment_flags(type)
      when Binary::EnumType
        4 # Discriminant is u32
      when Binary::OptionType
        alignment_option(type)
      when Binary::ResultType
        alignment_result(type)
      when Binary::OwnType, Binary::BorrowType
        4 # Resource handle alignment
      else
        1
      end
    end

    # Calculate size of a record type
    private def self.size_record(record : Binary::RecordType) : Int32
      return 0 if record.fields.empty?

      offset = 0
      record.fields.each do |field|
        field_align = alignment(field.type)
        offset = align_to(offset, field_align)
        offset += size(field.type)
      end

      # Align to record alignment
      align_to(offset, alignment_record(record))
    end

    # Calculate alignment of a record type
    private def self.alignment_record(record : Binary::RecordType) : Int32
      return 1 if record.fields.empty?

      record.fields.map { |f| alignment(f.type) }.max
    end

    # Calculate size of a variant type
    private def self.size_variant(variant : Binary::VariantType) : Int32
      return 4 if variant.cases.empty? # Just discriminant

      # Discriminant + largest case payload
      discriminant_size = size_discriminant(variant.cases.size)
      max_case_size = variant.cases.map { |c| c.type ? size(c.type.not_nil!) : 0 }.max

      discriminant_size + align_to(max_case_size, alignment_variant(variant))
    end

    # Calculate alignment of a variant type
    private def self.alignment_variant(variant : Binary::VariantType) : Int32
      discriminant_align = alignment_discriminant(variant.cases.size)
      case_aligns = variant.cases.compact_map { |c| c.type ? alignment(c.type.not_nil!) : nil }

      ([discriminant_align] + case_aligns).max
    end

    # Calculate size of a tuple type
    private def self.size_tuple(tuple : Binary::TupleType) : Int32
      return 0 if tuple.types.empty?

      offset = 0
      tuple.types.each do |type|
        type_align = alignment(type)
        offset = align_to(offset, type_align)
        offset += size(type)
      end

      align_to(offset, alignment_tuple(tuple))
    end

    # Calculate alignment of a tuple type
    private def self.alignment_tuple(tuple : Binary::TupleType) : Int32
      return 1 if tuple.types.empty?

      tuple.types.map { |t| alignment(t) }.max
    end

    # Calculate size of a flags type
    private def self.size_flags(flags : Binary::FlagsType) : Int32
      num_flags = flags.labels.size
      return 0 if num_flags == 0

      # Flags are packed into the smallest integer type that fits
      if num_flags <= 8
        1
      elsif num_flags <= 16
        2
      elsif num_flags <= 32
        4
      else
        # Multiple u32s
        ((num_flags + 31) // 32) * 4
      end
    end

    # Calculate alignment of a flags type
    private def self.alignment_flags(flags : Binary::FlagsType) : Int32
      num_flags = flags.labels.size
      return 1 if num_flags == 0

      if num_flags <= 8
        1
      elsif num_flags <= 16
        2
      else
        4
      end
    end

    # Calculate size of an enum type
    private def self.size_enum(enum_type : Binary::EnumType) : Int32
      size_discriminant(enum_type.cases.size)
    end

    # Calculate size of an option type
    private def self.size_option(option : Binary::OptionType) : Int32
      # 1 byte discriminant + payload
      1 + size(option.some_type)
    end

    # Calculate alignment of an option type
    private def self.alignment_option(option : Binary::OptionType) : Int32
      [1, alignment(option.some_type)].max
    end

    # Calculate size of a result type
    private def self.size_result(result : Binary::ResultType) : Int32
      # Discriminant + max(ok_size, err_size)
      ok_size = result.ok_type ? size(result.ok_type.not_nil!) : 0
      err_size = result.err_type ? size(result.err_type.not_nil!) : 0

      size_discriminant(2) + [ok_size, err_size].max
    end

    # Calculate alignment of a result type
    private def self.alignment_result(result : Binary::ResultType) : Int32
      ok_align = result.ok_type ? alignment(result.ok_type.not_nil!) : 1
      err_align = result.err_type ? alignment(result.err_type.not_nil!) : 1

      [alignment_discriminant(2), ok_align, err_align].max
    end

    # Calculate size of a discriminant for N cases
    private def self.size_discriminant(num_cases : Int32) : Int32
      if num_cases <= 256
        1
      elsif num_cases <= 65536
        2
      else
        4
      end
    end

    # Calculate alignment of a discriminant for N cases
    private def self.alignment_discriminant(num_cases : Int32) : Int32
      size_discriminant(num_cases)
    end

    # Align offset to alignment boundary
    private def self.align_to(offset : Int32, alignment : Int32) : Int32
      (offset + alignment - 1) & ~(alignment - 1)
    end

    # Lifter converts flat core values from linear memory to component values.
    #
    # The lifter reads from linear memory and constructs rich Crystal values
    # (strings, arrays, etc.) according to the Canonical ABI specification.
    #
    # ## Example
    #
    # ```
    # memory = Bytes.new(1024)
    # options = CanonicalABI::Options.new(encoding: Encoding::UTF8)
    # lifter = CanonicalABI::Lifter.new(memory, options)
    #
    # # Lift a string (ptr=100, len=5)
    # str = lifter.lift_string(100_u32, 5_u32)
    # ```
    class Lifter
      def initialize(@memory : Bytes, @options : Options)
      end

      # Lift a string from memory
      def lift_string(ptr : UInt32, len : UInt32) : String
        bytes = @memory[ptr, len]
        case @options.encoding
        when Encoding::UTF8
          String.new(bytes)
        when Encoding::UTF16
          # TODO: Implement UTF-16 decoding
          raise "UTF-16 encoding not yet implemented"
        when Encoding::CompactUTF16
          # TODO: Implement compact UTF-16 decoding
          raise "Compact UTF-16 encoding not yet implemented"
        else
          raise "Unknown encoding: #{@options.encoding}"
        end
      end

      # Lift a list from memory
      def lift_list(element_type : Binary::ComponentType, ptr : UInt32, len : UInt32) : Array(JSON::Any)
        result = [] of JSON::Any
        element_size = CanonicalABI.size(element_type)
        element_align = CanonicalABI.alignment(element_type)

        offset = ptr
        len.times do
          offset = CanonicalABI.align_to(offset.to_i32, element_align).to_u32
          element = lift_value(element_type, offset)
          result << element
          offset += element_size
        end

        result
      end

      # Lift a value of any component type
      def lift_value(type : Binary::ComponentType, offset : UInt32) : JSON::Any
        case type
        when Binary::PrimitiveType::Bool
          JSON::Any.new(@memory[offset] != 0)
        when Binary::PrimitiveType::U8
          JSON::Any.new(@memory[offset].to_i64)
        when Binary::PrimitiveType::S8
          JSON::Any.new(@memory[offset].unsafe_as(Int8).to_i64)
        when Binary::PrimitiveType::U16
          val = @memory[offset].to_u16 | (@memory[offset + 1].to_u16 << 8)
          JSON::Any.new(val.to_i64)
        when Binary::PrimitiveType::S16
          val = @memory[offset].to_u16 | (@memory[offset + 1].to_u16 << 8)
          JSON::Any.new(val.unsafe_as(Int16).to_i64)
        when Binary::PrimitiveType::U32
          val = read_u32(offset)
          JSON::Any.new(val.to_i64)
        when Binary::PrimitiveType::S32
          val = read_u32(offset)
          JSON::Any.new(val.unsafe_as(Int32).to_i64)
        when Binary::PrimitiveType::U64
          val = read_u64(offset)
          JSON::Any.new(val.unsafe_as(Int64))
        when Binary::PrimitiveType::S64
          val = read_u64(offset)
          JSON::Any.new(val.unsafe_as(Int64))
        when Binary::PrimitiveType::F32
          val = read_f32(offset)
          JSON::Any.new(val.to_f64)
        when Binary::PrimitiveType::F64
          val = read_f64(offset)
          JSON::Any.new(val)
        when Binary::PrimitiveType::Char
          codepoint = read_u32(offset)
          JSON::Any.new(codepoint.chr.to_s)
        when Binary::PrimitiveType::String
          ptr = read_u32(offset)
          len = read_u32(offset + 4)
          JSON::Any.new(lift_string(ptr, len))
        when Binary::ListType
          ptr = read_u32(offset)
          len = read_u32(offset + 4)
          JSON::Any.new(lift_list(type.element_type, ptr, len))
        when Binary::OwnType, Binary::BorrowType
          handle = read_u32(offset)
          JSON::Any.new(handle.to_i64)
        else
          raise "Unsupported type for lifting: #{type.class}"
        end
      end

      private def read_u32(offset : UInt32) : UInt32
        @memory[offset].to_u32 |
          (@memory[offset + 1].to_u32 << 8) |
          (@memory[offset + 2].to_u32 << 16) |
          (@memory[offset + 3].to_u32 << 24)
      end

      private def read_u64(offset : UInt32) : UInt64
        read_u32(offset).to_u64 | (read_u32(offset + 4).to_u64 << 32)
      end

      private def read_f32(offset : UInt32) : Float32
        bits = read_u32(offset)
        pointerof(bits).as(Float32*).value
      end

      private def read_f64(offset : UInt32) : Float64
        bits = read_u64(offset)
        pointerof(bits).as(Float64*).value
      end
    end

    # Lowerer converts component values to flat core values in linear memory.
    #
    # The lowerer writes rich Crystal values to linear memory in the format
    # expected by core WebAssembly functions, handling memory allocation
    # for dynamic data structures.
    #
    # ## Example
    #
    # ```
    # memory = Bytes.new(1024)
    # options = CanonicalABI::Options.new(
    #   encoding: Encoding::UTF8,
    #   realloc: 0_u32 # Function index for realloc
    # )
    # lowerer = CanonicalABI::Lowerer.new(memory, options)
    #
    # # Lower a string (returns ptr and length)
    # ptr, len = lowerer.lower_string("Hello")
    # ```
    class Lowerer
      def initialize(@memory : Bytes, @options : Options)
      end

      # Lower a string to memory
      # Returns (ptr, len) tuple
      def lower_string(value : String) : {UInt32, UInt32}
        bytes = case @options.encoding
                when Encoding::UTF8
                  value.to_slice
                when Encoding::UTF16
                  # TODO: Implement UTF-16 encoding
                  raise "UTF-16 encoding not yet implemented"
                when Encoding::CompactUTF16
                  # TODO: Implement compact UTF-16 encoding
                  raise "Compact UTF-16 encoding not yet implemented"
                else
                  raise "Unknown encoding: #{@options.encoding}"
                end

        # Allocate memory for string (requires realloc)
        ptr = allocate(bytes.size.to_u32, 1_u32)
        bytes.each_with_index do |byte, i|
          @memory[ptr + i] = byte
        end

        {ptr, bytes.size.to_u32}
      end

      # Lower a list to memory
      # Returns (ptr, len) tuple
      def lower_list(element_type : Binary::ComponentType, values : Array(JSON::Any)) : {UInt32, UInt32}
        element_size = CanonicalABI.size(element_type)
        element_align = CanonicalABI.alignment(element_type)
        total_size = values.size * element_size

        # Allocate memory for list
        ptr = allocate(total_size.to_u32, element_align.to_u32)

        offset = ptr
        values.each do |value|
          offset = CanonicalABI.align_to(offset.to_i32, element_align).to_u32
          lower_value(element_type, value, offset)
          offset += element_size
        end

        {ptr, values.size.to_u32}
      end

      # Lower a value of any component type to memory at offset
      def lower_value(type : Binary::ComponentType, value : JSON::Any, offset : UInt32) : Nil
        case type
        when Binary::PrimitiveType::Bool
          @memory[offset] = value.as_bool ? 1_u8 : 0_u8
        when Binary::PrimitiveType::U8
          @memory[offset] = value.as_i64.to_u8
        when Binary::PrimitiveType::S8
          @memory[offset] = value.as_i64.to_i8.unsafe_as(UInt8)
        when Binary::PrimitiveType::U16
          val = value.as_i64.to_u16
          @memory[offset] = (val & 0xFF).to_u8
          @memory[offset + 1] = ((val >> 8) & 0xFF).to_u8
        when Binary::PrimitiveType::S16
          val = value.as_i64.to_i16
          write_u16(offset, val.unsafe_as(UInt16))
        when Binary::PrimitiveType::U32
          write_u32(offset, value.as_i64.to_u32)
        when Binary::PrimitiveType::S32
          write_u32(offset, value.as_i64.to_i32.unsafe_as(UInt32))
        when Binary::PrimitiveType::U64
          write_u64(offset, value.as_i64.to_u64)
        when Binary::PrimitiveType::S64
          write_u64(offset, value.as_i64.to_i64.unsafe_as(UInt64))
        when Binary::PrimitiveType::F32
          write_f32(offset, value.as_f.to_f32)
        when Binary::PrimitiveType::F64
          write_f64(offset, value.as_f)
        when Binary::PrimitiveType::Char
          codepoint = value.as_s.char_at(0).ord
          write_u32(offset, codepoint.to_u32)
        when Binary::PrimitiveType::String
          ptr, len = lower_string(value.as_s)
          write_u32(offset, ptr)
          write_u32(offset + 4, len)
        when Binary::ListType
          ptr, len = lower_list(type.element_type, value.as_a)
          write_u32(offset, ptr)
          write_u32(offset + 4, len)
        when Binary::OwnType, Binary::BorrowType
          write_u32(offset, value.as_i64.to_u32)
        else
          raise "Unsupported type for lowering: #{type.class}"
        end
      end

      private def write_u16(offset : UInt32, value : UInt16) : Nil
        @memory[offset] = (value & 0xFF).to_u8
        @memory[offset + 1] = ((value >> 8) & 0xFF).to_u8
      end

      private def write_u32(offset : UInt32, value : UInt32) : Nil
        @memory[offset] = (value & 0xFF).to_u8
        @memory[offset + 1] = ((value >> 8) & 0xFF).to_u8
        @memory[offset + 2] = ((value >> 16) & 0xFF).to_u8
        @memory[offset + 3] = ((value >> 24) & 0xFF).to_u8
      end

      private def write_u64(offset : UInt32, value : UInt64) : Nil
        write_u32(offset, (value & 0xFFFFFFFF).to_u32)
        write_u32(offset + 4, ((value >> 32) & 0xFFFFFFFF).to_u32)
      end

      private def write_f32(offset : UInt32, value : Float32) : Nil
        bits = pointerof(value).as(UInt32*).value
        write_u32(offset, bits)
      end

      private def write_f64(offset : UInt32, value : Float64) : Nil
        bits = pointerof(value).as(UInt64*).value
        write_u64(offset, bits)
      end

      private def allocate(size : UInt32, align : UInt32) : UInt32
        realloc_func = @options.realloc
        raise "No realloc function available for allocation" unless realloc_func

        # Call realloc(original_ptr=0, original_size=0, alignment, new_size)
        # This would need to invoke the actual WASM realloc function
        # For now, raise an error as we need runtime integration
        raise "Realloc function invocation not yet implemented"
      end
    end
  end
end
