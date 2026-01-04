require "./network"

module Awsm::WASI::Preview2
  # wasi:sockets/tcp interface
  #
  # Provides TCP socket functionality for WASI components.
  module Tcp
    # TCP socket resource
    class TcpSocket
      @socket : VSock::TCPSocket
      @provider : VSock::Provider

      def initialize(@socket : VSock::TCPSocket, @provider : VSock::Provider)
      end

      # Start a connect operation to a remote address
      def start_connect(network : Network::IpSocketAddress) : Result(Nil, Network::ErrorCode)
        begin
          # For already connected sockets (from provider.tcp_connect), this is a no-op
          Result(Nil, Network::ErrorCode).ok(nil)
        rescue ex : Socket::ConnectError
          Result(Nil, Network::ErrorCode).err(Network::ErrorCode::ConnectionRefused)
        rescue ex : Socket::Error
          Result(Nil, Network::ErrorCode).err(Network::ErrorCode::Unknown)
        rescue ex
          Result(Nil, Network::ErrorCode).err(Network::ErrorCode::Unknown)
        end
      end

      # Finish the connect operation
      def finish_connect : Result(Nil, Network::ErrorCode)
        # Already connected from start_connect
        Result(Nil, Network::ErrorCode).ok(nil)
      end

      # Read from the socket
      def read(max_bytes : UInt64) : Result(Bytes, Network::ErrorCode)
        begin
          buffer = Bytes.new(max_bytes)
          bytes_read = @socket.read(buffer)
          Result(Bytes, Network::ErrorCode).ok(buffer[0, bytes_read])
        rescue ex : IO::TimeoutError
          Result(Bytes, Network::ErrorCode).err(Network::ErrorCode::Timeout)
        rescue ex : IO::Error
          if ex.message.try(&.includes?("closed"))
            Result(Bytes, Network::ErrorCode).err(Network::ErrorCode::ConnectionReset)
          else
            Result(Bytes, Network::ErrorCode).err(Network::ErrorCode::Unknown)
          end
        rescue ex
          Result(Bytes, Network::ErrorCode).err(Network::ErrorCode::Unknown)
        end
      end

      # Write to the socket
      def write(data : Bytes) : Result(UInt64, Network::ErrorCode)
        begin
          @socket.write(data)
          Result(UInt64, Network::ErrorCode).ok(data.size.to_u64)
        rescue ex : IO::TimeoutError
          Result(UInt64, Network::ErrorCode).err(Network::ErrorCode::Timeout)
        rescue ex : IO::Error
          if ex.message.try(&.includes?("closed"))
            Result(UInt64, Network::ErrorCode).err(Network::ErrorCode::ConnectionReset)
          else
            Result(UInt64, Network::ErrorCode).err(Network::ErrorCode::Unknown)
          end
        rescue ex
          Result(UInt64, Network::ErrorCode).err(Network::ErrorCode::Unknown)
        end
      end

      # Get local address
      def local_address : Result(Network::IpSocketAddress, Network::ErrorCode)
        addr = Network.from_vsock_address(@socket.local_address)
        Result(Network::IpSocketAddress, Network::ErrorCode).ok(addr)
      end

      # Get remote address
      def remote_address : Result(Network::IpSocketAddress, Network::ErrorCode)
        if remote = @socket.remote_address
          addr = Network.from_vsock_address(remote)
          Result(Network::IpSocketAddress, Network::ErrorCode).ok(addr)
        else
          Result(Network::IpSocketAddress, Network::ErrorCode).err(Network::ErrorCode::InvalidArgument)
        end
      end

      # Shutdown the socket (read, write, or both)
      def shutdown(how : ShutdownType) : Result(Nil, Network::ErrorCode)
        begin
          # VSock sockets don't have granular shutdown, so we just close
          if how.both?
            @socket.close
          end
          Result(Nil, Network::ErrorCode).ok(nil)
        rescue ex
          Result(Nil, Network::ErrorCode).err(Network::ErrorCode::Unknown)
        end
      end

      # Close the socket
      def close
        @socket.close
      end
    end

    # Shutdown type
    enum ShutdownType
      Read
      Write
      Both
    end

    # Create a TCP socket
    def self.create_tcp_socket(provider : VSock::Provider) : TcpSocket
      # Create an unconnected socket (will be connected via start_connect)
      vsock_socket = provider.tcp_socket
      TcpSocket.new(vsock_socket, provider)
    end

    # Connect to a TCP server
    def self.tcp_connect(provider : VSock::Provider, network : Network::IpSocketAddress) : Result(TcpSocket, Network::ErrorCode)
      begin
        vsock_addr = Network.to_vsock_address(network)
        vsock_socket = provider.tcp_connect(vsock_addr.host, vsock_addr.port)
        socket = TcpSocket.new(vsock_socket, provider)
        Result(TcpSocket, Network::ErrorCode).ok(socket)
      rescue ex : Socket::ConnectError
        Result(TcpSocket, Network::ErrorCode).err(Network::ErrorCode::ConnectionRefused)
      rescue ex : Socket::Error
        Result(TcpSocket, Network::ErrorCode).err(Network::ErrorCode::Unknown)
      rescue ex
        Result(TcpSocket, Network::ErrorCode).err(Network::ErrorCode::Unknown)
      end
    end
  end
end
