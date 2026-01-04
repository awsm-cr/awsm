module Awsm::WASI::Preview1
  # WASI error codes
  enum Errno : UInt16
    Success  =  0
    TooBig   =  1 # Argument list too long
    Access   =  2 # Permission denied
    Again    =  6 # Resource unavailable, try again
    BadF     =  8 # Bad file descriptor
    Busy     = 10 # Device or resource busy
    Exist    = 20 # File exists
    Inval    = 28 # Invalid argument
    Io       = 29 # I/O error
    IsDir    = 31 # Is a directory
    NoEnt    = 44 # No such file or directory
    NoSys    = 52 # Function not supported
    NotDir   = 54 # Not a directory
    NotEmpty = 55 # Directory not empty
    Perm     = 63 # Operation not permitted
  end

  # File descriptor type
  alias Fd = UInt32

  # Size type
  alias Size = UInt64

  # File size type
  alias FileSize = UInt64

  # Timestamp type (nanoseconds since epoch)
  alias Timestamp = UInt64

  # Stream error type
  enum StreamError
    LastOperationFailed
    Closed
  end

  # Result type for operations that can fail
  # Use Result.ok(value) or Result.err(error) to create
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
      if err?
        raise "Called unwrap on error result: #{@err_value}"
      end
      @ok_value.not_nil!
    end

    def unwrap_err : E
      if ok?
        raise "Called unwrap_err on ok result"
      end
      @err_value.not_nil!
    end

    # Get the value if ok, otherwise return nil
    def value : T?
      @ok_value
    end

    # Get the error if err, otherwise return nil
    def error : E?
      @err_value
    end
  end
end
