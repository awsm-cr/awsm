require "./reader"
require "./instruction_parser"
require "../ast/module"

module Awsm::Binary
  # Parser for WASM module sections
  module SectionParser
    extend self

    # Section IDs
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

    # Parse custom section
    def parse_custom_section(reader : Reader, size : UInt32) : AST::CustomSection
      name = reader.read_name
      # Read remaining bytes as data
      remaining = size - (name.bytesize + LEB128.encoded_size(name.bytesize.to_u32))
      data = reader.read_bytes(remaining.to_i32)
      AST::CustomSection.new(name, data)
    end

    # Parse type section
    def parse_type_section(reader : Reader) : Array(FuncType)
      reader.read_vector { reader.read_func_type }
    end

    # Parse import section
    def parse_import_section(reader : Reader) : Array(AST::Import)
      reader.read_vector { parse_import(reader) }
    end

    private def parse_import(reader : Reader) : AST::Import
      module_name = reader.read_name
      name = reader.read_name
      kind_byte = reader.read_byte

      case kind_byte
      when 0x00 # function
        type_idx = reader.read_u32
        descriptor = AST::Import::FunctionImport.new(type_idx)
        AST::Import.new(module_name, name, AST::Import::ImportKind::Function, descriptor)
      when 0x01 # table
        table_type = reader.read_table_type
        descriptor = AST::Import::TableImport.new(table_type)
        AST::Import.new(module_name, name, AST::Import::ImportKind::Table, descriptor)
      when 0x02 # memory
        mem_type = reader.read_mem_type
        descriptor = AST::Import::MemoryImport.new(mem_type)
        AST::Import.new(module_name, name, AST::Import::ImportKind::Memory, descriptor)
      when 0x03 # global
        global_type = reader.read_global_type
        descriptor = AST::Import::GlobalImport.new(global_type)
        AST::Import.new(module_name, name, AST::Import::ImportKind::Global, descriptor)
      else
        raise ParseError.new("Invalid import kind: 0x#{kind_byte.to_s(16)}")
      end
    end

    # Parse function section (just type indices)
    def parse_function_section(reader : Reader) : Array(UInt32)
      reader.read_vector { reader.read_u32 }
    end

    # Parse table section
    def parse_table_section(reader : Reader) : Array(TableType)
      reader.read_vector { reader.read_table_type }
    end

    # Parse memory section
    def parse_memory_section(reader : Reader) : Array(MemType)
      reader.read_vector { reader.read_mem_type }
    end

    # Parse global section
    def parse_global_section(reader : Reader) : Array(AST::Global)
      reader.read_vector { parse_global(reader) }
    end

    private def parse_global(reader : Reader) : AST::Global
      global_type = reader.read_global_type
      init = InstructionParser.parse_expression(reader)
      AST::Global.new(global_type, init)
    end

    # Parse export section
    def parse_export_section(reader : Reader) : Array(AST::Export)
      reader.read_vector { parse_export(reader) }
    end

    private def parse_export(reader : Reader) : AST::Export
      name = reader.read_name
      kind = ExternalKind.from_byte(reader.read_byte)
      index = reader.read_u32
      AST::Export.new(name, kind, index)
    end

    # Parse start section
    def parse_start_section(reader : Reader) : UInt32
      reader.read_u32
    end

    # Parse element section
    def parse_element_section(reader : Reader) : Array(AST::Element)
      reader.read_vector { parse_element(reader) }
    end

    private def parse_element(reader : Reader) : AST::Element
      flags = reader.read_u32

      case flags
      when 0 # Active with table index 0, funcidx expressions
        offset = InstructionParser.parse_expression(reader)
        init = reader.read_vector do
          func_idx = reader.read_u32
          [AST::RefFuncInstruction.new(func_idx).as(AST::Instruction)]
        end
        AST::Element.active(0_u32, offset, ValueType::FuncRef, init)
      when 1                        # Passive, elemkind, funcidx expressions
        elemkind = reader.read_byte # 0x00 = funcref
        init = reader.read_vector do
          func_idx = reader.read_u32
          [AST::RefFuncInstruction.new(func_idx).as(AST::Instruction)]
        end
        AST::Element.passive(ValueType::FuncRef, init)
      when 2 # Active with explicit table index, funcidx expressions
        table_idx = reader.read_u32
        offset = InstructionParser.parse_expression(reader)
        elemkind = reader.read_byte
        init = reader.read_vector do
          func_idx = reader.read_u32
          [AST::RefFuncInstruction.new(func_idx).as(AST::Instruction)]
        end
        AST::Element.active(table_idx, offset, ValueType::FuncRef, init)
      when 3 # Declarative, elemkind, funcidx expressions
        elemkind = reader.read_byte
        init = reader.read_vector do
          func_idx = reader.read_u32
          [AST::RefFuncInstruction.new(func_idx).as(AST::Instruction)]
        end
        AST::Element.declarative(ValueType::FuncRef, init)
      when 4 # Active with table index 0, expression initializers
        offset = InstructionParser.parse_expression(reader)
        init = reader.read_vector { InstructionParser.parse_expression(reader) }
        AST::Element.active(0_u32, offset, ValueType::FuncRef, init)
      when 5 # Passive, reftype, expression initializers
        ref_type = reader.read_value_type
        init = reader.read_vector { InstructionParser.parse_expression(reader) }
        AST::Element.passive(ref_type, init)
      when 6 # Active with explicit table index, expression initializers
        table_idx = reader.read_u32
        offset = InstructionParser.parse_expression(reader)
        ref_type = reader.read_value_type
        init = reader.read_vector { InstructionParser.parse_expression(reader) }
        AST::Element.active(table_idx, offset, ref_type, init)
      when 7 # Declarative, reftype, expression initializers
        ref_type = reader.read_value_type
        init = reader.read_vector { InstructionParser.parse_expression(reader) }
        AST::Element.declarative(ref_type, init)
      else
        raise ParseError.new("Invalid element flags: #{flags}")
      end
    end

    # Parse code section
    def parse_code_section(reader : Reader, type_indices : Array(UInt32)) : Array(AST::Function)
      count = reader.read_u32
      Array(AST::Function).new(count.to_i32) do |i|
        parse_function_body(reader, type_indices[i]? || 0_u32)
      end
    end

    private def parse_function_body(reader : Reader, type_idx : UInt32) : AST::Function
      size = reader.read_u32
      # Parse locals
      locals = [] of ValueType
      local_count = reader.read_u32
      local_count.times do
        count = reader.read_u32
        vt = reader.read_value_type
        count.times { locals << vt }
      end

      # Parse function body
      body = InstructionParser.parse_expression(reader)

      AST::Function.new(type_idx, locals, body)
    end

    # Parse data section
    def parse_data_section(reader : Reader) : Array(AST::Data)
      reader.read_vector { parse_data(reader) }
    end

    private def parse_data(reader : Reader) : AST::Data
      flags = reader.read_u32

      case flags
      when 0 # Active with memory index 0
        offset = InstructionParser.parse_expression(reader)
        init_size = reader.read_u32
        init = reader.read_bytes(init_size.to_i32)
        AST::Data.active(0_u32, offset, init)
      when 1 # Passive
        init_size = reader.read_u32
        init = reader.read_bytes(init_size.to_i32)
        AST::Data.passive(init)
      when 2 # Active with explicit memory index
        mem_idx = reader.read_u32
        offset = InstructionParser.parse_expression(reader)
        init_size = reader.read_u32
        init = reader.read_bytes(init_size.to_i32)
        AST::Data.active(mem_idx, offset, init)
      else
        raise ParseError.new("Invalid data flags: #{flags}")
      end
    end

    # Helper to get LEB128 encoded size (approximation)
    private module LEB128
      def self.encoded_size(value : UInt32) : Int32
        size = 0
        loop do
          size += 1
          value >>= 7
          break if value == 0
        end
        size
      end
    end
  end
end
