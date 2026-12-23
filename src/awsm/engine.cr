require "awsm-ast"
require "awsm-wasm"
require "awsm-wat"
require "awsm-runtime"
require "awsm-wasi"

# Root namespace for the AWSM WebAssembly runtime.
#
# ```
# engine = Awsm::Engine.new
# mod = engine.load_file("program.wasm")
# instance = engine.instantiate(mod) { |_linker| }
# puts instance.run
# ```
module Awsm
  # High-level engine for loading, caching, instantiating, and running
  # WebAssembly modules with optional automatic WASI integration.
  #
  # Parsed `AST::Module` instances are memoized in an internal content-addressed
  # `ModuleCache` so repeated loads of identical `.wasm` or `.wat` inputs avoid
  # redundant parsing.
  #
  # ```
  # engine = Awsm::Engine.new
  #
  # # Load a module from disk
  # mod = engine.load_file("program.wasm")
  #
  # # Instantiate with automatic WASI detection
  # instance = engine.instantiate_wasi(mod) do |config|
  #   config.args(["arg1", "arg2"])
  #   config.env({"DEBUG" => "1"})
  #   config.stdin(STDIN)
  #   config.stdout(STDOUT)
  #   config.stderr(STDERR)
  # end
  #
  # # Run the module's entry point
  # exit_code = instance.run
  # ```
  class Engine
    # Content-addressed cache mapping hashed module inputs to parsed `AST::Module` values.
    alias ModuleCache = Hash(String, AST::Module)

    @cache : ModuleCache

    # Creates a new `Engine` instance.
    #
    # - *cache*: Optional pre-existing `ModuleCache` to share across engine
    #   instances. When `nil`, a fresh empty cache is created.
    def initialize(cache : ModuleCache? = nil)
      @cache = cache || ModuleCache.new
    end

    # Loads and parses a binary WebAssembly (`.wasm`) module from a file on disk.
    #
    # Delegates to `#load_bytes`, so identical file contents are served from the
    # engine's module cache.
    #
    # - *path*: Filesystem path to the `.wasm` file.
    # - Returns: The parsed `AST::Module`.
    # - Raises: `File::NotFoundError` / `IO::Error` if the file cannot be read,
    #   or a binary parser error if the file is not valid WebAssembly.
    #
    # ```
    # engine = Awsm::Engine.new
    # mod = engine.load_file("hello.wasm")
    # ```
    def load_file(path : String) : AST::Module
      content = File.read(path)
      load_bytes(content.to_slice)
    end

    # Loads and parses a binary WebAssembly module from raw bytes.
    #
    # Results are cached by a hash of *bytes*; subsequent calls with identical
    # bytes return the cached `AST::Module` without re-parsing.
    #
    # - *bytes*: Raw `.wasm` binary payload.
    # - Returns: The parsed `AST::Module`.
    # - Raises: A binary parser error if *bytes* is malformed WebAssembly.
    #
    # ```
    # engine = Awsm::Engine.new
    # mod = engine.load_bytes(File.read("hello.wasm").to_slice)
    # ```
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

    # Parses a WebAssembly Text Format (`.wat`) string into an `AST::Module`.
    #
    # The resulting module is stored in the engine's cache keyed by the hash of
    # *text*.
    #
    # - *text*: WebAssembly text source (`.wat`).
    # - Returns: The parsed `AST::Module`.
    # - Raises: A WAT parser error if *text* contains syntax errors.
    #
    # ```
    # engine = Awsm::Engine.new
    # mod = engine.load_wat("(module (func (export \"answer\") (result i32) i32.const 42))")
    # ```
    def load_wat(text : String) : AST::Module
      # Parse WAT to module
      mod = Text::Parser.parse(text)

      # Cache it (WAT content hash)
      cache_key = compute_cache_key(text.to_slice)
      @cache[cache_key] = mod

      mod
    end

    # Instantiates *mod* with automatic WASI version detection.
    #
    # Inspects the module's imports to detect WASI Preview 1
    # (`wasi_snapshot_preview1`) or Preview 2 (`wasi:*`), yields a `WASIConfig`
    # to *block* for customization, and links the corresponding WASI context.
    #
    # - *mod*: Parsed `AST::Module` to instantiate.
    # - *block*: Configuration block receiving a fresh `WASIConfig`.
    # - Returns: A ready-to-execute `Instance`.
    # - Raises: `Exception` if no WASI imports are detected on *mod*, if the
    #   detected WASI version is unsupported, or if linking/instantiation fails.
    #
    # ```
    # engine = Awsm::Engine.new
    # mod = engine.load_file("wasi_app.wasm")
    # instance = engine.instantiate_wasi(mod) do |config|
    #   config.args(["wasi_app", "--flag"])
    #   config.preopen("/data", "./host_data")
    # end
    # exit_code = instance.run
    # ```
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

    # Instantiates *mod* with manual host import configuration.
    #
    # Creates a new `Runtime::Store` and `Runtime::Linker`, yields the linker to
    # *block* so callers can define custom host imports, and instantiates the
    # module without a WASI context.
    #
    # - *mod*: Parsed `AST::Module` to instantiate.
    # - *block*: Configuration block receiving the `Runtime::Linker`.
    # - Returns: A ready-to-execute `Instance`.
    # - Raises: Linking or runtime instantiation errors if required imports are
    #   missing or incompatible, or if the module's start function traps.
    #
    # ```
    # engine = Awsm::Engine.new
    # mod = engine.load_wat("(module (func (export \"inc\") (param i32) (result i32) local.get 0 i32.const 1 i32.add))")
    # instance = engine.instantiate(mod) { |_linker| }
    # puts instance.call("inc", 41).try(&.as_i32) # => 42
    # ```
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

    # Removes all cached `AST::Module` entries from this engine's module cache.
    def clear_cache
      @cache.clear
    end

    # Returns the number of parsed modules currently stored in this engine's cache.
    def cache_size : Int32
      @cache.size
    end
  end

  # Configuration builder for WASI execution contexts passed to
  # `Engine#instantiate_wasi`.
  #
  # Supports configuring CLI arguments, environment variables, standard I/O
  # streams, virtual filesystems (`VFS`), virtualized TCP/UDP sockets (`VSock`),
  # and preopened directories.
  #
  # ```
  # config = Awsm::WASIConfig.new
  # config.args(["app", "--verbose"])
  # config.env({"LOG_LEVEL" => "debug"})
  # config.stdout(STDOUT)
  # config.preopen("/work", "./workspace")
  # config.memory_sockets
  # ```
  class WASIConfig
    # Command-line arguments exposed to the guest module.
    property args : Array(String)?

    # Explicit environment variables exposed to the guest module.
    property env_vars : Hash(String, String)?

    # Standard input stream bound to the guest module.
    property stdin : ::IO?

    # Standard output stream bound to the guest module.
    property stdout : ::IO?

    # Standard error stream bound to the guest module.
    property stderr : ::IO?

    # Virtual filesystem implementation backing guest file operations.
    property vfs : VFS::FileSystem?

    # Virtual TCP network backend for guest socket operations.
    property tcp_network : VSock::TCP::Network?

    # Virtual UDP network backend for guest socket operations.
    property udp_network : VSock::UDP::Network?

    # List of `{guest_path, host_path}` preopened directory mappings.
    property preopens : Array(Tuple(String, String?))

    # Whether the guest inherits the host process environment variables.
    property inherit_env : Bool

    # Creates an empty `WASIConfig` with all optional resources unset and
    # `inherit_env` disabled.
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

    # Sets the command-line arguments passed to the guest module.
    #
    # - *args*: Array of argument strings (conventionally starting with `argv[0]`).
    def args(args : Array(String))
      @args = args
    end

    # Sets the environment variables visible to the guest module.
    #
    # - *env*: Key-value map of environment variable names to values.
    def env(env : Hash(String, String))
      @env_vars = env
    end

    # Sets the standard input stream (`fd 0`) for the guest module.
    #
    # - *io*: Readable `::IO` backing guest `stdin`.
    def stdin(io : ::IO)
      @stdin = io
    end

    # Sets the standard output stream (`fd 1`) for the guest module.
    #
    # - *io*: Writable `::IO` backing guest `stdout`.
    def stdout(io : ::IO)
      @stdout = io
    end

    # Sets the standard error stream (`fd 2`) for the guest module.
    #
    # - *io*: Writable `::IO` backing guest `stderr`.
    def stderr(io : ::IO)
      @stderr = io
    end

    # Enables inheriting the host process's environment variables into the guest.
    def inherit_env
      @inherit_env = true
    end

    # Sets the virtual filesystem implementation used by the guest.
    #
    # - *filesystem*: `VFS::FileSystem` backend (e.g., host or in-memory VFS).
    def vfs(filesystem : VFS::FileSystem)
      @vfs = filesystem
    end

    # Sets the TCP network backend used by the guest.
    #
    # - *network*: `VSock::TCP::Network` implementation.
    def tcp(network : VSock::TCP::Network)
      @tcp_network = network
    end

    # Sets the UDP network backend used by the guest.
    #
    # - *network*: `VSock::UDP::Network` implementation.
    def udp(network : VSock::UDP::Network)
      @udp_network = network
    end

    # Configures both TCP and UDP networking to use real host system sockets.
    def system_sockets
      @tcp_network = VSock::TCP.system
      @udp_network = VSock::UDP.system
    end

    # Configures both TCP and UDP networking to use isolated in-memory virtual sockets.
    def memory_sockets
      @tcp_network = VSock::TCP.memory
      @udp_network = VSock::UDP.memory
    end

    # Configures both TCP and UDP networking to use in-memory virtual sockets
    # attached to a shared *gateway*.
    #
    # - *gateway*: Shared `VSock::Memory::Gateway` enabling multiple guests or
    #   host endpoints to communicate over the same virtual network.
    def memory_sockets(gateway : VSock::Memory::Gateway)
      @tcp_network = VSock::TCP.memory(gateway)
      @udp_network = VSock::UDP.memory(gateway)
    end

    # Adds a preopened directory mapping accessible to the guest module.
    #
    # - *guest_path*: Path presented inside the guest sandbox.
    # - *host_path*: Optional host filesystem path backing *guest_path*. When
    #   `nil`, *guest_path* is also used as the host path.
    def preopen(guest_path : String, host_path : String? = nil)
      @preopens << {guest_path, host_path}
    end
  end

  # Wrapper around an instantiated WebAssembly module and its `Runtime::Store`
  # providing convenience helpers for calling exported functions and running
  # WASI/CLI entry points.
  #
  # ```
  # engine = Awsm::Engine.new
  # mod = engine.load_wat("(module (func (export \"mul\") (param i32 i32) (result i32) local.get 0 local.get 1 i32.mul))")
  # instance = engine.instantiate(mod) { |_linker| }
  #
  # product = instance.call("mul", 6, 7)
  # puts product.try(&.as_i32) # => 42
  # ```
  class Instance
    # Runtime store owning this instance's functions, memories, tables, and globals.
    getter store : Runtime::Store

    # Underlying instantiated `Runtime::ModuleInstance`.
    getter instance : Runtime::ModuleInstance

    # Associated WASI Preview 1 context, or `nil` if instantiated without one.
    getter wasi_context : WASI::Preview1::Context?

    # Creates a new `Instance` wrapper.
    #
    # - *store*: `Runtime::Store` backing the module instance.
    # - *instance*: Instantiated `Runtime::ModuleInstance`.
    # - *wasi_context*: Optional `WASI::Preview1::Context` bound to the instance.
    def initialize(@store : Runtime::Store, @instance : Runtime::ModuleInstance, @wasi_context : WASI::Preview1::Context?)
    end

    # Invokes an exported WebAssembly function by *name*.
    #
    # Primitive Crystal arguments (`Int32`, `Int64`, `Float32`, `Float64`) are
    # automatically converted into `Runtime::Value` instances; `Runtime::Value`
    # arguments are passed through directly.
    #
    # - *name*: Exact name of the exported function.
    # - *args*: Positional arguments to pass to the exported function.
    # - Returns: The first `Runtime::Value` returned by the function, or `nil`
    #   if the function produces no results.
    # - Raises: `Exception` if *name* is not exported, if the export is not a
    #   function, if an argument has an unsupported type, or if execution traps.
    #
    # ```
    # result = instance.call("add", 10, 32)
    # puts result.try(&.as_i32) # => 42
    # ```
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

    # Executes the module's entry point (`_start` or `main`) and returns its
    # exit status code.
    #
    # Checks for a WASI `_start` export first; if `_start` invokes `proc_exit`
    # (raising `WASI::WasiExit`), the exit code is captured and returned,
    # otherwise `0` is returned on normal completion. If `_start` is absent,
    # falls back to calling `main` and returns its first `i32` result (or `0` if
    # it returns no value).
    #
    # - Returns: Process-style exit status code (`0` indicates success).
    # - Raises: `Exception` if neither `_start` nor `main` is exported, or if a
    #   WebAssembly trap occurs during execution.
    #
    # ```
    # exit_code = instance.run
    # puts "Exited with #{exit_code}"
    # ```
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
