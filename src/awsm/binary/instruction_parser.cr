require "./reader"
require "../ast/instruction"

module Awsm::Binary
  # Parser for WebAssembly instructions in the binary format.
  #
  # This module handles parsing individual WebAssembly instructions from their
  # binary encoding. Instructions are the fundamental building blocks of WebAssembly
  # code, performing operations like arithmetic, memory access, control flow, etc.
  #
  # WebAssembly instructions are encoded with:
  # - A single-byte opcode (or multi-byte for extended opcodes like 0xFC prefix)
  # - Optional immediate operands (indices, memory arguments, constants, etc.)
  #
  # Instructions are organized into categories:
  # - Control: block, loop, if, br, return, call
  # - Parametric: drop, select
  # - Variable: local.get, local.set, global.get, global.set
  # - Memory: load, store, memory.size, memory.grow
  # - Numeric: const, arithmetic, comparison, conversion operations
  # - Reference: ref.null, ref.func, ref.is_null
  # - Table: table.get, table.set, and bulk operations
  #
  # See: https://webassembly.github.io/spec/core/binary/instructions.html
  module InstructionParser
    extend self

    # Parses a sequence of instructions forming an expression.
    #
    # An expression is a sequence of instructions terminated by an END opcode (0x0B).
    # Expressions are used in function bodies, initializers, and control structures.
    #
    # Binary format: instruction* END
    #
    # ```
    # # Example: Parse a simple expression like (i32.const 42)
    # # Binary: 0x41 0x2A 0x0B
    # expr = InstructionParser.parse_expression(reader)
    # # Returns: [I32ConstInstruction(42)]
    # ```
    #
    # *reader* - The binary reader positioned at the start of the expression
    def parse_expression(reader : Reader) : AST::Expression
      instructions = [] of AST::Instruction

      loop do
        instr = parse_instruction(reader)
        break if instr.is_a?(AST::SimpleInstruction) && instr.opcode.end?
        instructions << instr
      end

      instructions
    end

    # Parses a single instruction from the binary format.
    #
    # Instructions consist of an opcode byte followed by zero or more immediate
    # operands. The operand types and count depend on the specific opcode.
    #
    # Some instructions use a two-byte encoding with a 0xFC prefix for extended
    # opcodes (bulk memory and table operations).
    #
    # Binary format: opcode [immediates...]
    #
    # ```
    # # Example: Parse i32.const 42
    # # Binary: 0x41 0x2A
    # instr = InstructionParser.parse_instruction(reader)
    # # Returns: I32ConstInstruction(42)
    # ```
    #
    # *reader* - The binary reader positioned at the start of an instruction
    #
    # Raises `UnknownOpcode` if an invalid opcode is encountered.
    def parse_instruction(reader : Reader) : AST::Instruction
      opcode_byte = reader.read_byte

      # Handle simple cases first
      case opcode_byte
      # Control instructions
      when 0x00 then AST::SimpleInstruction.new(AST::Opcode::Unreachable)
      when 0x01 then AST::SimpleInstruction.new(AST::Opcode::Nop)
      when 0x02 then parse_block(reader, AST::Opcode::Block)
      when 0x03 then parse_block(reader, AST::Opcode::Loop)
      when 0x04 then parse_if(reader)
      when 0x05 then AST::SimpleInstruction.new(AST::Opcode::Else)
      when 0x0B then AST::SimpleInstruction.new(AST::Opcode::End)
      when 0x0C then AST::BrInstruction.new(AST::Opcode::Br, reader.read_u32)
      when 0x0D then AST::BrInstruction.new(AST::Opcode::BrIf, reader.read_u32)
      when 0x0E then parse_br_table(reader)
      when 0x0F then AST::SimpleInstruction.new(AST::Opcode::Return)
      when 0x10 then AST::CallInstruction.new(reader.read_u32)
      when 0x11
        type_idx = reader.read_u32
        table_idx = reader.read_u32
        AST::CallIndirectInstruction.new(type_idx, table_idx)

        # Parametric instructions
      when 0x1A then AST::SimpleInstruction.new(AST::Opcode::Drop)
      when 0x1B then AST::SimpleInstruction.new(AST::Opcode::Select)
      when 0x1C then parse_select_typed(reader)
        # Variable instructions
      when 0x20 then AST::VarInstruction.new(AST::Opcode::LocalGet, reader.read_u32)
      when 0x21 then AST::VarInstruction.new(AST::Opcode::LocalSet, reader.read_u32)
      when 0x22 then AST::VarInstruction.new(AST::Opcode::LocalTee, reader.read_u32)
      when 0x23 then AST::VarInstruction.new(AST::Opcode::GlobalGet, reader.read_u32)
      when 0x24 then AST::VarInstruction.new(AST::Opcode::GlobalSet, reader.read_u32)
        # Table instructions
      when 0x25 then AST::TableInstruction.new(AST::Opcode::TableGet, reader.read_u32)
      when 0x26 then AST::TableInstruction.new(AST::Opcode::TableSet, reader.read_u32)
        # Memory instructions
      when 0x28 then parse_memory_instr(reader, AST::Opcode::I32Load)
      when 0x29 then parse_memory_instr(reader, AST::Opcode::I64Load)
      when 0x2A then parse_memory_instr(reader, AST::Opcode::F32Load)
      when 0x2B then parse_memory_instr(reader, AST::Opcode::F64Load)
      when 0x2C then parse_memory_instr(reader, AST::Opcode::I32Load8S)
      when 0x2D then parse_memory_instr(reader, AST::Opcode::I32Load8U)
      when 0x2E then parse_memory_instr(reader, AST::Opcode::I32Load16S)
      when 0x2F then parse_memory_instr(reader, AST::Opcode::I32Load16U)
      when 0x30 then parse_memory_instr(reader, AST::Opcode::I64Load8S)
      when 0x31 then parse_memory_instr(reader, AST::Opcode::I64Load8U)
      when 0x32 then parse_memory_instr(reader, AST::Opcode::I64Load16S)
      when 0x33 then parse_memory_instr(reader, AST::Opcode::I64Load16U)
      when 0x34 then parse_memory_instr(reader, AST::Opcode::I64Load32S)
      when 0x35 then parse_memory_instr(reader, AST::Opcode::I64Load32U)
      when 0x36 then parse_memory_instr(reader, AST::Opcode::I32Store)
      when 0x37 then parse_memory_instr(reader, AST::Opcode::I64Store)
      when 0x38 then parse_memory_instr(reader, AST::Opcode::F32Store)
      when 0x39 then parse_memory_instr(reader, AST::Opcode::F64Store)
      when 0x3A then parse_memory_instr(reader, AST::Opcode::I32Store8)
      when 0x3B then parse_memory_instr(reader, AST::Opcode::I32Store16)
      when 0x3C then parse_memory_instr(reader, AST::Opcode::I64Store8)
      when 0x3D then parse_memory_instr(reader, AST::Opcode::I64Store16)
      when 0x3E then parse_memory_instr(reader, AST::Opcode::I64Store32)
      when 0x3F
        reader.read_byte # reserved byte (must be 0x00)
        AST::MemorySizeGrowInstruction.new(AST::Opcode::MemorySize)
      when 0x40
        reader.read_byte # reserved byte (must be 0x00)
        AST::MemorySizeGrowInstruction.new(AST::Opcode::MemoryGrow)

        # Numeric constants
      when 0x41 then AST::I32ConstInstruction.new(reader.read_i32)
      when 0x42 then AST::I64ConstInstruction.new(reader.read_i64)
      when 0x43 then AST::F32ConstInstruction.new(reader.read_f32_le)
      when 0x44 then AST::F64ConstInstruction.new(reader.read_f64_le)
        # All other opcodes are simple (no immediate arguments)
      when 0x45..0xC4
        opcode = AST::Opcode.new(opcode_byte.to_u16)
        AST::SimpleInstruction.new(opcode)

        # Reference types
      when 0xD0
        ref_type = reader.read_value_type
        AST::RefNullInstruction.new(ref_type)
      when 0xD1 then AST::SimpleInstruction.new(AST::Opcode::RefIsNull)
      when 0xD2 then AST::RefFuncInstruction.new(reader.read_u32)
        # FC-prefixed instructions (bulk memory and table operations)
      when 0xFC
        parse_fc_instruction(reader)
      else
        raise Error::UnknownOpcode.new(opcode_byte)
      end
    end

    # Parse block instruction (block/loop)
    private def parse_block(reader : Reader, opcode : AST::Opcode) : AST::BlockInstruction
      block_type = parse_block_type(reader)
      body = [] of AST::Instruction

      loop do
        instr = parse_instruction(reader)
        break if instr.is_a?(AST::SimpleInstruction) && instr.opcode.end?
        body << instr
      end

      AST::BlockInstruction.new(opcode, block_type, body)
    end

    # Parse if instruction
    private def parse_if(reader : Reader) : AST::IfInstruction
      block_type = parse_block_type(reader)
      then_body = [] of AST::Instruction
      else_body = [] of AST::Instruction
      in_else = false

      loop do
        instr = parse_instruction(reader)

        if instr.is_a?(AST::SimpleInstruction)
          if instr.opcode.else?
            in_else = true
            next
          elsif instr.opcode.end?
            break
          end
        end

        if in_else
          else_body << instr
        else
          then_body << instr
        end
      end

      AST::IfInstruction.new(block_type, then_body, else_body)
    end

    # Parse block type
    private def parse_block_type(reader : Reader) : AST::BlockType
      byte = reader.read_byte

      case byte
      when 0x40 # empty
        AST::BlockType.empty
      when 0x7F, 0x7E, 0x7D, 0x7C, 0x70, 0x6F # value type
        AST::BlockType.value(Types::ValueType.from_byte(byte))
      else # type index (signed LEB128)
        # We need to re-interpret the byte as a signed LEB128
        # For simplicity, if it's < 0x40, treat as type index
        AST::BlockType.type_idx(byte.to_u32)
      end
    end

    # Parse br_table instruction
    private def parse_br_table(reader : Reader) : AST::BrTableInstruction
      labels = reader.read_vector { reader.read_u32 }
      default_label = reader.read_u32
      AST::BrTableInstruction.new(labels, default_label)
    end

    # Parse select with types
    private def parse_select_typed(reader : Reader) : AST::SelectTypedInstruction
      types = reader.read_vector { reader.read_value_type }
      AST::SelectTypedInstruction.new(types)
    end

    # Parse memory instruction (load/store)
    private def parse_memory_instr(reader : Reader, opcode : AST::Opcode) : AST::MemoryInstruction
      align = reader.read_u32
      offset = reader.read_u32
      memarg = AST::MemArg.new(align, offset)
      AST::MemoryInstruction.new(opcode, memarg)
    end

    # Parse FC-prefixed instruction (bulk memory and table operations)
    private def parse_fc_instruction(reader : Reader) : AST::Instruction
      fc_opcode_byte = reader.read_u32.to_u8
      fc_opcode = AST::FcOpcode.new(fc_opcode_byte)

      case fc_opcode
      # Saturating truncate operations (simple, no immediates)
      when .i32_trunc_sat_f32_s?, .i32_trunc_sat_f32_u?,
           .i32_trunc_sat_f64_s?, .i32_trunc_sat_f64_u?,
           .i64_trunc_sat_f32_s?, .i64_trunc_sat_f32_u?,
           .i64_trunc_sat_f64_s?, .i64_trunc_sat_f64_u?
        AST::FcInstruction.new(fc_opcode)
        # memory.init data_idx mem_idx
      when .memory_init?
        data_idx = reader.read_u32
        mem_idx = reader.read_u32
        AST::MemoryInitInstruction.new(data_idx, mem_idx)

        # data.drop data_idx
      when .data_drop?
        data_idx = reader.read_u32
        AST::DataDropInstruction.new(data_idx)

        # memory.copy dest_mem src_mem
      when .memory_copy?
        dest_mem = reader.read_u32
        src_mem = reader.read_u32
        AST::MemoryCopyInstruction.new(dest_mem, src_mem)

        # memory.fill mem_idx
      when .memory_fill?
        mem_idx = reader.read_u32
        AST::MemoryFillInstruction.new(mem_idx)

        # table.init elem_idx table_idx
      when .table_init?
        elem_idx = reader.read_u32
        table_idx = reader.read_u32
        AST::TableInitInstruction.new(elem_idx, table_idx)

        # elem.drop elem_idx
      when .elem_drop?
        elem_idx = reader.read_u32
        AST::ElemDropInstruction.new(elem_idx)

        # table.copy dest_table src_table
      when .table_copy?
        dest_table = reader.read_u32
        src_table = reader.read_u32
        AST::TableCopyInstruction.new(dest_table, src_table)

        # table.grow table_idx
      when .table_grow?
        table_idx = reader.read_u32
        AST::TableGrowInstruction.new(table_idx)

        # table.size table_idx
      when .table_size?
        table_idx = reader.read_u32
        AST::TableSizeInstruction.new(table_idx)

        # table.fill table_idx
      when .table_fill?
        table_idx = reader.read_u32
        AST::TableFillInstruction.new(table_idx)
      else
        raise "Unknown FC opcode: 0x#{fc_opcode_byte.to_s(16)}"
      end
    end
  end
end
