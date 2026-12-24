class Awsm::Engine
  # An instantiated module, ready to call.
  class Instance
    getter module : AST::Module

    # The store owning this instance's memories, tables and globals.
    getter store : Runtime::Store

    # The underlying runtime instance.
    getter runtime : Runtime::ModuleInstance

    # :nodoc:
    def initialize(@module, @store, @runtime, @wasi : WASI::Preview1::Context? = nil)
    end

    # Calls an exported function and returns its results.
    #
    # Crystal numbers are passed as the WebAssembly type of the same width;
    # `Value`s are passed as they are.
    # Raises `Error::Trap` if the guest traps and `WASI::Exit` if it exits.
    def call(name : String, *args : Int32 | Int64 | Float32 | Float64 | Value) : Array(Value)
      call(name, args.map { |arg| wrap(arg) }.to_a.map(&.as(Value)))
    end

    # :ditto:
    def call(name : String) : Array(Value)
      call(name, [] of Value)
    end

    # :ditto:
    def call(name : String, args : Array(Value)) : Array(Value)
      type = function_type(name)
      params = type.params.types
      raise Error::WrongNumberOfArguments.new(params.size, args.size) unless params.size == args.size
      params.zip(args) do |param, arg|
        raise Error::RuntimeError.new("#{name} expects #{param}, got #{arg}") unless fits?(param, arg)
      end
      runtime.call(name, args)
    end

    # Runs the program: calls `_start`, or else `main` without arguments.
    #
    # Returns the exit code: the one the guest exited with, the integer `main`
    # returned, or 0. The instance's WASI resources are released afterwards.
    def run : Int32
      entry = {"_start", "main"}.find { |name| exports_function?(name) }
      raise Error::ExportNotFound.new("_start") unless entry
      result = call(entry).first?
      result && result.i32? ? result.as_i32 : 0
    rescue exit : WASI::Exit
      exit.code.to_i32!
    ensure
      close
    end

    def exports_function?(name : String) : Bool
      @module.exports.any? { |export| export.name == name && export.kind.function? }
    end

    # The type of an exported function. Raises `Error::ExportNotFound` or
    # `Error::NotAFunction`.
    def function_type(name : String) : Types::FuncType
      export = @module.exports.find { |candidate| candidate.name == name } || raise Error::ExportNotFound.new(name)
      raise Error::NotAFunction.new(name) unless export.kind.function?
      store.function(runtime.function_addr(name)).type
    end

    # An exported memory, or nil.
    def memory?(name : String = "memory") : Runtime::Memory?
      runtime.exported_memory?(name)
    end

    # Closes the files and sockets the guest left open. `#run` does this itself.
    def close : Nil
      @wasi.try(&.close)
    end

    private def fits?(type : Types::ValueType, value : Value) : Bool
      case type
      when .i32?  then value.i32?
      when .i64?  then value.i64?
      when .f32?  then value.f32?
      when .f64?  then value.f64?
      when .v128? then value.v128?
      else             !(value.i32? || value.i64? || value.f32? || value.f64? || value.v128?)
      end
    end

    private def wrap(arg) : Value
      case arg
      in Int32   then Value.i32(arg)
      in Int64   then Value.i64(arg)
      in Float32 then Value.f32(arg)
      in Float64 then Value.f64(arg)
      in Value   then arg
      end
    end
  end
end
