require "../../../spec_helper"

describe "Awsm::Component::Binary::Parser - Import/Export Sections" do
  describe "import section" do
    it "parses function import" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Import section (ID=10)
        io.write_byte(0x0a_u8) # Section ID

        # Section size: 1 (count) + 1 (name len) + 3 ("foo") + 1 (sort) + 1 (type index)
        section_size = 7
        io.write_byte(section_size.to_u8)

        # Import vector
        io.write_byte(0x01_u8) # 1 import
        # Name "foo"
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x66, 0x6f, 0x6f]) # "foo"
        # Descriptor
        io.write_byte(0x01_u8) # Sort: func
        io.write_byte(0x00_u8) # Type index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.imports.size.should eq(1)
      import = component.imports[0]
      import.name.should eq("foo")
      import.descriptor.should be_a(Awsm::Component::ComponentAST::ImportFunc)

      func_import = import.descriptor.as(Awsm::Component::ComponentAST::ImportFunc)
      func_import.type_index.should eq(0)
    end

    it "parses multiple imports of different kinds" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Import section
        io.write_byte(0x0a_u8) # Section ID

        # Section size
        section_size = 1 +               # count
                       (1 + 3 + 1 + 1) + # import 0: name len + "foo" + sort + index
                       (1 + 3 + 1 + 1)   # import 1: name len + "bar" + sort + index
        io.write_byte(section_size.to_u8)

        # Import vector
        io.write_byte(0x02_u8) # 2 imports

        # Import 0: func "foo"
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x66, 0x6f, 0x6f]) # "foo"
        io.write_byte(0x01_u8)            # Sort: func
        io.write_byte(0x00_u8)            # Type index 0

        # Import 1: value "bar"
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x62, 0x61, 0x72]) # "bar"
        io.write_byte(0x02_u8)            # Sort: value
        io.write_byte(0x01_u8)            # Type index 1
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.imports.size.should eq(2)

      # Import 0
      import0 = component.imports[0]
      import0.name.should eq("foo")
      import0.descriptor.should be_a(Awsm::Component::ComponentAST::ImportFunc)
      import0.descriptor.as(Awsm::Component::ComponentAST::ImportFunc).type_index.should eq(0)

      # Import 1
      import1 = component.imports[1]
      import1.name.should eq("bar")
      import1.descriptor.should be_a(Awsm::Component::ComponentAST::ImportValue)
      import1.descriptor.as(Awsm::Component::ComponentAST::ImportValue).type_index.should eq(1)
    end

    it "parses type import with bounds" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Import section
        io.write_byte(0x0a_u8) # Section ID

        # Section size: 1 (count) + 1 (name len) + 1 (name "t") + 1 (sort) + 1 (bounds)
        section_size = 5
        io.write_byte(section_size.to_u8)

        # Import vector
        io.write_byte(0x01_u8) # 1 import
        io.write_byte(0x01_u8) # Name length
        io.write_byte(0x74_u8) # "t"
        io.write_byte(0x03_u8) # Sort: type
        io.write_byte(0x00_u8) # Bounds: Eq
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.imports.size.should eq(1)
      import = component.imports[0]
      import.name.should eq("t")
      import.descriptor.should be_a(Awsm::Component::ComponentAST::ImportType)

      type_import = import.descriptor.as(Awsm::Component::ComponentAST::ImportType)
      type_import.bounds.should eq(Awsm::Component::ComponentAST::TypeBounds::Eq)
    end

    it "parses instance import" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Import section
        io.write_byte(0x0a_u8) # Section ID

        # Section size: 1 (count) + 1 (name len) + 3 ("foo") + 1 (sort) + 1 (type index)
        section_size = 7
        io.write_byte(section_size.to_u8)

        # Import vector
        io.write_byte(0x01_u8)            # 1 import
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x66, 0x6f, 0x6f]) # "foo"
        io.write_byte(0x05_u8)            # Sort: instance
        io.write_byte(0x02_u8)            # Type index 2
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.imports.size.should eq(1)
      import = component.imports[0]
      import.name.should eq("foo")
      import.descriptor.should be_a(Awsm::Component::ComponentAST::ImportInstance)
      import.descriptor.as(Awsm::Component::ComponentAST::ImportInstance).type_index.should eq(2)
    end

    it "parses core module import" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Import section
        io.write_byte(0x0a_u8) # Section ID

        # Section size: 1 (count) + 1 (name len) + 6 ("module") + 1 (sort) + 1 (type index)
        section_size = 10
        io.write_byte(section_size.to_u8)

        # Import vector
        io.write_byte(0x01_u8)                              # 1 import
        io.write_byte(0x06_u8)                              # Name length
        io.write(Bytes[0x6d, 0x6f, 0x64, 0x75, 0x6c, 0x65]) # "module"
        io.write_byte(0x00_u8)                              # Sort: core module
        io.write_byte(0x00_u8)                              # Type index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.imports.size.should eq(1)
      import = component.imports[0]
      import.name.should eq("module")
      import.descriptor.should be_a(Awsm::Component::ComponentAST::ImportCoreModule)
      import.descriptor.as(Awsm::Component::ComponentAST::ImportCoreModule).type_index.should eq(0)
    end
  end

  describe "export section" do
    it "parses function export" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Export section (ID=11)
        io.write_byte(0x0b_u8) # Section ID

        # Section size: 1 (count) + 1 (name len) + 3 ("add") + 1 (sort) + 1 (index)
        section_size = 7
        io.write_byte(section_size.to_u8)

        # Export vector
        io.write_byte(0x01_u8) # 1 export
        # Name "add"
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x61, 0x64, 0x64]) # "add"
        # Descriptor
        io.write_byte(0x01_u8) # Sort: func
        io.write_byte(0x00_u8) # Index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.exports.size.should eq(1)
      export = component.exports[0]
      export.name.should eq("add")
      export.descriptor.should be_a(Awsm::Component::ComponentAST::ExportFunc)

      func_export = export.descriptor.as(Awsm::Component::ComponentAST::ExportFunc)
      func_export.index.should eq(0)
    end

    it "parses multiple exports of different kinds" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Export section
        io.write_byte(0x0b_u8) # Section ID

        # Section size
        section_size = 1 +               # count
                       (1 + 3 + 1 + 1) + # export 0: name len + "add" + sort + index
                       (1 + 2 + 1 + 1)   # export 1: name len + "pi" + sort + index
        io.write_byte(section_size.to_u8)

        # Export vector
        io.write_byte(0x02_u8) # 2 exports

        # Export 0: func "add"
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x61, 0x64, 0x64]) # "add"
        io.write_byte(0x01_u8)            # Sort: func
        io.write_byte(0x00_u8)            # Index 0

        # Export 1: value "pi"
        io.write_byte(0x02_u8)      # Name length
        io.write(Bytes[0x70, 0x69]) # "pi"
        io.write_byte(0x02_u8)      # Sort: value
        io.write_byte(0x00_u8)      # Index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.exports.size.should eq(2)

      # Export 0
      export0 = component.exports[0]
      export0.name.should eq("add")
      export0.descriptor.should be_a(Awsm::Component::ComponentAST::ExportFunc)
      export0.descriptor.as(Awsm::Component::ComponentAST::ExportFunc).index.should eq(0)

      # Export 1
      export1 = component.exports[1]
      export1.name.should eq("pi")
      export1.descriptor.should be_a(Awsm::Component::ComponentAST::ExportValue)
      export1.descriptor.as(Awsm::Component::ComponentAST::ExportValue).index.should eq(0)
    end

    it "parses type export" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Export section
        io.write_byte(0x0b_u8) # Section ID

        # Section size: 1 (count) + 1 (name len) + 3 ("foo") + 1 (sort) + 1 (index)
        section_size = 7
        io.write_byte(section_size.to_u8)

        # Export vector
        io.write_byte(0x01_u8)            # 1 export
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x66, 0x6f, 0x6f]) # "foo"
        io.write_byte(0x03_u8)            # Sort: type
        io.write_byte(0x01_u8)            # Index 1
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.exports.size.should eq(1)
      export = component.exports[0]
      export.name.should eq("foo")
      export.descriptor.should be_a(Awsm::Component::ComponentAST::ExportType)
      export.descriptor.as(Awsm::Component::ComponentAST::ExportType).index.should eq(1)
    end

    it "parses instance export" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Export section
        io.write_byte(0x0b_u8) # Section ID

        # Section size: 1 (count) + 1 (name len) + 7 ("service") + 1 (sort) + 1 (index)
        section_size = 11
        io.write_byte(section_size.to_u8)

        # Export vector
        io.write_byte(0x01_u8)                                    # 1 export
        io.write_byte(0x07_u8)                                    # Name length
        io.write(Bytes[0x73, 0x65, 0x72, 0x76, 0x69, 0x63, 0x65]) # "service"
        io.write_byte(0x05_u8)                                    # Sort: instance
        io.write_byte(0x00_u8)                                    # Index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.exports.size.should eq(1)
      export = component.exports[0]
      export.name.should eq("service")
      export.descriptor.should be_a(Awsm::Component::ComponentAST::ExportInstance)
      export.descriptor.as(Awsm::Component::ComponentAST::ExportInstance).index.should eq(0)
    end

    it "parses component export" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Export section
        io.write_byte(0x0b_u8) # Section ID

        # Section size: 1 (count) + 1 (name len) + 3 ("sub") + 1 (sort) + 1 (index)
        section_size = 7
        io.write_byte(section_size.to_u8)

        # Export vector
        io.write_byte(0x01_u8)            # 1 export
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x73, 0x75, 0x62]) # "sub"
        io.write_byte(0x04_u8)            # Sort: component
        io.write_byte(0x00_u8)            # Index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.exports.size.should eq(1)
      export = component.exports[0]
      export.name.should eq("sub")
      export.descriptor.should be_a(Awsm::Component::ComponentAST::ExportComponent)
      export.descriptor.as(Awsm::Component::ComponentAST::ExportComponent).index.should eq(0)
    end
  end

  describe "combined import and export" do
    it "parses component with both imports and exports" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Import section
        io.write_byte(0x0a_u8) # Section ID
        section_size = 7       # 1 (count) + 1 (name len) + 3 ("log") + 1 (sort) + 1 (type index)
        io.write_byte(section_size.to_u8)
        io.write_byte(0x01_u8)            # 1 import
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x6c, 0x6f, 0x67]) # "log"
        io.write_byte(0x01_u8)            # Sort: func
        io.write_byte(0x00_u8)            # Type index 0

        # Export section
        io.write_byte(0x0b_u8) # Section ID
        section_size = 7       # 1 (count) + 1 (name len) + 3 ("run") + 1 (sort) + 1 (index)
        io.write_byte(section_size.to_u8)
        io.write_byte(0x01_u8)            # 1 export
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x72, 0x75, 0x6e]) # "run"
        io.write_byte(0x01_u8)            # Sort: func
        io.write_byte(0x00_u8)            # Index 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.imports.size.should eq(1)
      component.imports[0].name.should eq("log")

      component.exports.size.should eq(1)
      component.exports[0].name.should eq("run")
    end
  end
end
