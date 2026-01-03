require "../../../spec_helper"

describe Awsm::Component::Binary::TypeDecoder do
  describe "primitive types" do
    it "decodes bool" do
      bytes = Bytes[0x7f] # Bool opcode
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should eq(Awsm::Component::Binary::PrimitiveType::Bool)
    end

    it "decodes s8" do
      bytes = Bytes[0x7e]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should eq(Awsm::Component::Binary::PrimitiveType::S8)
    end

    it "decodes u32" do
      bytes = Bytes[0x79]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should eq(Awsm::Component::Binary::PrimitiveType::U32)
    end

    it "decodes string" do
      bytes = Bytes[0x73]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should eq(Awsm::Component::Binary::PrimitiveType::String)
    end
  end

  describe "list types" do
    it "decodes list<u8>" do
      bytes = Bytes[
        0x70, # List opcode
        0x7d, # U8 opcode
      ]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should be_a(Awsm::Component::Binary::ListType)
      list_type = type.as(Awsm::Component::Binary::ListType)
      list_type.element_type.should eq(Awsm::Component::Binary::PrimitiveType::U8)
    end

    it "decodes nested list<list<u32>>" do
      bytes = Bytes[
        0x70, # List opcode
        0x70, # List opcode (nested)
        0x79, # U32 opcode
      ]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should be_a(Awsm::Component::Binary::ListType)
      outer_list = type.as(Awsm::Component::Binary::ListType)
      outer_list.element_type.should be_a(Awsm::Component::Binary::ListType)
      inner_list = outer_list.element_type.as(Awsm::Component::Binary::ListType)
      inner_list.element_type.should eq(Awsm::Component::Binary::PrimitiveType::U32)
    end
  end

  describe "option types" do
    it "decodes option<u32>" do
      bytes = Bytes[
        0x6b, # Option opcode
        0x79, # U32 opcode
      ]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should be_a(Awsm::Component::Binary::OptionType)
      option_type = type.as(Awsm::Component::Binary::OptionType)
      option_type.some_type.should eq(Awsm::Component::Binary::PrimitiveType::U32)
    end
  end

  describe "result types" do
    it "decodes result<u32, string>" do
      bytes = Bytes[
        0x6a, # Result opcode
        0x79, # U32 opcode (ok type)
        0x73, # String opcode (err type)
      ]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should be_a(Awsm::Component::Binary::ResultType)
      result_type = type.as(Awsm::Component::Binary::ResultType)
      result_type.ok_type.should eq(Awsm::Component::Binary::PrimitiveType::U32)
      result_type.err_type.should eq(Awsm::Component::Binary::PrimitiveType::String)
    end
  end

  describe "tuple types" do
    it "decodes tuple<u32, string>" do
      bytes = Bytes[
        0x6f, # Tuple opcode
        0x02, # 2 elements
        0x79, # U32 opcode
        0x73, # String opcode
      ]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should be_a(Awsm::Component::Binary::TupleType)
      tuple_type = type.as(Awsm::Component::Binary::TupleType)
      tuple_type.types.size.should eq(2)
      tuple_type.types[0].should eq(Awsm::Component::Binary::PrimitiveType::U32)
      tuple_type.types[1].should eq(Awsm::Component::Binary::PrimitiveType::String)
    end
  end

  describe "enum types" do
    it "decodes enum with cases" do
      bytes = Bytes[
        0x6d,             # Enum opcode
        0x02,             # 2 cases
        0x03,             # Case name length
        0x66, 0x6f, 0x6f, # "foo"
        0x03,             # Case name length
        0x62, 0x61, 0x72, # "bar"
      ]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should be_a(Awsm::Component::Binary::EnumType)
      enum_type = type.as(Awsm::Component::Binary::EnumType)
      enum_type.cases.size.should eq(2)
      enum_type.cases[0].should eq("foo")
      enum_type.cases[1].should eq("bar")
    end
  end

  describe "flags types" do
    it "decodes flags with labels" do
      bytes = Bytes[
        0x6e,                         # Flags opcode
        0x02,                         # 2 labels
        0x04,                         # Label name length
        0x72, 0x65, 0x61, 0x64,       # "read"
        0x05,                         # Label name length
        0x77, 0x72, 0x69, 0x74, 0x65, # "write"
      ]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should be_a(Awsm::Component::Binary::FlagsType)
      flags_type = type.as(Awsm::Component::Binary::FlagsType)
      flags_type.labels.size.should eq(2)
      flags_type.labels[0].should eq("read")
      flags_type.labels[1].should eq("write")
    end
  end

  describe "record types" do
    it "decodes record with fields" do
      bytes = Bytes[
        0x72, # Record opcode
        0x02, # 2 fields
        0x01, # Field name length
        0x78, # "x"
        0x79, # U32 opcode
        0x01, # Field name length
        0x79, # "y"
        0x79, # U32 opcode
      ]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should be_a(Awsm::Component::Binary::RecordType)
      record_type = type.as(Awsm::Component::Binary::RecordType)
      record_type.fields.size.should eq(2)
      record_type.fields[0].name.should eq("x")
      record_type.fields[0].type.should eq(Awsm::Component::Binary::PrimitiveType::U32)
      record_type.fields[1].name.should eq("y")
      record_type.fields[1].type.should eq(Awsm::Component::Binary::PrimitiveType::U32)
    end
  end

  describe "resource types" do
    it "decodes own<resource>" do
      bytes = Bytes[
        0x69, # Own opcode
        0x05, # Resource index 5
      ]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should be_a(Awsm::Component::Binary::OwnType)
      own_type = type.as(Awsm::Component::Binary::OwnType)
      own_type.resource_idx.should eq(5)
    end

    it "decodes borrow<resource>" do
      bytes = Bytes[
        0x68, # Borrow opcode
        0x03, # Resource index 3
      ]
      reader = Awsm::Component::Binary::ComponentReader.new(bytes)
      decoder = Awsm::Component::Binary::TypeDecoder.new(reader)

      type = decoder.decode_valtype
      type.should be_a(Awsm::Component::Binary::BorrowType)
      borrow_type = type.as(Awsm::Component::Binary::BorrowType)
      borrow_type.resource_idx.should eq(3)
    end
  end
end
