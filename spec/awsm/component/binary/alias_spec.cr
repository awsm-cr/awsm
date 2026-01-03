require "../../../spec_helper"

describe "Awsm::Component::Binary::Parser - Alias Section" do
  describe "outer aliases" do
    it "parses outer alias to type" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Alias section (ID=6)
        io.write_byte(0x06_u8) # Section ID

        # Section size: 1 (count) + 1 (sort) + 1 (outer count) + 1 (kind) + 1 (index)
        section_size = 5
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8) # 1 alias
        io.write_byte(0x00_u8) # Sort: outer
        io.write_byte(0x01_u8) # Outer count: 1 (parent component)
        io.write_byte(0x03_u8) # Kind: type
        io.write_byte(0x00_u8) # Index: 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.aliases.size.should eq(1)
      alias_entry = component.aliases[0]
      alias_entry.target.should be_a(Awsm::Component::ComponentAST::OuterAlias)

      outer = alias_entry.target.as(Awsm::Component::ComponentAST::OuterAlias)
      outer.outer_count.should eq(1)
      outer.kind.should eq(Awsm::Component::ComponentAST::AliasKind::Type)
      outer.index.should eq(0)
    end

    it "parses outer alias to func" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Alias section
        io.write_byte(0x06_u8) # Section ID

        # Section size
        section_size = 5
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8) # 1 alias
        io.write_byte(0x00_u8) # Sort: outer
        io.write_byte(0x02_u8) # Outer count: 2 (grandparent component)
        io.write_byte(0x04_u8) # Kind: func
        io.write_byte(0x05_u8) # Index: 5
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.aliases.size.should eq(1)
      outer = component.aliases[0].target.as(Awsm::Component::ComponentAST::OuterAlias)
      outer.outer_count.should eq(2)
      outer.kind.should eq(Awsm::Component::ComponentAST::AliasKind::Func)
      outer.index.should eq(5)
    end

    it "parses outer alias to core module" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Alias section
        io.write_byte(0x06_u8) # Section ID

        # Section size
        section_size = 5
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8) # 1 alias
        io.write_byte(0x00_u8) # Sort: outer
        io.write_byte(0x01_u8) # Outer count: 1
        io.write_byte(0x00_u8) # Kind: core module
        io.write_byte(0x00_u8) # Index: 0
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.aliases.size.should eq(1)
      outer = component.aliases[0].target.as(Awsm::Component::ComponentAST::OuterAlias)
      outer.kind.should eq(Awsm::Component::ComponentAST::AliasKind::CoreModule)
    end
  end

  describe "instance export aliases" do
    it "parses instance export alias" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Alias section
        io.write_byte(0x06_u8) # Section ID

        # Section size: 1 (count) + 1 (sort) + 1 (instance idx) + 1 (kind) + 1 (name len) + 3 (name)
        section_size = 8
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8)            # 1 alias
        io.write_byte(0x01_u8)            # Sort: instance export
        io.write_byte(0x00_u8)            # Instance index: 0
        io.write_byte(0x04_u8)            # Kind: func
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x61, 0x64, 0x64]) # Name: "add"
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.aliases.size.should eq(1)
      alias_entry = component.aliases[0]
      alias_entry.target.should be_a(Awsm::Component::ComponentAST::InstanceExportAlias)

      instance_export = alias_entry.target.as(Awsm::Component::ComponentAST::InstanceExportAlias)
      instance_export.instance_index.should eq(0)
      instance_export.kind.should eq(Awsm::Component::ComponentAST::AliasKind::Func)
      instance_export.name.should eq("add")
    end

    it "parses instance export alias to type" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Alias section
        io.write_byte(0x06_u8) # Section ID

        # Section size
        section_size = 11
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8)                              # 1 alias
        io.write_byte(0x01_u8)                              # Sort: instance export
        io.write_byte(0x02_u8)                              # Instance index: 2
        io.write_byte(0x03_u8)                              # Kind: type
        io.write_byte(0x06_u8)                              # Name length
        io.write(Bytes[0x72, 0x65, 0x63, 0x6f, 0x72, 0x64]) # Name: "record"
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.aliases.size.should eq(1)
      instance_export = component.aliases[0].target.as(Awsm::Component::ComponentAST::InstanceExportAlias)
      instance_export.instance_index.should eq(2)
      instance_export.kind.should eq(Awsm::Component::ComponentAST::AliasKind::Type)
      instance_export.name.should eq("record")
    end

    it "parses instance export alias to value" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Alias section
        io.write_byte(0x06_u8) # Section ID

        # Section size
        section_size = 7
        io.write_byte(section_size.to_u8)

        io.write_byte(0x01_u8)      # 1 alias
        io.write_byte(0x01_u8)      # Sort: instance export
        io.write_byte(0x01_u8)      # Instance index: 1
        io.write_byte(0x05_u8)      # Kind: value
        io.write_byte(0x02_u8)      # Name length
        io.write(Bytes[0x70, 0x69]) # Name: "pi"
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.aliases.size.should eq(1)
      instance_export = component.aliases[0].target.as(Awsm::Component::ComponentAST::InstanceExportAlias)
      instance_export.kind.should eq(Awsm::Component::ComponentAST::AliasKind::Value)
      instance_export.name.should eq("pi")
    end
  end

  describe "multiple aliases" do
    it "parses multiple aliases of different types" do
      bytes = IO::Memory.new.tap do |io|
        # Component preamble
        io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
        io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
        io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

        # Alias section
        io.write_byte(0x06_u8) # Section ID

        # Section size: 1 (count) + 4 (outer) + 7 (instance export)
        section_size = 12
        io.write_byte(section_size.to_u8)

        io.write_byte(0x02_u8) # 2 aliases

        # Alias 0: outer
        io.write_byte(0x00_u8) # Sort: outer
        io.write_byte(0x01_u8) # Outer count: 1
        io.write_byte(0x03_u8) # Kind: type
        io.write_byte(0x00_u8) # Index: 0

        # Alias 1: instance export
        io.write_byte(0x01_u8)            # Sort: instance export
        io.write_byte(0x00_u8)            # Instance index: 0
        io.write_byte(0x04_u8)            # Kind: func
        io.write_byte(0x03_u8)            # Name length
        io.write(Bytes[0x66, 0x6f, 0x6f]) # Name: "foo"
      end.to_slice

      parser = Awsm::Component::Binary::Parser.new(bytes)
      component = parser.parse

      component.aliases.size.should eq(2)

      # Alias 0
      component.aliases[0].target.should be_a(Awsm::Component::ComponentAST::OuterAlias)
      outer = component.aliases[0].target.as(Awsm::Component::ComponentAST::OuterAlias)
      outer.kind.should eq(Awsm::Component::ComponentAST::AliasKind::Type)

      # Alias 1
      component.aliases[1].target.should be_a(Awsm::Component::ComponentAST::InstanceExportAlias)
      instance_export = component.aliases[1].target.as(Awsm::Component::ComponentAST::InstanceExportAlias)
      instance_export.kind.should eq(Awsm::Component::ComponentAST::AliasKind::Func)
      instance_export.name.should eq("foo")
    end
  end

  describe "all alias kinds" do
    it "supports all alias kinds" do
      # Test that we can parse all 7 alias kinds
      kinds = [
        {byte: 0x00_u8, expected: Awsm::Component::ComponentAST::AliasKind::CoreModule},
        {byte: 0x01_u8, expected: Awsm::Component::ComponentAST::AliasKind::CoreType},
        {byte: 0x03_u8, expected: Awsm::Component::ComponentAST::AliasKind::Type},
        {byte: 0x04_u8, expected: Awsm::Component::ComponentAST::AliasKind::Func},
        {byte: 0x05_u8, expected: Awsm::Component::ComponentAST::AliasKind::Value},
        {byte: 0x06_u8, expected: Awsm::Component::ComponentAST::AliasKind::Component},
        {byte: 0x07_u8, expected: Awsm::Component::ComponentAST::AliasKind::Instance},
      ]

      kinds.each do |kind_data|
        bytes = IO::Memory.new.tap do |io|
          # Component preamble
          io.write(Bytes[0x00, 0x61, 0x73, 0x6D]) # Magic
          io.write(Bytes[0x0d, 0x00, 0x00, 0x00]) # Version
          io.write(Bytes[0x01, 0x00, 0x00, 0x00]) # Layer

          # Alias section
          io.write_byte(0x06_u8) # Section ID
          section_size = 5
          io.write_byte(section_size.to_u8)

          io.write_byte(0x01_u8)          # 1 alias
          io.write_byte(0x00_u8)          # Sort: outer
          io.write_byte(0x01_u8)          # Outer count: 1
          io.write_byte(kind_data[:byte]) # Kind
          io.write_byte(0x00_u8)          # Index: 0
        end.to_slice

        parser = Awsm::Component::Binary::Parser.new(bytes)
        component = parser.parse

        outer = component.aliases[0].target.as(Awsm::Component::ComponentAST::OuterAlias)
        outer.kind.should eq(kind_data[:expected])
      end
    end
  end
end
