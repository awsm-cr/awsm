module Awsm::Runtime
  # Runtime store - holds all runtime instances
  # Manages functions, tables, memories, and globals with MT-safe access
  class Store
    # Function instance - either host or WASM
    abstract class FunctionInstance
      abstract def type : FuncType
      abstract def invoke(args : Array(Value)) : Array(Value)
    end

    # WASM function instance
    class WasmFunction < FunctionInstance
      getter type : FuncType
      getter code : AST::Function
      getter locals : Array(ValueType)
      @store : Store?

      def initialize(@type : FuncType, @code : AST::Function)
        # Expand local declarations into flat array
        @locals = @type.params.types.dup
        @code.locals.each do |local_type|
          @locals << local_type
        end
        @store = nil
      end

      # Set the store reference (called after adding to store)
      def store=(store : Store)
        @store = store
      end

      def invoke(args : Array(Value)) : Array(Value)
        # This needs to create an executor and execute the function
        # But we need access to the store, which creates a circular dependency
        # For now, raise an error - execution should go through Executor.execute_function
        raise "WasmFunction.invoke should not be called directly - use Executor.execute_function"
      end
    end

    # Host function instance
    class HostFunction < FunctionInstance
      getter type : FuncType
      @callback : Proc(Array(Value), Array(Value))

      def initialize(@type : FuncType, @callback : Proc(Array(Value), Array(Value)))
      end

      def invoke(args : Array(Value)) : Array(Value)
        @callback.call(args)
      end
    end

    # Table instance
    class TableInstance
      getter table_type : TableType
      @elements : Array(UInt32?)

      def initialize(@table_type : TableType)
        @elements = Array(UInt32?).new(table_type.limits.min, nil)
      end

      def size : UInt32
        @elements.size.to_u32
      end

      def grow(delta : UInt32, init_value : UInt32?) : Int32
        new_size = size + delta

        # Check against max
        if @table_type.limits.max
          return -1 if new_size > @table_type.limits.max.not_nil!
        end

        old_size = size
        @elements.concat(Array.new(delta.to_i32, init_value))
        old_size.to_i32
      end

      def get(index : UInt32) : UInt32?
        raise InvalidTableIndex.new(index) if index >= size
        @elements[index]
      end

      def set(index : UInt32, value : UInt32?) : Nil
        raise InvalidTableIndex.new(index) if index >= size
        @elements[index] = value
      end
    end

    # Global instance
    class GlobalInstance
      getter global_type : GlobalType
      @value : Value

      def initialize(@global_type : GlobalType, @value : Value)
      end

      def get : Value
        @value
      end

      def set(value : Value) : Nil
        raise ValidationError.new("Cannot mutate immutable global") unless @global_type.mutable
        @value = value
      end
    end

    # Store contents
    @types : Array(FuncType)
    @functions : Array(FunctionInstance)
    @tables : Array(TableInstance)
    @memories : Array(Memory)
    @globals : Array(GlobalInstance)
    @data_segments : Array(Bytes?)          # Data segments (nil if dropped)
    @elem_segments : Array(Array(UInt32?)?) # Element segments (nil if dropped)

    {% if flag?(:mt) %}
      @mutex : Mutex = Mutex.new

      private def with_lock(&block)
        @mutex.synchronize { yield }
      end
    {% else %}
      private def with_lock(&block)
        yield
      end
    {% end %}

    def initialize
      @types = [] of FuncType
      @functions = [] of FunctionInstance
      @tables = [] of TableInstance
      @memories = [] of Memory
      @globals = [] of GlobalInstance
      @data_segments = [] of Bytes?
      @elem_segments = [] of Array(UInt32?)?
    end

    # Type management
    def add_type(type : FuncType) : UInt32
      with_lock do
        @types << type
        (@types.size - 1).to_u32
      end
    end

    def type(index : UInt32) : FuncType
      with_lock do
        raise InvalidTypeIndex.new(index) if index >= @types.size
        @types[index]
      end
    end

    def type_count : UInt32
      with_lock { @types.size.to_u32 }
    end

    # Function management
    def add_function(func : FunctionInstance) : UInt32
      with_lock do
        @functions << func
        (@functions.size - 1).to_u32
      end
    end

    def function(index : UInt32) : FunctionInstance
      with_lock do
        raise InvalidFunctionIndex.new(index) if index >= @functions.size
        @functions[index]
      end
    end

    def function_count : UInt32
      with_lock { @functions.size.to_u32 }
    end

    # Table management
    def add_table(table : TableInstance) : UInt32
      with_lock do
        @tables << table
        (@tables.size - 1).to_u32
      end
    end

    def table(index : UInt32) : TableInstance
      with_lock do
        raise InvalidTableIndex.new(index) if index >= @tables.size
        @tables[index]
      end
    end

    def table_count : UInt32
      with_lock { @tables.size.to_u32 }
    end

    # Memory management
    def add_memory(memory : Memory) : UInt32
      with_lock do
        @memories << memory
        (@memories.size - 1).to_u32
      end
    end

    def memory(index : UInt32) : Memory
      with_lock do
        raise InvalidMemoryIndex.new(index) if index >= @memories.size
        @memories[index]
      end
    end

    def memory_count : UInt32
      with_lock { @memories.size.to_u32 }
    end

    # Global management
    def add_global(global : GlobalInstance) : UInt32
      with_lock do
        @globals << global
        (@globals.size - 1).to_u32
      end
    end

    def global(index : UInt32) : GlobalInstance
      with_lock do
        raise InvalidGlobalIndex.new(index) if index >= @globals.size
        @globals[index]
      end
    end

    def global_count : UInt32
      with_lock { @globals.size.to_u32 }
    end

    # Data segment management
    def add_data_segment(data : Bytes) : UInt32
      with_lock do
        @data_segments << data
        (@data_segments.size - 1).to_u32
      end
    end

    def data_segment(index : UInt32) : Bytes?
      with_lock do
        raise "Invalid data segment index: #{index}" if index >= @data_segments.size
        @data_segments[index]
      end
    end

    def drop_data_segment(index : UInt32) : Nil
      with_lock do
        raise "Invalid data segment index: #{index}" if index >= @data_segments.size
        @data_segments[index] = nil
      end
    end

    def data_segment_count : UInt32
      with_lock { @data_segments.size.to_u32 }
    end

    # Element segment management
    def add_elem_segment(elems : Array(UInt32?)) : UInt32
      with_lock do
        @elem_segments << elems
        (@elem_segments.size - 1).to_u32
      end
    end

    def elem_segment(index : UInt32) : Array(UInt32?)?
      with_lock do
        raise "Invalid element segment index: #{index}" if index >= @elem_segments.size
        @elem_segments[index]
      end
    end

    def drop_elem_segment(index : UInt32) : Nil
      with_lock do
        raise "Invalid element segment index: #{index}" if index >= @elem_segments.size
        @elem_segments[index] = nil
      end
    end

    def elem_segment_count : UInt32
      with_lock { @elem_segments.size.to_u32 }
    end
  end
end
