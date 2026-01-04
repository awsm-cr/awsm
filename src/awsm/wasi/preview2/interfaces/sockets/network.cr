require "vsock"

module Awsm::WASI::Preview2
  # wasi:sockets/network interface
  #
  # Provides core network functionality and error types for socket operations.
  module Network
    # Network error codes
    enum ErrorCode
      # Unknown error
      Unknown
      # Access denied
      AccessDenied
      # Address not available
      AddressNotAvailable
      # Address already in use
      AddressInUse
      # Remote address not reachable
      AddressNotReachable
      # Connection aborted
      ConnectionAborted
      # Connection refused
      ConnectionRefused
      # Connection reset
      ConnectionReset
      # Host unreachable
      HostUnreachable
      # Network down
      NetworkDown
      # Network unreachable
      NetworkUnreachable
      # Connection timed out
      Timeout
      # Invalid argument
      InvalidArgument
      # Operation would block
      WouldBlock
    end

    # IP address family
    enum IpAddressFamily
      IPv4
      IPv6
    end

    # IP address representation
    alias IpAddress = {IpAddressFamily, String}

    # IP socket address (IP + port)
    struct IpSocketAddress
      property address : IpAddress
      property port : UInt16

      def initialize(@address : IpAddress, @port : UInt16)
      end

      def initialize(family : IpAddressFamily, host : String, @port : UInt16)
        @address = {family, host}
      end
    end

    # Convert VSock address to WASI IP socket address
    def self.from_vsock_address(addr : VSock::Address) : IpSocketAddress
      family = addr.ipv6? ? IpAddressFamily::IPv6 : IpAddressFamily::IPv4
      IpSocketAddress.new(family, addr.host, addr.port.to_u16)
    end

    # Convert WASI IP socket address to VSock address
    def self.to_vsock_address(addr : IpSocketAddress) : VSock::Address
      family = case addr.address[0]
               when IpAddressFamily::IPv6
                 VSock::Address::Family::IPv6
               else
                 VSock::Address::Family::IPv4
               end
      VSock::Address.new(family, addr.address[1], addr.port.to_i32)
    end
  end
end
