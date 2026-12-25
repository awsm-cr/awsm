require "sync/rw_lock"

class Awsm::Engine
  # :nodoc:
  # Keeps a bounded number of modules by their exact source, so two
  # different sources can never be mistaken for each other.
  class ModuleCache
    private record Source, format : Symbol, content : Bytes

    def initialize(@capacity : Int32)
      raise ArgumentError.new("cache size must not be negative") if capacity < 0
      @modules = {} of Source => Runtime::CompiledModule
      @lock = Sync::RWLock.new
    end

    # Returns the module loaded from *content* before, or the block's.
    def fetch(format : Symbol, content : Bytes, & : -> Runtime::CompiledModule) : Runtime::CompiledModule
      if mod = @lock.read { @modules[Source.new(format, content)]? }
        return mod
      end
      mod = yield
      return mod if @capacity == 0
      source = Source.new(format, content.dup)
      @lock.write do
        if existing = @modules[source]?
          return existing
        end
        @modules.shift if @modules.size >= @capacity
        @modules[source] = mod
      end
      mod
    end
  end
end
