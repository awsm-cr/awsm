require "./reader"
require "./section_parser"
require "../ast/module"

module Awsm::Binary
  # Main parser for WebAssembly modules
  module Parser
    extend self

    # Magic number: \0asm
    MAGIC_NUMBER = 0x6D736100_u32

    # WASM version
    VERSION = 1_u32

    # Parse a WASM module from bytes
    def parse(bytes : Bytes) : AST::Module
      io = IO::Memory.new(bytes)
      reader = Reader.new(io)
      parse_module(reader)
    end

    # Parse a WASM module from IO
    def parse(io : IO) : AST::Module
      reader = Reader.new(io)
      parse_module(reader)
    end

    # Parse a WASM module from a reader
    private def parse_module(reader : Reader) : AST::Module
      # Read and validate magic number
      magic = reader.read_u32_le
      raise InvalidMagic.new unless magic == MAGIC_NUMBER

      # Read and validate version
      version = reader.read_u32_le
      raise InvalidVersion.new(version) unless version == VERSION

      # Parse sections
      mod = AST::Module.new

      until reader.eof?
        section_id_byte = reader.read_byte
        section_size = reader.read_u32

        section_id = begin
          SectionParser::SectionID.new(section_id_byte)
        rescue
          raise UnknownSection.new(section_id_byte)
        end

        case section_id
        when .custom?
          mod.custom_sections << SectionParser.parse_custom_section(reader, section_size)
        when .type?
          mod.types.concat(SectionParser.parse_type_section(reader))
        when .import?
          mod.imports.concat(SectionParser.parse_import_section(reader))
        when .function?
          mod.function_types.concat(SectionParser.parse_function_section(reader))
        when .table?
          mod.tables.concat(SectionParser.parse_table_section(reader))
        when .memory?
          mod.memories.concat(SectionParser.parse_memory_section(reader))
        when .global?
          mod.globals.concat(SectionParser.parse_global_section(reader))
        when .export?
          mod.exports.concat(SectionParser.parse_export_section(reader))
        when .start?
          mod.start = SectionParser.parse_start_section(reader)
        when .element?
          mod.elements.concat(SectionParser.parse_element_section(reader))
        when .code?
          mod.functions.concat(SectionParser.parse_code_section(reader, mod.function_types))
        when .data?
          mod.data.concat(SectionParser.parse_data_section(reader))
        when .data_count?
          # Data count section (post-MVP)
          # Just read the count for now, we'll validate later
          reader.read_u32
        end
      end

      # Validate module structure
      mod.validate_structure

      mod
    end
  end
end
