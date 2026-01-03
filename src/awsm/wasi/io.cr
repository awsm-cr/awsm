require "./types"
require "./resource_table"

module Awsm::WASI
  # WASI io/streams interface (Preview2)
  # Provides input and output streams with fiber-aware I/O
  module IO
    # Input stream resource
    class InputStream
      getter io : ::IO

      def initialize(@io : ::IO)
      end

      # Read from the stream
      # This automatically yields the fiber if it would block
      def read(max_bytes : UInt64) : Result(Bytes, StreamError)
        buffer = Bytes.new(max_bytes)
        begin
          bytes_read = @io.read(buffer)
          Result(Bytes, StreamError).ok(buffer[0, bytes_read])
        rescue ex : ::IO::Error
          Result(Bytes, StreamError).err(StreamError::LastOperationFailed)
        rescue ex
          Result(Bytes, StreamError).err(StreamError::LastOperationFailed)
        end
      end

      # Blocking read - reads exactly the requested number of bytes
      # This automatically yields the fiber during blocking operations
      def blocking_read(length : UInt64) : Result(Bytes, StreamError)
        buffer = Bytes.new(length)
        begin
          @io.read_fully(buffer)
          Result(Bytes, StreamError).ok(buffer)
        rescue ex : ::IO::EOFError
          Result(Bytes, StreamError).err(StreamError::Closed)
        rescue ex : ::IO::Error
          Result(Bytes, StreamError).err(StreamError::LastOperationFailed)
        rescue ex
          Result(Bytes, StreamError).err(StreamError::LastOperationFailed)
        end
      end

      # Skip bytes in the stream
      def skip(length : UInt64) : Result(UInt64, StreamError)
        begin
          skipped = @io.skip(length.to_i64)
          if skipped
            Result(UInt64, StreamError).ok(skipped.to_u64)
          else
            Result(UInt64, StreamError).ok(0_u64)
          end
        rescue ex : ::IO::Error
          Result(UInt64, StreamError).err(StreamError::LastOperationFailed)
        rescue ex
          Result(UInt64, StreamError).err(StreamError::LastOperationFailed)
        end
      end

      # Close the stream
      def close
        @io.close unless @io.closed?
      end

      def closed? : Bool
        @io.closed?
      end
    end

    # Output stream resource
    class OutputStream
      getter io : ::IO

      def initialize(@io : ::IO)
      end

      # Write to the stream
      # This automatically yields the fiber if it would block
      def write(data : Bytes) : Result(UInt64, StreamError)
        begin
          @io.write(data)
          Result(UInt64, StreamError).ok(data.size.to_u64)
        rescue ex : ::IO::Error
          Result(UInt64, StreamError).err(StreamError::LastOperationFailed)
        rescue ex
          Result(UInt64, StreamError).err(StreamError::LastOperationFailed)
        end
      end

      # Blocking write - writes all data
      # This automatically yields the fiber during blocking operations
      def blocking_write(data : Bytes) : Result(UInt64, StreamError)
        begin
          @io.write(data)
          @io.flush
          Result(UInt64, StreamError).ok(data.size.to_u64)
        rescue ex : ::IO::Error
          Result(UInt64, StreamError).err(StreamError::LastOperationFailed)
        rescue ex
          Result(UInt64, StreamError).err(StreamError::LastOperationFailed)
        end
      end

      # Flush the stream
      def flush : Result(Nil, StreamError)
        begin
          @io.flush
          Result(Nil, StreamError).ok(nil)
        rescue ex : ::IO::Error
          Result(Nil, StreamError).err(StreamError::LastOperationFailed)
        rescue ex
          Result(Nil, StreamError).err(StreamError::LastOperationFailed)
        end
      end

      # Close the stream
      def close
        @io.close unless @io.closed?
      end

      def closed? : Bool
        @io.closed?
      end
    end

    # Error stream (typically stderr)
    alias ErrorStream = OutputStream
  end
end
