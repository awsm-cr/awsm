require "../../../spec_helper"

describe Awsm::Component::WIT::Parser do
  describe "package parsing" do
    it "parses package declaration" do
      input = "package wasi:filesystem;"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      doc.package.should_not be_nil
      package = doc.package.not_nil!
      package.namespace.should eq("wasi")
      package.name.should eq("filesystem")
      package.version.should be_nil
    end

    it "parses package declaration with version" do
      input = "package wasi:filesystem@0.1.0;"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      package = doc.package.not_nil!
      package.namespace.should eq("wasi")
      package.name.should eq("filesystem")
      package.version.should eq("0.1.0")
    end
  end

  describe "type parsing" do
    it "parses primitive types" do
      input = <<-WIT
      interface test {
        type my-int = u32;
      }
      WIT
      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      type_def.name.should eq("my-int")
      type_def.type.should eq(Awsm::Component::WIT::AST::PrimitiveType::U32)
    end

    it "parses list types" do
      input = <<-WIT
      interface test {
        type buffer = list<u8>;
      }
      WIT
      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      type_def.name.should eq("buffer")

      list_type = type_def.type.as(Awsm::Component::WIT::AST::ListType)
      list_type.element_type.should eq(Awsm::Component::WIT::AST::PrimitiveType::U8)
    end

    it "parses option types" do
      input = <<-WIT
      interface test {
        type maybe-value = option<u32>;
      }
      WIT
      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      option_type = type_def.type.as(Awsm::Component::WIT::AST::OptionType)
      option_type.some_type.should eq(Awsm::Component::WIT::AST::PrimitiveType::U32)
    end

    it "parses result types" do
      input = <<-WIT
      interface test {
        type http-result = result<string, u32>;
      }
      WIT
      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      result_type = type_def.type.as(Awsm::Component::WIT::AST::ResultType)
      result_type.ok_type.should eq(Awsm::Component::WIT::AST::PrimitiveType::String)
      result_type.err_type.should eq(Awsm::Component::WIT::AST::PrimitiveType::U32)
    end

    it "parses tuple types" do
      input = <<-WIT
      interface test {
        type pair = tuple<u32, string>;
      }
      WIT
      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      tuple_type = type_def.type.as(Awsm::Component::WIT::AST::TupleType)
      tuple_type.types.size.should eq(2)
      tuple_type.types[0].should eq(Awsm::Component::WIT::AST::PrimitiveType::U32)
      tuple_type.types[1].should eq(Awsm::Component::WIT::AST::PrimitiveType::String)
    end
  end

  describe "record parsing" do
    it "parses record definition" do
      input = <<-WIT
      interface test {
        record point {
          x: u32,
          y: u32,
        }
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      type_def.name.should eq("point")

      record_type = type_def.type.as(Awsm::Component::WIT::AST::RecordType)
      record_type.fields.size.should eq(2)
      record_type.fields[0].name.should eq("x")
      record_type.fields[0].type.should eq(Awsm::Component::WIT::AST::PrimitiveType::U32)
      record_type.fields[1].name.should eq("y")
      record_type.fields[1].type.should eq(Awsm::Component::WIT::AST::PrimitiveType::U32)
    end
  end

  describe "variant parsing" do
    it "parses variant definition" do
      input = <<-WIT
      interface test {
        variant allowed-destinations {
          none,
          any,
          restricted(list<u8>),
        }
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      type_def.name.should eq("allowed-destinations")

      variant_type = type_def.type.as(Awsm::Component::WIT::AST::VariantType)
      variant_type.cases.size.should eq(3)
      variant_type.cases[0].name.should eq("none")
      variant_type.cases[0].type.should be_nil
      variant_type.cases[1].name.should eq("any")
      variant_type.cases[1].type.should be_nil
      variant_type.cases[2].name.should eq("restricted")
      variant_type.cases[2].type.should_not be_nil
    end
  end

  describe "enum parsing" do
    it "parses enum definition" do
      input = <<-WIT
      interface test {
        enum error-code {
          access,
          bad-descriptor,
        }
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      type_def.name.should eq("error-code")

      enum_type = type_def.type.as(Awsm::Component::WIT::AST::EnumType)
      enum_type.cases.size.should eq(2)
      enum_type.cases[0].should eq("access")
      enum_type.cases[1].should eq("bad-descriptor")
    end
  end

  describe "flags parsing" do
    it "parses flags definition" do
      input = <<-WIT
      interface test {
        flags allowed-methods {
          get,
          post,
          put,
          delete,
        }
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      type_def.name.should eq("allowed-methods")

      flags_type = type_def.type.as(Awsm::Component::WIT::AST::FlagsType)
      flags_type.flags.size.should eq(4)
      flags_type.flags[0].should eq("get")
      flags_type.flags[1].should eq("post")
      flags_type.flags[2].should eq("put")
      flags_type.flags[3].should eq("delete")
    end
  end

  describe "resource parsing" do
    it "parses resource definition" do
      input = <<-WIT
      interface test {
        resource blob {
          write: func(bytes: list<u8>);
          read: func(n: u32) -> list<u8>;
        }
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      type_def.name.should eq("blob")

      resource_type = type_def.type.as(Awsm::Component::WIT::AST::ResourceType)
      resource_type.methods.size.should eq(2)

      resource_type.methods[0].name.should eq("write")
      resource_type.methods[0].params.size.should eq(1)
      resource_type.methods[0].params[0].name.should eq("bytes")
      resource_type.methods[0].results.size.should eq(0)

      resource_type.methods[1].name.should eq("read")
      resource_type.methods[1].params.size.should eq(1)
      resource_type.methods[1].params[0].name.should eq("n")
      resource_type.methods[1].results.size.should eq(1)
    end
  end

  describe "interface parsing" do
    it "parses interface with type and function" do
      input = <<-WIT
      interface canvas {
        type canvas-id = u64;

        draw-line: func(canvas: canvas-id);
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      interface.name.should eq("canvas")
      interface.items.size.should eq(2)

      type_def = interface.items[0].as(Awsm::Component::WIT::AST::TypeDef)
      type_def.name.should eq("canvas-id")

      func = interface.items[1].as(Awsm::Component::WIT::AST::Function)
      func.name.should eq("draw-line")
      func.params.size.should eq(1)
      func.params[0].name.should eq("canvas")
    end
  end

  describe "world parsing" do
    it "parses world with imports and exports" do
      input = <<-WIT
      world calculator {
        import error-reporter;
        export printer;
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      world = doc.items[0].as(Awsm::Component::WIT::AST::World)
      world.name.should eq("calculator")
      world.items.size.should eq(2)

      import = world.items[0].as(Awsm::Component::WIT::AST::Import)
      import.name.should eq("error-reporter")

      export = world.items[1].as(Awsm::Component::WIT::AST::Export)
      export.name.should eq("printer")
    end
  end

  describe "function parsing" do
    it "parses function with no parameters" do
      input = <<-WIT
      interface test {
        do-nothing: func();
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      func = interface.items[0].as(Awsm::Component::WIT::AST::Function)
      func.name.should eq("do-nothing")
      func.params.size.should eq(0)
      func.results.size.should eq(0)
    end

    it "parses function with parameters" do
      input = <<-WIT
      interface test {
        greet: func(name: string) -> string;
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      func = interface.items[0].as(Awsm::Component::WIT::AST::Function)
      func.name.should eq("greet")
      func.params.size.should eq(1)
      func.params[0].name.should eq("name")
      func.params[0].type.should eq(Awsm::Component::WIT::AST::PrimitiveType::String)
      func.results.size.should eq(1)
      func.results[0].should eq(Awsm::Component::WIT::AST::PrimitiveType::String)
    end

    it "parses function with multiple parameters" do
      input = <<-WIT
      interface test {
        add: func(a: u32, b: u32) -> u32;
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      func = interface.items[0].as(Awsm::Component::WIT::AST::Function)
      func.name.should eq("add")
      func.params.size.should eq(2)
      func.params[0].name.should eq("a")
      func.params[0].type.should eq(Awsm::Component::WIT::AST::PrimitiveType::U32)
      func.params[1].name.should eq("b")
      func.params[1].type.should eq(Awsm::Component::WIT::AST::PrimitiveType::U32)
      func.results.size.should eq(1)
    end
  end

  describe "doc comments" do
    it "parses doc comments on interfaces" do
      input = <<-WIT
      /// This is a test interface
      interface test {
        greet: func(name: string);
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      interface.doc.should eq("This is a test interface")
    end
  end

  describe "complete example" do
    it "parses a complete WIT file" do
      input = <<-WIT
      package wasi:filesystem@0.1.0;

      interface types {
        enum error-code {
          access,
          bad-descriptor,
        }

        resource descriptor {
          read: func(length: u32) -> result<list<u8>, error-code>;
        }
      }

      world example {
        import types;
        export run: func() -> u32;
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      parser = Awsm::Component::WIT::Parser.new(lexer.tokenize)
      doc = parser.parse

      # Check package
      doc.package.should_not be_nil
      package = doc.package.not_nil!
      package.namespace.should eq("wasi")
      package.name.should eq("filesystem")
      package.version.should eq("0.1.0")

      # Check items
      doc.items.size.should eq(2)

      # Check interface
      interface = doc.items[0].as(Awsm::Component::WIT::AST::Interface)
      interface.name.should eq("types")
      interface.items.size.should eq(2)

      # Check world
      world = doc.items[1].as(Awsm::Component::WIT::AST::World)
      world.name.should eq("example")
      world.items.size.should eq(2)
    end
  end
end
