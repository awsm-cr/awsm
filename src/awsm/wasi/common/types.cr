module Awsm::WASI
  # Stream error type - shared between Preview 1 and Preview 2
  enum StreamError
    LastOperationFailed
    Closed
  end

  # Result type for operations that can fail
  # Use Result.ok(value) or Result.err(error) to create
  # Shared between Preview 1 and Preview 2
  struct Result(T, E)
    @tag : Symbol
    @ok_value : T?
    @err_value : E?

    private def initialize(@tag : Symbol, @ok_value : T?, @err_value : E?)
    end

    def self.ok(value : T)
      new(:ok, value, nil)
    end

    def self.err(error : E)
      new(:err, nil, error)
    end

    def ok?
      @tag == :ok
    end

    def err?
      @tag == :err
    end

    def unwrap : T
      raise "Called unwrap on an error result" if err?
      @ok_value.not_nil!
    end

    def unwrap_err : E
      raise "Called unwrap_err on an ok result" if ok?
      @err_value.not_nil!
    end

    def map(&block : T -> U) : Result(U, E) forall U
      if ok?
        Result(U, E).ok(yield unwrap)
      else
        Result(U, E).err(unwrap_err)
      end
    end

    def map_err(&block : E -> F) : Result(T, F) forall F
      if ok?
        Result(T, F).ok(unwrap)
      else
        Result(T, F).err(yield unwrap_err)
      end
    end
  end
end
