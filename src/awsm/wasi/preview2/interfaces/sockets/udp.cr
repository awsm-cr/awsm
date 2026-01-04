require "./network"

module Awsm::WASI::Preview2
  # wasi:sockets/udp interface
  #
  # Provides UDP socket functionality for WASI components.
  module Udp
    # UDP socket resource
    class UdpSocket
      @socket : VSock::UDPSocket
      @provider : VSock::Provider

      def initialize(@socket : VSock::UDPSocket, @provider : VSock::Provider)
      end

      # Send a datagram to a specific address
      def send(data : Bytes, remote_address : Network::IpSocketAddress) : Result(UInt64, Network::ErrorCode)
        begin
          vsock_addr = Network.to_vsock_address(remote_address)
          bytes_sent = @socket.send(data, vsock_addr)
          Result(UInt64, Network::ErrorCode).ok(bytes_sent.to_u64)
        rescue ex : IO::TimeoutError
          Result(UInt64, Network::ErrorCode).err(Network::ErrorCode::Timeout)
        rescue ex : IO::Error
          Result(UInt64, Network::ErrorCode).err(Network::ErrorCode::Unknown)
        rescue ex
          Result(UInt64, Network::ErrorCode).err(Network::ErrorCode::Unknown)
        end
      end

      # Receive a datagram
      def receive(max_bytes : UInt64) : Result({Bytes, Network::IpSocketAddress}, Network::ErrorCode)
        begin
          buffer = Bytes.new(max_bytes)
          bytes_read, sender = @socket.receive(buffer)
          wasi_addr = Network.from_vsock_address(sender)
          Result({Bytes, Network::IpSocketAddress}, Network::ErrorCode).ok({buffer[0, bytes_read], wasi_addr})
        rescue ex : IO::TimeoutError
          Result({Bytes, Network::IpSocketAddress}, Network::ErrorCode).err(Network::ErrorCode::Timeout)
        rescue ex : IO::Error
          Result({Bytes, Network::IpSocketAddress}, Network::ErrorCode).err(Network::ErrorCode::Unknown)
        rescue ex
          Result({Bytes, Network::IpSocketAddress}, Network::ErrorCode).err(Network::ErrorCode::Unknown)
        end
      end

      # Get local address
      def local_address : Result(Network::IpSocketAddress, Network::ErrorCode)
        addr = Network.from_vsock_address(@socket.local_address)
        Result(Network::IpSocketAddress, Network::ErrorCode).ok(addr)
      end

      # Close the socket
      def close
        @socket.close
      end
    end

    # Create a UDP socket
    def self.create_udp_socket(provider : VSock::Provider) : UdpSocket
      vsock_socket = provider.udp_socket
      UdpSocket.new(vsock_socket, provider)
    end

    # Create a UDP socket bound to a specific address
    def self.create_bound_udp_socket(provider : VSock::Provider, local_address : Network::IpSocketAddress) : Result(UdpSocket, Network::ErrorCode)
      begin
        vsock_addr = Network.to_vsock_address(local_address)
        vsock_socket = provider.udp_socket(vsock_addr.host, vsock_addr.port)
        socket = UdpSocket.new(vsock_socket, provider)
        Result(UdpSocket, Network::ErrorCode).ok(socket)
      rescue ex : Socket::BindError
        Result(UdpSocket, Network::ErrorCode).err(Network::ErrorCode::AddressInUse)
      rescue ex : Socket::Error
        Result(UdpSocket, Network::ErrorCode).err(Network::ErrorCode::Unknown)
      rescue ex
        Result(UdpSocket, Network::ErrorCode).err(Network::ErrorCode::Unknown)
      end
    end
  end
end
