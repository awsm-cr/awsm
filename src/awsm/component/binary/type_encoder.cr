require "./writer"
require "./type_decoder"

module Awsm::Component::Binary
  # Encoder for component value types to binary format.
  #
  # Encodes component type AST structures into their binary representation.
  # This is the inverse operation of `TypeDecoder`.
  #
  # ## Usage
  #
  # ```
  # io = IO::Memory.new
  # writer = ComponentWriter.new(io)
  # encoder = TypeEncoder.new(writer)
  #
  # # Encode a string type
  # encoder.encode_valtype(PrimitiveType::String)
  #
  # # Encode a record type
  # record = RecordType.new([
  #   RecordField.new("name", PrimitiveType::String),
  #   RecordField.new("age", PrimitiveType::U32),
  # ])
  # encoder.encode_valtype(record)
  # ```
  class TypeEncoder
    @writer : ComponentWriter

    def initialize(@writer : ComponentWriter)
    end

    # Encode a component value type
    def encode_valtype(type : ComponentType) : Nil
      case type
      # Primitive types
      when PrimitiveType
        encode_primitive(type)
        # Constructed types
      when RecordType
        encode_record(type)
      when VariantType
        encode_variant(type)
      when ListType
        encode_list(type)
      when TupleType
        encode_tuple(type)
      when FlagsType
        encode_flags(type)
      when EnumType
        encode_enum(type)
      when OptionType
        encode_option(type)
      when ResultType
        encode_result(type)
      when OwnType
        encode_own(type)
      when BorrowType
        encode_borrow(type)
      else
        raise "Unknown component type: #{type.class}"
      end
    end

    # Encode primitive types
    private def encode_primitive(type : PrimitiveType) : Nil
      opcode = case type
               when .bool?
                 ComponentValType::Bool
               when .s8?
                 ComponentValType::S8
               when .u8?
                 ComponentValType::U8
               when .s16?
                 ComponentValType::S16
               when .u16?
                 ComponentValType::U16
               when .s32?
                 ComponentValType::S32
               when .u32?
                 ComponentValType::U32
               when .s64?
                 ComponentValType::S64
               when .u64?
                 ComponentValType::U64
               when .f32?
                 ComponentValType::F32
               when .f64?
                 ComponentValType::F64
               when .char?
                 ComponentValType::Char
               when .string?
                 ComponentValType::String
               else
                 raise "Unknown primitive type: #{type}"
               end
      @writer.write_component_valtype_opcode(opcode)
    end

    # Encode a record type
    private def encode_record(type : RecordType) : Nil
      @writer.write_component_valtype_opcode(ComponentValType::Record)
      @writer.write_vector(type.fields) do |field|
        @writer.write_name(field.name)
        encode_valtype(field.type)
      end
    end

    # Encode a variant type
    private def encode_variant(type : VariantType) : Nil
      @writer.write_component_valtype_opcode(ComponentValType::Variant)
      @writer.write_vector(type.cases) do |variant_case|
        @writer.write_name(variant_case.name)
        # Variant cases can have optional types
        if case_type = variant_case.type
          @writer.write_byte(1_u8)
          encode_valtype(case_type)
        else
          @writer.write_byte(0_u8)
        end
      end
    end

    # Encode a list type
    private def encode_list(type : ListType) : Nil
      @writer.write_component_valtype_opcode(ComponentValType::List)
      encode_valtype(type.element_type)
    end

    # Encode a tuple type
    private def encode_tuple(type : TupleType) : Nil
      @writer.write_component_valtype_opcode(ComponentValType::Tuple)
      @writer.write_vector(type.types) do |tuple_type|
        encode_valtype(tuple_type)
      end
    end

    # Encode a flags type
    private def encode_flags(type : FlagsType) : Nil
      @writer.write_component_valtype_opcode(ComponentValType::Flags)
      @writer.write_vector(type.labels) do |label|
        @writer.write_name(label)
      end
    end

    # Encode an enum type
    private def encode_enum(type : EnumType) : Nil
      @writer.write_component_valtype_opcode(ComponentValType::Enum)
      @writer.write_vector(type.cases) do |enum_case|
        @writer.write_name(enum_case)
      end
    end

    # Encode an option type
    private def encode_option(type : OptionType) : Nil
      @writer.write_component_valtype_opcode(ComponentValType::Option)
      encode_valtype(type.some_type)
    end

    # Encode a result type
    private def encode_result(type : ResultType) : Nil
      @writer.write_component_valtype_opcode(ComponentValType::Result)
      encode_valtype(type.ok_type)
      encode_valtype(type.err_type)
    end

    # Encode an owned resource type
    private def encode_own(type : OwnType) : Nil
      @writer.write_component_valtype_opcode(ComponentValType::Own)
      @writer.write_u32(type.resource_idx)
    end

    # Encode a borrowed resource type
    private def encode_borrow(type : BorrowType) : Nil
      @writer.write_component_valtype_opcode(ComponentValType::Borrow)
      @writer.write_u32(type.resource_idx)
    end
  end
end
