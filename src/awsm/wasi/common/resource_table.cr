module Awsm::WASI
  # Resource table for managing WASI resources
  # Resources are opaque handles to host objects (files, streams, etc.)
  class ResourceTable(T)
    @next_handle : UInt32
    @resources : Hash(UInt32, T)

    {% if flag?(:mt) %}
      @mutex : Mutex

      def with_lock(&block)
        @mutex.synchronize { yield }
      end
    {% else %}
      def with_lock(&block)
        yield
      end
    {% end %}

    def initialize
      @next_handle = 1_u32 # Start at 1, 0 is reserved/invalid
      @resources = {} of UInt32 => T

      {% if flag?(:mt) %}
        @mutex = Mutex.new
      {% end %}
    end

    # Add a resource and return its handle
    def add(resource : T) : UInt32
      with_lock do
        handle = @next_handle
        @next_handle += 1
        @resources[handle] = resource
        handle
      end
    end

    # Get a resource by handle
    def get(handle : UInt32) : T?
      with_lock do
        @resources[handle]?
      end
    end

    # Get a resource by handle, raising if not found
    def get!(handle : UInt32) : T
      with_lock do
        resource = @resources[handle]?
        raise "Invalid resource handle: #{handle}" unless resource
        resource
      end
    end

    # Remove a resource by handle
    def remove(handle : UInt32) : T?
      with_lock do
        @resources.delete(handle)
      end
    end

    # Check if a handle exists
    def has?(handle : UInt32) : Bool
      with_lock do
        @resources.has_key?(handle)
      end
    end

    # Get the number of resources
    def size : Int32
      with_lock do
        @resources.size
      end
    end

    # Clear all resources
    def clear
      with_lock do
        @resources.clear
      end
    end
  end
end
