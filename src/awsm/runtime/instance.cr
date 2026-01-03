module Awsm::Runtime
  # Module instance - represents an instantiated WASM module
  class ModuleInstance
    getter store : Store
    getter module : AST::Module
    @function_addrs : Array(UInt32)
    @table_addrs : Array(UInt32)
    @memory_addrs : Array(UInt32)
    @global_addrs : Array(UInt32)
    @exports : Hash(String, Export)

    # Export types
    enum ExportKind
      Function
      Table
      Memory
      Global
    end

    struct Export
      getter kind : ExportKind
      getter index : UInt32

      def initialize(@kind, @index)
      end
    end

    def initialize(@store : Store, @module : AST::Module, linker : Linker)
      @function_addrs = [] of UInt32
      @table_addrs = [] of UInt32
      @memory_addrs = [] of UInt32
      @global_addrs = [] of UInt32
      @exports = {} of String => Export

      # Add module types to store
      instantiate_types

      # Instantiate imports
      instantiate_imports(linker)

      # Instantiate defined functions
      instantiate_functions

      # Instantiate tables
      instantiate_tables

      # Instantiate memories
      instantiate_memories

      # Instantiate globals
      instantiate_globals

      # Process exports
      process_exports

      # Initialize data segments
      initialize_data

      # Initialize element segments
      initialize_elements

      # Run start function if present
      run_start if @module.start
    end

    private def instantiate_types
      @module.types.each do |type|
        @store.add_type(type)
      end
    end

    private def instantiate_imports(linker : Linker)
      @module.imports.each do |import|
        import_value = linker.get(import.module_name, import.name)
        unless import_value
          raise ImportError.new(import.module_name, import.name, "not found in linker")
        end

        case import.kind
        when .function?
          unless import_value.is_a?(Store::FunctionInstance)
            raise ImportError.new(import.module_name, import.name, "expected function, got #{import_value.class}")
          end
          @function_addrs << @store.add_function(import_value)
        when .table?
          unless import_value.is_a?(Store::TableInstance)
            raise ImportError.new(import.module_name, import.name, "expected table, got #{import_value.class}")
          end
          @table_addrs << @store.add_table(import_value)
        when .memory?
          unless import_value.is_a?(Memory)
            raise ImportError.new(import.module_name, import.name, "expected memory, got #{import_value.class}")
          end
          @memory_addrs << @store.add_memory(import_value)
        when .global?
          unless import_value.is_a?(Store::GlobalInstance)
            raise ImportError.new(import.module_name, import.name, "expected global, got #{import_value.class}")
          end
          @global_addrs << @store.add_global(import_value)
        end
      end
    end

    private def instantiate_functions
      @module.functions.each_with_index do |func, idx|
        type_idx = @module.function_types[idx]
        func_type = @module.types[type_idx]
        wasm_func = Store::WasmFunction.new(func_type, func)
        @function_addrs << @store.add_function(wasm_func)
      end
    end

    private def instantiate_tables
      @module.tables.each do |table_type|
        table = Store::TableInstance.new(table_type)
        @table_addrs << @store.add_table(table)
      end
    end

    private def instantiate_memories
      @module.memories.each do |mem_type|
        memory = Memory.new(mem_type.limits)
        @memory_addrs << @store.add_memory(memory)
      end
    end

    private def instantiate_globals
      executor = Executor.new(@store)

      @module.globals.each do |global|
        # Evaluate initializer expression
        executor.operand_stack.clear
        executor.control_stack.clear
        executor.execute_function_body(global.init)

        initial_value = executor.operand_stack.pop
        global_inst = Store::GlobalInstance.new(global.global_type, initial_value)
        @global_addrs << @store.add_global(global_inst)
      end
    end

    private def process_exports
      @module.exports.each do |exp|
        kind = case exp.kind
               when .function? then ExportKind::Function
               when .table?    then ExportKind::Table
               when .memory?   then ExportKind::Memory
               when .global?   then ExportKind::Global
               else                 raise "Unknown export kind"
               end

        @exports[exp.name] = Export.new(kind, exp.index)
      end
    end

    private def initialize_data
      # Initialize active data segments
      # Passive segments are stored for later use with memory.init instruction
      executor = Executor.new(@store)

      @module.data.each do |data|
        next unless data.mode.active?

        # Get the memory instance
        mem_idx = data.mem_idx || 0_u32
        raise ValidationError.new("Data segment memory index out of bounds") if mem_idx >= @memory_addrs.size

        memory = @store.memory(@memory_addrs[mem_idx])

        # Evaluate the offset expression to get the base address
        offset_expr = data.offset.not_nil!
        executor.execute_function_body(offset_expr)
        offset_value = executor.operand_stack.pop
        offset = offset_value.as_i32.to_u32

        # Write the data to memory
        memory.write(offset, data.init)
      end
    end

    private def initialize_elements
      # Initialize active element segments
      # Passive and declarative segments are stored for later use
      executor = Executor.new(@store)

      @module.elements.each do |elem|
        next unless elem.mode.active?

        # Get the table instance
        table_idx = elem.table_idx || 0_u32
        raise ValidationError.new("Element segment table index out of bounds") if table_idx >= @table_addrs.size

        table = @store.table(@table_addrs[table_idx])

        # Evaluate the offset expression to get the base index
        offset_expr = elem.offset.not_nil!
        executor.execute_function_body(offset_expr)
        offset_value = executor.operand_stack.pop
        offset = offset_value.as_i32.to_u32

        # Evaluate each init expression and store in table
        elem.init.each_with_index do |init_expr, i|
          executor.execute_function_body(init_expr)
          value = executor.operand_stack.pop

          # Get the function index from the value
          func_idx = case value.kind
                     when .func_ref?
                       value.as_func_ref
                     else
                       raise TypeMismatch.new("funcref", value.kind.to_s)
                     end

          # Store in table
          table.set(offset + i, func_idx)
        end
      end
    end

    private def run_start
      # Run the start function if present
      # The start function takes no parameters and returns no values
      start_idx = @module.start
      return unless start_idx

      # The start index is in the module's function index space
      # Call it with no arguments
      call_by_index(start_idx, [] of Value)
    end

    # Call an exported function
    def call(name : String, args : Array(Value)) : Array(Value)
      export = @exports[name]?
      raise KeyError.new("Export not found: #{name}") unless export
      raise "Export is not a function: #{name}" unless export.kind.function?

      func_idx = @function_addrs[export.index]
      executor = Executor.new(@store)
      executor.call(func_idx, args)
    end

    # Call a function by its module function index
    private def call_by_index(module_func_idx : UInt32, args : Array(Value)) : Array(Value)
      raise "Function index out of bounds" if module_func_idx >= @function_addrs.size
      store_func_idx = @function_addrs[module_func_idx]
      executor = Executor.new(@store)
      executor.call(store_func_idx, args)
    end

    # Get an exported function address
    def function_addr(name : String) : UInt32
      export = @exports[name]?
      raise "Export not found: #{name}" unless export
      raise "Export is not a function: #{name}" unless export.kind.function?

      @function_addrs[export.index]
    end
  end
end
