require "../../../spec_helper"

describe "Awsm::Component::Binary::Parser - Type Section" do
  describe "defined types" do
    it "parses defined type with primitive" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Type section (ID=7)
        io.write_byte(0x07_u8) # Section ID

        # Section size
        section_size = 3 # 1 (count) + 1 (opcode) + 1 (type)
        io.write_byte(section_size.to_u8)

        # Type vector
        io.write_byte(0x01_u8) # 1 type definition
        io.write_byte(0x40_u8) # Defined type opcode
        io.write_byte(0x79_u8) # U32 type
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.types.size.should eq(1)
      type_def = component.types[0].definition
      type_def.should be_a(Awsm::Component::ComponentAST::DefinedType)

      defined = type_def.as(Awsm::Component::ComponentAST::DefinedType)
      defined.value_type.should eq(Awsm::Component::Binary::PrimitiveType::U32)
    end

    it "parses multiple defined types" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Type section
        io.write_byte(0x07_u8) # Section ID

        # Section size: 1 (count) + 2*(1 opcode + 1 type)
        section_size = 5
        io.write_byte(section_size.to_u8)

        # Type vector
        io.write_byte(0x02_u8) # 2 type definitions
        # Type 0: defined<u32>
        io.write_byte(0x40_u8) # Defined type opcode
        io.write_byte(0x79_u8) # U32 type
        # Type 1: defined<string>
        io.write_byte(0x40_u8) # Defined type opcode
        io.write_byte(0x73_u8) # String type
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.types.size.should eq(2)

      type0 = component.types[0].definition.as(Awsm::Component::ComponentAST::DefinedType)
      type0.value_type.should eq(Awsm::Component::Binary::PrimitiveType::U32)

      type1 = component.types[1].definition.as(Awsm::Component::ComponentAST::DefinedType)
      type1.value_type.should eq(Awsm::Component::Binary::PrimitiveType::String)
    end

    it "parses defined type with list" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Type section
        io.write_byte(0x07_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (list opcode) + 1 (element type)
        section_size = 4
        io.write_byte(section_size.to_u8)

        # Type vector
        io.write_byte(0x01_u8) # 1 type definition
        io.write_byte(0x40_u8) # Defined type opcode
        io.write_byte(0x70_u8) # List opcode
        io.write_byte(0x7d_u8) # U8 element type
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.types.size.should eq(1)
      type_def = component.types[0].definition.as(Awsm::Component::ComponentAST::DefinedType)
      type_def.value_type.should be_a(Awsm::Component::Binary::ListType)

      list_type = type_def.value_type.as(Awsm::Component::Binary::ListType)
      list_type.element_type.should eq(Awsm::Component::Binary::PrimitiveType::U8)
    end
  end

  describe "function types" do
    it "parses function with no params and no results" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Type section
        io.write_byte(0x07_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (param count) + 1 (result count)
        section_size = 4
        io.write_byte(section_size.to_u8)

        # Type vector
        io.write_byte(0x01_u8) # 1 type definition
        io.write_byte(0x41_u8) # Function type opcode
        io.write_byte(0x00_u8) # 0 parameters
        io.write_byte(0x00_u8) # 0 results
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.types.size.should eq(1)
      type_def = component.types[0].definition
      type_def.should be_a(Awsm::Component::ComponentAST::FunctionType)

      func_type = type_def.as(Awsm::Component::ComponentAST::FunctionType)
      func_type.params.size.should eq(0)
      func_type.results.size.should eq(0)
    end

    it "parses function with params and result" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Type section
        io.write_byte(0x07_u8) # Section ID

        # Calculate section size
        # 1 (count) + 1 (opcode) +
        # 1 (param count) + 1 (name len) + 1 (name) + 1 (type) +
        # 1 (result count) + 1 (result type)
        section_size = 8
        io.write_byte(section_size.to_u8)

        # Type vector
        io.write_byte(0x01_u8) # 1 type definition
        io.write_byte(0x41_u8) # Function type opcode

        # Parameters
        io.write_byte(0x01_u8) # 1 parameter
        io.write_byte(0x01_u8) # Name length
        io.write_byte(0x78_u8) # "x"
        io.write_byte(0x79_u8) # U32 type

        # Results
        io.write_byte(0x01_u8) # 1 result
        io.write_byte(0x79_u8) # U32 type
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.types.size.should eq(1)
      func_type = component.types[0].definition.as(Awsm::Component::ComponentAST::FunctionType)

      func_type.params.size.should eq(1)
      func_type.params[0].name.should eq("x")
      func_type.params[0].type.should eq(Awsm::Component::Binary::PrimitiveType::U32)

      func_type.results.size.should eq(1)
      func_type.results[0].should eq(Awsm::Component::Binary::PrimitiveType::U32)
    end

    it "parses function with multiple params" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Type section
        io.write_byte(0x07_u8) # Section ID

        # Calculate section size
        # 1 (count) + 1 (opcode) +
        # 1 (param count) +
        #   1 (name len) + 1 (name "x") + 1 (type u32) +
        #   1 (name len) + 1 (name "y") + 1 (type u32) +
        # 1 (result count) + 1 (result type)
        section_size = 11
        io.write_byte(section_size.to_u8)

        # Type vector
        io.write_byte(0x01_u8) # 1 type definition
        io.write_byte(0x41_u8) # Function type opcode

        # Parameters
        io.write_byte(0x02_u8) # 2 parameters
        # Param 1
        io.write_byte(0x01_u8) # Name length
        io.write_byte(0x78_u8) # "x"
        io.write_byte(0x79_u8) # U32 type
        # Param 2
        io.write_byte(0x01_u8) # Name length
        io.write_byte(0x79_u8) # "y"
        io.write_byte(0x79_u8) # U32 type

        # Results
        io.write_byte(0x01_u8) # 1 result
        io.write_byte(0x79_u8) # U32 type
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.types.size.should eq(1)
      func_type = component.types[0].definition.as(Awsm::Component::ComponentAST::FunctionType)

      func_type.params.size.should eq(2)
      func_type.params[0].name.should eq("x")
      func_type.params[0].type.should eq(Awsm::Component::Binary::PrimitiveType::U32)
      func_type.params[1].name.should eq("y")
      func_type.params[1].type.should eq(Awsm::Component::Binary::PrimitiveType::U32)

      func_type.results.size.should eq(1)
      func_type.results[0].should eq(Awsm::Component::Binary::PrimitiveType::U32)
    end
  end

  describe "resource types" do
    it "parses resource with no representation or destructor" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Type section
        io.write_byte(0x07_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (has_rep) + 1 (has_dtor)
        section_size = 4
        io.write_byte(section_size.to_u8)

        # Type vector
        io.write_byte(0x01_u8) # 1 type definition
        io.write_byte(0x3f_u8) # Resource type opcode
        io.write_byte(0x00_u8) # No representation
        io.write_byte(0x00_u8) # No destructor
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.types.size.should eq(1)
      type_def = component.types[0].definition
      type_def.should be_a(Awsm::Component::ComponentAST::ResourceType)

      resource = type_def.as(Awsm::Component::ComponentAST::ResourceType)
      resource.rep.should be_nil
      resource.dtor.should be_nil
    end

    it "parses resource with representation" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Type section
        io.write_byte(0x07_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (has_rep) + 1 (rep type) + 1 (has_dtor)
        section_size = 5
        io.write_byte(section_size.to_u8)

        # Type vector
        io.write_byte(0x01_u8) # 1 type definition
        io.write_byte(0x3f_u8) # Resource type opcode
        io.write_byte(0x01_u8) # Has representation
        io.write_byte(0x79_u8) # U32 representation
        io.write_byte(0x00_u8) # No destructor
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.types.size.should eq(1)
      resource = component.types[0].definition.as(Awsm::Component::ComponentAST::ResourceType)

      resource.rep.should eq(Awsm::Component::Binary::ComponentValType::U32)
      resource.dtor.should be_nil
    end

    it "parses resource with destructor" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Type section
        io.write_byte(0x07_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (has_rep) + 1 (has_dtor) + 1 (dtor idx)
        section_size = 5
        io.write_byte(section_size.to_u8)

        # Type vector
        io.write_byte(0x01_u8) # 1 type definition
        io.write_byte(0x3f_u8) # Resource type opcode
        io.write_byte(0x00_u8) # No representation
        io.write_byte(0x01_u8) # Has destructor
        io.write_byte(0x05_u8) # Destructor index 5
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.types.size.should eq(1)
      resource = component.types[0].definition.as(Awsm::Component::ComponentAST::ResourceType)

      resource.rep.should be_nil
      resource.dtor.should eq(5)
    end
  end
end
