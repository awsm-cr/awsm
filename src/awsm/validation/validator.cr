require "logit"
require "./context"
require "../ast/module"
require "../ast/instruction"

module Awsm::Validation
  # Main validator for WASM modules
  module Validator
    extend self

    # Check for unsupported WebAssembly features and reject them explicitly
    #
    # This runtime currently does not support:
    # - SIMD (v128 type and SIMD instructions)
    # - Threads/Atomics (shared memory, atomic instructions)
    # - Exception Handling (try/catch/throw)
    # - Tail Calls (return_call, return_call_indirect)
    private def check_unsupported_features(mod : AST::Module) : Nil
      # Check for SIMD: v128 type in function signatures, locals, or globals
      mod.types.each_with_index do |func_type, idx|
        func_type.params.types.each do |param_type|
          if param_type.v128?
            raise Error::ValidationError.new("SIMD (v128 type) is not supported - found in function type #{idx} parameters")
          end
        end
        func_type.results.types.each do |result_type|
          if result_type.v128?
            raise Error::ValidationError.new("SIMD (v128 type) is not supported - found in function type #{idx} results")
          end
        end
      end

      mod.globals.each_with_index do |global, idx|
        if global.global_type.value_type.v128?
          raise Error::ValidationError.new("SIMD (v128 type) is not supported - found in global #{idx}")
        end
      end

      mod.functions.each_with_index do |func, idx|
        func.locals.each do |local_type|
          if local_type.v128?
            raise Error::ValidationError.new("SIMD (v128 type) is not supported - found in function #{idx} locals")
          end
        end
      end

      # Note: Shared memory (threads feature) would be detected during parsing
      # when the memory flags byte has bit 1 set. The parser would reject this
      # before we get to validation. Similarly, atomic instructions (0xFE prefix)
      # and exception handling instructions would fail during parsing.
      #
      # Tail call instructions (return_call 0x12, return_call_indirect 0x13) would
      # also be rejected during opcode parsing if not supported.
    end

    # Validate a complete module
    @[Logit::Log]
    def validate(mod : AST::Module) : Nil
      # First check for unsupported features
      check_unsupported_features(mod)

      # Module structure validation is done during parsing
      # Here we do type checking

      # Validate all function bodies
      mod.functions.each_with_index do |func, i|
        validate_function(mod, func, i.to_u32)
      end

      # Validate globals initialization expressions
      mod.globals.each_with_index do |global, i|
        validate_constant_expression(mod, global.init, global.global_type.value_type)
      end

      # Validate element segments
      mod.elements.each do |elem|
        if offset = elem.offset
          validate_constant_expression(mod, offset, Types::ValueType::I32)
        end
      end

      # Validate data segments
      mod.data.each do |data|
        if offset = data.offset
          validate_constant_expression(mod, offset, Types::ValueType::I32)
        end
      end
    end

    # Validate a function body
    @[Logit::Log]
    def validate_function(mod : AST::Module, func : AST::Function, func_idx : UInt32) : Nil
      # Get function type
      type_idx = mod.function_types[func_idx]
      func_type = mod.types[type_idx]

      # Build local types (params + locals)
      locals = func_type.params.types.dup
      locals.concat(func.locals)

      # Create validation context
      ctx = Context.new(mod, locals, func_type.results)

      # Push function control frame
      ctx.push_control(
        ControlFrame::Kind::Function,
        AST::BlockType.type_idx(type_idx)
      )

      # Validate function body
      validate_expression(ctx, func.body)

      # Pop function frame
      ctx.pop_control
    end

    # Validate an expression (sequence of instructions)
    @[Logit::Log(log_args: false)]
    def validate_expression(ctx : Context, expr : AST::Expression) : Nil
      expr.each do |instr|
        validate_instruction(ctx, instr)
      end
    end

    # Validate a constant expression (for globals/offsets)
    def validate_constant_expression(mod : AST::Module, expr : AST::Expression, expected_type : Types::ValueType) : Nil
      # Constant expressions have limited instruction set
      expr.each do |instr|
        case instr
        when AST::I32ConstInstruction, AST::I64ConstInstruction,
             AST::F32ConstInstruction, AST::F64ConstInstruction
          # OK
        when AST::VarInstruction
          # global.get is allowed (for imported immutable globals)
          unless instr.opcode.global_get?
            raise Error::ValidationError.new("Invalid instruction in constant expression")
          end
        when AST::RefNullInstruction, AST::RefFuncInstruction
          # OK for reference types
        else
          raise Error::ValidationError.new("Invalid instruction in constant expression")
        end
      end

      # Create a temporary context to check the type
      temp_ctx = Context.new(mod, [] of Types::ValueType, Types::ResultType.new([expected_type]))
      temp_ctx.push_control(ControlFrame::Kind::Function, AST::BlockType.value(expected_type))
      validate_expression(temp_ctx, expr)
      temp_ctx.pop_control
    end

    # Validate a single instruction
    def validate_instruction(ctx : Context, instr : AST::Instruction) : Nil
      case instr
      when AST::SimpleInstruction
        validate_simple_instruction(ctx, instr)
      when AST::BlockInstruction
        validate_block_instruction(ctx, instr)
      when AST::IfInstruction
        validate_if_instruction(ctx, instr)
      when AST::BrInstruction
        validate_br_instruction(ctx, instr)
      when AST::BrTableInstruction
        validate_br_table_instruction(ctx, instr)
      when AST::CallInstruction
        validate_call_instruction(ctx, instr)
      when AST::CallIndirectInstruction
        validate_call_indirect_instruction(ctx, instr)
      when AST::VarInstruction
        validate_var_instruction(ctx, instr)
      when AST::MemoryInstruction
        validate_memory_instruction(ctx, instr)
      when AST::I32ConstInstruction
        ctx.push_type(Types::ValueType::I32)
      when AST::I64ConstInstruction
        ctx.push_type(Types::ValueType::I64)
      when AST::F32ConstInstruction
        ctx.push_type(Types::ValueType::F32)
      when AST::F64ConstInstruction
        ctx.push_type(Types::ValueType::F64)
      when AST::SelectTypedInstruction
        validate_select_typed(ctx, instr)
      when AST::RefNullInstruction
        ctx.push_type(instr.ref_type)
      when AST::RefFuncInstruction
        # Validate function index exists
        ctx.function_type(instr.func_idx)
        ctx.push_type(Types::ValueType::FuncRef)
      when AST::FcInstruction
        validate_fc_instruction(ctx, instr)
      when AST::MemoryInitInstruction
        validate_memory_init(ctx, instr)
      when AST::DataDropInstruction
        validate_data_drop(ctx, instr)
      when AST::MemoryCopyInstruction
        validate_memory_copy(ctx, instr)
      when AST::MemoryFillInstruction
        validate_memory_fill(ctx, instr)
      when AST::TableInitInstruction
        validate_table_init(ctx, instr)
      when AST::ElemDropInstruction
        validate_elem_drop(ctx, instr)
      when AST::TableCopyInstruction
        validate_table_copy(ctx, instr)
      when AST::TableGrowInstruction
        validate_table_grow(ctx, instr)
      when AST::TableSizeInstruction
        validate_table_size(ctx, instr)
      when AST::TableFillInstruction
        validate_table_fill(ctx, instr)
      else
        raise "Unknown instruction type: #{instr.class}"
      end
    end

    private def validate_simple_instruction(ctx : Context, instr : AST::SimpleInstruction) : Nil
      case instr.opcode
      # Control
      when .unreachable?
        ctx.mark_unreachable
      when .nop?
        # No-op
      when .return?
        ctx.pop_types(ctx.return_type)
        ctx.mark_unreachable
      when .drop?
        ctx.pop_type
      when .select?
        ctx.pop_type(Types::ValueType::I32)
        t2 = ctx.pop_type
        t1 = ctx.pop_type
        unless t1 == t2
          raise Error::TypeMismatch.new(t1.to_s, t2.to_s)
        end
        ctx.push_type(t1)

        # i32 comparisons
      when .i32_eqz?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::I32)
      when .i32_eq?, .i32_ne?, .i32_lt_s?, .i32_lt_u?, .i32_gt_s?, .i32_gt_u?, .i32_le_s?, .i32_le_u?, .i32_ge_s?, .i32_ge_u?
        ctx.pop_type(Types::ValueType::I32)
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::I32)

        # i64 comparisons
      when .i64_eqz?
        ctx.pop_type(Types::ValueType::I64)
        ctx.push_type(Types::ValueType::I32)
      when .i64_eq?, .i64_ne?, .i64_lt_s?, .i64_lt_u?, .i64_gt_s?, .i64_gt_u?, .i64_le_s?, .i64_le_u?, .i64_ge_s?, .i64_ge_u?
        ctx.pop_type(Types::ValueType::I64)
        ctx.pop_type(Types::ValueType::I64)
        ctx.push_type(Types::ValueType::I32)

        # f32/f64 comparisons
      when .f32_eq?, .f32_ne?, .f32_lt?, .f32_gt?, .f32_le?, .f32_ge?
        ctx.pop_type(Types::ValueType::F32)
        ctx.pop_type(Types::ValueType::F32)
        ctx.push_type(Types::ValueType::I32)
      when .f64_eq?, .f64_ne?, .f64_lt?, .f64_gt?, .f64_le?, .f64_ge?
        ctx.pop_type(Types::ValueType::F64)
        ctx.pop_type(Types::ValueType::F64)
        ctx.push_type(Types::ValueType::I32)

        # i32 arithmetic
      when .i32_clz?, .i32_ctz?, .i32_popcnt?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::I32)
      when .i32_add?, .i32_sub?, .i32_mul?, .i32_div_s?, .i32_div_u?, .i32_rem_s?, .i32_rem_u?,
           .i32_and?, .i32_or?, .i32_xor?, .i32_shl?, .i32_shr_s?, .i32_shr_u?, .i32_rotl?, .i32_rotr?
        ctx.pop_type(Types::ValueType::I32)
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::I32)

        # i64 arithmetic (similar pattern)
      when .i64_clz?, .i64_ctz?, .i64_popcnt?
        ctx.pop_type(Types::ValueType::I64)
        ctx.push_type(Types::ValueType::I64)
      when .i64_add?, .i64_sub?, .i64_mul?, .i64_div_s?, .i64_div_u?, .i64_rem_s?, .i64_rem_u?,
           .i64_and?, .i64_or?, .i64_xor?, .i64_shl?, .i64_shr_s?, .i64_shr_u?, .i64_rotl?, .i64_rotr?
        ctx.pop_type(Types::ValueType::I64)
        ctx.pop_type(Types::ValueType::I64)
        ctx.push_type(Types::ValueType::I64)

        # f32/f64 arithmetic
      when .f32_abs?, .f32_neg?, .f32_ceil?, .f32_floor?, .f32_trunc?, .f32_nearest?, .f32_sqrt?
        ctx.pop_type(Types::ValueType::F32)
        ctx.push_type(Types::ValueType::F32)
      when .f32_add?, .f32_sub?, .f32_mul?, .f32_div?, .f32_min?, .f32_max?, .f32_copysign?
        ctx.pop_type(Types::ValueType::F32)
        ctx.pop_type(Types::ValueType::F32)
        ctx.push_type(Types::ValueType::F32)
      when .f64_abs?, .f64_neg?, .f64_ceil?, .f64_floor?, .f64_trunc?, .f64_nearest?, .f64_sqrt?
        ctx.pop_type(Types::ValueType::F64)
        ctx.push_type(Types::ValueType::F64)
      when .f64_add?, .f64_sub?, .f64_mul?, .f64_div?, .f64_min?, .f64_max?, .f64_copysign?
        ctx.pop_type(Types::ValueType::F64)
        ctx.pop_type(Types::ValueType::F64)
        ctx.push_type(Types::ValueType::F64)

        # Conversions
      when .i32_wrap_i64?
        ctx.pop_type(Types::ValueType::I64)
        ctx.push_type(Types::ValueType::I32)
      when .i32_trunc_f32_s?, .i32_trunc_f32_u?
        ctx.pop_type(Types::ValueType::F32)
        ctx.push_type(Types::ValueType::I32)
      when .i32_trunc_f64_s?, .i32_trunc_f64_u?
        ctx.pop_type(Types::ValueType::F64)
        ctx.push_type(Types::ValueType::I32)
      when .i64_extend_i32_s?, .i64_extend_i32_u?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::I64)
      when .i64_trunc_f32_s?, .i64_trunc_f32_u?
        ctx.pop_type(Types::ValueType::F32)
        ctx.push_type(Types::ValueType::I64)
      when .i64_trunc_f64_s?, .i64_trunc_f64_u?
        ctx.pop_type(Types::ValueType::F64)
        ctx.push_type(Types::ValueType::I64)
      when .f32_convert_i32_s?, .f32_convert_i32_u?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::F32)
      when .f32_convert_i64_s?, .f32_convert_i64_u?
        ctx.pop_type(Types::ValueType::I64)
        ctx.push_type(Types::ValueType::F32)
      when .f32_demote_f64?
        ctx.pop_type(Types::ValueType::F64)
        ctx.push_type(Types::ValueType::F32)
      when .f64_convert_i32_s?, .f64_convert_i32_u?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::F64)
      when .f64_convert_i64_s?, .f64_convert_i64_u?
        ctx.pop_type(Types::ValueType::I64)
        ctx.push_type(Types::ValueType::F64)
      when .f64_promote_f32?
        ctx.pop_type(Types::ValueType::F32)
        ctx.push_type(Types::ValueType::F64)
      when .i32_reinterpret_f32?
        ctx.pop_type(Types::ValueType::F32)
        ctx.push_type(Types::ValueType::I32)
      when .i64_reinterpret_f64?
        ctx.pop_type(Types::ValueType::F64)
        ctx.push_type(Types::ValueType::I64)
      when .f32_reinterpret_i32?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::F32)
      when .f64_reinterpret_i64?
        ctx.pop_type(Types::ValueType::I64)
        ctx.push_type(Types::ValueType::F64)

        # Sign extension
      when .i32_extend8_s?, .i32_extend16_s?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::I32)
      when .i64_extend8_s?, .i64_extend16_s?, .i64_extend32_s?
        ctx.pop_type(Types::ValueType::I64)
        ctx.push_type(Types::ValueType::I64)

        # Reference types
      when .ref_is_null?
        # Pop any reference type, push i32
        t = ctx.pop_type
        unless t.func_ref? || t.extern_ref?
          raise Error::TypeMismatch.new("reftype", t.to_s)
        end
        ctx.push_type(Types::ValueType::I32)
      else
        raise "Unhandled simple instruction: #{instr.opcode}"
      end
    end

    private def validate_block_instruction(ctx : Context, instr : AST::BlockInstruction) : Nil
      kind = instr.opcode.loop? ? ControlFrame::Kind::Loop : ControlFrame::Kind::Block
      ctx.push_control(kind, instr.block_type)
      validate_expression(ctx, instr.body)
      ctx.pop_control
    end

    private def validate_if_instruction(ctx : Context, instr : AST::IfInstruction) : Nil
      ctx.pop_type(Types::ValueType::I32)
      ctx.push_control(ControlFrame::Kind::If, instr.block_type)
      validate_expression(ctx, instr.then_body)

      if !instr.else_body.empty?
        # Reset to start of block for else
        frame = ctx.control_stack.peek
        ctx.type_stack.truncate(frame.height)
        frame.start_types.types.each { |t| ctx.type_stack.push(t) }

        validate_expression(ctx, instr.else_body)
      end

      ctx.pop_control
    end

    private def validate_br_instruction(ctx : Context, instr : AST::BrInstruction) : Nil
      frame = ctx.control_stack.label(instr.label_idx)
      # Branch to loop goes to start, branch to block/if goes to end
      target_types = frame.kind.loop? ? frame.start_types : frame.end_types
      ctx.pop_types(target_types)

      if instr.opcode.br?
        ctx.mark_unreachable
      else # br_if
        ctx.push_types(target_types)
      end
    end

    private def validate_br_table_instruction(ctx : Context, instr : AST::BrTableInstruction) : Nil
      ctx.pop_type(Types::ValueType::I32)

      # Get default target type
      default_frame = ctx.control_stack.label(instr.default_label)
      default_types = default_frame.kind.loop? ? default_frame.start_types : default_frame.end_types

      # All targets must have same type
      instr.labels.each do |label|
        frame = ctx.control_stack.label(label)
        target_types = frame.kind.loop? ? frame.start_types : frame.end_types
        unless target_types == default_types
          raise Error::ValidationError.new("br_table targets have inconsistent types")
        end
      end

      ctx.pop_types(default_types)
      ctx.mark_unreachable
    end

    private def validate_call_instruction(ctx : Context, instr : AST::CallInstruction) : Nil
      func_type = ctx.function_type(instr.func_idx)
      ctx.pop_types(func_type.params)
      ctx.push_types(func_type.results)
    end

    private def validate_call_indirect_instruction(ctx : Context, instr : AST::CallIndirectInstruction) : Nil
      ctx.pop_type(Types::ValueType::I32) # table index
      func_type = ctx.func_type(instr.type_idx)
      ctx.pop_types(func_type.params)
      ctx.push_types(func_type.results)
    end

    private def validate_var_instruction(ctx : Context, instr : AST::VarInstruction) : Nil
      case instr.opcode
      when .local_get?
        t = ctx.local_type(instr.index)
        ctx.push_type(t)
      when .local_set?, .local_tee?
        t = ctx.local_type(instr.index)
        ctx.pop_type(t)
        ctx.push_type(t) if instr.opcode.local_tee?
      when .global_get?
        t = ctx.global_type(instr.index).value_type
        ctx.push_type(t)
      when .global_set?
        global_type = ctx.global_type(instr.index)
        raise Error::ValidationError.new("Cannot set immutable global") unless global_type.mutable
        ctx.pop_type(global_type.value_type)
      end
    end

    private def validate_memory_instruction(ctx : Context, instr : AST::MemoryInstruction) : Nil
      # Check that memory exists
      raise Error::ValidationError.new("No memory defined") if ctx.module.memories.empty? && ctx.module.import_memory_count == 0

      case instr.opcode
      when .i32_load?, .i32_load8_s?, .i32_load8_u?, .i32_load16_s?, .i32_load16_u?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::I32)
      when .i64_load?, .i64_load8_s?, .i64_load8_u?, .i64_load16_s?, .i64_load16_u?, .i64_load32_s?, .i64_load32_u?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::I64)
      when .f32_load?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::F32)
      when .f64_load?
        ctx.pop_type(Types::ValueType::I32)
        ctx.push_type(Types::ValueType::F64)
      when .i32_store?, .i32_store8?, .i32_store16?
        ctx.pop_type(Types::ValueType::I32)
        ctx.pop_type(Types::ValueType::I32)
      when .i64_store?, .i64_store8?, .i64_store16?, .i64_store32?
        ctx.pop_type(Types::ValueType::I64)
        ctx.pop_type(Types::ValueType::I32)
      when .f32_store?
        ctx.pop_type(Types::ValueType::F32)
        ctx.pop_type(Types::ValueType::I32)
      when .f64_store?
        ctx.pop_type(Types::ValueType::F64)
        ctx.pop_type(Types::ValueType::I32)
      end
    end

    private def validate_select_typed(ctx : Context, instr : AST::SelectTypedInstruction) : Nil
      ctx.pop_type(Types::ValueType::I32)
      raise Error::ValidationError.new("select must have exactly one type") unless instr.types.size == 1
      t = instr.types[0]
      ctx.pop_type(t)
      ctx.pop_type(t)
      ctx.push_type(t)
    end

    # FC instruction validation

    private def validate_fc_instruction(ctx : Context, instr : AST::FcInstruction) : Nil
      # Saturating truncate operations
      case instr.fc_opcode
      when .i32_trunc_sat_f32_s?, .i32_trunc_sat_f32_u?
        ctx.pop_type(Types::ValueType::F32)
        ctx.push_type(Types::ValueType::I32)
      when .i32_trunc_sat_f64_s?, .i32_trunc_sat_f64_u?
        ctx.pop_type(Types::ValueType::F64)
        ctx.push_type(Types::ValueType::I32)
      when .i64_trunc_sat_f32_s?, .i64_trunc_sat_f32_u?
        ctx.pop_type(Types::ValueType::F32)
        ctx.push_type(Types::ValueType::I64)
      when .i64_trunc_sat_f64_s?, .i64_trunc_sat_f64_u?
        ctx.pop_type(Types::ValueType::F64)
        ctx.push_type(Types::ValueType::I64)
      else
        raise Error::ValidationError.new("Unknown FC opcode: #{instr.fc_opcode}")
      end
    end

    private def validate_memory_init(ctx : Context, instr : AST::MemoryInitInstruction) : Nil
      # Validate data segment exists
      raise Error::ValidationError.new("Data segment index out of bounds: #{instr.data_idx}") if instr.data_idx >= ctx.module.data.size
      # Validate memory exists
      raise Error::ValidationError.new("Memory index out of bounds: #{instr.mem_idx}") if instr.mem_idx >= ctx.module.memories.size
      # Pop: i32 (size), i32 (offset in data), i32 (dest in memory)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(Types::ValueType::I32)
    end

    private def validate_data_drop(ctx : Context, instr : AST::DataDropInstruction) : Nil
      # Validate data segment exists
      raise Error::ValidationError.new("Data segment index out of bounds: #{instr.data_idx}") if instr.data_idx >= ctx.module.data.size
    end

    private def validate_memory_copy(ctx : Context, instr : AST::MemoryCopyInstruction) : Nil
      # Validate memories exist
      raise Error::ValidationError.new("Dest memory index out of bounds: #{instr.dest_mem}") if instr.dest_mem >= ctx.module.memories.size
      raise Error::ValidationError.new("Src memory index out of bounds: #{instr.src_mem}") if instr.src_mem >= ctx.module.memories.size
      # Pop: i32 (size), i32 (src offset), i32 (dest offset)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(Types::ValueType::I32)
    end

    private def validate_memory_fill(ctx : Context, instr : AST::MemoryFillInstruction) : Nil
      # Validate memory exists
      raise Error::ValidationError.new("Memory index out of bounds: #{instr.mem_idx}") if instr.mem_idx >= ctx.module.memories.size
      # Pop: i32 (size), i32 (value), i32 (offset)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(Types::ValueType::I32)
    end

    private def validate_table_init(ctx : Context, instr : AST::TableInitInstruction) : Nil
      # Validate element segment exists
      raise Error::ValidationError.new("Element segment index out of bounds: #{instr.elem_idx}") if instr.elem_idx >= ctx.module.elements.size
      # Validate table exists
      raise Error::ValidationError.new("Table index out of bounds: #{instr.table_idx}") if instr.table_idx >= ctx.module.tables.size
      # Pop: i32 (size), i32 (offset in elem), i32 (dest in table)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(Types::ValueType::I32)
    end

    private def validate_elem_drop(ctx : Context, instr : AST::ElemDropInstruction) : Nil
      # Validate element segment exists
      raise Error::ValidationError.new("Element segment index out of bounds: #{instr.elem_idx}") if instr.elem_idx >= ctx.module.elements.size
    end

    private def validate_table_copy(ctx : Context, instr : AST::TableCopyInstruction) : Nil
      # Validate tables exist
      raise Error::ValidationError.new("Dest table index out of bounds: #{instr.dest_table}") if instr.dest_table >= ctx.module.tables.size
      raise Error::ValidationError.new("Src table index out of bounds: #{instr.src_table}") if instr.src_table >= ctx.module.tables.size
      # Pop: i32 (size), i32 (src offset), i32 (dest offset)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(Types::ValueType::I32)
    end

    private def validate_table_grow(ctx : Context, instr : AST::TableGrowInstruction) : Nil
      # Validate table exists
      raise Error::ValidationError.new("Table index out of bounds: #{instr.table_idx}") if instr.table_idx >= ctx.module.tables.size
      # Get table type
      table = ctx.module.tables[instr.table_idx]
      # Pop: i32 (delta), ref_type (init value)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(table.elem_type)
      # Push: i32 (old size or -1)
      ctx.push_type(Types::ValueType::I32)
    end

    private def validate_table_size(ctx : Context, instr : AST::TableSizeInstruction) : Nil
      # Validate table exists
      raise Error::ValidationError.new("Table index out of bounds: #{instr.table_idx}") if instr.table_idx >= ctx.module.tables.size
      # Push: i32 (size)
      ctx.push_type(Types::ValueType::I32)
    end

    private def validate_table_fill(ctx : Context, instr : AST::TableFillInstruction) : Nil
      # Validate table exists
      raise Error::ValidationError.new("Table index out of bounds: #{instr.table_idx}") if instr.table_idx >= ctx.module.tables.size
      # Get table type
      table = ctx.module.tables[instr.table_idx]
      # Pop: i32 (size), ref_type (value), i32 (offset)
      ctx.pop_type(Types::ValueType::I32)
      ctx.pop_type(table.elem_type)
      ctx.pop_type(Types::ValueType::I32)
    end
  end
end
