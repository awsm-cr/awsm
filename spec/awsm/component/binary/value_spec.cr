require "../../../spec_helper"

describe "Awsm::Component::Binary::Parser - Value Section" do
  it "parses single value" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Value section (ID=12 / 0x0c)
      io.write_byte(0x0c_u8) # Section ID

      # Section size: 1 (count) + 1 (type idx) + 1 (value size) + 4 (value data)
      section_size = 7
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8) # 1 value

      # Value: type index + encoded value
      io.write_byte(0x00_u8)                  # Type index 0
      io.write_byte(0x04_u8)                  # Value size
      io.write(Bytes[0x01, 0x02, 0x03, 0x04]) # Value data
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.values.size.should eq(1)
    value = component.values[0]
    value.type_index.should eq(0)
    value.data.size.should eq(4)
  end

  it "parses multiple values" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Value section
      io.write_byte(0x0c_u8) # Section ID

      # Section size: 1 (count) + (1 + 1 + 2) + (1 + 1 + 3)
      section_size = 10
      io.write_byte(section_size.to_u8)

      io.write_byte(0x02_u8) # 2 values

      # Value 0
      io.write_byte(0x00_u8)      # Type index 0
      io.write_byte(0x02_u8)      # Value size
      io.write(Bytes[0xaa, 0xbb]) # Value data

      # Value 1
      io.write_byte(0x01_u8)            # Type index 1
      io.write_byte(0x03_u8)            # Value size
      io.write(Bytes[0xcc, 0xdd, 0xee]) # Value data
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.values.size.should eq(2)
    component.values[0].type_index.should eq(0)
    component.values[0].data.size.should eq(2)
    component.values[1].type_index.should eq(1)
    component.values[1].data.size.should eq(3)
  end

  it "parses empty value data" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Value section
      io.write_byte(0x0c_u8) # Section ID

      # Section size: 1 (count) + 1 (type idx) + 1 (value size)
      section_size = 3
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8) # 1 value
      io.write_byte(0x00_u8) # Type index 0
      io.write_byte(0x00_u8) # Value size: 0
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.values.size.should eq(1)
    component.values[0].type_index.should eq(0)
    component.values[0].data.size.should eq(0)
  end
end
