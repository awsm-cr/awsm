require "../../../spec_helper"

describe "Awsm::Component::Binary::Parser - Core Instance Section" do
  it "parses core instance with no arguments" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Core Instance section (ID=2)
      io.write_byte(0x02_u8) # Section ID

      # Section size: 1 (count) + 1 (module idx) + 1 (args count)
      section_size = 3
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8) # 1 core instance
      io.write_byte(0x00_u8) # Module index 0
      io.write_byte(0x00_u8) # 0 arguments
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.core_instances.size.should eq(1)
    core_instance = component.core_instances[0]
    core_instance.module_index.should eq(0)
    core_instance.args.size.should eq(0)
  end

  it "parses core instance with arguments" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Core Instance section
      io.write_byte(0x02_u8) # Section ID

      # Section size: 1 (count) + 1 (module idx) + 1 (args count) +
      #               (1 name len + 6 name + 1 kind + 1 index)
      section_size = 12
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8)                              # 1 core instance
      io.write_byte(0x00_u8)                              # Module index 0
      io.write_byte(0x01_u8)                              # 1 argument
      io.write_byte(0x06_u8)                              # Name length
      io.write(Bytes[0x6d, 0x65, 0x6d, 0x6f, 0x72, 0x79]) # Name: "memory"
      io.write_byte(0x02_u8)                              # Kind: memory
      io.write_byte(0x00_u8)                              # Index: 0
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.core_instances.size.should eq(1)
    core_instance = component.core_instances[0]
    core_instance.module_index.should eq(0)
    core_instance.args.size.should eq(1)
    core_instance.args[0].name.should eq("memory")
    core_instance.args[0].kind.should eq(0x02)
    core_instance.args[0].index.should eq(0)
  end

  it "parses core instance with multiple arguments" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Core Instance section
      io.write_byte(0x02_u8) # Section ID

      # Section size: 1 (count) + 1 (module idx) + 1 (args count) +
      #               2 * (1 name len + 1 name + 1 kind + 1 index)
      section_size = 11
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8) # 1 core instance
      io.write_byte(0x01_u8) # Module index 1
      io.write_byte(0x02_u8) # 2 arguments

      # Arg 0
      io.write_byte(0x01_u8) # Name length
      io.write_byte(0x66_u8) # Name: "f"
      io.write_byte(0x00_u8) # Kind: func
      io.write_byte(0x00_u8) # Index: 0

      # Arg 1
      io.write_byte(0x01_u8) # Name length
      io.write_byte(0x67_u8) # Name: "g"
      io.write_byte(0x00_u8) # Kind: func
      io.write_byte(0x01_u8) # Index: 1
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.core_instances.size.should eq(1)
    core_instance = component.core_instances[0]
    core_instance.module_index.should eq(1)
    core_instance.args.size.should eq(2)
    core_instance.args[0].name.should eq("f")
    core_instance.args[0].kind.should eq(0x00)
    core_instance.args[0].index.should eq(0)
    core_instance.args[1].name.should eq("g")
    core_instance.args[1].kind.should eq(0x00)
    core_instance.args[1].index.should eq(1)
  end

  it "parses multiple core instances" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Core Instance section
      io.write_byte(0x02_u8) # Section ID

      # Section size: 1 (count) + 2 (instance 0) + 2 (instance 1)
      section_size = 5
      io.write_byte(section_size.to_u8)

      io.write_byte(0x02_u8) # 2 core instances

      # Instance 0
      io.write_byte(0x00_u8) # Module index 0
      io.write_byte(0x00_u8) # 0 arguments

      # Instance 1
      io.write_byte(0x01_u8) # Module index 1
      io.write_byte(0x00_u8) # 0 arguments
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.core_instances.size.should eq(2)
    component.core_instances[0].module_index.should eq(0)
    component.core_instances[1].module_index.should eq(1)
  end

  it "parses core instance with various argument kinds" do
    bytes = IO::Memory.new.tap do |io|
      # Component preamble
      io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
      io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
      io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

      # Core Instance section
      io.write_byte(0x02_u8) # Section ID

      # Section size: 1 (count) + 1 (module idx) + 1 (args count) +
      #               3 * (1 name len + 1 name + 1 kind + 1 index)
      section_size = 15
      io.write_byte(section_size.to_u8)

      io.write_byte(0x01_u8) # 1 core instance
      io.write_byte(0x00_u8) # Module index 0
      io.write_byte(0x03_u8) # 3 arguments

      # Arg 0: func
      io.write_byte(0x01_u8) # Name length
      io.write_byte(0x66_u8) # Name: "f"
      io.write_byte(0x00_u8) # Kind: func (0x00)
      io.write_byte(0x00_u8) # Index: 0

      # Arg 1: table
      io.write_byte(0x01_u8) # Name length
      io.write_byte(0x74_u8) # Name: "t"
      io.write_byte(0x01_u8) # Kind: table (0x01)
      io.write_byte(0x00_u8) # Index: 0

      # Arg 2: memory
      io.write_byte(0x01_u8) # Name length
      io.write_byte(0x6d_u8) # Name: "m"
      io.write_byte(0x02_u8) # Kind: memory (0x02)
      io.write_byte(0x00_u8) # Index: 0
    end.to_slice

    parser = Awsm::Component::Binary::Parser.new(bytes)
    component = parser.parse

    component.core_instances.size.should eq(1)
    core_instance = component.core_instances[0]
    core_instance.args.size.should eq(3)
    core_instance.args[0].kind.should eq(0x00) # func
    core_instance.args[1].kind.should eq(0x01) # table
    core_instance.args[2].kind.should eq(0x02) # memory
  end
end
