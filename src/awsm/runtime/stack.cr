module Awsm::Runtime
  # Operand stack for WASM execution
  # Holds runtime values during instruction execution
  class OperandStack
    @stack : Array(Value)
    @max_size : Int32

    def initialize(max_size : Int32 = 65536)
      @stack = [] of Value
      @max_size = max_size
    end

    def push(value : Value) : Nil
      raise Error::StackOverflow.new if @stack.size >= @max_size
      @stack << value
    end

    def pop : Value
      raise Error::StackUnderflow.new if @stack.empty?
      @stack.pop
    end

    def pop_i32 : Int32
      pop.as_i32
    end

    def pop_i64 : Int64
      pop.as_i64
    end

    def pop_f32 : Float32
      pop.as_f32
    end

    def pop_f64 : Float64
      pop.as_f64
    end

    def pop_func_ref : UInt32?
      pop.as_func_ref
    end

    def pop_extern_ref : UInt32?
      pop.as_extern_ref
    end

    def peek : Value
      raise Error::StackUnderflow.new if @stack.empty?
      @stack.last
    end

    def size : Int32
      @stack.size
    end

    def empty? : Bool
      @stack.empty?
    end

    def clear : Nil
      @stack.clear
    end

    # Get value at depth (0 = top of stack)
    def at(depth : Int32) : Value
      raise Error::StackUnderflow.new if depth >= @stack.size || depth < 0
      @stack[@stack.size - 1 - depth]
    end

    # Drop n values from stack
    def drop(n : Int32) : Nil
      raise Error::StackUnderflow.new if n > @stack.size
      n.times { @stack.pop }
    end
  end

  # Control frame for tracking blocks during execution
  struct ControlFrame
    enum Kind
      Block
      Loop
      If
      Function
    end

    getter kind : Kind
    getter arity : Int32        # Number of return values
    getter stack_height : Int32 # Height of value stack when entered
    getter continuation : Int32 # PC to jump to on normal exit
    getter else_pc : Int32?     # PC of else branch (for if blocks)

    def initialize(@kind : Kind, @arity : Int32, @stack_height : Int32,
                   @continuation : Int32, @else_pc : Int32? = nil)
    end

    def loop? : Bool
      @kind.loop?
    end

    def if? : Bool
      @kind.if?
    end

    def function? : Bool
      @kind.function?
    end
  end

  # Control stack for tracking block nesting
  class ControlStack
    @stack : Array(ControlFrame)
    @max_size : Int32

    def initialize(max_size : Int32 = 65536)
      @stack = [] of ControlFrame
      @max_size = max_size
    end

    def push(frame : ControlFrame) : Nil
      raise Error::StackOverflow.new if @stack.size >= @max_size
      @stack << frame
    end

    def pop : ControlFrame
      raise Error::ControlStackUnderflow.new if @stack.empty?
      @stack.pop
    end

    def peek : ControlFrame
      raise Error::ControlStackUnderflow.new if @stack.empty?
      @stack.last
    end

    # Get frame at label depth (0 = current frame)
    def label(depth : UInt32) : ControlFrame
      idx = @stack.size - 1 - depth.to_i
      raise Error::InvalidLabelDepth.new(depth) if idx < 0
      @stack[idx]
    end

    def size : Int32
      @stack.size
    end

    def empty? : Bool
      @stack.empty?
    end

    def clear : Nil
      @stack.clear
    end
  end
end
