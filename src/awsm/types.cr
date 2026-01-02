module Awsm
  # WASM value types
  enum ValueType : UInt8
    I32       = 0x7F
    I64       = 0x7E
    F32       = 0x7D
    F64       = 0x7C
    V128      = 0x7B
    FuncRef   = 0x70
    ExternRef = 0x6F

    def self.from_byte(byte : UInt8) : ValueType
      ValueType.new(byte)
    rescue
      raise ParseError.new("Invalid value type: 0x#{byte.to_s(16)}")
    end

    def to_s(io : IO) : Nil
      io << to_s
    end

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

  # Result type - sequence of value types
  struct ResultType
    include Indexable(ValueType)

    getter types : Array(ValueType)

    def initialize(@types = [] of ValueType)
    end

    def self.empty : ResultType
      new
    end

    def size : Int32
      @types.size
    end

    def unsafe_fetch(index : Int) : ValueType
      @types.unsafe_fetch(index)
    end

    def ==(other : ResultType) : Bool
      @types == other.types
    end

    def to_s(io : IO) : Nil
      io << "["
      @types.join(io, ", ")
      io << "]"
    end
  end

  # Function type signature
  struct FuncType
    include Comparable(FuncType)

    getter params : ResultType
    getter results : ResultType

    def initialize(@params, @results)
    end

    def self.new(params : Array(ValueType), results : Array(ValueType))
      new(ResultType.new(params), ResultType.new(results))
    end

    def <=>(other : FuncType) : Int32
      cmp = @params.types <=> other.params.types
      return cmp unless cmp == 0
      @results.types <=> other.results.types
    end

    def ==(other : FuncType) : Bool
      @params == other.params && @results == other.results
    end

    def to_s(io : IO) : Nil
      io << "func "
      @params.to_s(io)
      io << " -> "
      @results.to_s(io)
    end
  end

  # Limits for memory/table
  struct Limits
    getter min : UInt32
    getter max : UInt32?

    def initialize(@min, @max = nil)
    end

    def ==(other : Limits) : Bool
      @min == other.min && @max == other.max
    end

    def to_s(io : IO) : Nil
      io << "limits(min=#{@min}"
      if m = @max
        io << ", max=#{m}"
      end
      io << ")"
    end
  end

  # Memory type
  struct MemType
    getter limits : Limits

    def initialize(@limits)
    end

    def ==(other : MemType) : Bool
      @limits == other.limits
    end

    def to_s(io : IO) : Nil
      io << "memory "
      @limits.to_s(io)
    end
  end

  # Table type
  struct TableType
    getter limits : Limits
    getter elem_type : ValueType

    def initialize(@limits, @elem_type)
    end

    def ==(other : TableType) : Bool
      @limits == other.limits && @elem_type == other.elem_type
    end

    def to_s(io : IO) : Nil
      io << "table "
      @elem_type.to_s(io)
      io << " "
      @limits.to_s(io)
    end
  end

  # Global type
  struct GlobalType
    getter value_type : ValueType
    getter mutable : Bool

    def initialize(@value_type, @mutable)
    end

    def ==(other : GlobalType) : Bool
      @value_type == other.value_type && @mutable == other.mutable
    end

    def to_s(io : IO) : Nil
      io << "global "
      io << "(mut " if @mutable
      @value_type.to_s(io)
      io << ")" if @mutable
    end
  end

  # External kind (for imports/exports)
  enum ExternalKind : UInt8
    Function = 0x00
    Table    = 0x01
    Memory   = 0x02
    Global   = 0x03

    def self.from_byte(byte : UInt8) : ExternalKind
      ExternalKind.new(byte)
    rescue
      raise ParseError.new("Invalid external kind: 0x#{byte.to_s(16)}")
    end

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
