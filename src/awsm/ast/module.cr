require "./instruction"

module Awsm::AST
  # Import descriptor
  struct Import
    getter module_name : String
    getter name : String
    getter kind : ImportKind
    getter descriptor : Descriptor

    def initialize(@module_name, @name, @kind, @descriptor)
    end

    enum ImportKind
      Function
      Table
      Memory
      Global
    end

    # Specific import types
    alias Descriptor = FunctionImport | TableImport | MemoryImport | GlobalImport

    struct FunctionImport
      getter type_idx : UInt32

      def initialize(@type_idx)
      end
    end

    struct TableImport
      getter table_type : TableType

      def initialize(@table_type)
      end
    end

    struct MemoryImport
      getter mem_type : MemType

      def initialize(@mem_type)
      end
    end

    struct GlobalImport
      getter global_type : GlobalType

      def initialize(@global_type)
      end
    end
  end

  # Export descriptor
  struct Export
    getter name : String
    getter kind : ExternalKind
    getter index : UInt32

    def initialize(@name, @kind, @index)
    end
  end

  # Function definition
  struct Function
    getter type_idx : UInt32
    getter locals : Array(ValueType)
    getter body : Expression

    def initialize(@type_idx, @locals, @body)
    end
  end

  # Global definition
  struct Global
    getter global_type : GlobalType
    getter init : Expression

    def initialize(@global_type, @init)
    end
  end

  # Table element segment
  struct Element
    enum Mode
      Active
      Passive
      Declarative
    end

    getter mode : Mode
    getter table_idx : UInt32?
    getter offset : Expression?
    getter elem_type : ValueType
    getter init : Array(Expression)

    def initialize(@mode, @table_idx, @offset, @elem_type, @init)
    end

    # Active element (with table index and offset)
    def self.active(table_idx : UInt32, offset : Expression, elem_type : ValueType, init : Array(Expression))
      new(Mode::Active, table_idx, offset, elem_type, init)
    end

    # Passive element
    def self.passive(elem_type : ValueType, init : Array(Expression))
      new(Mode::Passive, nil, nil, elem_type, init)
    end

    # Declarative element
    def self.declarative(elem_type : ValueType, init : Array(Expression))
      new(Mode::Declarative, nil, nil, elem_type, init)
    end
  end

  # Data segment
  struct Data
    enum Mode
      Active
      Passive
    end

    getter mode : Mode
    getter mem_idx : UInt32?
    getter offset : Expression?
    getter init : Bytes

    def initialize(@mode, @mem_idx, @offset, @init)
    end

    # Active data segment
    def self.active(mem_idx : UInt32, offset : Expression, init : Bytes)
      new(Mode::Active, mem_idx, offset, init)
    end

    # Passive data segment
    def self.passive(init : Bytes)
      new(Mode::Passive, nil, nil, init)
    end
  end

  # Custom section
  struct CustomSection
    getter name : String
    getter data : Bytes

    def initialize(@name, @data)
    end
  end

  # Complete WASM module
  class Module
    # Custom sections (can appear multiple times)
    getter custom_sections : Array(CustomSection)

    # Type section (function signatures)
    getter types : Array(FuncType)

    # Import section
    getter imports : Array(Import)

    # Function section (type indices for functions)
    getter function_types : Array(UInt32)

    # Table section
    getter tables : Array(TableType)

    # Memory section
    getter memories : Array(MemType)

    # Global section
    getter globals : Array(Global)

    # Export section
    getter exports : Array(Export)

    # Start section (optional)
    property start : UInt32?

    # Element section
    getter elements : Array(Element)

    # Code section (function bodies)
    getter functions : Array(Function)

    # Data section
    getter data : Array(Data)

    def initialize
      @custom_sections = [] of CustomSection
      @types = [] of FuncType
      @imports = [] of Import
      @function_types = [] of UInt32
      @tables = [] of TableType
      @memories = [] of MemType
      @globals = [] of Global
      @exports = [] of Export
      @start = nil
      @elements = [] of Element
      @functions = [] of Function
      @data = [] of Data
    end

    # Get total number of functions (imports + defined)
    def function_count : UInt32
      import_func_count + @functions.size.to_u32
    end

    # Get number of imported functions
    def import_func_count : UInt32
      @imports.count { |i| i.kind.function? }.to_u32
    end

    # Get number of imported tables
    def import_table_count : UInt32
      @imports.count { |i| i.kind.table? }.to_u32
    end

    # Get number of imported memories
    def import_memory_count : UInt32
      @imports.count { |i| i.kind.memory? }.to_u32
    end

    # Get number of imported globals
    def import_global_count : UInt32
      @imports.count { |i| i.kind.global? }.to_u32
    end

    # Validate basic module structure
    def validate_structure : Nil
      # WASM 1.0 allows at most one memory
      total_memories = @memories.size + import_memory_count
      raise MultipleMemories.new if total_memories > 1

      # WASM 1.0 allows at most one table
      total_tables = @tables.size + import_table_count
      raise MultipleTables.new if total_tables > 1

      # Check for duplicate exports
      export_names = Set(String).new
      @exports.each do |exp|
        raise DuplicateExport.new(exp.name) if export_names.includes?(exp.name)
        export_names << exp.name
      end

      # Function section and code section must have same length
      # Note: function_types are for defined functions only (not imported)
      if @function_types.size != @functions.size
        raise ValidationError.new(
          "Function section size (#{@function_types.size}) != Code section size (#{@functions.size})"
        )
      end
    end
  end
end
