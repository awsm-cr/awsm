require "./writer"
require "../ast/instruction"

module Awsm::Binary
  # Encoder for WebAssembly instructions
  module InstructionEncoder
    extend self

    # Encode a sequence of instructions (an expression)
    # Writes instructions followed by END opcode (0x0B)
    def encode_expression(writer : Writer, instructions : AST::Expression) : Nil
      instructions.each do |instr|
        encode_instruction(writer, instr)
      end
      writer.write_byte(AST::Opcode::End.value.to_u8)
    end

    # Encode a single instruction
    def encode_instruction(writer : Writer, instr : AST::Instruction) : Nil
      case instr
      when AST::SimpleInstruction
        writer.write_byte(instr.opcode.value.to_u8)
      when AST::BlockInstruction
        encode_block(writer, instr)
      when AST::IfInstruction
        encode_if(writer, instr)
      when AST::BrInstruction
        writer.write_byte(instr.opcode.value.to_u8)
        writer.write_u32(instr.label_idx)
      when AST::BrTableInstruction
        encode_br_table(writer, instr)
      when AST::CallInstruction
        writer.write_byte(AST::Opcode::Call.value.to_u8)
        writer.write_u32(instr.func_idx)
      when AST::CallIndirectInstruction
        writer.write_byte(AST::Opcode::CallIndirect.value.to_u8)
        writer.write_u32(instr.type_idx)
        writer.write_u32(instr.table_idx)
      when AST::SelectTypedInstruction
        encode_select_typed(writer, instr)
      when AST::VarInstruction
        writer.write_byte(instr.opcode.value.to_u8)
        writer.write_u32(instr.index)
      when AST::TableInstruction
        writer.write_byte(instr.opcode.value.to_u8)
        writer.write_u32(instr.table_idx)
      when AST::MemoryInstruction
        encode_memory_instr(writer, instr)
      when AST::MemorySizeGrowInstruction
        writer.write_byte(instr.opcode.value.to_u8)
        writer.write_byte(0x00_u8) # Reserved byte
      when AST::I32ConstInstruction
        writer.write_byte(AST::Opcode::I32Const.value.to_u8)
        writer.write_i32(instr.value)
      when AST::I64ConstInstruction
        writer.write_byte(AST::Opcode::I64Const.value.to_u8)
        writer.write_i64(instr.value)
      when AST::F32ConstInstruction
        writer.write_byte(AST::Opcode::F32Const.value.to_u8)
        writer.write_f32_le(instr.value)
      when AST::F64ConstInstruction
        writer.write_byte(AST::Opcode::F64Const.value.to_u8)
        writer.write_f64_le(instr.value)
      when AST::RefNullInstruction
        writer.write_byte(AST::Opcode::RefNull.value.to_u8)
        writer.write_value_type(instr.ref_type)
      when AST::RefFuncInstruction
        writer.write_byte(AST::Opcode::RefFunc.value.to_u8)
        writer.write_u32(instr.func_idx)
      when AST::FcInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(instr.fc_opcode.value.to_u32)
      when AST::MemoryInitInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(AST::FcOpcode::MemoryInit.value.to_u32)
        writer.write_u32(instr.data_idx)
        writer.write_u32(instr.mem_idx)
      when AST::DataDropInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(AST::FcOpcode::DataDrop.value.to_u32)
        writer.write_u32(instr.data_idx)
      when AST::MemoryCopyInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(AST::FcOpcode::MemoryCopy.value.to_u32)
        writer.write_u32(instr.dest_mem)
        writer.write_u32(instr.src_mem)
      when AST::MemoryFillInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(AST::FcOpcode::MemoryFill.value.to_u32)
        writer.write_u32(instr.mem_idx)
      when AST::TableInitInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(AST::FcOpcode::TableInit.value.to_u32)
        writer.write_u32(instr.elem_idx)
        writer.write_u32(instr.table_idx)
      when AST::ElemDropInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(AST::FcOpcode::ElemDrop.value.to_u32)
        writer.write_u32(instr.elem_idx)
      when AST::TableCopyInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(AST::FcOpcode::TableCopy.value.to_u32)
        writer.write_u32(instr.dest_table)
        writer.write_u32(instr.src_table)
      when AST::TableGrowInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(AST::FcOpcode::TableGrow.value.to_u32)
        writer.write_u32(instr.table_idx)
      when AST::TableSizeInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(AST::FcOpcode::TableSize.value.to_u32)
        writer.write_u32(instr.table_idx)
      when AST::TableFillInstruction
        writer.write_byte(0xFC_u8) # FC prefix
        writer.write_u32(AST::FcOpcode::TableFill.value.to_u32)
        writer.write_u32(instr.table_idx)
      else
        raise "Unknown instruction type: #{instr.class}"
      end
    end

    # Encode block instruction (block/loop)
    private def encode_block(writer : Writer, instr : AST::BlockInstruction) : Nil
      writer.write_byte(instr.opcode.value.to_u8)
      encode_block_type(writer, instr.block_type)

      instr.body.each do |body_instr|
        encode_instruction(writer, body_instr)
      end

      writer.write_byte(AST::Opcode::End.value.to_u8)
    end

    # Encode if instruction
    private def encode_if(writer : Writer, instr : AST::IfInstruction) : Nil
      writer.write_byte(AST::Opcode::If.value.to_u8)
      encode_block_type(writer, instr.block_type)

      instr.then_body.each do |then_instr|
        encode_instruction(writer, then_instr)
      end

      unless instr.else_body.empty?
        writer.write_byte(AST::Opcode::Else.value.to_u8)
        instr.else_body.each do |else_instr|
          encode_instruction(writer, else_instr)
        end
      end

      writer.write_byte(AST::Opcode::End.value.to_u8)
    end

    # Encode block type
    private def encode_block_type(writer : Writer, block_type : AST::BlockType) : Nil
      case block_type.kind
      when .empty?
        writer.write_byte(0x40_u8)
      when .value_type?
        if vt = block_type.value_type
          writer.write_value_type(vt)
        end
      when .type_index?
        if idx = block_type.type_index
          # Type index is encoded as signed LEB128
          writer.write_byte(idx.to_u8)
        end
      end
    end

    # Encode br_table instruction
    private def encode_br_table(writer : Writer, instr : AST::BrTableInstruction) : Nil
      writer.write_byte(AST::Opcode::BrTable.value.to_u8)
      writer.write_vector(instr.labels) { |label| writer.write_u32(label) }
      writer.write_u32(instr.default_label)
    end

    # Encode select with types
    private def encode_select_typed(writer : Writer, instr : AST::SelectTypedInstruction) : Nil
      writer.write_byte(AST::Opcode::SelectTyped.value.to_u8)
      writer.write_vector(instr.types) { |type| writer.write_value_type(type) }
    end

    # Encode memory instruction (load/store)
    private def encode_memory_instr(writer : Writer, instr : AST::MemoryInstruction) : Nil
      writer.write_byte(instr.opcode.value.to_u8)
      writer.write_u32(instr.memarg.align)
      writer.write_u32(instr.memarg.offset)
    end
  end
end
