module Awsm::Runtime
  # Runtime value - represents a value on the operand stack during execution
  struct Value
    enum Kind : UInt8
      I32
      I64
      F32
      F64
      FuncRef
      ExternRef
    end

    getter kind : Kind

    # Only one of these will be valid based on kind
    @i32_val : Int32
    @i64_val : Int64
    @f32_val : Float32
    @f64_val : Float64
    @ref_val : UInt32 # used for both funcref and externref

    private def initialize(@kind : Kind, i32 : Int32 = 0, i64 : Int64 = 0_i64,
                           f32 : Float32 = 0_f32, f64 : Float64 = 0_f64, ref : UInt32 = 0_u32)
      @i32_val = i32
      @i64_val = i64
      @f32_val = f32
      @f64_val = f64
      @ref_val = ref
    end

    # Factory methods
    def self.i32(value : Int32) : Value
      new(Kind::I32, i32: value)
    end

    def self.i64(value : Int64) : Value
      new(Kind::I64, i64: value)
    end

    def self.f32(value : Float32) : Value
      new(Kind::F32, f32: value)
    end

    def self.f64(value : Float64) : Value
      new(Kind::F64, f64: value)
    end

    def self.func_ref(index : UInt32?) : Value
      # Use 1-based indexing internally: 0 = null, 1 = index 0, 2 = index 1, etc.
      new(Kind::FuncRef, ref: index.nil? ? 0_u32 : index + 1)
    end

    def self.extern_ref(index : UInt32?) : Value
      # Use 1-based indexing internally: 0 = null, 1 = index 0, 2 = index 1, etc.
      new(Kind::ExternRef, ref: index.nil? ? 0_u32 : index + 1)
    end

    # Accessors with type checking
    def as_i32 : Int32
      raise Error::TypeMismatch.new("i32", @kind.to_s) unless @kind.i32?
      @i32_val
    end

    def as_i64 : Int64
      raise Error::TypeMismatch.new("i64", @kind.to_s) unless @kind.i64?
      @i64_val
    end

    def as_f32 : Float32
      raise Error::TypeMismatch.new("f32", @kind.to_s) unless @kind.f32?
      @f32_val
    end

    def as_f64 : Float64
      raise Error::TypeMismatch.new("f64", @kind.to_s) unless @kind.f64?
      @f64_val
    end

    def as_func_ref : UInt32?
      raise Error::TypeMismatch.new("funcref", @kind.to_s) unless @kind.func_ref?
      # Convert from 1-based internal representation: 0 = null, 1 = index 0, etc.
      @ref_val == 0_u32 ? nil : @ref_val - 1
    end

    def as_extern_ref : UInt32?
      raise Error::TypeMismatch.new("externref", @kind.to_s) unless @kind.extern_ref?
      # Convert from 1-based internal representation: 0 = null, 1 = index 0, etc.
      @ref_val == 0_u32 ? nil : @ref_val - 1
    end

    # Type predicates
    def i32? : Bool
      @kind.i32?
    end

    def i64? : Bool
      @kind.i64?
    end

    def f32? : Bool
      @kind.f32?
    end

    def f64? : Bool
      @kind.f64?
    end

    def func_ref? : Bool
      @kind.func_ref?
    end

    def extern_ref? : Bool
      @kind.extern_ref?
    end

    def to_s(io : IO) : Nil
      case @kind
      when .i32?
        io << "i32(" << @i32_val << ")"
      when .i64?
        io << "i64(" << @i64_val << ")"
      when .f32?
        io << "f32(" << @f32_val << ")"
      when .f64?
        io << "f64(" << @f64_val << ")"
      when .func_ref?
        io << "funcref(" << @ref_val << ")"
      when .extern_ref?
        io << "externref(" << @ref_val << ")"
      end
    end
  end
end
