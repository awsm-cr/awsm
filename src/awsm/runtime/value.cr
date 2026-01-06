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

    alias Storage = Int32 | Int64 | Float32 | Float64 | UInt32

    getter kind : Kind

    # The underlying storage is interpreted according to `kind`.
    @val : Storage

    private def initialize(@kind : Kind, @val : Storage)
    end

    # Factory methods
    def self.i32(value : Int32) : Value
      new(Kind::I32, value)
    end

    def self.i64(value : Int64) : Value
      new(Kind::I64, value)
    end

    def self.f32(value : Float32) : Value
      new(Kind::F32, value)
    end

    def self.f64(value : Float64) : Value
      new(Kind::F64, value)
    end

    def self.func_ref(index : UInt32?) : Value
      # Use 1-based indexing internally: 0 = null, 1 = index 0, 2 = index 1, etc.
      new(Kind::FuncRef, index.nil? ? 0_u32 : index + 1)
    end

    def self.extern_ref(index : UInt32?) : Value
      # Use 1-based indexing internally: 0 = null, 1 = index 0, 2 = index 1, etc.
      new(Kind::ExternRef, index.nil? ? 0_u32 : index + 1)
    end

    # Accessors with type checking
    def as_i32 : Int32
      raise Error::TypeMismatch.new("i32", @kind.to_s) unless @kind.i32?
      @val.as(Int32)
    end

    def as_i64 : Int64
      raise Error::TypeMismatch.new("i64", @kind.to_s) unless @kind.i64?
      @val.as(Int64)
    end

    def as_f32 : Float32
      raise Error::TypeMismatch.new("f32", @kind.to_s) unless @kind.f32?
      @val.as(Float32)
    end

    def as_f64 : Float64
      raise Error::TypeMismatch.new("f64", @kind.to_s) unless @kind.f64?
      @val.as(Float64)
    end

    def as_func_ref : UInt32?
      raise Error::TypeMismatch.new("funcref", @kind.to_s) unless @kind.func_ref?
      ref = @val.as(UInt32)
      ref == 0_u32 ? nil : ref - 1
    end

    def as_extern_ref : UInt32?
      raise Error::TypeMismatch.new("externref", @kind.to_s) unless @kind.extern_ref?
      ref = @val.as(UInt32)
      ref == 0_u32 ? nil : ref - 1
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
        io << "i32(" << @val.as(Int32) << ")"
      when .i64?
        io << "i64(" << @val.as(Int64) << ")"
      when .f32?
        io << "f32(" << @val.as(Float32) << ")"
      when .f64?
        io << "f64(" << @val.as(Float64) << ")"
      when .func_ref?
        io << "funcref(" << @val.as(UInt32) << ")"
      when .extern_ref?
        io << "externref(" << @val.as(UInt32) << ")"
      end
    end

    def to_json(json : JSON::Builder) : Nil
      json.object do
        json.field "kind", @kind.to_s.downcase
        json.field "value" do
          case @kind
          when .i32?
            json.number @val.as(Int32)
          when .i64?
            json.number @val.as(Int64)
          when .f32?
            json.number @val.as(Float32)
          when .f64?
            json.number @val.as(Float64)
          when .func_ref?
            if ref = as_func_ref
              json.number ref
            else
              json.null
            end
          when .extern_ref?
            if ref = as_extern_ref
              json.number ref
            else
              json.null
            end
          end
        end
      end
    end
  end
end
