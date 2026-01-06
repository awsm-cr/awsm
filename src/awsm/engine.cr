require "./ast/module"
require "./binary/parser"
require "./text/parser"
require "./runtime/store"
require "./runtime/linker"
require "./runtime/instance"
require "./wasi/preview1/context"
require "./wasi/preview2/context"

module Awsm
  # High-level engine for WebAssembly execution
  #
  # Provides a simplified API for loading, instantiating, and running
  # WebAssembly modules with automatic WASI integration.
  #
  # ## Example
  #
  # ```
  # engine = Awsm::Engine.new
  #
  # # Load a module
  # module = engine.load_file("program.wasm")
  #
  # # Instantiate with WASI (auto-detected)
  # instance = engine.instantiate_wasi(module) do |config|
  #   config.args(["arg1", "arg2"])
  #   config.env({"DEBUG" => "1"})
  #   config.stdin(STDIN)
  #   config.stdout(STDOUT)
  #   config.stderr(STDERR)
  # end
  #
  # # Run the module
  # exit_code = instance.run
  # ```
  class Engine
    # Module cache for content-addressed storage
    alias ModuleCache = Hash(String, AST::Module)

    @cache : ModuleCache

    def initialize(cache : ModuleCache? = nil)
      @cache = cache || ModuleCache.new
    end

    # Load a module from a file
    def load_file(path : String) : AST::Module
      content = File.read(path)
      load_bytes(content.to_slice)
    end

    # Load a module from bytes
    def load_bytes(bytes : Bytes) : AST::Module
      # Check cache first (content-addressed by hash)
      cache_key = compute_cache_key(bytes)

      if cached = @cache[cache_key]?
        return cached
      end

      # Parse the module
      mod = Binary::Parser.parse(bytes)

      # Store in cache
      @cache[cache_key] = mod

      mod
    end

    # Load a module from WAT text
    def load_wat(text : String) : AST::Module
      # Parse WAT to module
      mod = Text::Parser.parse(text)

      # Cache it (WAT content hash)
      cache_key = compute_cache_key(text.to_slice)
      @cache[cache_key] = mod

      mod
    end

    # Instantiate a module with automatic WASI detection
    #
    # Automatically detects WASI Preview 1 or Preview 2 imports and
    # configures the appropriate context.
    def instantiate_wasi(mod : AST::Module, &block : WASIConfig -> _) : Instance
      # Create WASI config
      config = WASIConfig.new

      # Let user configure it
      yield config

      # Detect WASI version
      wasi_version = detect_wasi_version(mod)

      case wasi_version
      when :preview1
        instantiate_wasi_preview1(mod, config)
      when :preview2
        instantiate_wasi_preview2(mod, config)
      when :none
        raise "No WASI imports detected. Use instantiate() for manual import configuration."
      else
        raise "Unsupported WASI version: #{wasi_version}"
      end
    end

    # Instantiate a module with manual import configuration
    def instantiate(mod : AST::Module, &block : Runtime::Linker -> _) : Instance
      store = Runtime::Store.new
      linker = Runtime::Linker.new(store)

      # Let user define imports
      yield linker

      # Link and instantiate
      instance = Runtime::ModuleInstance.new(store, mod, linker)

      Instance.new(store, instance, nil)
    end

    private def instantiate_wasi_preview1(mod : AST::Module, config : WASIConfig) : Instance
      # For Preview 1, use the legacy constructor with direct parameters
      args = config.args || [] of String
      env_vars = config.env_vars || {} of String => String
      preopen_paths = config.preopens.map { |guest, host| host || guest }

      ctx = WASI::Preview1::Context.new(
        args: args,
        env: env_vars,
        preopen_dirs: preopen_paths,
        vfs: config.vfs,
        tcp_network: config.tcp_network,
        udp_network: config.udp_network
      )

      # Create store and linker
      store = Runtime::Store.new
      linker = Runtime::Linker.new(store)

      # Link WASI functions (using CLI linker helper)
      CLI.link_wasi_preview1(linker, store, ctx)

      # Link and instantiate
      instance = Runtime::ModuleInstance.new(store, mod, linker)

      Instance.new(store, instance, ctx)
    end

    private def instantiate_wasi_preview2(mod : AST::Module, config : WASIConfig) : Instance
      # Build WASI Preview 2 context
      ctx_builder = WASI::Preview2::Context.build

      # Apply configuration
      ctx_builder = ctx_builder.args(config.args) if config.args
      ctx_builder = ctx_builder.stdin(config.stdin) if config.stdin
      ctx_builder = ctx_builder.stdout(config.stdout) if config.stdout
      ctx_builder = ctx_builder.stderr(config.stderr) if config.stderr
      ctx_builder = ctx_builder.vfs(config.vfs) if config.vfs
      ctx_builder = ctx_builder.tcp(config.tcp_network) if config.tcp_network
      ctx_builder = ctx_builder.udp(config.udp_network) if config.udp_network

      if config.env_vars
        config.env_vars.not_nil!.each do |k, v|
          ctx_builder = ctx_builder.env({k => v})
        end
      end

      if config.inherit_env
        ctx_builder = ctx_builder.inherit_env
      end

      ctx = ctx_builder.build

      # Apply preopens
      config.preopens.each do |guest_path, host_path|
        ctx.add_preopen(host_path || guest_path, guest_path)
      end

      # Create store and linker
      store = Runtime::Store.new
      linker = Runtime::Linker.new(store)

      # Link WASI Preview 2 functions
      # TODO: Implement WASI Preview 2 linker helper
      # For now, this is a placeholder

      # Link and instantiate
      instance = Runtime::ModuleInstance.new(store, mod, linker)

      Instance.new(store, instance, ctx)
    end

    private def detect_wasi_version(mod : AST::Module) : Symbol
      # Check imports for WASI signatures
      mod.imports.each do |import|
        if import.module_name == "wasi_snapshot_preview1"
          return :preview1
        elsif import.module_name.starts_with?("wasi:")
          return :preview2
        end
      end

      :none
    end

    private def compute_cache_key(bytes : Bytes) : String
      # Use a simple hash of the bytes as cache key
      # In production, you might want to use a proper content hash like SHA256
      bytes.hash.to_s
    end

    # Clear the module cache
    def clear_cache
      @cache.clear
    end

    # Get cache size
    def cache_size : Int32
      @cache.size
    end
  end

  # WASI configuration builder
  class WASIConfig
    property args : Array(String)?
    property env_vars : Hash(String, String)?
    property stdin : ::IO?
    property stdout : ::IO?
    property stderr : ::IO?
    property vfs : VFS::FileSystem?
    property tcp_network : VSock::TCP::Network?
    property udp_network : VSock::UDP::Network?
    property preopens : Array(Tuple(String, String?))
    property inherit_env : Bool

    def initialize
      @args = nil
      @env_vars = nil
      @stdin = nil
      @stdout = nil
      @stderr = nil
      @vfs = nil
      @tcp_network = nil
      @udp_network = nil
      @preopens = [] of Tuple(String, String?)
      @inherit_env = false
    end

    def args(args : Array(String))
      @args = args
    end

    def env(env : Hash(String, String))
      @env_vars = env
    end

    def stdin(io : ::IO)
      @stdin = io
    end

    def stdout(io : ::IO)
      @stdout = io
    end

    def stderr(io : ::IO)
      @stderr = io
    end

    def inherit_env
      @inherit_env = true
    end

    def vfs(filesystem : VFS::FileSystem)
      @vfs = filesystem
    end

    def tcp(network : VSock::TCP::Network)
      @tcp_network = network
    end

    def udp(network : VSock::UDP::Network)
      @udp_network = network
    end

    # Set both TCP and UDP to system sockets
    def system_sockets
      @tcp_network = VSock::TCP.system
      @udp_network = VSock::UDP.system
    end

    # Set both TCP and UDP to memory sockets
    def memory_sockets
      @tcp_network = VSock::TCP.memory
      @udp_network = VSock::UDP.memory
    end

    # Set both TCP and UDP to memory sockets with shared gateway
    def memory_sockets(gateway : VSock::Memory::Gateway)
      @tcp_network = VSock::TCP.memory(gateway)
      @udp_network = VSock::UDP.memory(gateway)
    end

    def preopen(guest_path : String, host_path : String? = nil)
      @preopens << {guest_path, host_path}
    end
  end

  # Instance wrapper for convenient execution
  class Instance
    getter store : Runtime::Store
    getter instance : Runtime::ModuleInstance
    getter wasi_context : WASI::Preview1::Context?

    def initialize(@store : Runtime::Store, @instance : Runtime::ModuleInstance, @wasi_context : WASI::Preview1::Context?)
    end

    # Call an exported function by name
    def call(name : String, *args) : Runtime::Value?
      func = @instance.exports[name]?
      raise "Export '#{name}' not found" unless func

      case func
      when Runtime::Function
        # Convert args to Values if needed
        value_args = args.map do |arg|
          case arg
          when Runtime::Value
            arg
          when Int32
            Runtime::Value.i32(arg)
          when Int64
            Runtime::Value.i64(arg)
          when Float32
            Runtime::Value.f32(arg)
          when Float64
            Runtime::Value.f64(arg)
          else
            raise "Unsupported argument type: #{arg.class}"
          end
        end.to_a

        results = func.call(value_args)
        results.first? # Return first result or nil
      else
        raise "Export '#{name}' is not a function"
      end
    end

    # Run the module's _start function (returns exit code)
    def run : Int32
      # Try _start first (WASI command)
      if start = @instance.exports["_start"]?
        case start
        when Runtime::Function
          begin
            start.call([] of Runtime::Value)
            return 0 # Success
          rescue ex : WASI::WasiExit
            return ex.code
          end
        end
      end

      # Try main function
      if main = @instance.exports["main"]?
        case main
        when Runtime::Function
          result = main.call([] of Runtime::Value)
          if result.size > 0 && result.first.is_a?(Runtime::Value)
            return result.first.as_i32
          end
          return 0
        end
      end

      raise "No _start or main export found"
    end
  end
end
