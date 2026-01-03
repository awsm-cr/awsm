require "../../../spec_helper"

describe "Awsm::Component::Binary::Parser - Start Section" do
  it "parses start with no arguments" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Start section (ID=9)
      io.write_byte(0x09_u8) # Section ID

      # Section size: 1 (func idx) + 1 (args count) + 1 (result count)
      section_size = 3
      io.write_byte(section_size.to_u8)

      io.write_byte(0x00_u8) # Function index 0
      io.write_byte(0x00_u8) # 0 arguments
      io.write_byte(0x00_u8) # 0 results
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.start.should_not be_nil
    start = component.start.not_nil!
    start.func_index.should eq(0)
    start.args.size.should eq(0)
  end

  it "parses start with arguments" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Start section
      io.write_byte(0x09_u8) # Section ID

      # Section size: 1 (func idx) + 1 (args count) + 2 (args) + 1 (result count)
      section_size = 5
      io.write_byte(section_size.to_u8)

      io.write_byte(0x02_u8) # Function index 2
      io.write_byte(0x02_u8) # 2 arguments
      io.write_byte(0x00_u8) # Argument 0: value index 0
      io.write_byte(0x01_u8) # Argument 1: value index 1
      io.write_byte(0x00_u8) # 0 results
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.start.should_not be_nil
    start = component.start.not_nil!
    start.func_index.should eq(2)
    start.args.size.should eq(2)
    start.args[0].should eq(0)
    start.args[1].should eq(1)
  end

  it "parses start with multiple arguments" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Start section
      io.write_byte(0x09_u8) # Section ID

      # Section size: 1 (func idx) + 1 (args count) + 4 (args) + 1 (result count)
      section_size = 7
      io.write_byte(section_size.to_u8)

      io.write_byte(0x05_u8) # Function index 5
      io.write_byte(0x04_u8) # 4 arguments
      io.write_byte(0x00_u8) # Argument 0
      io.write_byte(0x01_u8) # Argument 1
      io.write_byte(0x02_u8) # Argument 2
      io.write_byte(0x03_u8) # Argument 3
      io.write_byte(0x00_u8) # 0 results
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.start.should_not be_nil
    start = component.start.not_nil!
    start.func_index.should eq(5)
    start.args.size.should eq(4)
    start.args[0].should eq(0)
    start.args[1].should eq(1)
    start.args[2].should eq(2)
    start.args[3].should eq(3)
  end

  it "handles component without start section" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer
      # No sections
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.start.should be_nil
  end

  it "parses component with start and other sections" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Export section first
      io.write_byte(0x0b_u8) # Section ID
      section_size = 7
      io.write_byte(section_size.to_u8)
      io.write_byte(0x01_u8)            # 1 export
      io.write_byte(0x03_u8)            # Name length
      io.write(Bytes[0x72, 0x75, 0x6e]) # "run"
      io.write_byte(0x01_u8)            # Sort: func
      io.write_byte(0x00_u8)            # Index 0

      # Start section
      io.write_byte(0x09_u8) # Section ID
      section_size = 3
      io.write_byte(section_size.to_u8)
      io.write_byte(0x00_u8) # Function index 0
      io.write_byte(0x00_u8) # 0 arguments
      io.write_byte(0x00_u8) # 0 results
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    # Check export was parsed
    component.exports.size.should eq(1)
    component.exports[0].name.should eq("run")

    # Check start was parsed
    component.start.should_not be_nil
    start = component.start.not_nil!
    start.func_index.should eq(0)
    start.args.size.should eq(0)
  end
end
