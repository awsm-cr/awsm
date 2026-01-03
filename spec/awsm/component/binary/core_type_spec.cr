require "../../../spec_helper"

describe "Awsm::Component::Binary::Parser - Core Type Section" do
  it "parses single core type" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Core Type section (ID=3)
      io.write_byte(0x03_u8) # Section ID

      # Section size: 1 (count) + 1 (type size) + 5 (type data)
      section_size = 7
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8) # 1 core type

      # Type data: function type (0x60) with one i32 param and one i32 result
      io.write_byte(0x05_u8)                        # Type size: 5 bytes
      io.write(Bytes[0x60, 0x01, 0x7f, 0x01, 0x7f]) # func (i32) -> i32
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.core_types.size.should eq(1)
    core_type = component.core_types[0]
    core_type.data.size.should eq(5)
    core_type.data[0].should eq(0x60)
  end

  it "parses multiple core types" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Core Type section
      io.write_byte(0x03_u8) # Section ID

      # Section size: 1 (count) + (1 + 3) + (1 + 2)
      section_size = 8
      io.write_byte(section_size.to_u8)

      io.write_byte(0x02_u8) # 2 core types

      # Type 0: function type
      io.write_byte(0x03_u8)            # Type size
      io.write(Bytes[0x60, 0x00, 0x00]) # func () -> ()

      # Type 1: function type
      io.write_byte(0x02_u8)      # Type size
      io.write(Bytes[0x60, 0x00]) # func ()
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.core_types.size.should eq(2)
    component.core_types[0].data.size.should eq(3)
    component.core_types[1].data.size.should eq(2)
  end

  it "parses empty core type data" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Core Type section
      io.write_byte(0x03_u8) # Section ID

      # Section size: 1 (count) + 1 (type size)
      section_size = 2
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8) # 1 core type
      io.write_byte(0x00_u8) # Type size: 0
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.core_types.size.should eq(1)
    component.core_types[0].data.size.should eq(0)
  end

  it "parses larger core type" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Core Type section
      io.write_byte(0x03_u8) # Section ID

      # Section size: 1 (count) + 1 (type size) + 8 (type data)
      section_size = 10
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8) # 1 core type

      # Larger type data
      io.write_byte(0x08_u8)                                          # Type size: 8 bytes
      io.write(Bytes[0x60, 0x03, 0x7f, 0x7f, 0x7f, 0x02, 0x7f, 0x7f]) # func (i32, i32, i32) -> (i32, i32)
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.core_types.size.should eq(1)
    component.core_types[0].data.size.should eq(8)
  end
end
