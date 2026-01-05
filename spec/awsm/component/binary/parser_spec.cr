require "../../../spec_helper"

describe Awsm::Component::Binary::Parser do
  describe "component detection" do
    it "validates component preamble" do
      # Create a minimal component binary
      # Magic: 0x00 0x61 0x73 0x6D
      # Version: 0x0d 0x00 0x00 0x00
      # Layer: 0x01 0x00 0x00 0x00
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D, # Magic
        0x0d, 0x00, 0x00, 0x00, # Version (0x0d = component pre-standard)
        0x01, 0x00, 0x00, 0x00, # Layer (0x01 = component)
      ]

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.should_not be_nil
    end

    it "rejects incorrect magic bytes" do
      bytes = Bytes[
        0xFF, 0xFF, 0xFF, 0xFF, # Wrong magic
        0x0d, 0x00, 0x00, 0x00,
        0x01, 0x00, 0x00, 0x00,
      ]

      parser = Awsm::Component::Binary::Parser.new(bytes)

      expect_raises(Awsm::Error::InvalidMagic) do
        parser.parse
      end
    end

    it "rejects incorrect version" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D, # Magic
        0x01, 0x00, 0x00, 0x00, # Wrong version (core WASM version)
        0x01, 0x00, 0x00, 0x00,
      ]

      parser = Awsm::Component::Binary::Parser.new(bytes)

      expect_raises(Awsm::Component::Binary::ComponentError, /Unsupported component version/) do
        parser.parse
      end
    end

    it "rejects incorrect layer (core module instead of component)" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D, # Magic
        0x0d, 0x00, 0x00, 0x00, # Component version
        0x00, 0x00, 0x00, 0x00, # Layer 0 (core module, not component)
      ]

      parser = Awsm::Component::Binary::Parser.new(bytes)

      expect_raises(Awsm::Component::Binary::ComponentError, /Expected component layer/) do
        parser.parse
      end
    end
  end

  describe "section parsing" do
    it "parses empty component" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D, # Magic
        0x0d, 0x00, 0x00, 0x00, # Version
        0x01, 0x00, 0x00, 0x00, # Layer
      # No sections
      ]

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.core_modules.size.should eq(0)
      component.imports.size.should eq(0)
      component.exports.size.should eq(0)
    end

    it "parses component with custom section" do
      bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D, # Magic
        0x0d, 0x00, 0x00, 0x00, # Version
        0x01, 0x00, 0x00, 0x00, # Layer
        # Custom section (ID=0)
        0x00,                   # Section ID
        0x09,                   # Section size (9 bytes, LEB128)
        0x04,                   # Name length
        0x74, 0x65, 0x73, 0x74, # "test"
        0x00, 0x00, 0x00, 0x00, # Custom data
      ]

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      # Custom sections are ignored, so component should be empty
      component.should_not be_nil
    end

    it "parses component with core module section" do
      # Create a minimal core WASM module
      core_module = Bytes[
        0x00, 0x61, 0x73, 0x6D, # Magic
        0x01, 0x00, 0x00, 0x00, # Version
      ]

      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Core module section (ID=1)
        io.write_byte(0x01_u8) # Section ID

        # Section size = 1 byte (module size as LEB128) + module size
        section_size = 1 + core_module.size
        io.write_byte(section_size.to_u8) # Section size (LEB128, single byte for small values)

        # Module size (as LEB128, single byte for small values)
        io.write_byte(core_module.size.to_u8)

        # Core module binary
        io.write(core_module)
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.core_modules.size.should eq(1)
      component.core_modules[0].size.should eq(core_module.size)
    end
  end

  describe "component section IDs" do
    it "recognizes all section IDs" do
      Awsm::Component::Binary::ComponentSectionId::Custom.value.should eq(0)
      Awsm::Component::Binary::ComponentSectionId::CoreModule.value.should eq(1)
      Awsm::Component::Binary::ComponentSectionId::CoreInstance.value.should eq(2)
      Awsm::Component::Binary::ComponentSectionId::CoreType.value.should eq(3)
      Awsm::Component::Binary::ComponentSectionId::Component.value.should eq(4)
      Awsm::Component::Binary::ComponentSectionId::Instance.value.should eq(5)
      Awsm::Component::Binary::ComponentSectionId::Alias.value.should eq(6)
      Awsm::Component::Binary::ComponentSectionId::Type.value.should eq(7)
      Awsm::Component::Binary::ComponentSectionId::Canonical.value.should eq(8)
      Awsm::Component::Binary::ComponentSectionId::Start.value.should eq(9)
      Awsm::Component::Binary::ComponentSectionId::Import.value.should eq(10)
      Awsm::Component::Binary::ComponentSectionId::Export.value.should eq(11)
      Awsm::Component::Binary::ComponentSectionId::Value.value.should eq(12)
    end
  end

  describe "component value types" do
    it "has correct opcodes for primitive types" do
      Awsm::Component::Binary::ComponentValType::Bool.value.should eq(0x7f)
      Awsm::Component::Binary::ComponentValType::S8.value.should eq(0x7e)
      Awsm::Component::Binary::ComponentValType::U8.value.should eq(0x7d)
      Awsm::Component::Binary::ComponentValType::S16.value.should eq(0x7c)
      Awsm::Component::Binary::ComponentValType::U16.value.should eq(0x7b)
      Awsm::Component::Binary::ComponentValType::S32.value.should eq(0x7a)
      Awsm::Component::Binary::ComponentValType::U32.value.should eq(0x79)
      Awsm::Component::Binary::ComponentValType::S64.value.should eq(0x78)
      Awsm::Component::Binary::ComponentValType::U64.value.should eq(0x77)
      Awsm::Component::Binary::ComponentValType::F32.value.should eq(0x76)
      Awsm::Component::Binary::ComponentValType::F64.value.should eq(0x75)
      Awsm::Component::Binary::ComponentValType::Char.value.should eq(0x74)
      Awsm::Component::Binary::ComponentValType::String.value.should eq(0x73)
    end

    it "has correct opcodes for constructed types" do
      Awsm::Component::Binary::ComponentValType::Record.value.should eq(0x72)
      Awsm::Component::Binary::ComponentValType::Variant.value.should eq(0x71)
      Awsm::Component::Binary::ComponentValType::List.value.should eq(0x70)
      Awsm::Component::Binary::ComponentValType::Tuple.value.should eq(0x6f)
      Awsm::Component::Binary::ComponentValType::Flags.value.should eq(0x6e)
      Awsm::Component::Binary::ComponentValType::Enum.value.should eq(0x6d)
      Awsm::Component::Binary::ComponentValType::Option.value.should eq(0x6b)
      Awsm::Component::Binary::ComponentValType::Result.value.should eq(0x6a)
    end
  end
end
