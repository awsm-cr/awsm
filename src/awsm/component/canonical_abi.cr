require "./component_ast"
require "./binary/type_decoder"

module Awsm::Component
  # Canonical ABI implementation for Component Model
  #
  # Handles lifting (core -> component) and lowering (component -> core) of values
  # according to the Canonical ABI specification.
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
  end
end
