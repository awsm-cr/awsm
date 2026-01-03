require "../../../spec_helper"

describe "Awsm::Component::Binary::Parser - Component Section" do
  it "parses single nested component" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Component section (ID=4)
      io.write_byte(0x04_u8) # Section ID

      # Section size: 1 (count) + 1 (component size) + 12 (nested component)
      section_size = 14
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8) # 1 nested component

      # Nested component (minimal valid component)
      io.write_byte(0x0c_u8)                  # Component size: 12 bytes
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.components.size.should eq(1)
    nested = component.components[0]
    nested.should be_a(Awsm::Component::ComponentAST::Component)
  end

  it "parses multiple nested components" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Component section
      io.write_byte(0x04_u8) # Section ID

      # Section size: 1 (count) + (1 + 12) + (1 + 12)
      section_size = 27
      io.write_byte(section_size.to_u8)

      io.write_byte(0x02_u8) # 2 nested components

      # Nested component 0
      io.write_byte(0x0c_u8)                  # Component size: 12 bytes
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Nested component 1
      io.write_byte(0x0c_u8)                  # Component size: 12 bytes
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.components.size.should eq(2)
    component.components[0].should be_a(Awsm::Component::ComponentAST::Component)
    component.components[1].should be_a(Awsm::Component::ComponentAST::Component)
  end

  it "parses nested component with sections" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Component section
      io.write_byte(0x04_u8) # Section ID

      # Nested component with export section
      # Section size: 1 (count) + 1 (component size) + (12 preamble + 9 export section)
      section_size = 23
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8) # 1 nested component

      # Nested component size: 12 (preamble) + 9 (export section)
      io.write_byte(0x15_u8)                  # Component size: 21 bytes
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Export section in nested component
      io.write_byte(0x0b_u8)            # Section ID: export
      io.write_byte(0x07_u8)            # Section size: 7
      io.write_byte(0x01_u8)            # 1 export
      io.write_byte(0x03_u8)            # Name length
      io.write(Bytes[0x66, 0x6f, 0x6f]) # Name: "foo"
      io.write_byte(0x01_u8)            # Sort: func
      io.write_byte(0x00_u8)            # Index: 0
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.components.size.should eq(1)
    nested = component.components[0]
    nested.exports.size.should eq(1)
    nested.exports[0].name.should eq("foo")
  end
end
