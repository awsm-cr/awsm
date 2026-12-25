require "awsm-ast"
require "awsm-wasm"
require "awsm-wat"
require "awsm-validator"
require "awsm-runtime"
require "awsm-wasi"
require "./engine/module_cache"
require "./engine/instance"
require "./engine/components"

module Awsm
  # Loads, validates and instantiates core WebAssembly modules, and runs
  # components.
  #
  # Modules are validated when loaded. Loading the same source again returns the
  # same `Runtime::CompiledModule`, so its functions are compiled once for all
  # instances. An engine may be shared between threads. Each instance gets its
  # own `Runtime::Store`.
  #
  # Loading takes no more work than `Runtime::ExecutionLimits#max_compile_work`
  # allows, and lets other fibers run now and then. Load in the block of
  # `WorkLimit#apply` to be able to stop it.
  #
  # ```
  # engine = Awsm::Engine.new
  # mod = engine.load_wat(%[(module (func (export "add") (param i32 i32) (result i32)
  #   local.get 0 local.get 1 i32.add))])
  # engine.instantiate(mod).call("add", 2, 3).first.as_i32 # => 5
  # ```
  class Engine
    # Resource limits applied to every instance this engine creates.
    getter limits : Runtime::ExecutionLimits

    # Whether modules and components may use the proposal
    # [shared-everything-threads](https://github.com/WebAssembly/shared-everything-threads).
    getter? shared_everything : Bool

    # Memory that everything this engine runs may take together, or nil for any
    # amount.
    getter memory_budget : Runtime::MemoryBudget?

    # *cache_size* is how many loaded modules to keep; 0 disables the cache.
    # Engines can share a *memory_budget*.
    #
    # *shared_everything* allows a proposal that is not finished. What uses it may
    # stop working with any new version. Threads that components start with it run
    # in `WASI::Config#thread_context`.
    def initialize(@limits : Runtime::ExecutionLimits = Runtime::ExecutionLimits.default, cache_size : Int32 = 64, *,
                   @shared_everything : Bool = false, @memory_budget : Runtime::MemoryBudget? = nil)
      @cache = ModuleCache.new(cache_size)
    end

    # Loads a binary (`.wasm`) or text (`.wat`) module, told apart by content.
    def load_file(path : String | Path) : Runtime::CompiledModule
      bytes = File.open(path, &.getb_to_end)
      bytes.size >= 4 && bytes[0] == 0 ? load_bytes(bytes) : load_wat(String.new(bytes))
    end

    # Parses and validates a binary module.
    # Raises `Error::ParseError` or `Error::ValidationError`.
    def load_bytes(bytes : Bytes) : Runtime::CompiledModule
      @cache.fetch(:binary, bytes) { limited { compile(Binary::Parser.parse(bytes)) } }
    end

    # Parses and validates a module in the text format.
    # Raises `Error::ParseError` or `Error::ValidationError`.
    def load_wat(text : String) : Runtime::CompiledModule
      @cache.fetch(:text, text.to_slice) { limited { compile(Text::Parser.parse(text)) } }
    end

    # Instantiates a module that imports nothing.
    def instantiate(mod : Runtime::CompiledModule) : Instance
      instantiate(mod) { }
    end

    # Yields a linker to define the module's imports on, then instantiates it.
    # Raises `Error::ImportError` if an import is missing or has the wrong type.
    def instantiate(mod : Runtime::CompiledModule, & : Runtime::Linker ->) : Instance
      linker = Runtime::Linker.new
      yield linker
      build(mod, linker)
    end

    # Yields a WASI configuration that grants nothing, then instantiates *mod*
    # with the preview1 functions backed by it.
    #
    # ```
    # instance = engine.instantiate_wasi(mod) do |config|
    #   config.args = ["tool", "--verbose"]
    #   config.stdout = STDOUT
    #   config.preopen("/data", host: "./data", read_only: true)
    # end
    # exit_code = instance.run
    # ```
    #
    # Programs that start threads also need `WASI::Config#max_threads`.
    def instantiate_wasi(mod : Runtime::CompiledModule, & : WASI::Config ->) : Instance
      config = WASI::Config.new
      yield config
      instantiate_wasi(mod, config)
    end

    # Instantiates *mod* with the preview1 functions backed by *config*.
    def instantiate_wasi(mod : Runtime::CompiledModule, config : WASI::Config) : Instance
      instantiate_wasi(mod, config) { }
    end

    # Like the above, and yields the linker to define further imports on.
    def instantiate_wasi(mod : Runtime::CompiledModule, config : WASI::Config, & : Runtime::Linker ->) : Instance
      context = WASI::Preview1::Context.new(config)
      begin
        linker = Runtime::Linker.new
        WASI::Preview1.link(linker, context)
        yield linker
        with_wasi(mod, linker, context)
      rescue ex
        context.close
        raise ex
      end
    end

    private def with_wasi(mod : Runtime::CompiledModule, linker : Runtime::Linker, context : WASI::Preview1::Context) : Instance
      unless context.config.max_threads > 0 && WASI::Preview1::Threads.used_by?(mod)
        return build(mod, linker, context)
      end
      threads = WASI::Preview1::Threads.new(context, mod, linker, @limits, @memory_budget)
      begin
        Instance.new(threads.run { threads.instantiate }, context, threads)
      rescue ex
        threads.close
        raise ex
      end
    end

    private def compile(mod : AST::Module) : Runtime::CompiledModule
      Runtime::CompiledModule.new(mod, shared_everything: shared_everything?)
    end

    # Runs a block that loads something. Other fibers may run meanwhile, even
    # without a limit.
    private def limited(& : -> T) : T forall T
      WorkLimit.new(@limits.max_compile_work).apply { yield }
    end

    private def build(mod : Runtime::CompiledModule, linker : Runtime::Linker, context : WASI::Preview1::Context? = nil) : Instance
      Instance.new(Runtime::ModuleInstance.new(Runtime::Store.new(@memory_budget), mod, linker, @limits), context)
    end
  end
end
