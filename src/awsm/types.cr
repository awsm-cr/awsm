# Core WebAssembly type system definitions.
#
# This module contains the fundamental type definitions used throughout
# the WebAssembly specification, including value types, function signatures,
# memory and table limits, and import/export descriptors.
module Awsm::Types
  # WebAssembly value types.
  #
  # Value types classify individual values in WebAssembly. They are used
  # to specify the types of local variables, parameters, results, and
  # elements stored in tables and memory.
  #
  # ```
  # # Parse a value type from a byte
  # vt = ValueType.from_byte(0x7F_u8) # => ValueType::I32
  #
  # # Convert to WAT text format
  # vt.to_s # => "i32"
  # ```
  enum ValueType : UInt8
    # 32-bit integer type
    I32 = 0x7F
    # 64-bit integer type
    I64 = 0x7E
    # 32-bit floating point type
    F32 = 0x7D
    # 64-bit floating point type
    F64 = 0x7C
    # 128-bit vector type (SIMD)
    V128 = 0x7B
    # Function reference type
    FuncRef = 0x70
    # External reference type
    ExternRef = 0x6F

    # Parses a value type from a byte value.
    #
    # Raises `ParseError` if the byte does not represent a valid value type.
    #
    # ```
    # ValueType.from_byte(0x7F_u8) # => ValueType::I32
    # ValueType.from_byte(0xFF_u8) # raises ParseError
    # ```
    def self.from_byte(byte : UInt8) : ValueType
      ValueType.new(byte)
    rescue
      raise Error::ParseError.new("Invalid value type: 0x#{byte.to_s(16)}")
    end

    # :nodoc:
    def to_s(io : IO) : Nil
      io << to_s
    end

    # Converts the value type to its WebAssembly Text (WAT) format string.
    #
    # ```
    # ValueType::I32.to_s       # => "i32"
    # ValueType::FuncRef.to_s   # => "funcref"
    # ValueType::ExternRef.to_s # => "externref"
    # ```
    def to_s : String
      case self
      when .i32?        then "i32"
      when .i64?        then "i64"
      when .f32?        then "f32"
      when .f64?        then "f64"
      when .v128?       then "v128"
      when .func_ref?   then "funcref"
      when .extern_ref? then "externref"
      else                   "unknown"
      end
    end
  end

  # A sequence of value types representing function parameters or results.
  #
  # Result types are used to specify the signature of WebAssembly functions,
  # blocks, loops, and if statements. They can be empty, single-valued, or
  # multi-valued (in WebAssembly 1.0+).
  #
  # ```
  # # Empty result (no values)
  # empty = ResultType.empty
  #
  # # Single i32 result
  # single = ResultType.new([ValueType::I32])
  #
  # # Multiple results
  # multi = ResultType.new([ValueType::I32, ValueType::I64])
  # ```
  struct ResultType
    include Indexable(ValueType)

    getter types : Array(ValueType)

    # Creates a new result type with the given value types.
    def initialize(@types = [] of ValueType)
    end

    # Creates an empty result type (no values).
    def self.empty : ResultType
      new
    end

    # :nodoc:
    def size : Int32
      @types.size
    end

    # :nodoc:
    def unsafe_fetch(index : Int) : ValueType
      @types.unsafe_fetch(index)
    end

    # :nodoc:
    def ==(other : ResultType) : Bool
      @types == other.types
    end

    # :nodoc:
    def to_s(io : IO) : Nil
      io << "["
      @types.join(io, ", ")
      io << "]"
    end
  end

  # Function type signature.
  #
  # Describes the signature of a WebAssembly function, including its parameter
  # types and result types. Function types are used to validate function calls
  # and ensure type safety.
  #
  # ```
  # # Function with no parameters returning i32
  # func_type = FuncType.new([], [ValueType::I32])
  #
  # # Function taking i32, i64 and returning f64
  # func_type = FuncType.new(
  #   [ValueType::I32, ValueType::I64],
  #   [ValueType::F64]
  # )
  # ```
  struct FuncType
    include Comparable(FuncType)

    # Parameter types of the function
    getter params : ResultType
    # Result types of the function
    getter results : ResultType

    # Creates a new function type with the given parameter and result types.
    def initialize(@params, @results)
    end

    # Creates a new function type from arrays of parameter and result value types.
    def self.new(params : Array(ValueType), results : Array(ValueType))
      new(ResultType.new(params), ResultType.new(results))
    end

    # :nodoc:
    def <=>(other : FuncType) : Int32
      cmp = @params.types <=> other.params.types
      return cmp unless cmp == 0
      @results.types <=> other.results.types
    end

    # :nodoc:
    def ==(other : FuncType) : Bool
      @params == other.params && @results == other.results
    end

    # :nodoc:
    def to_s(io : IO) : Nil
      io << "func "
      @params.to_s(io)
      io << " -> "
      @results.to_s(io)
    end
  end

  # Size limits for resizable storage (memory and tables).
  #
  # Limits specify the minimum size and optional maximum size for memories
  # and tables. The minimum is required and must be provided at creation time.
  # The maximum is optional but if provided constrains growth operations.
  #
  # Units are pages (64KiB) for memories and elements for tables.
  #
  # ```
  # # Memory with minimum 1 page, no maximum (can grow indefinitely)
  # limits = Limits.new(min: 1)
  #
  # # Memory with minimum 1 page, maximum 10 pages
  # limits = Limits.new(min: 1, max: 10)
  # ```
  struct Limits
    # Minimum size (in pages for memory, elements for tables)
    getter min : UInt32
    # Maximum size (optional, `nil` means no limit)
    getter max : UInt32?

    # Creates a new limits specification.
    #
    # - *min* : Minimum required size
    # - *max* : Optional maximum size (defaults to `nil` for unlimited growth)
    def initialize(@min, @max = nil)
    end

    # :nodoc:
    def ==(other : Limits) : Bool
      @min == other.min && @max == other.max
    end

    # :nodoc:
    def to_s(io : IO) : Nil
      io << "limits(min=#{@min}"
      if m = @max
        io << ", max=#{m}"
      end
      io << ")"
    end
  end

  # WebAssembly linear memory type.
  #
  # Defines the size constraints for a linear memory. Memories are measured
  # in pages, where each page is 64KiB (65,536 bytes).
  #
  # ```
  # # Memory with initial size of 1 page (64KiB)
  # mem_type = MemType.new(Limits.new(min: 1))
  #
  # # Memory with 1 page minimum, 10 pages maximum (640KiB max)
  # mem_type = MemType.new(Limits.new(min: 1, max: 10))
  # ```
  struct MemType
    # Size limits for this memory
    getter limits : Limits

    # Creates a new memory type with the given size limits.
    def initialize(@limits)
    end

    # :nodoc:
    def ==(other : MemType) : Bool
      @limits == other.limits
    end

    # :nodoc:
    def to_s(io : IO) : Nil
      io << "memory "
      @limits.to_s(io)
    end
  end

  # WebAssembly table type.
  #
  # Tables are arrays of opaque values (typically function references or external
  # references). They enable indirect function calls and reference type storage.
  #
  # ```
  # # Table of function references, initially 10 elements
  # table_type = TableType.new(
  #   Limits.new(min: 10),
  #   ValueType::FuncRef
  # )
  #
  # # Table with maximum size constraint
  # table_type = TableType.new(
  #   Limits.new(min: 10, max: 100),
  #   ValueType::FuncRef
  # )
  # ```
  struct TableType
    # Size limits for this table
    getter limits : Limits
    # Type of elements stored in the table (typically FuncRef or ExternRef)
    getter elem_type : ValueType

    # Creates a new table type.
    #
    # - *limits* : Size constraints for the table
    # - *elem_type* : Type of references stored in the table
    def initialize(@limits, @elem_type)
    end

    # :nodoc:
    def ==(other : TableType) : Bool
      @limits == other.limits && @elem_type == other.elem_type
    end

    # :nodoc:
    def to_s(io : IO) : Nil
      io << "table "
      @elem_type.to_s(io)
      io << " "
      @limits.to_s(io)
    end
  end

  # WebAssembly global variable type.
  #
  # Globals hold a single value that persists across function calls. They can
  # be either mutable or immutable (constant).
  #
  # ```
  # # Immutable i32 global (constant)
  # global_type = GlobalType.new(ValueType::I32, mutable: false)
  #
  # # Mutable i64 global (variable)
  # global_type = GlobalType.new(ValueType::I64, mutable: true)
  # ```
  struct GlobalType
    # Type of value stored in the global
    getter value_type : ValueType
    # Whether the global can be modified after initialization
    getter mutable : Bool

    # Creates a new global type.
    #
    # - *value_type* : The type of value this global holds
    # - *mutable* : Whether the global value can be changed
    def initialize(@value_type, @mutable)
    end

    # :nodoc:
    def ==(other : GlobalType) : Bool
      @value_type == other.value_type && @mutable == other.mutable
    end

    # :nodoc:
    def to_s(io : IO) : Nil
      io << "global "
      io << "(mut " if @mutable
      @value_type.to_s(io)
      io << ")" if @mutable
    end
  end

  # Kind of external definition (for imports and exports).
  #
  # WebAssembly modules can import and export various kinds of definitions.
  # This enum identifies which kind of definition is being imported or exported.
  #
  # ```
  # # Parse from binary format
  # kind = ExternalKind.from_byte(0x00_u8) # => ExternalKind::Function
  #
  # # Convert to WAT text format
  # kind.to_s # => "func"
  # ```
  enum ExternalKind : UInt8
    # A function import or export
    Function = 0x00
    # A table import or export
    Table = 0x01
    # A memory import or export
    Memory = 0x02
    # A global import or export
    Global = 0x03

    # Parses an external kind from a byte value.
    #
    # Raises `ParseError` if the byte does not represent a valid external kind.
    #
    # ```
    # ExternalKind.from_byte(0x00_u8) # => ExternalKind::Function
    # ExternalKind.from_byte(0xFF_u8) # raises ParseError
    # ```
    def self.from_byte(byte : UInt8) : ExternalKind
      ExternalKind.new(byte)
    rescue
      raise Error::ParseError.new("Invalid external kind: 0x#{byte.to_s(16)}")
    end

    # Converts the external kind to its WebAssembly Text (WAT) format string.
    #
    # ```
    # ExternalKind::Function.to_s # => "func"
    # ExternalKind::Memory.to_s   # => "memory"
    # ```
    # :nodoc:
    def to_s(io : IO) : Nil
      case self
      when .function? then io << "func"
      when .table?    then io << "table"
      when .memory?   then io << "memory"
      when .global?   then io << "global"
      end
    end
  end
end
