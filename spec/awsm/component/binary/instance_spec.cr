require "../../../spec_helper"

describe "Awsm::Component::Binary::Parser - Instance Section" do
  describe "component instantiation" do
    it "parses component instantiation with no arguments" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Instance section (ID=5)
        io.write_byte(0x05_u8) # Section ID

        # Section size: 1 (count) + 1 (sort) + 1 (component idx) + 1 (args count)
        section_size = 4
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8) # 1 instance
        io.write_byte(0x00_u8) # Sort: instantiate component
        io.write_byte(0x00_u8) # Component index 0
        io.write_byte(0x00_u8) # 0 arguments
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.instances.size.should eq(1)
      instance = component.instances[0]
      instance.instantiation.should be_a(Awsm::Component::ComponentAST::ComponentInstantiation)

      comp_inst = instance.instantiation.as(Awsm::Component::ComponentAST::ComponentInstantiation)
      comp_inst.component_index.should eq(0)
      comp_inst.args.size.should eq(0)
    end

    it "parses component instantiation with arguments" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Instance section
        io.write_byte(0x05_u8) # Section ID

        # Section size: 1 (count) + 1 (sort) + 1 (component idx) + 1 (args count) +
        #               (1 name len + 3 name + 1 kind + 1 index)
        section_size = 10
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8)            # 1 instance
        io.write_byte(0x00_u8)            # Sort: instantiate component
        io.write_byte(0x02_u8)            # Component index 2
        io.write_byte(0x01_u8)            # 1 argument
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x6c, 0x6f, 0x67]) # Name: "log"
        io.write_byte(0x01_u8)            # Kind: func
        io.write_byte(0x00_u8)            # Index: 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.instances.size.should eq(1)
      comp_inst = component.instances[0].instantiation.as(Awsm::Component::ComponentAST::ComponentInstantiation)
      comp_inst.component_index.should eq(2)
      comp_inst.args.size.should eq(1)
      comp_inst.args[0].name.should eq("log")
      comp_inst.args[0].kind.should eq(0x01)
      comp_inst.args[0].index.should eq(0)
    end

    it "parses component instantiation with multiple arguments" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Instance section
        io.write_byte(0x05_u8) # Section ID

        # Section size: 1 (count) + 1 (sort) + 1 (component idx) + 1 (args count) +
        #               2 * (1 name len + 1 name + 1 kind + 1 index)
        section_size = 12
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8) # 1 instance
        io.write_byte(0x00_u8) # Sort: instantiate component
        io.write_byte(0x00_u8) # Component index 0
        io.write_byte(0x02_u8) # 2 arguments

        # Arg 0
        io.write_byte(0x01_u8) # Name length
        io.write_byte(0x78_u8) # Name: "x"
        io.write_byte(0x02_u8) # Kind: value
        io.write_byte(0x00_u8) # Index: 0

        # Arg 1
        io.write_byte(0x01_u8) # Name length
        io.write_byte(0x79_u8) # Name: "y"
        io.write_byte(0x02_u8) # Kind: value
        io.write_byte(0x01_u8) # Index: 1
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.instances.size.should eq(1)
      comp_inst = component.instances[0].instantiation.as(Awsm::Component::ComponentAST::ComponentInstantiation)
      comp_inst.args.size.should eq(2)
      comp_inst.args[0].name.should eq("x")
      comp_inst.args[0].index.should eq(0)
      comp_inst.args[1].name.should eq("y")
      comp_inst.args[1].index.should eq(1)
    end
  end

  describe "export instantiation" do
    it "parses export instantiation" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Instance section
        io.write_byte(0x05_u8) # Section ID

        # Section size: 1 (count) + 1 (sort) + 1 (exports count) +
        #               (1 name len + 3 name + 1 kind + 1 index)
        section_size = 9
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8)            # 1 instance
        io.write_byte(0x01_u8)            # Sort: instantiate from exports
        io.write_byte(0x01_u8)            # 1 export
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x61, 0x64, 0x64]) # Name: "add"
        io.write_byte(0x01_u8)            # Kind: func
        io.write_byte(0x00_u8)            # Index: 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.instances.size.should eq(1)
      instance = component.instances[0]
      instance.instantiation.should be_a(Awsm::Component::ComponentAST::ExportInstantiation)

      export_inst = instance.instantiation.as(Awsm::Component::ComponentAST::ExportInstantiation)
      export_inst.exports.size.should eq(1)
      export_inst.exports[0].name.should eq("add")
      export_inst.exports[0].kind.should eq(0x01)
      export_inst.exports[0].index.should eq(0)
    end

    it "parses export instantiation with multiple exports" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Instance section
        io.write_byte(0x05_u8) # Section ID

        # Section size: 1 (count) + 1 (sort) + 1 (exports count) +
        #               2 * (1 name len + 3 name + 1 kind + 1 index)
        section_size = 15
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8) # 1 instance
        io.write_byte(0x01_u8) # Sort: instantiate from exports
        io.write_byte(0x02_u8) # 2 exports

        # Export 0
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x61, 0x64, 0x64]) # Name: "add"
        io.write_byte(0x01_u8)            # Kind: func
        io.write_byte(0x00_u8)            # Index: 0

        # Export 1
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x73, 0x75, 0x62]) # Name: "sub"
        io.write_byte(0x01_u8)            # Kind: func
        io.write_byte(0x01_u8)            # Index: 1
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.instances.size.should eq(1)
      export_inst = component.instances[0].instantiation.as(Awsm::Component::ComponentAST::ExportInstantiation)
      export_inst.exports.size.should eq(2)
      export_inst.exports[0].name.should eq("add")
      export_inst.exports[0].index.should eq(0)
      export_inst.exports[1].name.should eq("sub")
      export_inst.exports[1].index.should eq(1)
    end
  end

  describe "multiple instances" do
    it "parses multiple instances of different types" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Instance section
        io.write_byte(0x05_u8) # Section ID

        # Section size: 1 (count) +
        #   (1 sort + 1 component idx + 1 args count) +  # instance 0: 3
        #   (1 sort + 1 exports count + 1+3+1+1)         # instance 1: 8
        section_size = 12
        io.write_byte(section_size.to_u8)

        io.write_byte(0x02_u8) # 2 instances

        # Instance 0: component instantiation
        io.write_byte(0x00_u8) # Sort: instantiate component
        io.write_byte(0x00_u8) # Component index 0
        io.write_byte(0x00_u8) # 0 arguments

        # Instance 1: export instantiation
        io.write_byte(0x01_u8)            # Sort: instantiate from exports
        io.write_byte(0x01_u8)            # 1 export
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x66, 0x6f, 0x6f]) # Name: "foo"
        io.write_byte(0x01_u8)            # Kind: func
        io.write_byte(0x00_u8)            # Index: 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.instances.size.should eq(2)

      # Instance 0
      component.instances[0].instantiation.should be_a(Awsm::Component::ComponentAST::ComponentInstantiation)
      comp_inst = component.instances[0].instantiation.as(Awsm::Component::ComponentAST::ComponentInstantiation)
      comp_inst.component_index.should eq(0)

      # Instance 1
      component.instances[1].instantiation.should be_a(Awsm::Component::ComponentAST::ExportInstantiation)
      export_inst = component.instances[1].instantiation.as(Awsm::Component::ComponentAST::ExportInstantiation)
      export_inst.exports[0].name.should eq("foo")
    end
  end
end
