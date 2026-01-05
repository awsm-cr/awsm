require "./writer"
require "./type_encoder"
require "../component_ast"

module Awsm::Component::Binary
  # Encoder for WebAssembly Component Model binaries.
  #
  # Encodes a `ComponentAST::Component` structure into a valid component binary.
  # The encoder handles all sections and ensures proper ordering and encoding.
  #
  # ## Encoding Process
  #
  # 1. Write component preamble (magic + version + layer)
  # 2. Write each section with proper size prefix
  # 3. Recursively encode nested components
  # 4. Return complete binary
  #
  # ## Usage
  #
  # ```
  # component = ComponentAST::Component.new
  # # ... build component structure
  # bytes = Encoder.encode(component)
  # File.write("output.wasm", bytes)
  # ```
  #
  # The encoder produces binaries compatible with the Component Model specification.
  module Encoder
    extend self

    # Encode a component to bytes.
    #
    # Returns a `Bytes` object containing the complete component binary.
    def encode(component : ComponentAST::Component) : Bytes
      io = IO::Memory.new
      encode(component, io)
      io.to_slice
    end

    # Encode a component to IO
    def encode(component : ComponentAST::Component, io : IO) : Nil
      writer = ComponentWriter.new(io)

      # Write preamble (magic + version + layer)
      writer.write_component_preamble

      # Write sections in order
      # Note: Custom sections can appear anywhere, but we skip them for now

      # Each core module gets its own section (not a vector)
      component.core_modules.each do |module_bytes|
        encode_core_module_section(writer, module_bytes)
      end
      encode_core_instance_section(writer, component.core_instances) unless component.core_instances.empty?
      encode_core_type_section(writer, component.core_types) unless component.core_types.empty?
      encode_component_section(writer, component.components) unless component.components.empty?
      encode_instance_section(writer, component.instances) unless component.instances.empty?
      encode_alias_section(writer, component.aliases) unless component.aliases.empty?
      encode_type_section(writer, component.types) unless component.types.empty?
      encode_canonical_section(writer, component.canonicals) unless component.canonicals.empty?
      if start = component.start
        encode_start_section(writer, start)
      end
      encode_import_section(writer, component.imports) unless component.imports.empty?
      encode_export_section(writer, component.exports) unless component.exports.empty?
      encode_value_section(writer, component.values) unless component.values.empty?
    end

    # Encode core module section
    # Note: Each core module gets its own section (not a vector)
    private def encode_core_module_section(writer : ComponentWriter, module_bytes : Bytes) : Nil
      write_section(writer, ComponentSectionId::CoreModule) do |section_writer|
        section_writer.write_u32(module_bytes.size.to_u32)
        section_writer.write_bytes(module_bytes)
      end
    end

    # Encode core instance section
    private def encode_core_instance_section(writer : ComponentWriter, core_instances : Array(ComponentAST::CoreInstance)) : Nil
      write_section(writer, ComponentSectionId::CoreInstance) do |section_writer|
        section_writer.write_vector(core_instances) do |instance|
          section_writer.write_u32(instance.module_index)
          section_writer.write_vector(instance.args) do |arg|
            section_writer.write_name(arg.name)
            section_writer.write_byte(arg.kind)
            section_writer.write_u32(arg.index)
          end
        end
      end
    end

    # Encode core type section
    private def encode_core_type_section(writer : ComponentWriter, core_types : Array(ComponentAST::CoreType)) : Nil
      write_section(writer, ComponentSectionId::CoreType) do |section_writer|
        section_writer.write_vector(core_types) do |core_type|
          section_writer.write_u32(core_type.data.size.to_u32)
          section_writer.write_bytes(core_type.data)
        end
      end
    end

    # Encode component section (nested components)
    private def encode_component_section(writer : ComponentWriter, components : Array(ComponentAST::Component)) : Nil
      write_section(writer, ComponentSectionId::Component) do |section_writer|
        section_writer.write_vector(components) do |nested_component|
          # Recursively encode nested component
          nested_bytes = encode(nested_component)
          section_writer.write_u32(nested_bytes.size.to_u32)
          section_writer.write_bytes(nested_bytes)
        end
      end
    end

    # Encode instance section
    private def encode_instance_section(writer : ComponentWriter, instances : Array(ComponentAST::Instance)) : Nil
      write_section(writer, ComponentSectionId::Instance) do |section_writer|
        section_writer.write_vector(instances) do |instance|
          case instantiation = instance.instantiation
          when ComponentAST::ComponentInstantiation
            section_writer.write_byte(0x00_u8)
            section_writer.write_u32(instantiation.component_index)
            section_writer.write_vector(instantiation.args) do |arg|
              section_writer.write_name(arg.name)
              section_writer.write_byte(arg.kind)
              section_writer.write_u32(arg.index)
            end
          when ComponentAST::ExportInstantiation
            section_writer.write_byte(0x01_u8)
            section_writer.write_vector(instantiation.exports) do |export|
              section_writer.write_name(export.name)
              section_writer.write_byte(export.kind)
              section_writer.write_u32(export.index)
            end
          end
        end
      end
    end

    # Encode alias section
    private def encode_alias_section(writer : ComponentWriter, aliases : Array(ComponentAST::Alias)) : Nil
      write_section(writer, ComponentSectionId::Alias) do |section_writer|
        section_writer.write_vector(aliases) do |alias_entry|
          case target = alias_entry.target
          when ComponentAST::OuterAlias
            section_writer.write_byte(0x00_u8)
            section_writer.write_u32(target.outer_count)
            section_writer.write_alias_kind(target.kind)
            section_writer.write_u32(target.index)
          when ComponentAST::InstanceExportAlias
            section_writer.write_byte(0x01_u8)
            section_writer.write_u32(target.instance_index)
            section_writer.write_alias_kind(target.kind)
            section_writer.write_name(target.name)
          end
        end
      end
    end

    # Encode type section
    private def encode_type_section(writer : ComponentWriter, types : Array(ComponentAST::Type)) : Nil
      write_section(writer, ComponentSectionId::Type) do |section_writer|
        type_encoder = TypeEncoder.new(section_writer)

        section_writer.write_vector(types) do |type|
          case definition = type.definition
          when ComponentAST::DefinedType
            section_writer.write_byte(0x40_u8)
            type_encoder.encode_valtype(definition.value_type)
          when ComponentAST::FunctionType
            section_writer.write_byte(0x41_u8)
            encode_function_type(section_writer, type_encoder, definition)
          when ComponentAST::ComponentType
            section_writer.write_byte(0x42_u8)
            # TODO: Implement component type encoding
          when ComponentAST::InstanceType
            section_writer.write_byte(0x43_u8)
            # TODO: Implement instance type encoding
          when ComponentAST::ResourceType
            section_writer.write_byte(0x3f_u8)
            encode_resource_type(section_writer, definition)
          end
        end
      end
    end

    # Encode function type
    private def encode_function_type(writer : ComponentWriter, encoder : TypeEncoder, func_type : ComponentAST::FunctionType) : Nil
      writer.write_vector(func_type.params) do |param|
        writer.write_name(param.name)
        encoder.encode_valtype(param.type)
      end

      writer.write_vector(func_type.results) do |result_type|
        encoder.encode_valtype(result_type)
      end
    end

    # Encode resource type
    private def encode_resource_type(writer : ComponentWriter, resource_type : ComponentAST::ResourceType) : Nil
      if rep = resource_type.rep
        writer.write_byte(0x01_u8)
        writer.write_byte(rep.value)
      else
        writer.write_byte(0x00_u8)
      end

      if dtor = resource_type.dtor
        writer.write_byte(0x01_u8)
        writer.write_u32(dtor)
      else
        writer.write_byte(0x00_u8)
      end
    end

    # Encode canonical section
    private def encode_canonical_section(writer : ComponentWriter, canonicals : Array(ComponentAST::Canonical)) : Nil
      write_section(writer, ComponentSectionId::Canonical) do |section_writer|
        section_writer.write_vector(canonicals) do |canonical|
          case definition = canonical.definition
          when ComponentAST::CanonicalLift
            section_writer.write_byte(0x00_u8)
            section_writer.write_u32(definition.core_func_index)
            encode_canonical_options(section_writer, definition.options)
            section_writer.write_u32(definition.type_index)
          when ComponentAST::CanonicalLower
            section_writer.write_byte(0x01_u8)
            section_writer.write_u32(definition.func_index)
            encode_canonical_options(section_writer, definition.options)
          when ComponentAST::CanonicalResourceNew
            section_writer.write_byte(0x02_u8)
            section_writer.write_u32(definition.resource_index)
          when ComponentAST::CanonicalResourceDrop
            section_writer.write_byte(0x03_u8)
            section_writer.write_u32(definition.resource_index)
          when ComponentAST::CanonicalResourceRep
            section_writer.write_byte(0x04_u8)
            section_writer.write_u32(definition.resource_index)
          end
        end
      end
    end

    # Encode canonical options
    private def encode_canonical_options(writer : ComponentWriter, options : Array(ComponentAST::CanonicalOption)) : Nil
      writer.write_vector(options) do |option|
        writer.write_canonical_option(option)
      end
    end

    # Encode start section
    private def encode_start_section(writer : ComponentWriter, start : ComponentAST::Start) : Nil
      write_section(writer, ComponentSectionId::Start) do |section_writer|
        section_writer.write_u32(start.func_index)
        section_writer.write_vector(start.args) do |arg|
          section_writer.write_u32(arg)
        end
        # Result count (usually 0)
        section_writer.write_u32(0_u32)
      end
    end

    # Encode import section
    private def encode_import_section(writer : ComponentWriter, imports : Array(ComponentAST::Import)) : Nil
      write_section(writer, ComponentSectionId::Import) do |section_writer|
        section_writer.write_vector(imports) do |import|
          section_writer.write_name(import.name)
          encode_import_descriptor(section_writer, import.descriptor)
        end
      end
    end

    # Encode import descriptor
    private def encode_import_descriptor(writer : ComponentWriter, descriptor : ComponentAST::ImportDescriptor) : Nil
      case descriptor
      when ComponentAST::ImportCoreModule
        writer.write_byte(0x00_u8)
        writer.write_u32(descriptor.type_index)
      when ComponentAST::ImportFunc
        writer.write_byte(0x01_u8)
        writer.write_u32(descriptor.type_index)
      when ComponentAST::ImportValue
        writer.write_byte(0x02_u8)
        writer.write_u32(descriptor.type_index)
      when ComponentAST::ImportType
        writer.write_byte(0x03_u8)
        # Only Eq bounds supported for now
        writer.write_byte(0x00_u8)
      when ComponentAST::ImportComponent
        writer.write_byte(0x04_u8)
        writer.write_u32(descriptor.type_index)
      when ComponentAST::ImportInstance
        writer.write_byte(0x05_u8)
        writer.write_u32(descriptor.type_index)
      end
    end

    # Encode export section
    private def encode_export_section(writer : ComponentWriter, exports : Array(ComponentAST::Export)) : Nil
      write_section(writer, ComponentSectionId::Export) do |section_writer|
        section_writer.write_vector(exports) do |export|
          section_writer.write_name(export.name)
          encode_export_descriptor(section_writer, export.descriptor)
        end
      end
    end

    # Encode export descriptor
    private def encode_export_descriptor(writer : ComponentWriter, descriptor : ComponentAST::ExportDescriptor) : Nil
      case descriptor
      when ComponentAST::ExportCoreModule
        writer.write_byte(0x00_u8)
        writer.write_u32(descriptor.index)
      when ComponentAST::ExportFunc
        writer.write_byte(0x01_u8)
        writer.write_u32(descriptor.index)
      when ComponentAST::ExportValue
        writer.write_byte(0x02_u8)
        writer.write_u32(descriptor.index)
      when ComponentAST::ExportType
        writer.write_byte(0x03_u8)
        writer.write_u32(descriptor.index)
      when ComponentAST::ExportComponent
        writer.write_byte(0x04_u8)
        writer.write_u32(descriptor.index)
      when ComponentAST::ExportInstance
        writer.write_byte(0x05_u8)
        writer.write_u32(descriptor.index)
      end
    end

    # Encode value section
    private def encode_value_section(writer : ComponentWriter, values : Array(ComponentAST::Value)) : Nil
      write_section(writer, ComponentSectionId::Value) do |section_writer|
        section_writer.write_vector(values) do |value|
          section_writer.write_u32(value.type_index)
          section_writer.write_u32(value.data.size.to_u32)
          section_writer.write_bytes(value.data)
        end
      end
    end

    # Helper: write a section with size prefix
    private def write_section(writer : ComponentWriter, section_id : ComponentSectionId, &block) : Nil
      writer.write_component_section_id(section_id)

      # Write section content to a buffer to calculate size
      buffer = IO::Memory.new
      temp_writer = ComponentWriter.new(buffer)
      yield temp_writer

      # Write size and content
      size = buffer.pos
      buffer.rewind
      section_bytes = Bytes.new(size)
      buffer.read_fully(section_bytes)

      writer.write_u32(section_bytes.size.to_u32)
      writer.write_bytes(section_bytes)
    end
  end
end
