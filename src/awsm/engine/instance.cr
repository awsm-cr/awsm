class Awsm::Engine
  # An instantiated module, ready to call.
  class Instance
    # The underlying runtime instance.
    getter runtime : Runtime::ModuleInstance

    # :nodoc:
    def initialize(@runtime, @wasi : WASI::Preview1::Context? = nil, @threads : WASI::Preview1::Threads? = nil)
    end

    # Calls an exported function and returns its results.
    #
    # Crystal numbers are passed as the WebAssembly type of the same width;
    # `Value`s are passed as they are.
    #
    # If the guest starts threads, they continue after the call, until `#close`.
    # Whatever ends one of them ends all, and is raised here.
    #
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
        raise Error::RuntimeError.new("#{name} expects #{param}, got #{arg}") unless fits?(param, arg.kind)
      end
      if threads = @threads
        threads.run { runtime.call(name, args) }
      else
        runtime.call(name, args)
      end
    end

    # Runs the program: calls `_start`, or else `main` without arguments.
    #
    # Returns the exit code: the one the guest exited with, the integer `main`
    # returned, or 0. The instance's WASI resources are released afterwards.
    def run : Int32
      entry = {"_start", "main"}.find { |name| exports_function?(name) }
      raise Error::ExportNotFound.new("_start") unless entry
      result = call(entry).first?
      result && result.kind.i32? ? result.as_i32 : 0
    rescue exit : WASI::Exit
      exit.code.to_i32!
    ensure
      close
    end

    def exports_function?(name : String) : Bool
      runtime.export?(name).is_a?(Runtime::Function)
    end

    # The type of an exported function. Raises `Error::ExportNotFound` or
    # `Error::NotAFunction`.
    def function_type(name : String) : Types::FuncType
      export = runtime.export?(name) || raise Error::ExportNotFound.new(name)
      raise Error::NotAFunction.new(name) unless export.is_a?(Runtime::Function)
      export.type
    end

    # An exported memory, or nil.
    def memory?(name : String = "memory") : Runtime::Memory?
      runtime.export?(name).as?(Runtime::Memory)
    end

    # Ends the threads that the guest started, and closes the files and sockets it
    # left open. `#run` does this itself.
    def close : Nil
      @threads.try(&.close)
      @wasi.try(&.close)
      runtime.store.memory_budget.try(&.retire)
    end

    private def fits?(type : Types::ValueType, kind : Value::Kind) : Bool
      case type
      when .i32?  then kind.i32?
      when .i64?  then kind.i64?
      when .f32?  then kind.f32?
      when .f64?  then kind.f64?
      when .v128? then kind.v128?
      else             kind.ref?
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
