module Awsm::Runtime
  # The executor manages the execution context for running WebAssembly instructions.
  #
  # The `Executor` class is responsible for executing WebAssembly bytecode by managing
  # the operand stack, control flow stack, local variables, and program counter. It
  # implements the WebAssembly execution semantics including all instruction types,
  # control flow (blocks, loops, branches), and function calls.
  #
  # ## Execution Model
  #
  # The executor uses a stack-based execution model with:
  # - **Operand Stack**: Holds intermediate values during computation
  # - **Control Stack**: Tracks control flow frames (blocks, loops, if statements, functions)
  # - **Locals**: Function parameters and local variables
  # - **Program Counter**: Tracks the current instruction being executed
  #
  # ## Execution Limits
  #
  # The executor supports configurable execution limits to prevent resource exhaustion:
  # - Maximum instruction count (gas metering)
  # - Maximum call stack depth
  # - Maximum memory and table sizes
  #
  # ## Example
  #
  # ```
  # store = Awsm::Runtime::Store.new
  # executor = Awsm::Runtime::Executor.new(store)
  #
  # # Execute a function by index
  # results = executor.call(func_idx, [Value.i32(42)])
  # ```
  class Executor
    # The store containing all runtime instances
    getter store : Store

    # The operand stack for intermediate values
    getter operand_stack : OperandStack

    # The control stack for managing control flow
    getter control_stack : ControlStack

    # Number of instructions executed (for gas metering)
    getter instruction_count : UInt64

    # Execution limits configuration
    getter limits : ExecutionLimits

    @locals : Array(Value)
    @pc : Int32            # Program counter
    @branch_depth : Int32? # Track pending branches (nil = no branch, N = branch to depth N)

    # Creates a new executor.
    #
    # Parameters:
    # - `store`: The store containing runtime instances
    # - `limits`: Execution limits to prevent resource exhaustion (defaults to unlimited)
    def initialize(@store : Store, @limits : ExecutionLimits = ExecutionLimits.unlimited)
      @operand_stack = OperandStack.new
      @control_stack = ControlStack.new
      @locals = [] of Value
      @pc = 0
      @branch_depth = nil
      @instruction_count = 0_u64
    end

    # Resets the instruction counter to zero.
    #
    # Useful when reusing an executor for multiple function calls with independent
    # gas limits.
    def reset_instruction_count : Nil
      @instruction_count = 0_u64
    end

    # Executes a function call by index.
    #
    # This is the main entry point for executing WebAssembly functions. It handles
    # both WASM functions and host functions transparently.
    #
    # Parameters:
    # - `func_idx`: The index of the function to call in the store
    # - `args`: Array of arguments matching the function's parameter types
    #
    # Returns an array of values matching the function's result types.
    # Raises `WrongNumberOfArguments` if the argument count doesn't match.
    def call(func_idx : UInt32, args : Array(Value)) : Array(Value)
      func = @store.function(func_idx)

      # Validate argument count
      if args.size != func.type.params.types.size
        raise Error::WrongNumberOfArguments.new(
          func.type.params.types.size,
          args.size
        )
      end

      # Dispatch based on function type
      case func
      when Store::WasmFunction
        execute_function(func, args)
      when Store::HostFunction
        func.invoke(args)
      else
        raise "Unknown function type: #{func.class}"
      end
    end

    # Executes a sequence of instructions without a function frame.
    #
    # This method is used for executing initializer expressions (for globals,
    # data segments, and element segments) which don't have function frames.
    #
    # Parameters:
    # - `instructions`: Array of instructions to execute
    def execute_function_body(instructions : Array(AST::Instruction)) : Nil
      saved_pc = @pc
      @pc = 0
      execute_block(instructions)
      @pc = saved_pc
    end

    # Executes a WebAssembly function.
    #
    # This method sets up the execution context for a WASM function, including
    # local variables, the function frame, and executes the function body.
    #
    # Parameters:
    # - `func`: The WASM function instance to execute
    # - `args`: Array of arguments matching the function's parameter types
    #
    # Returns an array of values matching the function's result types.
    # Raises `CallStackLimitExceeded` if the call stack depth limit is exceeded.
    def execute_function(func : Store::WasmFunction, args : Array(Value)) : Array(Value)
      # Check call depth limit
      if max_depth = @limits.max_call_depth
        if @control_stack.size >= max_depth
          raise Error::CallStackLimitExceeded.new(max_depth)
        end
      end

      # Initialize locals with parameters and local variables
      @locals = args.dup

      # Add local variables (initialized to zero)
      func.locals[args.size..].each do |local_type|
        @locals << default_value(local_type)
      end

      # Push function frame
      @control_stack.push(ControlFrame.new(
        kind: ControlFrame::Kind::Function,
        arity: func.type.results.types.size,
        stack_height: @operand_stack.size,
        continuation: func.code.body.size
      ))

      # Execute function body
      @pc = 0
      execute_block(func.code.body)

      # Pop function frame
      frame = @control_stack.pop

      # Check if function returned via branch
      if bd = @branch_depth
        if bd == 0
          # Branch targeted this function - results are already on stack
          @branch_depth = nil
        else
          # Branch should have been handled by now
          raise "Unexpected branch depth after function execution"
        end
      end

      # Collect return values (they're on top of the stack)
      results = [] of Value
      frame.arity.times do
        results.unshift(@operand_stack.pop)
      end

      results
    end

    # Executes a block of instructions.
    #
    # Continues executing instructions sequentially until the end of the block
    # or until a branch occurs. Branch execution is tracked via `@branch_depth`.
    #
    # Parameters:
    # - `instructions`: Array of instructions to execute
    private def execute_block(instructions : Array(AST::Instruction)) : Nil
      while @pc < instructions.size && @branch_depth.nil?
        instr = instructions[@pc]
        @pc += 1
        execute_instruction(instr)
      end
    end

    # Executes a single instruction.
    #
    # This method dispatches to the appropriate handler based on the instruction
    # type. It also increments the instruction counter and checks gas limits.
    #
    # Parameters:
    # - `instr`: The instruction to execute
    #
    # Raises `GasExhausted` if the instruction limit is exceeded.
    private def execute_instruction(instr : AST::Instruction) : Nil
      # Increment instruction counter and check gas limit
      @instruction_count += 1
      if max_instr = @limits.max_instructions
        if @instruction_count > max_instr
          raise Error::GasExhausted.new(max_instr)
        end
      end

      case instr
      when AST::SimpleInstruction
        execute_simple(instr)
      when AST::I32ConstInstruction
        @operand_stack.push(Value.i32(instr.value))
      when AST::I64ConstInstruction
        @operand_stack.push(Value.i64(instr.value))
      when AST::F32ConstInstruction
        @operand_stack.push(Value.f32(instr.value))
      when AST::F64ConstInstruction
        @operand_stack.push(Value.f64(instr.value))
      when AST::VarInstruction
        execute_var(instr)
      when AST::BlockInstruction
        execute_block_instr(instr)
      when AST::IfInstruction
        execute_if(instr)
      when AST::BrInstruction
        execute_br(instr)
      when AST::BrTableInstruction
        execute_br_table(instr)
      when AST::CallInstruction
        execute_call(instr)
      when AST::CallIndirectInstruction
        execute_call_indirect(instr)
      when AST::MemoryInstruction
        execute_memory(instr)
      when AST::MemorySizeGrowInstruction
        execute_memory_size_grow(instr)
      when AST::RefNullInstruction
        execute_ref_null(instr)
      when AST::RefFuncInstruction
        execute_ref_func(instr)
      when AST::TableInstruction
        execute_table(instr)
      when AST::FcInstruction
        execute_fc(instr)
      when AST::MemoryInitInstruction
        execute_memory_init(instr)
      when AST::DataDropInstruction
        execute_data_drop(instr)
      when AST::MemoryCopyInstruction
        execute_memory_copy(instr)
      when AST::MemoryFillInstruction
        execute_memory_fill(instr)
      when AST::TableInitInstruction
        execute_table_init(instr)
      when AST::ElemDropInstruction
        execute_elem_drop(instr)
      when AST::TableCopyInstruction
        execute_table_copy(instr)
      when AST::TableGrowInstruction
        execute_table_grow_instr(instr)
      when AST::TableSizeInstruction
        execute_table_size_instr(instr)
      when AST::TableFillInstruction
        execute_table_fill_instr(instr)
      else
        raise "Unimplemented instruction: #{instr.class}"
      end
    end

    # Execute simple (no-argument) instructions
    private def execute_simple(instr : AST::SimpleInstruction) : Nil
      case instr.opcode
      when .nop?
        # Do nothing
      when .unreachable?
        raise Error::Unreachable.new
      when .return?
        # Return is handled as a branch to the function frame
        depth = @control_stack.size - 1
        perform_branch(depth.to_u32)
      when .drop?
        @operand_stack.pop
      when .select?
        c = @operand_stack.pop_i32
        val2 = @operand_stack.pop
        val1 = @operand_stack.pop
        @operand_stack.push(c != 0 ? val1 : val2)

        # i32 arithmetic
      when .i32_add?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a &+ b))
      when .i32_sub?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a &- b))
      when .i32_mul?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a &* b))
      when .i32_div_s?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        raise Error::DivisionByZero.new if b == 0
        @operand_stack.push(Value.i32(a // b))
      when .i32_div_u?
        b = @operand_stack.pop_i32.to_u32
        a = @operand_stack.pop_i32.to_u32
        raise Error::DivisionByZero.new if b == 0
        @operand_stack.push(Value.i32((a // b).to_i32))
      when .i32_rem_s?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        raise Error::DivisionByZero.new if b == 0
        @operand_stack.push(Value.i32(a % b))
      when .i32_rem_u?
        b = @operand_stack.pop_i32.to_u32
        a = @operand_stack.pop_i32.to_u32
        raise Error::DivisionByZero.new if b == 0
        @operand_stack.push(Value.i32((a % b).to_i32))

        # i32 bitwise
      when .i32_and?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a & b))
      when .i32_or?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a | b))
      when .i32_xor?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a ^ b))
      when .i32_shl?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a << (b % 32)))
      when .i32_shr_s?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a >> (b % 32)))
      when .i32_shr_u?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i32((a >> (b % 32)).to_i32))
      when .i32_rotl?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i32(a.rotate_left(b % 32).to_i32))
      when .i32_rotr?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i32(a.rotate_right(b % 32).to_i32))

        # i32 unary
      when .i32_clz?
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i32(a.leading_zeros_count.to_i32))
      when .i32_ctz?
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i32(a.trailing_zeros_count.to_i32))
      when .i32_popcnt?
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i32(a.popcount.to_i32))

        # i32 comparison
      when .i32_eqz?
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a == 0 ? 1 : 0))
      when .i32_eq?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a == b ? 1 : 0))
      when .i32_ne?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a != b ? 1 : 0))
      when .i32_lt_s?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a < b ? 1 : 0))
      when .i32_lt_u?
        b = @operand_stack.pop_i32.to_u32
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i32(a < b ? 1 : 0))
      when .i32_gt_s?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a > b ? 1 : 0))
      when .i32_gt_u?
        b = @operand_stack.pop_i32.to_u32
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i32(a > b ? 1 : 0))
      when .i32_le_s?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a <= b ? 1 : 0))
      when .i32_le_u?
        b = @operand_stack.pop_i32.to_u32
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i32(a <= b ? 1 : 0))
      when .i32_ge_s?
        b = @operand_stack.pop_i32
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i32(a >= b ? 1 : 0))
      when .i32_ge_u?
        b = @operand_stack.pop_i32.to_u32
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i32(a >= b ? 1 : 0))

        # i64 unary
      when .i64_clz?
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.i64(a.leading_zeros_count.to_i64))
      when .i64_ctz?
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.i64(a.trailing_zeros_count.to_i64))
      when .i64_popcnt?
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.i64(a.popcount.to_i64))

        # i64 arithmetic
      when .i64_add?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i64(a &+ b))
      when .i64_sub?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i64(a &- b))
      when .i64_mul?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i64(a &* b))
      when .i64_div_s?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        raise Error::DivisionByZero.new if b == 0
        @operand_stack.push(Value.i64(a // b))
      when .i64_div_u?
        b = @operand_stack.pop_i64.to_u64
        a = @operand_stack.pop_i64.to_u64
        raise Error::DivisionByZero.new if b == 0
        @operand_stack.push(Value.i64((a // b).to_i64))
      when .i64_rem_s?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        raise Error::DivisionByZero.new if b == 0
        @operand_stack.push(Value.i64(a % b))
      when .i64_rem_u?
        b = @operand_stack.pop_i64.to_u64
        a = @operand_stack.pop_i64.to_u64
        raise Error::DivisionByZero.new if b == 0
        @operand_stack.push(Value.i64((a % b).to_i64))

        # i64 bitwise
      when .i64_and?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i64(a & b))
      when .i64_or?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i64(a | b))
      when .i64_xor?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i64(a ^ b))
      when .i64_shl?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i64(a << (b % 64)))
      when .i64_shr_s?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i64(a >> (b % 64)))
      when .i64_shr_u?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.i64((a >> (b % 64)).to_i64))
      when .i64_rotl?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.i64(a.rotate_left(b % 64).to_i64))
      when .i64_rotr?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.i64(a.rotate_right(b % 64).to_i64))

        # i64 comparison
      when .i64_eqz?
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i32(a == 0 ? 1 : 0))
      when .i64_eq?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i32(a == b ? 1 : 0))
      when .i64_ne?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i32(a != b ? 1 : 0))
      when .i64_lt_s?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i32(a < b ? 1 : 0))
      when .i64_lt_u?
        b = @operand_stack.pop_i64.to_u64
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.i32(a < b ? 1 : 0))
      when .i64_gt_s?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i32(a > b ? 1 : 0))
      when .i64_gt_u?
        b = @operand_stack.pop_i64.to_u64
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.i32(a > b ? 1 : 0))
      when .i64_le_s?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i32(a <= b ? 1 : 0))
      when .i64_le_u?
        b = @operand_stack.pop_i64.to_u64
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.i32(a <= b ? 1 : 0))
      when .i64_ge_s?
        b = @operand_stack.pop_i64
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i32(a >= b ? 1 : 0))
      when .i64_ge_u?
        b = @operand_stack.pop_i64.to_u64
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.i32(a >= b ? 1 : 0))

        # f32 unary
      when .f32_abs?
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a.abs.to_f32))
      when .f32_neg?
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(-a))
      when .f32_ceil?
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a.ceil.to_f32))
      when .f32_floor?
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a.floor.to_f32))
      when .f32_trunc?
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a.trunc.to_f32))
      when .f32_nearest?
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a.round.to_f32))
      when .f32_sqrt?
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(Math.sqrt(a).to_f32))

        # f32 arithmetic
      when .f32_add?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a + b))
      when .f32_sub?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a - b))
      when .f32_mul?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a * b))
      when .f32_div?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a / b))
      when .f32_min?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a < b ? a : b))
      when .f32_max?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32(a > b ? a : b))
      when .f32_copysign?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f32((a.abs * (b < 0 ? -1.0_f32 : 1.0_f32)).to_f32))

        # f32 comparison
      when .f32_eq?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.i32(a == b ? 1 : 0))
      when .f32_ne?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.i32(a != b ? 1 : 0))
      when .f32_lt?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.i32(a < b ? 1 : 0))
      when .f32_gt?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.i32(a > b ? 1 : 0))
      when .f32_le?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.i32(a <= b ? 1 : 0))
      when .f32_ge?
        b = @operand_stack.pop_f32
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.i32(a >= b ? 1 : 0))

        # f64 unary
      when .f64_abs?
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a.abs))
      when .f64_neg?
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(-a))
      when .f64_ceil?
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a.ceil))
      when .f64_floor?
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a.floor))
      when .f64_trunc?
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a.trunc))
      when .f64_nearest?
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a.round))
      when .f64_sqrt?
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(Math.sqrt(a)))

        # f64 arithmetic
      when .f64_add?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a + b))
      when .f64_sub?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a - b))
      when .f64_mul?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a * b))
      when .f64_div?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a / b))
      when .f64_min?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a < b ? a : b))
      when .f64_max?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a > b ? a : b))
      when .f64_copysign?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f64(a.abs * (b < 0 ? -1.0 : 1.0)))

        # f64 comparison
      when .f64_eq?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.i32(a == b ? 1 : 0))
      when .f64_ne?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.i32(a != b ? 1 : 0))
      when .f64_lt?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.i32(a < b ? 1 : 0))
      when .f64_gt?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.i32(a > b ? 1 : 0))
      when .f64_le?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.i32(a <= b ? 1 : 0))
      when .f64_ge?
        b = @operand_stack.pop_f64
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.i32(a >= b ? 1 : 0))

        # Conversions
      when .i32_wrap_i64?
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.i32(a.to_i32))
      when .i32_trunc_f32_s?
        a = @operand_stack.pop_f32
        raise "Invalid conversion: NaN" if a.nan?
        raise "Integer overflow" if a.infinite?
        @operand_stack.push(Value.i32(a.trunc.to_i32))
      when .i32_trunc_f32_u?
        a = @operand_stack.pop_f32
        raise "Invalid conversion: NaN" if a.nan?
        raise "Integer overflow" if a.infinite?
        @operand_stack.push(Value.i32(a.trunc.to_u32.to_i32))
      when .i32_trunc_f64_s?
        a = @operand_stack.pop_f64
        raise "Invalid conversion: NaN" if a.nan?
        raise "Integer overflow" if a.infinite?
        @operand_stack.push(Value.i32(a.trunc.to_i32))
      when .i32_trunc_f64_u?
        a = @operand_stack.pop_f64
        raise "Invalid conversion: NaN" if a.nan?
        raise "Integer overflow" if a.infinite?
        @operand_stack.push(Value.i32(a.trunc.to_u32.to_i32))
      when .i64_extend_i32_s?
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.i64(a.to_i64))
      when .i64_extend_i32_u?
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.i64(a.to_i64))
      when .i64_trunc_f32_s?
        a = @operand_stack.pop_f32
        raise "Invalid conversion: NaN" if a.nan?
        raise "Integer overflow" if a.infinite?
        @operand_stack.push(Value.i64(a.trunc.to_i64))
      when .i64_trunc_f32_u?
        a = @operand_stack.pop_f32
        raise "Invalid conversion: NaN" if a.nan?
        raise "Integer overflow" if a.infinite?
        @operand_stack.push(Value.i64(a.trunc.to_u64.to_i64))
      when .i64_trunc_f64_s?
        a = @operand_stack.pop_f64
        raise "Invalid conversion: NaN" if a.nan?
        raise "Integer overflow" if a.infinite?
        @operand_stack.push(Value.i64(a.trunc.to_i64))
      when .i64_trunc_f64_u?
        a = @operand_stack.pop_f64
        raise "Invalid conversion: NaN" if a.nan?
        raise "Integer overflow" if a.infinite?
        @operand_stack.push(Value.i64(a.trunc.to_u64.to_i64))
      when .f32_convert_i32_s?
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.f32(a.to_f32))
      when .f32_convert_i32_u?
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.f32(a.to_f32))
      when .f32_convert_i64_s?
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.f32(a.to_f32))
      when .f32_convert_i64_u?
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.f32(a.to_f32))
      when .f32_demote_f64?
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.f32(a.to_f32))
      when .f64_convert_i32_s?
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.f64(a.to_f64))
      when .f64_convert_i32_u?
        a = @operand_stack.pop_i32.to_u32
        @operand_stack.push(Value.f64(a.to_f64))
      when .f64_convert_i64_s?
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.f64(a.to_f64))
      when .f64_convert_i64_u?
        a = @operand_stack.pop_i64.to_u64
        @operand_stack.push(Value.f64(a.to_f64))
      when .f64_promote_f32?
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.f64(a.to_f64))

        # Reinterpret (bit casting)
      when .i32_reinterpret_f32?
        a = @operand_stack.pop_f32
        @operand_stack.push(Value.i32(a.unsafe_as(Int32)))
      when .i64_reinterpret_f64?
        a = @operand_stack.pop_f64
        @operand_stack.push(Value.i64(a.unsafe_as(Int64)))
      when .f32_reinterpret_i32?
        a = @operand_stack.pop_i32
        @operand_stack.push(Value.f32(a.unsafe_as(Float32)))
      when .f64_reinterpret_i64?
        a = @operand_stack.pop_i64
        @operand_stack.push(Value.f64(a.unsafe_as(Float64)))

        # Reference instructions
      when .ref_is_null?
        ref = @operand_stack.pop
        # A reference is null if its ref_val is 0
        is_null = case ref.kind
                  when .func_ref?
                    ref.as_func_ref.nil?
                  when .extern_ref?
                    ref.as_extern_ref.nil?
                  else
                    raise Error::TypeMismatch.new("reference", ref.kind.to_s)
                  end
        @operand_stack.push(Value.i32(is_null ? 1 : 0))
      else
        raise "Unimplemented simple instruction: #{instr.opcode}"
      end
    end

    # Execute variable instructions (local.get, local.set, etc.)
    private def execute_var(instr : AST::VarInstruction) : Nil
      case instr.opcode
      when .local_get?
        raise Error::InvalidLocalIndex.new(instr.index) if instr.index >= @locals.size
        @operand_stack.push(@locals[instr.index])
      when .local_set?
        raise Error::InvalidLocalIndex.new(instr.index) if instr.index >= @locals.size
        @locals[instr.index] = @operand_stack.pop
      when .local_tee?
        raise Error::InvalidLocalIndex.new(instr.index) if instr.index >= @locals.size
        val = @operand_stack.peek
        @locals[instr.index] = val
      when .global_get?
        global = @store.global(instr.index)
        @operand_stack.push(global.get)
      when .global_set?
        global = @store.global(instr.index)
        global.set(@operand_stack.pop)
      else
        raise "Unknown variable instruction: #{instr.opcode}"
      end
    end

    # Execute block/loop instruction
    private def execute_block_instr(instr : AST::BlockInstruction) : Nil
      if instr.opcode.loop?
        execute_loop(instr)
      else
        execute_block_struct(instr)
      end
    end

    # Execute block instruction
    private def execute_block_struct(instr : AST::BlockInstruction) : Nil
      # Determine result arity from block type
      arity = get_block_arity(instr.block_type, results: true)

      # Push control frame
      @control_stack.push(ControlFrame.new(
        kind: ControlFrame::Kind::Block,
        arity: arity,
        stack_height: @operand_stack.size,
        continuation: 0 # Not used for blocks (branch exits to after block)
      ))

      # Execute block body
      saved_pc = @pc
      @pc = 0
      execute_block(instr.body)
      @pc = saved_pc

      # Pop control frame
      frame = @control_stack.pop

      # Check if we're branching out of this block
      if bd = @branch_depth
        if bd == 0
          # Branch targets this block - clear branch and continue
          @branch_depth = nil
        else
          # Branch targets outer frame - propagate
          @branch_depth = bd - 1
          return
        end
      end

      # Results are already on stack
    end

    # Execute loop instruction
    private def execute_loop(instr : AST::BlockInstruction) : Nil
      # Determine parameter arity (for loops, branch arity is params, not results)
      param_arity = get_block_arity(instr.block_type, results: false)

      loop do
        # Push control frame
        @control_stack.push(ControlFrame.new(
          kind: ControlFrame::Kind::Loop,
          arity: param_arity,
          stack_height: @operand_stack.size - param_arity, # Params are on stack
          continuation: 0                                  # Branch restarts loop
        ))

        # Execute loop body
        saved_pc = @pc
        @pc = 0
        execute_block(instr.body)
        @pc = saved_pc

        # Pop control frame
        frame = @control_stack.pop

        # Check if we're branching
        if bd = @branch_depth
          if bd == 0
            # Branch targets this loop - restart!
            @branch_depth = nil
            next
          else
            # Branch targets outer frame - exit and propagate
            @branch_depth = bd - 1
            break
          end
        else
          # Normal loop exit
          break
        end
      end
    end

    # Get block arity from block type
    private def get_block_arity(block_type : AST::BlockType, results : Bool) : Int32
      case block_type.kind
      when .empty?
        0
      when .value_type?
        results ? 1 : 0
      when .type_index?
        func_type = @store.function(block_type.type_index.not_nil!).type
        results ? func_type.results.types.size : func_type.params.types.size
      else
        0
      end
    end

    # Execute if instruction
    private def execute_if(instr : AST::IfInstruction) : Nil
      condition = @operand_stack.pop_i32

      # Determine result arity
      arity = get_block_arity(instr.block_type, results: true)

      # Push control frame
      @control_stack.push(ControlFrame.new(
        kind: ControlFrame::Kind::If,
        arity: arity,
        stack_height: @operand_stack.size,
        continuation: 0
      ))

      # Execute appropriate branch
      saved_pc = @pc
      @pc = 0
      if condition != 0
        execute_block(instr.then_body)
      else
        execute_block(instr.else_body)
      end
      @pc = saved_pc

      # Pop control frame
      frame = @control_stack.pop

      # Check if we're branching out
      if bd = @branch_depth
        if bd == 0
          # Branch targets this if - clear and continue
          @branch_depth = nil
        else
          # Branch targets outer frame - propagate
          @branch_depth = bd - 1
          return
        end
      end

      # Results are already on stack
    end

    # Execute branch instruction (br, br_if, return)
    private def execute_br(instr : AST::BrInstruction) : Nil
      case instr.opcode
      when .br?
        # Unconditional branch
        perform_branch(instr.label_idx)
      when .br_if?
        # Conditional branch
        condition = @operand_stack.pop_i32
        if condition != 0
          perform_branch(instr.label_idx)
        end
      when .return?
        # Return from function - branch to outermost frame
        depth = @control_stack.size - 1
        perform_branch(depth.to_u32)
      else
        raise "Unknown branch opcode: #{instr.opcode}"
      end
    end

    # Execute branch table instruction
    private def execute_br_table(instr : AST::BrTableInstruction) : Nil
      # Pop index
      index = @operand_stack.pop_i32.to_u32

      # Select label (default if index out of bounds)
      label = if index < instr.labels.size
                instr.labels[index]
              else
                instr.default_label
              end

      # Perform the branch
      perform_branch(label)
    end

    # Perform a branch to a given depth
    private def perform_branch(depth : UInt32) : Nil
      # Get target frame
      frame = @control_stack.label(depth)

      # Collect values for the branch
      values = [] of Value
      frame.arity.times { values.unshift(@operand_stack.pop) }

      # Unwind operand stack to frame height
      while @operand_stack.size > frame.stack_height
        @operand_stack.pop
      end

      # Push values back
      values.each { |v| @operand_stack.push(v) }

      # Set branch depth to trigger unwinding
      @branch_depth = depth.to_i32
    end

    # Execute call instruction
    private def execute_call(instr : AST::CallInstruction) : Nil
      func = @store.function(instr.func_idx)

      # Pop arguments
      args = [] of Value
      func.type.params.types.size.times do
        args.unshift(@operand_stack.pop)
      end

      # Invoke function based on type
      results = case func
                when Store::WasmFunction
                  # For WASM functions, we need to execute them in a new frame
                  # Save current state
                  saved_locals = @locals
                  saved_pc = @pc
                  saved_branch = @branch_depth

                  # Execute the function
                  function_results = execute_function(func, args)

                  # Restore state
                  @locals = saved_locals
                  @pc = saved_pc
                  @branch_depth = saved_branch

                  function_results
                when Store::HostFunction
                  # Host functions handle their own execution
                  func.invoke(args)
                else
                  raise "Unknown function type"
                end

      # Push results
      results.each { |r| @operand_stack.push(r) }
    end

    # Execute call_indirect instruction
    private def execute_call_indirect(instr : AST::CallIndirectInstruction) : Nil
      # Get the expected function type
      expected_type = @store.type(instr.type_idx)

      # Pop the table index from the stack
      table_elem_idx = @operand_stack.pop_i32.to_u32

      # Get the function reference from the table
      table = @store.table(instr.table_idx)
      func_idx = table.get(table_elem_idx)

      # Check if element is null (uninitialized)
      raise Error::UninitializedElement.new(table_elem_idx) if func_idx.nil?

      # Get the function
      func = @store.function(func_idx)

      # Verify the function type matches the expected type
      unless func.type == expected_type
        raise Error::IndirectCallTypeMismatch.new
      end

      # Pop arguments
      args = [] of Value
      func.type.params.types.size.times do
        args.unshift(@operand_stack.pop)
      end

      # Invoke function (same as regular call)
      results = case func
                when Store::WasmFunction
                  # Save current state
                  saved_locals = @locals
                  saved_pc = @pc
                  saved_branch = @branch_depth

                  # Execute the function
                  function_results = execute_function(func, args)

                  # Restore state
                  @locals = saved_locals
                  @pc = saved_pc
                  @branch_depth = saved_branch

                  function_results
                when Store::HostFunction
                  func.invoke(args)
                else
                  raise "Unknown function type"
                end

      # Push results
      results.each { |r| @operand_stack.push(r) }
    end

    # Execute memory instruction
    private def execute_memory(instr : AST::MemoryInstruction) : Nil
      memory = @store.memory(0_u32)

      case instr.opcode
      when .i32_load?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i32(addr)
        @operand_stack.push(Value.i32(value))
      when .i32_load8_s?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i32_8s(addr)
        @operand_stack.push(Value.i32(value))
      when .i32_load8_u?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i32_8u(addr)
        @operand_stack.push(Value.i32(value))
      when .i32_load16_s?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i32_16s(addr)
        @operand_stack.push(Value.i32(value))
      when .i32_load16_u?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i32_16u(addr)
        @operand_stack.push(Value.i32(value))
      when .i32_store?
        value = @operand_stack.pop_i32
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        memory.write_i32(addr, value)
      when .i32_store8?
        value = @operand_stack.pop_i32
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        memory.write_i32_8(addr, value)
      when .i32_store16?
        value = @operand_stack.pop_i32
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        memory.write_i32_16(addr, value)
      when .i64_load?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i64(addr)
        @operand_stack.push(Value.i64(value))
      when .i64_load8_s?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i64_8s(addr)
        @operand_stack.push(Value.i64(value))
      when .i64_load8_u?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i64_8u(addr)
        @operand_stack.push(Value.i64(value))
      when .i64_load16_s?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i64_16s(addr)
        @operand_stack.push(Value.i64(value))
      when .i64_load16_u?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i64_16u(addr)
        @operand_stack.push(Value.i64(value))
      when .i64_load32_s?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i64_32s(addr)
        @operand_stack.push(Value.i64(value))
      when .i64_load32_u?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_i64_32u(addr)
        @operand_stack.push(Value.i64(value))
      when .i64_store?
        value = @operand_stack.pop_i64
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        memory.write_i64(addr, value)
      when .i64_store8?
        value = @operand_stack.pop_i64
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        memory.write_i64_8(addr, value)
      when .i64_store16?
        value = @operand_stack.pop_i64
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        memory.write_i64_16(addr, value)
      when .i64_store32?
        value = @operand_stack.pop_i64
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        memory.write_i64_32(addr, value)
      when .f32_load?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_f32(addr)
        @operand_stack.push(Value.f32(value))
      when .f32_store?
        value = @operand_stack.pop_f32
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        memory.write_f32(addr, value)
      when .f64_load?
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        value = memory.read_f64(addr)
        @operand_stack.push(Value.f64(value))
      when .f64_store?
        value = @operand_stack.pop_f64
        addr = @operand_stack.pop_i32.to_u32 + instr.memarg.offset
        memory.write_f64(addr, value)
      else
        raise "Unimplemented memory instruction: #{instr.opcode}"
      end
    end

    # Execute memory.size and memory.grow
    def execute_memory_size_grow(instr : AST::MemorySizeGrowInstruction) : Nil
      memory = @store.memory(instr.mem_idx)

      case instr.opcode
      when .memory_size?
        @operand_stack.push(Value.i32(memory.size.to_i32))
      when .memory_grow?
        delta = @operand_stack.pop_i32.to_u32
        new_size = memory.size + delta

        # Check memory limit
        if max_pages = @limits.max_memory_pages
          if new_size > max_pages
            # Return -1 to indicate failure (as per WASM spec)
            @operand_stack.push(Value.i32(-1))
            return
          end
        end

        old_size = memory.grow(delta)
        @operand_stack.push(Value.i32(old_size))
      else
        raise "Unknown memory size/grow opcode: #{instr.opcode}"
      end
    end

    # Execute ref.null - push a null reference of the given type
    private def execute_ref_null(instr : AST::RefNullInstruction) : Nil
      case instr.ref_type
      when .func_ref?
        @operand_stack.push(Value.func_ref(nil))
      when .extern_ref?
        @operand_stack.push(Value.extern_ref(nil))
      else
        raise "Invalid reference type for ref.null: #{instr.ref_type}"
      end
    end

    # Execute ref.func - push a function reference
    private def execute_ref_func(instr : AST::RefFuncInstruction) : Nil
      # Push a reference to the function at the given index
      # The index should be validated during module instantiation
      @operand_stack.push(Value.func_ref(instr.func_idx))
    end

    # Execute table instructions (table.get, table.set)
    private def execute_table(instr : AST::TableInstruction) : Nil
      table = @store.table(instr.table_idx)

      case instr.opcode
      when .table_get?
        # Pop index, get element, push funcref
        index = @operand_stack.pop_i32.to_u32
        elem = table.get(index)
        @operand_stack.push(Value.func_ref(elem))
      when .table_set?
        # Pop funcref value and index, set element
        val = @operand_stack.pop
        index = @operand_stack.pop_i32.to_u32

        # Extract the function index from the reference
        func_idx = case val.kind
                   when .func_ref?
                     val.as_func_ref
                   else
                     raise Error::TypeMismatch.new("funcref", val.kind.to_s)
                   end

        table.set(index, func_idx)
      else
        raise "Unknown table opcode: #{instr.opcode}"
      end
    end

    # Execute FC-prefixed instruction (saturating truncate operations)
    def execute_fc(instr : AST::FcInstruction) : Nil
      case instr.fc_opcode
      when .i32_trunc_sat_f32_s?
        val = @operand_stack.pop_f32
        result = val.nan? ? 0 : val.trunc.clamp(Int32::MIN, Int32::MAX).to_i32
        @operand_stack.push(Value.i32(result))
      when .i32_trunc_sat_f32_u?
        val = @operand_stack.pop_f32
        result = val.nan? || val < 0 ? 0_u32 : val.trunc.clamp(0, UInt32::MAX).to_u32
        @operand_stack.push(Value.i32(result.to_i32))
      when .i32_trunc_sat_f64_s?
        val = @operand_stack.pop_f64
        result = val.nan? ? 0 : val.trunc.clamp(Int32::MIN, Int32::MAX).to_i32
        @operand_stack.push(Value.i32(result))
      when .i32_trunc_sat_f64_u?
        val = @operand_stack.pop_f64
        result = val.nan? || val < 0 ? 0_u32 : val.trunc.clamp(0, UInt32::MAX).to_u32
        @operand_stack.push(Value.i32(result.to_i32))
      when .i64_trunc_sat_f32_s?
        val = @operand_stack.pop_f32
        result = val.nan? ? 0_i64 : val.trunc.clamp(Int64::MIN, Int64::MAX).to_i64
        @operand_stack.push(Value.i64(result))
      when .i64_trunc_sat_f32_u?
        val = @operand_stack.pop_f32
        result = val.nan? || val < 0 ? 0_u64 : val.trunc.clamp(0, UInt64::MAX).to_u64
        @operand_stack.push(Value.i64(result.to_i64))
      when .i64_trunc_sat_f64_s?
        val = @operand_stack.pop_f64
        result = val.nan? ? 0_i64 : val.trunc.clamp(Int64::MIN, Int64::MAX).to_i64
        @operand_stack.push(Value.i64(result))
      when .i64_trunc_sat_f64_u?
        val = @operand_stack.pop_f64
        result = val.nan? || val < 0 ? 0_u64 : val.trunc.clamp(0, UInt64::MAX).to_u64
        @operand_stack.push(Value.i64(result.to_i64))
      else
        raise "Unimplemented FC opcode: #{instr.fc_opcode}"
      end
    end

    # Execute memory.init instruction
    def execute_memory_init(instr : AST::MemoryInitInstruction) : Nil
      n = @operand_stack.pop_i32.to_u32
      s = @operand_stack.pop_i32.to_u32
      d = @operand_stack.pop_i32.to_u32

      memory = @store.memory(instr.mem_idx)
      data_segment = @store.data_segment(instr.data_idx)

      raise "Data segment has been dropped" if data_segment.nil?

      # Check bounds
      if s + n > data_segment.size || d + n > memory.byte_size
        raise Error::MemoryAccessOutOfBounds.new(d, n, memory.byte_size.to_u32)
      end

      # Copy from data segment to memory
      n.times do |i|
        memory.write_byte(d + i, data_segment[s + i])
      end
    end

    # Execute data.drop instruction
    def execute_data_drop(instr : AST::DataDropInstruction) : Nil
      @store.drop_data_segment(instr.data_idx)
    end

    # Execute memory.copy instruction
    def execute_memory_copy(instr : AST::MemoryCopyInstruction) : Nil
      n = @operand_stack.pop_i32.to_u32
      s = @operand_stack.pop_i32.to_u32
      d = @operand_stack.pop_i32.to_u32

      src_memory = @store.memory(instr.src_mem)
      dest_memory = @store.memory(instr.dest_mem)

      # Check bounds
      if s + n > src_memory.byte_size || d + n > dest_memory.byte_size
        raise Error::MemoryAccessOutOfBounds.new(d, n, dest_memory.byte_size.to_u32)
      end

      # Handle overlapping regions correctly
      if d <= s
        # Copy forward
        n.times do |i|
          byte = src_memory.read_byte(s + i)
          dest_memory.write_byte(d + i, byte)
        end
      else
        # Copy backward to handle overlap
        n.times do |i|
          offset = n - 1 - i
          byte = src_memory.read_byte(s + offset)
          dest_memory.write_byte(d + offset, byte)
        end
      end
    end

    # Execute memory.fill instruction
    def execute_memory_fill(instr : AST::MemoryFillInstruction) : Nil
      n = @operand_stack.pop_i32.to_u32
      val = @operand_stack.pop_i32.to_u8
      d = @operand_stack.pop_i32.to_u32

      memory = @store.memory(instr.mem_idx)

      # Check bounds
      if d + n > memory.byte_size
        raise Error::MemoryAccessOutOfBounds.new(d, n, memory.byte_size.to_u32)
      end

      # Fill memory
      n.times do |i|
        memory.write_byte(d + i, val)
      end
    end

    # Execute table.init instruction
    def execute_table_init(instr : AST::TableInitInstruction) : Nil
      n = @operand_stack.pop_i32.to_u32
      s = @operand_stack.pop_i32.to_u32
      d = @operand_stack.pop_i32.to_u32

      table = @store.table(instr.table_idx)
      elem_segment = @store.elem_segment(instr.elem_idx)

      raise "Element segment has been dropped" if elem_segment.nil?

      # Check bounds
      if s + n > elem_segment.size || d + n > table.size
        raise "Out of bounds table access"
      end

      # Copy from element segment to table
      n.times do |i|
        table.set(d + i, elem_segment[s + i])
      end
    end

    # Execute elem.drop instruction
    def execute_elem_drop(instr : AST::ElemDropInstruction) : Nil
      @store.drop_elem_segment(instr.elem_idx)
    end

    # Execute table.copy instruction
    def execute_table_copy(instr : AST::TableCopyInstruction) : Nil
      n = @operand_stack.pop_i32.to_u32
      s = @operand_stack.pop_i32.to_u32
      d = @operand_stack.pop_i32.to_u32

      src_table = @store.table(instr.src_table)
      dest_table = @store.table(instr.dest_table)

      # Check bounds
      if s + n > src_table.size || d + n > dest_table.size
        raise "Out of bounds table access"
      end

      # Handle overlapping regions correctly (when same table)
      if instr.src_table == instr.dest_table && d <= s
        # Copy forward
        n.times do |i|
          val = src_table.get(s + i)
          dest_table.set(d + i, val)
        end
      else
        # Copy backward to handle overlap
        n.times do |i|
          offset = n - 1 - i
          val = src_table.get(s + offset)
          dest_table.set(d + offset, val)
        end
      end
    end

    # Execute table.grow instruction
    def execute_table_grow_instr(instr : AST::TableGrowInstruction) : Nil
      delta = @operand_stack.pop_i32.to_u32
      val = @operand_stack.pop

      table = @store.table(instr.table_idx)
      new_size = table.size + delta

      # Check table size limit
      if max_elements = @limits.max_table_elements
        if new_size > max_elements
          # Return -1 to indicate failure (as per WASM spec)
          @operand_stack.push(Value.i32(-1))
          return
        end
      end

      # Extract nullable func index from value
      init_val = case val.kind
                 when .func_ref?
                   val.as_func_ref
                 else
                   raise Error::TypeMismatch.new("funcref", val.kind.to_s)
                 end

      result = table.grow(delta, init_val)
      @operand_stack.push(Value.i32(result))
    end

    # Execute table.size instruction
    def execute_table_size_instr(instr : AST::TableSizeInstruction) : Nil
      table = @store.table(instr.table_idx)
      @operand_stack.push(Value.i32(table.size.to_i32))
    end

    # Execute table.fill instruction
    def execute_table_fill_instr(instr : AST::TableFillInstruction) : Nil
      n = @operand_stack.pop_i32.to_u32
      val = @operand_stack.pop
      i = @operand_stack.pop_i32.to_u32

      table = @store.table(instr.table_idx)

      # Extract nullable func index from value
      fill_val = case val.kind
                 when .func_ref?
                   val.as_func_ref
                 else
                   raise Error::TypeMismatch.new("funcref", val.kind.to_s)
                 end

      # Check bounds
      if i + n > table.size
        raise "Out of bounds table access"
      end

      # Fill table
      n.times do |idx|
        table.set(i + idx, fill_val)
      end
    end

    # Get default value for a type
    private def default_value(type : Types::ValueType) : Value
      case type
      when .i32?        then Value.i32(0)
      when .i64?        then Value.i64(0_i64)
      when .f32?        then Value.f32(0_f32)
      when .f64?        then Value.f64(0_f64)
      when .func_ref?   then Value.func_ref(nil)
      when .extern_ref? then Value.extern_ref(nil)
      else
        raise "Unknown value type: #{type}"
      end
    end
  end
end
