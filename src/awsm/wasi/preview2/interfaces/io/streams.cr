# WASI Preview 2: wasi:io/streams@0.2.0
# Provides input and output stream resources

module Awsm::WASI::Preview2
  module Interfaces
    module IO
      # Input stream resource for reading bytes
      # This is a Preview 2 resource type
      class InputStream
        getter handle : UInt32
        getter io : ::IO

        def initialize(@handle : UInt32, @io : ::IO)
        end

        # Read up to len bytes from the stream
        # Returns the bytes read or an error
        def read(len : UInt64) : WASI::Result(Bytes, WASI::StreamError)
          buffer = Bytes.new(len)
          begin
            bytes_read = @io.read(buffer)
            WASI::Result(Bytes, WASI::StreamError).ok(buffer[0, bytes_read])
          rescue ex : ::IO::Error
            WASI::Result(Bytes, WASI::StreamError).err(WASI::StreamError::LastOperationFailed)
          end
        end

        # Blocking read - reads exactly len bytes or fails
        def blocking_read(len : UInt64) : WASI::Result(Bytes, WASI::StreamError)
          buffer = Bytes.new(len)
          begin
            @io.read_fully(buffer)
            WASI::Result(Bytes, WASI::StreamError).ok(buffer)
          rescue ex : ::IO::EOFError
            WASI::Result(Bytes, WASI::StreamError).err(WASI::StreamError::Closed)
          rescue ex : ::IO::Error
            WASI::Result(Bytes, WASI::StreamError).err(WASI::StreamError::LastOperationFailed)
          end
        end
      end

      # Output stream resource for writing bytes
      # This is a Preview 2 resource type
      class OutputStream
        getter handle : UInt32
        getter io : ::IO

        def initialize(@handle : UInt32, @io : ::IO)
        end

        # Write bytes to the stream
        # Returns number of bytes written or an error
        def write(data : Bytes) : WASI::Result(UInt64, WASI::StreamError)
          begin
            @io.write(data)
            WASI::Result(UInt64, WASI::StreamError).ok(data.size.to_u64)
          rescue ex : ::IO::Error
            WASI::Result(UInt64, WASI::StreamError).err(WASI::StreamError::LastOperationFailed)
          end
        end

        # Blocking write - writes all bytes or fails
        def blocking_write(data : Bytes) : WASI::Result(UInt64, WASI::StreamError)
          write(data)
        end

        # Flush any buffered data
        def flush : WASI::Result(Nil, WASI::StreamError)
          begin
            @io.flush
            WASI::Result(Nil, WASI::StreamError).ok(nil)
          rescue ex : ::IO::Error
            WASI::Result(Nil, WASI::StreamError).err(WASI::StreamError::LastOperationFailed)
          end
        end
      end
    end
  end
end
