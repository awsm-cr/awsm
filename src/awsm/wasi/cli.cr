require "./types"
require "./io"
require "./resource_table"

module Awsm::WASI
  # WASI cli interface (Preview2)
  # Provides command-line environment functionality
  module CLI
    # Environment variables
    class Environment
      @env : Hash(String, String)

      def initialize(env : Hash(String, String)? = nil)
        @env = env || ENV.to_h
      end

      # Get all environment variables as list of key=value strings
      def get_environment : Array(String)
        @env.map { |k, v| "#{k}=#{v}" }
      end

      # Get a specific environment variable
      def get_var(name : String) : String?
        @env[name]?
      end

      # Get all arguments (typically from ARGV)
      def get_arguments(args : Array(String)? = nil) : Array(String)
        args || ARGV
      end
    end

    # Standard streams (stdin, stdout, stderr)
    class StandardStreams
      getter stdin : ResourceTable(IO::InputStream)
      getter stdout : ResourceTable(IO::OutputStream)
      getter stderr : ResourceTable(IO::OutputStream)

      @stdin_handle : UInt32
      @stdout_handle : UInt32
      @stderr_handle : UInt32

      def initialize
        @stdin = ResourceTable(IO::InputStream).new
        @stdout = ResourceTable(IO::OutputStream).new
        @stderr = ResourceTable(IO::OutputStream).new

        # Register standard streams
        @stdin_handle = @stdin.add(IO::InputStream.new(STDIN))
        @stdout_handle = @stdout.add(IO::OutputStream.new(STDOUT))
        @stderr_handle = @stderr.add(IO::OutputStream.new(STDERR))
      end

      def stdin_handle : UInt32
        @stdin_handle
      end

      def stdout_handle : UInt32
        @stdout_handle
      end

      def stderr_handle : UInt32
        @stderr_handle
      end

      # Get stdin stream
      def get_stdin : IO::InputStream
        @stdin.get!(@stdin_handle)
      end

      # Get stdout stream
      def get_stdout : IO::OutputStream
        @stdout.get!(@stdout_handle)
      end

      # Get stderr stream
      def get_stderr : IO::OutputStream
        @stderr.get!(@stderr_handle)
      end
    end

    # Exit functionality
    class Exit
      # Exception raised when WASI program calls exit
      class ExitException < Exception
        getter code : Int32

        def initialize(@code : Int32)
          super("WASI exit: #{@code}")
        end
      end

      # Exit the process with the given code
      # In CLI context, this raises an exception to be caught by the CLI
      # In embedded context, this terminates the host process
      def exit(code : UInt32)
        raise ExitException.new(code.to_i)
      end
    end
  end
end
