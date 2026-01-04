require "./writer"
require "./section_encoder"
require "../ast/module"

module Awsm::Binary
  # Main encoder for WebAssembly modules
  module Encoder
    extend self

    # Magic number: \0asm
    MAGIC_NUMBER = 0x6D736100_u32

    # WASM version
    VERSION = 1_u32

    # Encode a WASM module to bytes
    def encode(module_ast : AST::Module) : Bytes
      io = IO::Memory.new
      encode(module_ast, io)
      io.to_slice
    end

    # Encode a WASM module to IO
    def encode(module_ast : AST::Module, io : IO) : Nil
      writer = Writer.new(io)

      # Write magic number and version
      writer.write_u32_le(MAGIC_NUMBER)
      writer.write_u32_le(VERSION)

      # Write sections in order
      # Custom sections can appear anywhere, but we'll write them at the beginning
      module_ast.custom_sections.each do |custom|
        SectionEncoder.encode_custom_section(writer, custom)
      end

      # Standard sections must appear in this order
      SectionEncoder.encode_type_section(writer, module_ast.types)
      SectionEncoder.encode_import_section(writer, module_ast.imports)
      SectionEncoder.encode_function_section(writer, module_ast.function_types)
      SectionEncoder.encode_table_section(writer, module_ast.tables)
      SectionEncoder.encode_memory_section(writer, module_ast.memories)
      SectionEncoder.encode_global_section(writer, module_ast.globals)
      SectionEncoder.encode_export_section(writer, module_ast.exports)
      SectionEncoder.encode_start_section(writer, module_ast.start)
      SectionEncoder.encode_element_section(writer, module_ast.elements)
      SectionEncoder.encode_code_section(writer, module_ast.functions)
      SectionEncoder.encode_data_section(writer, module_ast.data)
    end
  end
end
