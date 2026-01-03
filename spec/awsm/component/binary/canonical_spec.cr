require "../../../spec_helper"

describe "Awsm::Component::Binary::Parser - Canonical Section" do
  describe "canonical lift" do
    it "parses lift with no options" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Canonical section (ID=8)
        io.write_byte(0x08_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (core func idx) + 1 (options count) + 1 (type idx)
        section_size = 5
        io.write_byte(section_size.to_u8)

        # Canonical vector
        io.write_byte(0x01_u8) # 1 canonical function
        io.write_byte(0x00_u8) # Opcode: lift
        io.write_byte(0x00_u8) # Core function index 0
        io.write_byte(0x00_u8) # 0 options
        io.write_byte(0x00_u8) # Type index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.canonicals.size.should eq(1)
      canonical = component.canonicals[0]
      canonical.definition.should be_a(Awsm::Component::ComponentAST::CanonicalLift)

      lift = canonical.definition.as(Awsm::Component::ComponentAST::CanonicalLift)
      lift.core_func_index.should eq(0)
      lift.options.size.should eq(0)
      lift.type_index.should eq(0)
    end

    it "parses lift with UTF8 option" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Canonical section
        io.write_byte(0x08_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (core func idx) + 1 (options count) + 1 (option) + 1 (type idx)
        section_size = 6
        io.write_byte(section_size.to_u8)

        # Canonical vector
        io.write_byte(0x01_u8) # 1 canonical function
        io.write_byte(0x00_u8) # Opcode: lift
        io.write_byte(0x00_u8) # Core function index 0
        io.write_byte(0x01_u8) # 1 option
        io.write_byte(0x00_u8) # Option: UTF8
        io.write_byte(0x00_u8) # Type index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.canonicals.size.should eq(1)
      lift = component.canonicals[0].definition.as(Awsm::Component::ComponentAST::CanonicalLift)
      lift.options.size.should eq(1)
      lift.options[0].should eq(Awsm::Component::ComponentAST::CanonicalOption::UTF8)
    end

    it "parses lift with memory option" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Canonical section
        io.write_byte(0x08_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (core func idx) + 1 (options count) + 1 (option) + 1 (memory idx) + 1 (type idx)
        section_size = 7
        io.write_byte(section_size.to_u8)

        # Canonical vector
        io.write_byte(0x01_u8) # 1 canonical function
        io.write_byte(0x00_u8) # Opcode: lift
        io.write_byte(0x00_u8) # Core function index 0
        io.write_byte(0x01_u8) # 1 option
        io.write_byte(0x03_u8) # Option: Memory
        io.write_byte(0x00_u8) # Memory index 0
        io.write_byte(0x00_u8) # Type index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.canonicals.size.should eq(1)
      lift = component.canonicals[0].definition.as(Awsm::Component::ComponentAST::CanonicalLift)
      lift.options.size.should eq(1)
      lift.options[0].should eq(Awsm::Component::ComponentAST::CanonicalOption::Memory)
    end

    it "parses lift with multiple options" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Canonical section
        io.write_byte(0x08_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (core func idx) +
        #               1 (options count) + 1 (UTF8) + 1 (Memory opcode) + 1 (memory idx) +
        #               1 (type idx)
        section_size = 8
        io.write_byte(section_size.to_u8)

        # Canonical vector
        io.write_byte(0x01_u8) # 1 canonical function
        io.write_byte(0x00_u8) # Opcode: lift
        io.write_byte(0x00_u8) # Core function index 0
        io.write_byte(0x02_u8) # 2 options
        io.write_byte(0x00_u8) # Option: UTF8
        io.write_byte(0x03_u8) # Option: Memory
        io.write_byte(0x00_u8) # Memory index 0
        io.write_byte(0x00_u8) # Type index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.canonicals.size.should eq(1)
      lift = component.canonicals[0].definition.as(Awsm::Component::ComponentAST::CanonicalLift)
      lift.options.size.should eq(2)
      lift.options[0].should eq(Awsm::Component::ComponentAST::CanonicalOption::UTF8)
      lift.options[1].should eq(Awsm::Component::ComponentAST::CanonicalOption::Memory)
    end
  end

  describe "canonical lower" do
    it "parses lower with no options" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Canonical section
        io.write_byte(0x08_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (func idx) + 1 (options count)
        section_size = 4
        io.write_byte(section_size.to_u8)

        # Canonical vector
        io.write_byte(0x01_u8) # 1 canonical function
        io.write_byte(0x01_u8) # Opcode: lower
        io.write_byte(0x00_u8) # Function index 0
        io.write_byte(0x00_u8) # 0 options
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.canonicals.size.should eq(1)
      canonical = component.canonicals[0]
      canonical.definition.should be_a(Awsm::Component::ComponentAST::CanonicalLower)

      lower = canonical.definition.as(Awsm::Component::ComponentAST::CanonicalLower)
      lower.func_index.should eq(0)
      lower.options.size.should eq(0)
    end

    it "parses lower with realloc and post-return options" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Canonical section
        io.write_byte(0x08_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (func idx) + 1 (options count) +
        #               1 (realloc opcode) + 1 (realloc func idx) +
        #               1 (post-return opcode) + 1 (post-return func idx)
        section_size = 8
        io.write_byte(section_size.to_u8)

        # Canonical vector
        io.write_byte(0x01_u8) # 1 canonical function
        io.write_byte(0x01_u8) # Opcode: lower
        io.write_byte(0x00_u8) # Function index 0
        io.write_byte(0x02_u8) # 2 options
        io.write_byte(0x04_u8) # Option: Realloc
        io.write_byte(0x01_u8) # Realloc function index 1
        io.write_byte(0x05_u8) # Option: PostReturn
        io.write_byte(0x02_u8) # PostReturn function index 2
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.canonicals.size.should eq(1)
      lower = component.canonicals[0].definition.as(Awsm::Component::ComponentAST::CanonicalLower)
      lower.options.size.should eq(2)
      lower.options[0].should eq(Awsm::Component::ComponentAST::CanonicalOption::Realloc)
      lower.options[1].should eq(Awsm::Component::ComponentAST::CanonicalOption::PostReturn)
    end
  end

  describe "canonical resource operations" do
    it "parses resource.new" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Canonical section
        io.write_byte(0x08_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (resource idx)
        section_size = 3
        io.write_byte(section_size.to_u8)

        # Canonical vector
        io.write_byte(0x01_u8) # 1 canonical function
        io.write_byte(0x02_u8) # Opcode: resource.new
        io.write_byte(0x00_u8) # Resource index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.canonicals.size.should eq(1)
      canonical = component.canonicals[0]
      canonical.definition.should be_a(Awsm::Component::ComponentAST::CanonicalResourceNew)

      resource_new = canonical.definition.as(Awsm::Component::ComponentAST::CanonicalResourceNew)
      resource_new.resource_index.should eq(0)
    end

    it "parses resource.drop" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Canonical section
        io.write_byte(0x08_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (resource idx)
        section_size = 3
        io.write_byte(section_size.to_u8)

        # Canonical vector
        io.write_byte(0x01_u8) # 1 canonical function
        io.write_byte(0x03_u8) # Opcode: resource.drop
        io.write_byte(0x01_u8) # Resource index 1
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.canonicals.size.should eq(1)
      canonical = component.canonicals[0]
      canonical.definition.should be_a(Awsm::Component::ComponentAST::CanonicalResourceDrop)

      resource_drop = canonical.definition.as(Awsm::Component::ComponentAST::CanonicalResourceDrop)
      resource_drop.resource_index.should eq(1)
    end

    it "parses resource.rep" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Canonical section
        io.write_byte(0x08_u8) # Section ID

        # Section size: 1 (count) + 1 (opcode) + 1 (resource idx)
        section_size = 3
        io.write_byte(section_size.to_u8)

        # Canonical vector
        io.write_byte(0x01_u8) # 1 canonical function
        io.write_byte(0x04_u8) # Opcode: resource.rep
        io.write_byte(0x02_u8) # Resource index 2
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.canonicals.size.should eq(1)
      canonical = component.canonicals[0]
      canonical.definition.should be_a(Awsm::Component::ComponentAST::CanonicalResourceRep)

      resource_rep = canonical.definition.as(Awsm::Component::ComponentAST::CanonicalResourceRep)
      resource_rep.resource_index.should eq(2)
    end
  end

  describe "multiple canonical functions" do
    it "parses multiple canonical functions" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Canonical section
        io.write_byte(0x08_u8) # Section ID

        # Section size: 1 (count) +
        #   (1 opcode + 1 func + 1 opts + 1 type) +  # lift
        #   (1 opcode + 1 func + 1 opts)              # lower
        section_size = 8
        io.write_byte(section_size.to_u8)

        # Canonical vector
        io.write_byte(0x02_u8) # 2 canonical functions

        # Canonical 0: lift
        io.write_byte(0x00_u8) # Opcode: lift
        io.write_byte(0x00_u8) # Core function index 0
        io.write_byte(0x00_u8) # 0 options
        io.write_byte(0x00_u8) # Type index 0

        # Canonical 1: lower
        io.write_byte(0x01_u8) # Opcode: lower
        io.write_byte(0x00_u8) # Function index 0
        io.write_byte(0x00_u8) # 0 options
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.canonicals.size.should eq(2)
      component.canonicals[0].definition.should be_a(Awsm::Component::ComponentAST::CanonicalLift)
      component.canonicals[1].definition.should be_a(Awsm::Component::ComponentAST::CanonicalLower)
    end
  end
end
