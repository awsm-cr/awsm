require "../../../spec_helper"

describe "Awsm::Component::Binary::Encoder" do
  describe "encoding minimal components" do
    it "encodes an empty component" do
      component = Awsm::Component::ComponentAST::Component.new

      encoded = Awsm::Component::Binary::Encoder.encode(component)

      # Should have magic number, version, and layer (12 bytes)
      encoded.size.should eq(12)
      encoded[0, 4].should eq(Bytes[0x00, 0x61, 0x73, 0x6D]) # \0asm
      encoded[4, 4].should eq(Bytes[0x0d, 0x00, 0x00, 0x00]) # version 0x0d
      encoded[8, 4].should eq(Bytes[0x01, 0x00, 0x00, 0x00]) # layer 1 (component)
    end

    it "encodes and decodes an empty component" do
      component = Awsm::Component::ComponentAST::Component.new

      encoded = Awsm::Component::Binary::Encoder.encode(component)
      decoded = Awsm::Component::Binary::Parser.new(encoded).parse

      decoded.core_modules.size.should eq(0)
      decoded.core_instances.size.should eq(0)
      decoded.core_types.size.should eq(0)
      decoded.components.size.should eq(0)
      decoded.instances.size.should eq(0)
      decoded.aliases.size.should eq(0)
      decoded.types.size.should eq(0)
      decoded.canonicals.size.should eq(0)
      decoded.start.should be_nil
      decoded.imports.size.should eq(0)
      decoded.exports.size.should eq(0)
      decoded.values.size.should eq(0)
    end
  end

  describe "encoding components with core modules" do
    it "encodes a component with an embedded core module" do
      # Create a minimal core module
      core_module = Awsm::AST::Module.new
      core_module_bytes = Awsm::Binary::Encoder.encode(core_module)

      # Create component with embedded core module
      component = Awsm::Component::ComponentAST::Component.new
      component.core_modules << core_module_bytes

      # Encode and decode
      encoded = Awsm::Component::Binary::Encoder.encode(component)
      decoded = Awsm::Component::Binary::Parser.new(encoded).parse

      decoded.core_modules.size.should eq(1)
      decoded.core_modules[0].should eq(core_module_bytes)
    end
  end

  describe "encoding types" do
    it "encodes and decodes primitive types" do
      component = Awsm::Component::ComponentAST::Component.new

      # Add a type definition with a primitive type
      defined_type = Awsm::Component::ComponentAST::DefinedType.new(
        Awsm::Component::Binary::PrimitiveType::String
      )
      component.types << Awsm::Component::ComponentAST::Type.new(defined_type)

      # Encode and decode
      encoded = Awsm::Component::Binary::Encoder.encode(component)
      decoded = Awsm::Component::Binary::Parser.new(encoded).parse

      decoded.types.size.should eq(1)
      type_def = decoded.types[0].definition
      type_def.should be_a(Awsm::Component::ComponentAST::DefinedType)
      defined = type_def.as(Awsm::Component::ComponentAST::DefinedType)
      defined.value_type.should eq(Awsm::Component::Binary::PrimitiveType::String)
    end

    it "encodes and decodes record types" do
      component = Awsm::Component::ComponentAST::Component.new

      # Create a record type with two fields
      fields = [
        Awsm::Component::Binary::RecordField.new(
          "name",
          Awsm::Component::Binary::PrimitiveType::String
        ),
        Awsm::Component::Binary::RecordField.new(
          "age",
          Awsm::Component::Binary::PrimitiveType::U32
        ),
      ]
      record_type = Awsm::Component::Binary::RecordType.new(fields)
      defined_type = Awsm::Component::ComponentAST::DefinedType.new(record_type)
      component.types << Awsm::Component::ComponentAST::Type.new(defined_type)

      # Encode and decode
      encoded = Awsm::Component::Binary::Encoder.encode(component)
      decoded = Awsm::Component::Binary::Parser.new(encoded).parse

      decoded.types.size.should eq(1)
      type_def = decoded.types[0].definition.as(Awsm::Component::ComponentAST::DefinedType)
      record = type_def.value_type.as(Awsm::Component::Binary::RecordType)
      record.fields.size.should eq(2)
      record.fields[0].name.should eq("name")
      record.fields[0].type.should eq(Awsm::Component::Binary::PrimitiveType::String)
      record.fields[1].name.should eq("age")
      record.fields[1].type.should eq(Awsm::Component::Binary::PrimitiveType::U32)
    end

    it "encodes and decodes function types" do
      component = Awsm::Component::ComponentAST::Component.new

      # Create a function type: (name: string) -> list<u8>
      params = [
        Awsm::Component::ComponentAST::FunctionParam.new(
          "name",
          Awsm::Component::Binary::PrimitiveType::String
        ),
      ]
      results = [
        Awsm::Component::Binary::ListType.new(
          Awsm::Component::Binary::PrimitiveType::U8
        ).as(Awsm::Component::Binary::ComponentType),
      ]
      func_type = Awsm::Component::ComponentAST::FunctionType.new(params, results)
      component.types << Awsm::Component::ComponentAST::Type.new(func_type)

      # Encode and decode
      encoded = Awsm::Component::Binary::Encoder.encode(component)
      decoded = Awsm::Component::Binary::Parser.new(encoded).parse

      decoded.types.size.should eq(1)
      decoded_func = decoded.types[0].definition.as(Awsm::Component::ComponentAST::FunctionType)
      decoded_func.params.size.should eq(1)
      decoded_func.params[0].name.should eq("name")
      decoded_func.params[0].type.should eq(Awsm::Component::Binary::PrimitiveType::String)
      decoded_func.results.size.should eq(1)
      decoded_func.results[0].should be_a(Awsm::Component::Binary::ListType)
    end
  end

  describe "encoding imports and exports" do
    it "encodes and decodes imports" do
      component = Awsm::Component::ComponentAST::Component.new

      # Add a function import
      import_func = Awsm::Component::ComponentAST::ImportFunc.new(0_u32)
      component.imports << Awsm::Component::ComponentAST::Import.new("log", import_func)

      # Encode and decode
      encoded = Awsm::Component::Binary::Encoder.encode(component)
      decoded = Awsm::Component::Binary::Parser.new(encoded).parse

      decoded.imports.size.should eq(1)
      decoded.imports[0].name.should eq("log")
      decoded.imports[0].descriptor.should be_a(Awsm::Component::ComponentAST::ImportFunc)
    end

    it "encodes and decodes exports" do
      component = Awsm::Component::ComponentAST::Component.new

      # Add a function export
      export_func = Awsm::Component::ComponentAST::ExportFunc.new(0_u32)
      component.exports << Awsm::Component::ComponentAST::Export.new("main", export_func)

      # Encode and decode
      encoded = Awsm::Component::Binary::Encoder.encode(component)
      decoded = Awsm::Component::Binary::Parser.new(encoded).parse

      decoded.exports.size.should eq(1)
      decoded.exports[0].name.should eq("main")
      decoded.exports[0].descriptor.should be_a(Awsm::Component::ComponentAST::ExportFunc)
    end
  end

  describe "encoding canonicals" do
    it "encodes and decodes canonical lift" do
      component = Awsm::Component::ComponentAST::Component.new

      # Add canonical lift
      lift = Awsm::Component::ComponentAST::CanonicalLift.new(
        core_func_index: 0_u32,
        options: [Awsm::Component::ComponentAST::CanonicalOption::UTF8],
        type_index: 0_u32
      )
      component.canonicals << Awsm::Component::ComponentAST::Canonical.new(lift)

      # Encode and decode
      encoded = Awsm::Component::Binary::Encoder.encode(component)
      decoded = Awsm::Component::Binary::Parser.new(encoded).parse

      decoded.canonicals.size.should eq(1)
      decoded.canonicals[0].definition.should be_a(Awsm::Component::ComponentAST::CanonicalLift)
      lift_decoded = decoded.canonicals[0].definition.as(Awsm::Component::ComponentAST::CanonicalLift)
      lift_decoded.core_func_index.should eq(0_u32)
      lift_decoded.type_index.should eq(0_u32)
      lift_decoded.options.should contain(Awsm::Component::ComponentAST::CanonicalOption::UTF8)
    end

    it "encodes and decodes canonical lower" do
      component = Awsm::Component::ComponentAST::Component.new

      # Add canonical lower
      lower = Awsm::Component::ComponentAST::CanonicalLower.new(
        func_index: 0_u32,
        options: [Awsm::Component::ComponentAST::CanonicalOption::UTF16]
      )
      component.canonicals << Awsm::Component::ComponentAST::Canonical.new(lower)

      # Encode and decode
      encoded = Awsm::Component::Binary::Encoder.encode(component)
      decoded = Awsm::Component::Binary::Parser.new(encoded).parse

      decoded.canonicals.size.should eq(1)
      decoded.canonicals[0].definition.should be_a(Awsm::Component::ComponentAST::CanonicalLower)
      lower_decoded = decoded.canonicals[0].definition.as(Awsm::Component::ComponentAST::CanonicalLower)
      lower_decoded.func_index.should eq(0_u32)
      lower_decoded.options.should contain(Awsm::Component::ComponentAST::CanonicalOption::UTF16)
    end
  end
end
