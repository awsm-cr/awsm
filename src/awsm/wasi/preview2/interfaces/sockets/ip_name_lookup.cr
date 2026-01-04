require "./network"

module Awsm::WASI::Preview2
  # wasi:sockets/ip-name-lookup interface
  #
  # Provides DNS resolution functionality for WASI components.
  module IpNameLookup
    # Resolve a hostname to IP addresses
    #
    # Performs DNS resolution to convert a hostname into one or more IP addresses.
    # Returns all resolved addresses for the hostname.
    def self.resolve_addresses(
      provider : VSock::Provider,
      network : Network::Network,
      name : String,
    ) : Result(Array(Network::IpAddress), Network::ErrorCode)
      begin
        addresses = provider.resolve(name)

        if addresses.empty?
          return Result(Array(Network::IpAddress), Network::ErrorCode).err(Network::ErrorCode::NameUnresolvable)
        end

        # Convert VSock addresses to WASI IP addresses
        wasi_addresses = addresses.map do |addr|
          case addr.family
          when VSock::Address::Family::IPv4
            Network::IpAddress.new(Network::IpAddressFamily::IPv4, addr.host)
          when VSock::Address::Family::IPv6
            Network::IpAddress.new(Network::IpAddressFamily::IPv6, addr.host)
          else
            # Should not happen
            Network::IpAddress.new(Network::IpAddressFamily::IPv4, "0.0.0.0")
          end
        end

        Result(Array(Network::IpAddress), Network::ErrorCode).ok(wasi_addresses)
      rescue ex : Socket::Error
        Result(Array(Network::IpAddress), Network::ErrorCode).err(Network::ErrorCode::NameUnresolvable)
      rescue ex
        Result(Array(Network::IpAddress), Network::ErrorCode).err(Network::ErrorCode::Unknown)
      end
    end

    # Resolve socket address (hostname + port)
    #
    # Similar to resolve_addresses but includes port information.
    # Returns all resolved socket addresses for the hostname and port.
    def self.resolve_next_address(
      provider : VSock::Provider,
      network : Network::Network,
      name : String,
      port : UInt16?,
    ) : Result(Array(Network::IpSocketAddress), Network::ErrorCode)
      begin
        addresses = provider.resolve(name)

        if addresses.empty?
          return Result(Array(Network::IpSocketAddress), Network::ErrorCode).err(Network::ErrorCode::NameUnresolvable)
        end

        # Convert VSock addresses to WASI socket addresses
        wasi_addresses = addresses.map do |addr|
          family = case addr.family
                   when VSock::Address::Family::IPv6
                     Network::IpAddressFamily::IPv6
                   else
                     Network::IpAddressFamily::IPv4
                   end

          ip_addr = Network::IpAddress.new(family, addr.host)
          actual_port = port || 0_u16
          Network::IpSocketAddress.new(ip_addr, actual_port)
        end

        Result(Array(Network::IpSocketAddress), Network::ErrorCode).ok(wasi_addresses)
      rescue ex : Socket::Error
        Result(Array(Network::IpSocketAddress), Network::ErrorCode).err(Network::ErrorCode::NameUnresolvable)
      rescue ex
        Result(Array(Network::IpSocketAddress), Network::ErrorCode).err(Network::ErrorCode::Unknown)
      end
    end
  end
end
