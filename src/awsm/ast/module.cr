require "json"
require "./instruction"

# WebAssembly Abstract Syntax Tree (AST) definitions.
#
# This module contains the data structures that represent a parsed WebAssembly
# module and its components. The AST is an in-memory representation of a module's
# structure, including imports, exports, functions, tables, memories, globals,
# and data/element segments.
#
# The primary entry point is the `Module` class, which contains all module
# components organized by section type.
module Awsm::AST
  # WebAssembly import declaration.
  #
  # Imports allow a module to reference external definitions provided by the
  # embedder or other modules. Each import has a two-level namespace (module
  # name and item name) and describes what kind of item is being imported.
  #
  # ```
  # # Import a function
  # import = Import.new(
  #   "env",
  #   "log",
  #   Import::ImportKind::Function,
  #   Import::FunctionImport.new(type_idx: 0)
  # )
  # ```
  struct Import
    # Module name in the two-level import namespace (e.g., "env", "wasi_snapshot_preview1")
    getter module_name : String
    # Name of the imported item within the module (e.g., "memory", "fd_write")
    getter name : String
    # Kind of import (function, table, memory, or global)
    getter kind : ImportKind
    # Type descriptor for the imported item
    getter descriptor : Descriptor

    # Creates a new import declaration.
    #
    # - *module_name* : The module providing the import
    # - *name* : The name of the imported item
    # - *kind* : The kind of import
    # - *descriptor* : Type information for the import
    def initialize(@module_name, @name, @kind, @descriptor)
    end

    # Kind of imported item.
    enum ImportKind
      Function
      Table
      Memory
      Global
    end

    # Type descriptor for an import (union of specific import types).
    alias Descriptor = FunctionImport | TableImport | MemoryImport | GlobalImport

    # Function import descriptor.
    #
    # References a function signature by its type index.
    struct FunctionImport
      # Index into the module's type section specifying the function signature
      getter type_idx : UInt32

      # Creates a function import descriptor.
      def initialize(@type_idx)
      end
    end

    # Table import descriptor.
    #
    # Specifies the type and size limits of the imported table.
    struct TableImport
      # Type and limits of the imported table
      getter table_type : Types::TableType

      # Creates a table import descriptor.
      def initialize(@table_type)
      end
    end

    # Memory import descriptor.
    #
    # Specifies the size limits of the imported linear memory.
    struct MemoryImport
      # Type and limits of the imported memory
      getter mem_type : Types::MemType

      # Creates a memory import descriptor.
      def initialize(@mem_type)
      end
    end

    # Global import descriptor.
    #
    # Specifies the value type and mutability of the imported global.
    struct GlobalImport
      # Type and mutability of the imported global
      getter global_type : Types::GlobalType

      # Creates a global import descriptor.
      def initialize(@global_type)
      end
    end
  end

  # WebAssembly export declaration.
  #
  # Exports make internal module definitions accessible to the embedder or
  # other modules. Each export has a name and references an internal definition
  # by index.
  #
  # ```
  # # Export a function at index 0 with name "add"
  # export = Export.new("add", Types::ExternalKind::Function, 0)
  #
  # # Export memory at index 0 with name "memory"
  # export = Export.new("memory", Types::ExternalKind::Memory, 0)
  # ```
  struct Export
    # Name of the export (must be unique within the module)
    getter name : String
    # Kind of exported item (function, table, memory, or global)
    getter kind : Types::ExternalKind
    # Index of the exported item within its index space
    getter index : UInt32

    # Creates a new export declaration.
    #
    # - *name* : The export name
    # - *kind* : The kind of exported item
    # - *index* : The index of the item in its respective index space
    def initialize(@name, @kind, @index)
    end
  end

  # WebAssembly function definition.
  #
  # Represents a function defined within the module (not imported). The function
  # consists of a type signature reference, local variable declarations, and
  # the function body as an expression.
  #
  # ```
  # # Simple function with no locals
  # func = Function.new(
  #   type_idx: 0,
  #   locals: [] of Types::ValueType,
  #   body: [I32ConstInstruction.new(42)]
  # )
  # ```
  struct Function
    # Index into the type section specifying the function signature
    getter type_idx : UInt32
    # Local variable types (in addition to parameters)
    getter locals : Array(Types::ValueType)
    # Function body as a sequence of instructions
    getter body : Expression

    # Creates a new function definition.
    #
    # - *type_idx* : Index of the function's type signature
    # - *locals* : Additional local variables (beyond parameters)
    # - *body* : The function's instruction sequence
    def initialize(@type_idx, @locals, @body)
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "type_idx", @type_idx
        json.field "locals" do
          json.array do
            @locals.each { |t| json.string(t.to_s) }
          end
        end
        json.field "body_size", @body.size
      end
    end
  end

  # WebAssembly global variable definition.
  #
  # Represents a global variable defined within the module. Globals have a type
  # (including mutability) and an initializer expression that must be a constant
  # expression.
  #
  # ```
  # # Immutable i32 global initialized to 42
  # global = Global.new(
  #   Types::GlobalType.new(Types::ValueType::I32, mutable: false),
  #   [I32ConstInstruction.new(42)]
  # )
  # ```
  struct Global
    # Type and mutability of the global
    getter global_type : Types::GlobalType
    # Constant initializer expression
    getter init : Expression

    # Creates a new global definition.
    #
    # - *global_type* : The type and mutability
    # - *init* : Constant expression to initialize the global
    def initialize(@global_type, @init)
    end
  end

  # WebAssembly table element segment.
  #
  # Element segments initialize regions of tables with function references or
  # other reference types. They can be active (automatically initialized at
  # instantiation), passive (used with table.init), or declarative (used for
  # validation only).
  #
  # ```
  # # Active element: initialize table 0 at offset 0
  # elem = Element.active(
  #   table_idx: 0,
  #   offset: [I32ConstInstruction.new(0)],
  #   elem_type: Types::ValueType::FuncRef,
  #   init: [
  #     [RefFuncInstruction.new(0)],
  #     [RefFuncInstruction.new(1)],
  #   ]
  # )
  # ```
  struct Element
    # Element segment mode.
    enum Mode
      # Automatically initialize table at instantiation
      Active
      # Can be used with table.init instruction
      Passive
      # For validation only (forward declarations)
      Declarative
    end

    # Mode of the element segment
    getter mode : Mode
    # Table index (for active mode only)
    getter table_idx : UInt32?
    # Offset expression (for active mode only)
    getter offset : Expression?
    # Type of elements in this segment
    getter elem_type : Types::ValueType
    # Initializer expressions for each element
    getter init : Array(Expression)

    # Creates a new element segment.
    def initialize(@mode, @table_idx, @offset, @elem_type, @init)
    end

    # Creates an active element segment.
    #
    # Active segments are automatically copied to the table at instantiation.
    #
    # - *table_idx* : Index of the target table
    # - *offset* : Constant expression for the offset in the table
    # - *elem_type* : Type of elements
    # - *init* : Initializer expressions for each element
    def self.active(table_idx : UInt32, offset : Expression, elem_type : Types::ValueType, init : Array(Expression))
      new(Mode::Active, table_idx, offset, elem_type, init)
    end

    # Creates a passive element segment.
    #
    # Passive segments must be explicitly copied using the `table.init` instruction.
    #
    # - *elem_type* : Type of elements
    # - *init* : Initializer expressions for each element
    def self.passive(elem_type : Types::ValueType, init : Array(Expression))
      new(Mode::Passive, nil, nil, elem_type, init)
    end

    # Creates a declarative element segment.
    #
    # Declarative segments are used for validation only and are not instantiated.
    #
    # - *elem_type* : Type of elements
    # - *init* : Initializer expressions for each element
    def self.declarative(elem_type : Types::ValueType, init : Array(Expression))
      new(Mode::Declarative, nil, nil, elem_type, init)
    end
  end

  # WebAssembly data segment.
  #
  # Data segments initialize regions of linear memory with static data. They
  # can be active (automatically initialized at instantiation) or passive
  # (used with memory.init).
  #
  # ```
  # # Active data: initialize memory 0 at offset 0x100
  # data = Data.active(
  #   mem_idx: 0,
  #   offset: [I32ConstInstruction.new(0x100)],
  #   init: "Hello, WebAssembly!".to_slice
  # )
  # ```
  struct Data
    # Data segment mode.
    enum Mode
      # Automatically initialize memory at instantiation
      Active
      # Can be used with memory.init instruction
      Passive
    end

    # Mode of the data segment
    getter mode : Mode
    # Memory index (for active mode only)
    getter mem_idx : UInt32?
    # Offset expression (for active mode only)
    getter offset : Expression?
    # Raw byte data to initialize
    getter init : Bytes

    # Creates a new data segment.
    def initialize(@mode, @mem_idx, @offset, @init)
    end

    # Creates an active data segment.
    #
    # Active segments are automatically copied to memory at instantiation.
    #
    # - *mem_idx* : Index of the target memory
    # - *offset* : Constant expression for the offset in memory
    # - *init* : Raw bytes to copy
    def self.active(mem_idx : UInt32, offset : Expression, init : Bytes)
      new(Mode::Active, mem_idx, offset, init)
    end

    # Creates a passive data segment.
    #
    # Passive segments must be explicitly copied using the `memory.init` instruction.
    #
    # - *init* : Raw bytes available for copying
    def self.passive(init : Bytes)
      new(Mode::Passive, nil, nil, init)
    end
  end

  # WebAssembly custom section.
  #
  # Custom sections contain arbitrary data identified by a name. They are
  # ignored by the WebAssembly runtime but can be used by tools for debugging
  # information, metadata, etc.
  #
  # ```
  # # Custom section with name table (for debugging)
  # custom = CustomSection.new("name", data_bytes)
  # ```
  struct CustomSection
    # Name identifying the custom section
    getter name : String
    # Raw binary data of the custom section
    getter data : Bytes

    # Creates a new custom section.
    #
    # - *name* : The section name
    # - *data* : The section's binary payload
    def initialize(@name, @data)
    end
  end

  # Complete WebAssembly module.
  #
  # The `Module` class represents a fully parsed WebAssembly module containing
  # all sections: types, imports, functions, tables, memories, globals, exports,
  # start function, elements, code, data, and custom sections.
  #
  # WebAssembly modules use index spaces for different kinds of definitions.
  # For functions, tables, memories, and globals, imported items come first
  # in the index space, followed by locally defined items.
  #
  # ```
  # module_ast = Module.new
  #
  # # Add type signature
  # module_ast.types << Types::FuncType.new([], [Types::ValueType::I32])
  #
  # # Add function
  # module_ast.function_types << 0_u32
  # module_ast.functions << Function.new(
  #   type_idx: 0,
  #   locals: [] of Types::ValueType,
  #   body: [I32ConstInstruction.new(42)]
  # )
  #
  # # Export the function
  # module_ast.exports << Export.new("answer", Types::ExternalKind::Function, 0)
  # ```
  class Module
    # Source filename for this module (optional, for logging/debugging)
    property filename : String?

    # Custom sections (can appear multiple times throughout the module)
    getter custom_sections : Array(CustomSection)

    # Type section - function signatures used by functions
    getter types : Array(Types::FuncType)

    # Import section - external definitions required by the module
    getter imports : Array(Import)

    # Function section - type indices for locally defined functions (not imported)
    getter function_types : Array(UInt32)

    # Table section - locally defined tables
    getter tables : Array(Types::TableType)

    # Memory section - locally defined linear memories
    getter memories : Array(Types::MemType)

    # Global section - locally defined global variables
    getter globals : Array(Global)

    # Export section - definitions made available to the embedder
    getter exports : Array(Export)

    # Start section - optional function to run at instantiation
    property start : UInt32?

    # Element section - table initialization segments
    getter elements : Array(Element)

    # Code section - function bodies (must align with function_types)
    getter functions : Array(Function)

    # Data section - memory initialization segments
    getter data : Array(Data)

    # Creates a new empty module.
    def initialize(@filename : String? = nil)
      @custom_sections = [] of CustomSection
      @types = [] of Types::FuncType
      @imports = [] of Import
      @function_types = [] of UInt32
      @tables = [] of Types::TableType
      @memories = [] of Types::MemType
      @globals = [] of Global
      @exports = [] of Export
      @start = nil
      @elements = [] of Element
      @functions = [] of Function
      @data = [] of Data
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "filename", @filename
      end
    end

    # Returns the total number of functions (imported + locally defined).
    #
    # Function indices start with imports followed by locally defined functions.
    def function_count : UInt32
      import_func_count + @functions.size.to_u32
    end

    # Returns the number of imported functions.
    def import_func_count : UInt32
      @imports.count { |i| i.kind.function? }.to_u32
    end

    # Returns the number of imported tables.
    def import_table_count : UInt32
      @imports.count { |i| i.kind.table? }.to_u32
    end

    # Returns the number of imported memories.
    def import_memory_count : UInt32
      @imports.count { |i| i.kind.memory? }.to_u32
    end

    # Returns the number of imported globals.
    def import_global_count : UInt32
      @imports.count { |i| i.kind.global? }.to_u32
    end

    # Validates basic module structure constraints.
    #
    # Checks:
    # - At most one memory (WebAssembly 1.0 constraint)
    # - At most one table (WebAssembly 1.0 constraint)
    # - No duplicate export names
    # - Function section and code section have matching sizes
    #
    # Raises validation errors if any constraint is violated.
    def validate_structure : Nil
      # WASM 1.0 allows at most one memory
      total_memories = @memories.size + import_memory_count
      raise Error::MultipleMemories.new if total_memories > 1

      # WASM 1.0 allows at most one table
      total_tables = @tables.size + import_table_count
      raise Error::MultipleTables.new if total_tables > 1

      # Check for duplicate exports
      export_names = Set(String).new
      @exports.each do |exp|
        raise Error::DuplicateExport.new(exp.name) if export_names.includes?(exp.name)
        export_names << exp.name
      end

      # Function section and code section must have same length
      # Note: function_types are for defined functions only (not imported)
      if @function_types.size != @functions.size
        raise Error::ValidationError.new(
          "Function section size (#{@function_types.size}) != Code section size (#{@functions.size})"
        )
      end
    end
  end
end
