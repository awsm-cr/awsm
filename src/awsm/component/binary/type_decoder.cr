require "./reader"

module Awsm::Component::Binary
  # Decoder for component value types from binary format.
  #
  # Decodes component types from their binary representation into AST structures.
  # Component types include primitives, compound types (records, variants), and
  # parameterized types (lists, options, results).
  #
  # ## Type Encoding
  #
  # Each type starts with a single-byte opcode (from `ComponentValType`),
  # followed by type-specific data:
  #
  # - **Primitives**: Just the opcode (e.g., `0x7f` for bool)
  # - **Records**: Opcode + vector of (name, type) pairs
  # - **Variants**: Opcode + vector of (name, optional type) pairs
  # - **Lists**: Opcode + element type
  # - **Options**: Opcode + some type
  # - **Results**: Opcode + ok type + error type
  #
  # ## Usage
  #
  # ```
  # reader = ComponentReader.new(bytes)
  # decoder = TypeDecoder.new(reader)
  # type = decoder.decode_valtype
  # ```
  class TypeDecoder
    @reader : ComponentReader

    def initialize(@reader : ComponentReader)
    end

    # Decode a component value type
    def decode_valtype : ComponentType
      opcode_byte = @reader.read_byte
      opcode = ComponentValType.from_value(opcode_byte)

      case opcode
      # Primitive types
      when .bool?
        PrimitiveType::Bool
      when .s8?
        PrimitiveType::S8
      when .u8?
        PrimitiveType::U8
      when .s16?
        PrimitiveType::S16
      when .u16?
        PrimitiveType::U16
      when .s32?
        PrimitiveType::S32
      when .u32?
        PrimitiveType::U32
      when .s64?
        PrimitiveType::S64
      when .u64?
        PrimitiveType::U64
      when .f32?
        PrimitiveType::F32
      when .f64?
        PrimitiveType::F64
      when .char?
        PrimitiveType::Char
      when .string?
        PrimitiveType::String
        # Constructed types
      when .record?
        decode_record
      when .variant?
        decode_variant
      when .list?
        decode_list
      when .tuple?
        decode_tuple
      when .flags?
        decode_flags
      when .enum?
        decode_enum
      when .option?
        decode_option
      when .result?
        decode_result
      when .own?
        decode_own
      when .borrow?
        decode_borrow
      else
        raise ComponentError.new("Unsupported component value type: 0x#{opcode_byte.to_s(16)}")
      end
    end

    # Decode a record type
    private def decode_record : RecordType
      fields = @reader.read_vec do
        name = @reader.read_name
        field_type = decode_valtype
        RecordField.new(name, field_type)
      end
      RecordType.new(fields)
    end

    # Decode a variant type
    private def decode_variant : VariantType
      cases = @reader.read_vec do
        name = @reader.read_name
        # Variant cases can have optional types
        has_type = @reader.read_byte
        case_type = has_type == 1 ? decode_valtype : nil
        VariantCase.new(name, case_type)
      end
      VariantType.new(cases)
    end

    # Decode a list type
    private def decode_list : ListType
      element_type = decode_valtype
      ListType.new(element_type)
    end

    # Decode a tuple type
    private def decode_tuple : TupleType
      types = @reader.read_vec do
        decode_valtype
      end
      TupleType.new(types)
    end

    # Decode a flags type
    private def decode_flags : FlagsType
      labels = @reader.read_vec do
        @reader.read_name
      end
      FlagsType.new(labels)
    end

    # Decode an enum type
    private def decode_enum : EnumType
      cases = @reader.read_vec do
        @reader.read_name
      end
      EnumType.new(cases)
    end

    # Decode an option type
    private def decode_option : OptionType
      some_type = decode_valtype
      OptionType.new(some_type)
    end

    # Decode a result type
    private def decode_result : ResultType
      ok_type = decode_valtype
      err_type = decode_valtype
      ResultType.new(ok_type, err_type)
    end

    # Decode an owned resource type
    private def decode_own : OwnType
      resource_idx = @reader.read_u32
      OwnType.new(resource_idx)
    end

    # Decode a borrowed resource type
    private def decode_borrow : BorrowType
      resource_idx = @reader.read_u32
      BorrowType.new(resource_idx)
    end
  end

  # Component type hierarchy
  alias ComponentType = PrimitiveType | RecordType | VariantType | ListType | TupleType | FlagsType | EnumType | OptionType | ResultType | OwnType | BorrowType

  # Primitive types
  enum PrimitiveType
    Bool
    S8
    U8
    S16
    U16
    S32
    U32
    S64
    U64
    F32
    F64
    Char
    String
  end

  # Record type
  class RecordType
    property fields : Array(RecordField)

    def initialize(@fields : Array(RecordField))
    end
  end

  # Record field
  class RecordField
    property name : String
    property type : ComponentType

    def initialize(@name : String, @type : ComponentType)
    end
  end

  # Variant type
  class VariantType
    property cases : Array(VariantCase)

    def initialize(@cases : Array(VariantCase))
    end
  end

  # Variant case
  class VariantCase
    property name : String
    property type : ComponentType?

    def initialize(@name : String, @type : ComponentType? = nil)
    end
  end

  # List type
  class ListType
    property element_type : ComponentType

    def initialize(@element_type : ComponentType)
    end
  end

  # Tuple type
  class TupleType
    property types : Array(ComponentType)

    def initialize(@types : Array(ComponentType))
    end
  end

  # Flags type
  class FlagsType
    property labels : Array(String)

    def initialize(@labels : Array(String))
    end
  end

  # Enum type
  class EnumType
    property cases : Array(String)

    def initialize(@cases : Array(String))
    end
  end

  # Option type
  class OptionType
    property some_type : ComponentType

    def initialize(@some_type : ComponentType)
    end
  end

  # Result type
  class ResultType
    property ok_type : ComponentType
    property err_type : ComponentType

    def initialize(@ok_type : ComponentType, @err_type : ComponentType)
    end
  end

  # Owned resource type
  class OwnType
    property resource_idx : UInt32

    def initialize(@resource_idx : UInt32)
    end
  end

  # Borrowed resource type
  class BorrowType
    property resource_idx : UInt32

    def initialize(@resource_idx : UInt32)
    end
  end
end
