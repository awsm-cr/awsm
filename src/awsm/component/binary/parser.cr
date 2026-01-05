require "./reader"
require "./type_decoder"
require "../component_ast"

module Awsm::Component::Binary
  # Parser for WebAssembly Component Model binary format.
  #
  # Parses a complete component binary into a `ComponentAST::Component` structure.
  # The parser handles all component sections including modules, instances, types,
  # canonicals, imports, and exports.
  #
  # ## Parsing Process
  #
  # 1. Validate the component preamble (magic, version, layer)
  # 2. Read sections sequentially until EOF
  # 3. For each section, parse according to section type
  # 4. Build up the component AST structure
  #
  # ## Usage
  #
  # ```
  # bytes = File.read("component.wasm")
  # parser = Parser.new(bytes)
  # component = parser.parse
  #
  # # Access parsed data
  # puts "Imports: #{component.imports.size}"
  # puts "Exports: #{component.exports.size}"
  # ```
  #
  # ## Error Handling
  #
  # Raises `ComponentError` if the binary is malformed or contains
  # unsupported features.
  class Parser
    @reader : ComponentReader

    def initialize(bytes : Bytes)
      @reader = ComponentReader.new(bytes)
    end

    # Parse a component binary
    def parse : ComponentAST::Component
      # Validate preamble (magic + version + layer)
      @reader.validate_component_preamble

      component = ComponentAST::Component.new

      # Parse sections
      while !@reader.eof?
        section_id = @reader.read_component_section_id
        section_size = @reader.read_u32

        # Save position to verify we read exactly section_size bytes
        section_start = @reader.position
        section_end = section_start + section_size

        # Parse section based on ID
        case section_id
        when .custom?
          parse_custom_section(section_size)
        when .core_module?
          component.core_modules << parse_core_module_section
        when .core_instance?
          component.core_instances.concat(parse_core_instance_section)
        when .core_type?
          component.core_types.concat(parse_core_type_section)
        when .component?
          component.components.concat(parse_component_section)
        when .instance?
          component.instances.concat(parse_instance_section)
        when .alias?
          component.aliases.concat(parse_alias_section)
        when .type?
          component.types.concat(parse_type_section)
        when .canonical?
          component.canonicals.concat(parse_canonical_section)
        when .start?
          component.start = parse_start_section
        when .import?
          component.imports.concat(parse_import_section)
        when .export?
          component.exports.concat(parse_export_section)
        when .value?
          component.values.concat(parse_value_section)
        else
          raise ComponentError.new("Unknown section ID: #{section_id.value}")
        end

        # Verify we're at the expected position
        if @reader.position != section_end
          raise ComponentError.new("Section #{section_id} size mismatch: expected to be at #{section_end}, but at #{@reader.position}")
        end
      end

      component
    end

    # Parse custom section (metadata, ignored during validation)
    private def parse_custom_section(section_size : UInt32) : Nil
      section_start = @reader.position
      name = @reader.read_name
      # Skip the rest of the custom section data
      bytes_read = @reader.position - section_start
      remaining = section_size - bytes_read
      @reader.read_bytes(remaining.to_i32) if remaining > 0
    end

    # Parse core module section (contains a wrapped core WASM module)
    private def parse_core_module_section : Bytes
      # The section contains a complete core WASM module binary
      # For now, just read the bytes
      module_size = @reader.read_u32
      @reader.read_bytes(module_size.to_i32)
    end

    # Parse core instance section
    private def parse_core_instance_section : Array(ComponentAST::CoreInstance)
      @reader.read_vec do
        parse_core_instance
      end
    end

    # Parse a single core instance
    private def parse_core_instance : ComponentAST::CoreInstance
      module_index = @reader.read_u32
      args = @reader.read_vec do
        name = @reader.read_name
        kind = @reader.read_byte
        index = @reader.read_u32
        ComponentAST::InstantiationArg.new(name, kind, index)
      end
      ComponentAST::CoreInstance.new(module_index, args)
    end

    # Parse core type section
    private def parse_core_type_section : Array(ComponentAST::CoreType)
      @reader.read_vec do
        parse_core_type
      end
    end

    # Parse a single core type
    private def parse_core_type : ComponentAST::CoreType
      type_size = @reader.read_u32
      data = @reader.read_bytes(type_size.to_i32)
      ComponentAST::CoreType.new(data)
    end

    # Parse component section (nested component)
    private def parse_component_section : Array(ComponentAST::Component)
      @reader.read_vec do
        parse_nested_component
      end
    end

    # Parse a single nested component
    private def parse_nested_component : ComponentAST::Component
      component_size = @reader.read_u32
      component_bytes = @reader.read_bytes(component_size.to_i32)

      # Recursively parse the nested component
      nested_parser = Parser.new(component_bytes)
      nested_parser.parse
    end

    # Parse instance section
    private def parse_instance_section : Array(ComponentAST::Instance)
      @reader.read_vec do
        parse_instance
      end
    end

    # Parse a single instance
    private def parse_instance : ComponentAST::Instance
      sort = @reader.read_byte

      instantiation = case sort
                      when 0x00 # Instantiate component
                        component_index = @reader.read_u32
                        args = @reader.read_vec do
                          name = @reader.read_name
                          kind = @reader.read_byte
                          index = @reader.read_u32
                          ComponentAST::InstantiationArg.new(name, kind, index)
                        end
                        ComponentAST::ComponentInstantiation.new(component_index, args)
                      when 0x01 # Instantiate from exports
                        exports = @reader.read_vec do
                          name = @reader.read_name
                          kind = @reader.read_byte
                          index = @reader.read_u32
                          ComponentAST::InlineExport.new(name, kind, index)
                        end
                        ComponentAST::ExportInstantiation.new(exports)
                      else
                        raise ComponentError.new("Unknown instance sort: 0x#{sort.to_s(16)}")
                      end

      ComponentAST::Instance.new(instantiation)
    end

    # Parse alias section
    private def parse_alias_section : Array(ComponentAST::Alias)
      @reader.read_vec do
        parse_alias
      end
    end

    # Parse a single alias
    private def parse_alias : ComponentAST::Alias
      sort = @reader.read_byte

      target = case sort
               when 0x00 # Outer alias
                 outer_count = @reader.read_u32
                 kind = parse_alias_kind
                 index = @reader.read_u32
                 ComponentAST::OuterAlias.new(outer_count, kind, index)
               when 0x01 # Instance export alias
                 instance_index = @reader.read_u32
                 kind = parse_alias_kind
                 name = @reader.read_name
                 ComponentAST::InstanceExportAlias.new(instance_index, kind, name)
               else
                 raise ComponentError.new("Unknown alias sort: 0x#{sort.to_s(16)}")
               end

      ComponentAST::Alias.new(target)
    end

    # Parse alias kind
    private def parse_alias_kind : ComponentAST::AliasKind
      kind_byte = @reader.read_byte
      case kind_byte
      when 0x00
        ComponentAST::AliasKind::CoreModule
      when 0x01
        ComponentAST::AliasKind::CoreType
      when 0x03
        ComponentAST::AliasKind::Type
      when 0x04
        ComponentAST::AliasKind::Func
      when 0x05
        ComponentAST::AliasKind::Value
      when 0x06
        ComponentAST::AliasKind::Component
      when 0x07
        ComponentAST::AliasKind::Instance
      else
        raise ComponentError.new("Unknown alias kind: 0x#{kind_byte.to_s(16)}")
      end
    end

    # Parse type section
    private def parse_type_section : Array(ComponentAST::Type)
      decoder = TypeDecoder.new(@reader)

      # Read vector of type definitions
      @reader.read_vec do
        parse_type_definition(decoder)
      end
    end

    # Parse a single type definition
    private def parse_type_definition(decoder : TypeDecoder) : ComponentAST::Type
      opcode = @reader.read_byte

      definition = case opcode
                   when 0x40 # Defined type
                     value_type = decoder.decode_valtype
                     ComponentAST::DefinedType.new(value_type)
                   when 0x41 # Function type
                     parse_function_type(decoder)
                   when 0x42 # Component type
                     # TODO: Implement component type parsing
                     ComponentAST::ComponentType.new
                   when 0x43 # Instance type
                     # TODO: Implement instance type parsing
                     ComponentAST::InstanceType.new
                   when 0x3f # Resource type
                     parse_resource_type
                   else
                     raise ComponentError.new("Unknown type definition opcode: 0x#{opcode.to_s(16)}")
                   end

      ComponentAST::Type.new(definition)
    end

    # Parse function type
    private def parse_function_type(decoder : TypeDecoder) : ComponentAST::FunctionType
      # Read parameters
      params = @reader.read_vec do
        name = @reader.read_name
        param_type = decoder.decode_valtype
        ComponentAST::FunctionParam.new(name, param_type)
      end

      # Read results
      results = @reader.read_vec do
        decoder.decode_valtype
      end

      ComponentAST::FunctionType.new(params, results)
    end

    # Parse resource type
    private def parse_resource_type : ComponentAST::ResourceType
      # Resource can have optional representation and destructor
      has_rep = @reader.read_byte
      rep = has_rep == 1 ? ComponentValType.from_value(@reader.read_byte) : nil

      has_dtor = @reader.read_byte
      dtor = has_dtor == 1 ? @reader.read_u32 : nil

      ComponentAST::ResourceType.new(rep, dtor)
    end

    # Parse canonical section (ABI adapters)
    private def parse_canonical_section : Array(ComponentAST::Canonical)
      @reader.read_vec do
        parse_canonical_function
      end
    end

    # Parse a single canonical function
    private def parse_canonical_function : ComponentAST::Canonical
      opcode = @reader.read_byte

      definition = case opcode
                   when 0x00 # Lift
                     parse_canonical_lift
                   when 0x01 # Lower
                     parse_canonical_lower
                   when 0x02 # Resource.new
                     resource_index = @reader.read_u32
                     ComponentAST::CanonicalResourceNew.new(resource_index)
                   when 0x03 # Resource.drop
                     resource_index = @reader.read_u32
                     ComponentAST::CanonicalResourceDrop.new(resource_index)
                   when 0x04 # Resource.rep
                     resource_index = @reader.read_u32
                     ComponentAST::CanonicalResourceRep.new(resource_index)
                   else
                     raise ComponentError.new("Unknown canonical function opcode: 0x#{opcode.to_s(16)}")
                   end

      ComponentAST::Canonical.new(definition)
    end

    # Parse canonical lift
    private def parse_canonical_lift : ComponentAST::CanonicalLift
      core_func_index = @reader.read_u32
      options = parse_canonical_options
      type_index = @reader.read_u32
      ComponentAST::CanonicalLift.new(core_func_index, options, type_index)
    end

    # Parse canonical lower
    private def parse_canonical_lower : ComponentAST::CanonicalLower
      func_index = @reader.read_u32
      options = parse_canonical_options
      ComponentAST::CanonicalLower.new(func_index, options)
    end

    # Parse canonical options
    private def parse_canonical_options : Array(ComponentAST::CanonicalOption)
      @reader.read_vec do
        opcode = @reader.read_byte
        case opcode
        when 0x00
          ComponentAST::CanonicalOption::UTF8
        when 0x01
          ComponentAST::CanonicalOption::UTF16
        when 0x02
          ComponentAST::CanonicalOption::CompactUTF16
        when 0x03
          # Memory option followed by memory index
          _memory_index = @reader.read_u32
          ComponentAST::CanonicalOption::Memory
        when 0x04
          # Realloc option followed by function index
          _func_index = @reader.read_u32
          ComponentAST::CanonicalOption::Realloc
        when 0x05
          # PostReturn option followed by function index
          _func_index = @reader.read_u32
          ComponentAST::CanonicalOption::PostReturn
        else
          raise ComponentError.new("Unknown canonical option: 0x#{opcode.to_s(16)}")
        end
      end
    end

    # Parse start section
    private def parse_start_section : ComponentAST::Start
      func_index = @reader.read_u32
      args = @reader.read_vec do
        @reader.read_u32
      end
      # Result count (usually 0, can be ignored for now)
      _result_count = @reader.read_u32
      ComponentAST::Start.new(func_index, args)
    end

    # Parse import section
    private def parse_import_section : Array(ComponentAST::Import)
      @reader.read_vec do
        name = @reader.read_name
        descriptor = parse_import_descriptor
        ComponentAST::Import.new(name, descriptor)
      end
    end

    # Parse import descriptor
    private def parse_import_descriptor : ComponentAST::ImportDescriptor
      sort = @reader.read_byte

      case sort
      when 0x00 # Core module
        type_index = @reader.read_u32
        ComponentAST::ImportCoreModule.new(type_index)
      when 0x01 # Func
        type_index = @reader.read_u32
        ComponentAST::ImportFunc.new(type_index)
      when 0x02 # Value
        type_index = @reader.read_u32
        ComponentAST::ImportValue.new(type_index)
      when 0x03 # Type
        bounds = @reader.read_byte
        # For now, only support Eq (0x00)
        if bounds != 0x00
          raise ComponentError.new("Unsupported type bounds: 0x#{bounds.to_s(16)}")
        end
        ComponentAST::ImportType.new(ComponentAST::TypeBounds::Eq)
      when 0x04 # Component
        type_index = @reader.read_u32
        ComponentAST::ImportComponent.new(type_index)
      when 0x05 # Instance
        type_index = @reader.read_u32
        ComponentAST::ImportInstance.new(type_index)
      else
        raise ComponentError.new("Unknown import descriptor sort: 0x#{sort.to_s(16)}")
      end
    end

    # Parse export section
    private def parse_export_section : Array(ComponentAST::Export)
      @reader.read_vec do
        name = @reader.read_name
        descriptor = parse_export_descriptor
        ComponentAST::Export.new(name, descriptor)
      end
    end

    # Parse export descriptor
    private def parse_export_descriptor : ComponentAST::ExportDescriptor
      sort = @reader.read_byte

      case sort
      when 0x00 # Core module
        index = @reader.read_u32
        ComponentAST::ExportCoreModule.new(index)
      when 0x01 # Func
        index = @reader.read_u32
        ComponentAST::ExportFunc.new(index)
      when 0x02 # Value
        index = @reader.read_u32
        ComponentAST::ExportValue.new(index)
      when 0x03 # Type
        index = @reader.read_u32
        ComponentAST::ExportType.new(index)
      when 0x04 # Component
        index = @reader.read_u32
        ComponentAST::ExportComponent.new(index)
      when 0x05 # Instance
        index = @reader.read_u32
        ComponentAST::ExportInstance.new(index)
      else
        raise ComponentError.new("Unknown export descriptor sort: 0x#{sort.to_s(16)}")
      end
    end

    # Parse value section (gated feature)
    private def parse_value_section : Array(ComponentAST::Value)
      @reader.read_vec do
        parse_value
      end
    end

    # Parse a single value
    private def parse_value : ComponentAST::Value
      type_index = @reader.read_u32
      value_size = @reader.read_u32
      data = @reader.read_bytes(value_size.to_i32)
      ComponentAST::Value.new(type_index, data)
    end
  end
end
