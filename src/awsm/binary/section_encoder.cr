require "./writer"
require "./instruction_encoder"
require "../ast/module"

module Awsm::Binary
  # Encoder for WebAssembly module sections
  module SectionEncoder
    extend self

    # Section IDs (from spec)
    enum SectionID : UInt8
      Custom    =  0
      Type      =  1
      Import    =  2
      Function  =  3
      Table     =  4
      Memory    =  5
      Global    =  6
      Export    =  7
      Start     =  8
      Element   =  9
      Code      = 10
      Data      = 11
      DataCount = 12 # Post-MVP
    end

    # Encode type section
    def encode_type_section(writer : Writer, types : Array(FuncType)) : Nil
      return if types.empty?

      write_section(writer, SectionID::Type) do |section_writer|
        section_writer.write_vector(types) do |func_type|
          section_writer.write_func_type(func_type)
        end
      end
    end

    # Encode import section
    def encode_import_section(writer : Writer, imports : Array(AST::Import)) : Nil
      return if imports.empty?

      write_section(writer, SectionID::Import) do |section_writer|
        section_writer.write_vector(imports) do |import|
          section_writer.write_name(import.module_name)
          section_writer.write_name(import.name)

          case import.kind
          when .function?
            section_writer.write_byte(0x00_u8)
            descriptor = import.descriptor.as(AST::Import::FunctionImport)
            section_writer.write_u32(descriptor.type_idx)
          when .table?
            section_writer.write_byte(0x01_u8)
            descriptor = import.descriptor.as(AST::Import::TableImport)
            section_writer.write_table_type(descriptor.table_type)
          when .memory?
            section_writer.write_byte(0x02_u8)
            descriptor = import.descriptor.as(AST::Import::MemoryImport)
            section_writer.write_mem_type(descriptor.mem_type)
          when .global?
            section_writer.write_byte(0x03_u8)
            descriptor = import.descriptor.as(AST::Import::GlobalImport)
            section_writer.write_global_type(descriptor.global_type)
          end
        end
      end
    end

    # Encode function section (type indices for function bodies)
    def encode_function_section(writer : Writer, type_indices : Array(UInt32)) : Nil
      return if type_indices.empty?

      write_section(writer, SectionID::Function) do |section_writer|
        section_writer.write_vector(type_indices) do |type_idx|
          section_writer.write_u32(type_idx)
        end
      end
    end

    # Encode table section
    def encode_table_section(writer : Writer, tables : Array(TableType)) : Nil
      return if tables.empty?

      write_section(writer, SectionID::Table) do |section_writer|
        section_writer.write_vector(tables) do |table_type|
          section_writer.write_table_type(table_type)
        end
      end
    end

    # Encode memory section
    def encode_memory_section(writer : Writer, memories : Array(MemType)) : Nil
      return if memories.empty?

      write_section(writer, SectionID::Memory) do |section_writer|
        section_writer.write_vector(memories) do |mem_type|
          section_writer.write_mem_type(mem_type)
        end
      end
    end

    # Encode global section
    def encode_global_section(writer : Writer, globals : Array(AST::Global)) : Nil
      return if globals.empty?

      write_section(writer, SectionID::Global) do |section_writer|
        section_writer.write_vector(globals) do |global|
          section_writer.write_global_type(global.global_type)
          InstructionEncoder.encode_expression(section_writer, global.init)
        end
      end
    end

    # Encode export section
    def encode_export_section(writer : Writer, exports : Array(AST::Export)) : Nil
      return if exports.empty?

      write_section(writer, SectionID::Export) do |section_writer|
        section_writer.write_vector(exports) do |export|
          section_writer.write_name(export.name)
          section_writer.write_byte(export.kind.value)
          section_writer.write_u32(export.index)
        end
      end
    end

    # Encode start section
    def encode_start_section(writer : Writer, start_func : UInt32?) : Nil
      return unless start_func

      write_section(writer, SectionID::Start) do |section_writer|
        section_writer.write_u32(start_func)
      end
    end

    # Encode element section
    def encode_element_section(writer : Writer, elements : Array(AST::Element)) : Nil
      return if elements.empty?

      write_section(writer, SectionID::Element) do |section_writer|
        section_writer.write_vector(elements) do |elem|
          case elem.mode
          when .active?
            # Active element with table index 0 (legacy format)
            if elem.table_idx == 0 && elem.elem_type.func_ref?
              section_writer.write_byte(0x00_u8)
              if offset = elem.offset
                InstructionEncoder.encode_expression(section_writer, offset)
              end
              section_writer.write_vector(elem.init) do |init_expr|
                # Legacy format expects just function indices
                InstructionEncoder.encode_expression(section_writer, init_expr)
              end
            else
              # Active element with explicit table index
              section_writer.write_byte(0x02_u8)
              section_writer.write_u32(elem.table_idx || 0_u32)
              if offset = elem.offset
                InstructionEncoder.encode_expression(section_writer, offset)
              end
              section_writer.write_byte(0x00_u8) # elemkind = funcref
              section_writer.write_vector(elem.init) do |init_expr|
                InstructionEncoder.encode_expression(section_writer, init_expr)
              end
            end
          when .passive?
            section_writer.write_byte(0x01_u8)
            section_writer.write_byte(0x00_u8) # elemkind = funcref
            section_writer.write_vector(elem.init) do |init_expr|
              InstructionEncoder.encode_expression(section_writer, init_expr)
            end
          when .declarative?
            section_writer.write_byte(0x03_u8)
            section_writer.write_byte(0x00_u8) # elemkind = funcref
            section_writer.write_vector(elem.init) do |init_expr|
              InstructionEncoder.encode_expression(section_writer, init_expr)
            end
          end
        end
      end
    end

    # Encode code section (function bodies)
    def encode_code_section(writer : Writer, functions : Array(AST::Function)) : Nil
      return if functions.empty?

      write_section(writer, SectionID::Code) do |section_writer|
        section_writer.write_vector(functions) do |func|
          # Function body is itself a size-prefixed blob
          encode_function_body(section_writer, func)
        end
      end
    end

    # Encode data section
    def encode_data_section(writer : Writer, data : Array(AST::Data)) : Nil
      return if data.empty?

      write_section(writer, SectionID::Data) do |section_writer|
        section_writer.write_vector(data) do |segment|
          case segment.mode
          when .active?
            section_writer.write_byte(0x00_u8)
            if offset = segment.offset
              InstructionEncoder.encode_expression(section_writer, offset)
            end
            section_writer.write_u32(segment.init.size.to_u32)
            section_writer.write_bytes(segment.init)
          when .passive?
            section_writer.write_byte(0x01_u8)
            section_writer.write_u32(segment.init.size.to_u32)
            section_writer.write_bytes(segment.init)
          end
        end
      end
    end

    # Encode custom section
    def encode_custom_section(writer : Writer, custom : AST::CustomSection) : Nil
      write_section(writer, SectionID::Custom) do |section_writer|
        section_writer.write_name(custom.name)
        section_writer.write_bytes(custom.data)
      end
    end

    # Helper: write a section with size prefix
    private def write_section(writer : Writer, section_id : SectionID, &block) : Nil
      writer.write_byte(section_id.value)

      # Write section content to a buffer to calculate size
      buffer = IO::Memory.new
      temp_writer = Writer.new(buffer)
      yield temp_writer

      # Write size and content
      # Get the bytes that were written to the buffer
      size = buffer.pos
      buffer.rewind
      section_bytes = Bytes.new(size)
      buffer.read_fully(section_bytes)

      writer.write_u32(section_bytes.size.to_u32)
      writer.write_bytes(section_bytes)
    end

    # Helper: encode function body with locals compression
    private def encode_function_body(writer : Writer, func : AST::Function) : Nil
      # Function code is size-prefixed
      buffer = IO::Memory.new
      temp_writer = Writer.new(buffer)

      # Encode locals with RLE compression
      # Group consecutive locals of the same type
      compressed_locals = compress_locals(func.locals)
      temp_writer.write_vector(compressed_locals) do |local|
        temp_writer.write_u32(local[:count])
        temp_writer.write_value_type(local[:type])
      end

      # Encode function body
      InstructionEncoder.encode_expression(temp_writer, func.body)

      # Write size-prefixed body
      # Get the bytes that were written to the buffer
      size = buffer.pos
      buffer.rewind
      body_bytes = Bytes.new(size)
      buffer.read_fully(body_bytes)

      writer.write_u32(body_bytes.size.to_u32)
      writer.write_bytes(body_bytes)
    end

    # Compress locals using run-length encoding
    private def compress_locals(locals : Array(ValueType)) : Array(NamedTuple(count: UInt32, type: ValueType))
      return [] of NamedTuple(count: UInt32, type: ValueType) if locals.empty?

      compressed = [] of NamedTuple(count: UInt32, type: ValueType)
      current_type = locals[0]
      count = 1_u32

      locals[1..].each do |local_type|
        if local_type == current_type
          count += 1
        else
          compressed << {count: count, type: current_type}
          current_type = local_type
          count = 1_u32
        end
      end

      # Add the last group
      compressed << {count: count, type: current_type}
      compressed
    end
  end
end
