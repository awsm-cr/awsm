require "../../spec_helper"

describe "Awsm::Component::CanonicalABI" do
  describe ".size" do
    it "calculates size of primitive types" do
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::Bool).should eq(1)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::U8).should eq(1)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::S8).should eq(1)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::U16).should eq(2)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::S16).should eq(2)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::U32).should eq(4)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::S32).should eq(4)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::U64).should eq(8)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::S64).should eq(8)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::F32).should eq(4)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::F64).should eq(8)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::Char).should eq(4)
      Awsm::Component::CanonicalABI.size(Awsm::Component::Binary::PrimitiveType::String).should eq(8)
    end

    it "calculates size of list type" do
      list = Awsm::Component::Binary::ListType.new(Awsm::Component::Binary::PrimitiveType::U32)
      Awsm::Component::CanonicalABI.size(list).should eq(8) # pointer + length
    end

    it "calculates size of simple record" do
      fields = [
        Awsm::Component::Binary::RecordField.new("x", Awsm::Component::Binary::PrimitiveType::U32),
        Awsm::Component::Binary::RecordField.new("y", Awsm::Component::Binary::PrimitiveType::U32),
      ]
      record = Awsm::Component::Binary::RecordType.new(fields)

      Awsm::Component::CanonicalABI.size(record).should eq(8) # 4 + 4
    end

    it "calculates size of record with alignment padding" do
      fields = [
        Awsm::Component::Binary::RecordField.new("a", Awsm::Component::Binary::PrimitiveType::U8),
        Awsm::Component::Binary::RecordField.new("b", Awsm::Component::Binary::PrimitiveType::U32),
      ]
      record = Awsm::Component::Binary::RecordType.new(fields)

      # u8 (1 byte) + 3 bytes padding + u32 (4 bytes) = 8 bytes
      Awsm::Component::CanonicalABI.size(record).should eq(8)
    end

    it "calculates size of tuple type" do
      types = [
        Awsm::Component::Binary::PrimitiveType::U32,
        Awsm::Component::Binary::PrimitiveType::U32,
      ] of Awsm::Component::Binary::ComponentType
      tuple = Awsm::Component::Binary::TupleType.new(types)

      Awsm::Component::CanonicalABI.size(tuple).should eq(8)
    end

    it "calculates size of flags type" do
      # 8 flags = 1 byte
      flags_8 = Awsm::Component::Binary::FlagsType.new(["a", "b", "c", "d", "e", "f", "g", "h"])
      Awsm::Component::CanonicalABI.size(flags_8).should eq(1)

      # 16 flags = 2 bytes
      flags_16 = Awsm::Component::Binary::FlagsType.new((1..16).map(&.to_s))
      Awsm::Component::CanonicalABI.size(flags_16).should eq(2)

      # 32 flags = 4 bytes
      flags_32 = Awsm::Component::Binary::FlagsType.new((1..32).map(&.to_s))
      Awsm::Component::CanonicalABI.size(flags_32).should eq(4)

      # 64 flags = 8 bytes (2 x u32)
      flags_64 = Awsm::Component::Binary::FlagsType.new((1..64).map(&.to_s))
      Awsm::Component::CanonicalABI.size(flags_64).should eq(8)
    end

    it "calculates size of enum type" do
      # Small enum (< 256 cases) = 1 byte
      enum_small = Awsm::Component::Binary::EnumType.new(["red", "green", "blue"])
      Awsm::Component::CanonicalABI.size(enum_small).should eq(1)

      # Medium enum (256-65536 cases) = 2 bytes
      enum_medium = Awsm::Component::Binary::EnumType.new((1..300).map(&.to_s))
      Awsm::Component::CanonicalABI.size(enum_medium).should eq(2)
    end

    it "calculates size of option type" do
      option = Awsm::Component::Binary::OptionType.new(Awsm::Component::Binary::PrimitiveType::U32)

      # 1 byte discriminant + 4 bytes payload = 5 bytes
      Awsm::Component::CanonicalABI.size(option).should eq(5)
    end

    it "calculates size of result type" do
      result = Awsm::Component::Binary::ResultType.new(
        Awsm::Component::Binary::PrimitiveType::U32,
        Awsm::Component::Binary::PrimitiveType::String
      )

      # Discriminant (1 byte) + max(4, 8) = 1 + 8 = 9 bytes
      Awsm::Component::CanonicalABI.size(result).should eq(9)
    end

    it "calculates size of variant type" do
      cases = [
        Awsm::Component::Binary::VariantCase.new("none", nil),
        Awsm::Component::Binary::VariantCase.new("some", Awsm::Component::Binary::PrimitiveType::U32),
      ]
      variant = Awsm::Component::Binary::VariantType.new(cases)

      # Discriminant (1 byte) + largest case (4 bytes) = 5 bytes
      Awsm::Component::CanonicalABI.size(variant).should eq(5)
    end

    it "calculates size of resource handle" do
      own = Awsm::Component::Binary::OwnType.new(0_u32)
      borrow = Awsm::Component::Binary::BorrowType.new(0_u32)

      Awsm::Component::CanonicalABI.size(own).should eq(4)
      Awsm::Component::CanonicalABI.size(borrow).should eq(4)
    end
  end

  describe ".alignment" do
    it "calculates alignment of primitive types" do
      Awsm::Component::CanonicalABI.alignment(Awsm::Component::Binary::PrimitiveType::Bool).should eq(1)
      Awsm::Component::CanonicalABI.alignment(Awsm::Component::Binary::PrimitiveType::U8).should eq(1)
      Awsm::Component::CanonicalABI.alignment(Awsm::Component::Binary::PrimitiveType::U16).should eq(2)
      Awsm::Component::CanonicalABI.alignment(Awsm::Component::Binary::PrimitiveType::U32).should eq(4)
      Awsm::Component::CanonicalABI.alignment(Awsm::Component::Binary::PrimitiveType::U64).should eq(8)
      Awsm::Component::CanonicalABI.alignment(Awsm::Component::Binary::PrimitiveType::F32).should eq(4)
      Awsm::Component::CanonicalABI.alignment(Awsm::Component::Binary::PrimitiveType::F64).should eq(8)
    end

    it "calculates alignment of record type" do
      fields = [
        Awsm::Component::Binary::RecordField.new("a", Awsm::Component::Binary::PrimitiveType::U8),
        Awsm::Component::Binary::RecordField.new("b", Awsm::Component::Binary::PrimitiveType::U64),
      ]
      record = Awsm::Component::Binary::RecordType.new(fields)

      # Alignment is the max field alignment (8 for u64)
      Awsm::Component::CanonicalABI.alignment(record).should eq(8)
    end

    it "calculates alignment of tuple type" do
      types = [
        Awsm::Component::Binary::PrimitiveType::U8,
        Awsm::Component::Binary::PrimitiveType::U32,
      ] of Awsm::Component::Binary::ComponentType
      tuple = Awsm::Component::Binary::TupleType.new(types)

      # Alignment is the max element alignment (4 for u32)
      Awsm::Component::CanonicalABI.alignment(tuple).should eq(4)
    end

    it "calculates alignment of flags type" do
      flags_8 = Awsm::Component::Binary::FlagsType.new((1..8).map(&.to_s))
      Awsm::Component::CanonicalABI.alignment(flags_8).should eq(1)

      flags_16 = Awsm::Component::Binary::FlagsType.new((1..16).map(&.to_s))
      Awsm::Component::CanonicalABI.alignment(flags_16).should eq(2)

      flags_32 = Awsm::Component::Binary::FlagsType.new((1..32).map(&.to_s))
      Awsm::Component::CanonicalABI.alignment(flags_32).should eq(4)
    end

    it "calculates alignment of enum type" do
      enum_type = Awsm::Component::Binary::EnumType.new(["a", "b", "c"])
      Awsm::Component::CanonicalABI.alignment(enum_type).should eq(4)
    end
  end

  describe "Options" do
    it "creates options with defaults" do
      options = Awsm::Component::CanonicalABI::Options.new

      options.encoding.should eq(Awsm::Component::CanonicalABI::Encoding::UTF8)
      options.memory.should be_nil
      options.realloc.should be_nil
      options.post_return.should be_nil
    end

    it "creates options with custom values" do
      options = Awsm::Component::CanonicalABI::Options.new(
        encoding: Awsm::Component::CanonicalABI::Encoding::UTF16,
        memory: 0_u32,
        realloc: 1_u32,
        post_return: 2_u32
      )

      options.encoding.should eq(Awsm::Component::CanonicalABI::Encoding::UTF16)
      options.memory.should eq(0)
      options.realloc.should eq(1)
      options.post_return.should eq(2)
    end
  end
end
