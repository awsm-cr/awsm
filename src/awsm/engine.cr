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
  # Modules are validated when loaded, and loading the same source again returns
  # the same `AST::Module`; treat it as read-only. An engine may be shared
  # between threads. Each instance gets its own `Runtime::Store`.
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

    # *cache_size* is how many loaded modules to keep; 0 disables the cache.
    def initialize(@limits : Runtime::ExecutionLimits = Runtime::ExecutionLimits.default, cache_size : Int32 = 64)
      @cache = ModuleCache.new(cache_size)
    end

    # Loads a binary (`.wasm`) or text (`.wat`) module, told apart by content.
    def load_file(path : String | Path) : AST::Module
      bytes = File.open(path, &.getb_to_end)
      bytes.size >= 4 && bytes[0] == 0 ? load_bytes(bytes) : load_wat(String.new(bytes))
    end

    # Parses and validates a binary module.
    # Raises `Error::ParseError` or `Error::ValidationError`.
    def load_bytes(bytes : Bytes) : AST::Module
      @cache.fetch(:binary, bytes) { validated(Binary::Parser.parse(bytes)) }
    end

    # Parses and validates a module in the text format.
    # Raises `Error::ParseError` or `Error::ValidationError`.
    def load_wat(text : String) : AST::Module
      @cache.fetch(:text, text.to_slice) { validated(Text::Parser.parse(text)) }
    end

    # Instantiates a module that imports nothing.
    def instantiate(mod : AST::Module) : Instance
      instantiate(mod) { }
    end

    # Yields a linker to define the module's imports on, then instantiates it.
    # Raises `Error::ImportError` if an import is missing or has the wrong type.
    def instantiate(mod : AST::Module, & : Runtime::Linker ->) : Instance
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
    def instantiate_wasi(mod : AST::Module, & : WASI::Config ->) : Instance
      config = WASI::Config.new
      yield config
      instantiate_wasi(mod, config)
    end

    # Instantiates *mod* with the preview1 functions backed by *config*.
    def instantiate_wasi(mod : AST::Module, config : WASI::Config) : Instance
      instantiate_wasi(mod, config) { }
    end

    # Like the above, and yields the linker to define further imports on.
    def instantiate_wasi(mod : AST::Module, config : WASI::Config, & : Runtime::Linker ->) : Instance
      context = WASI::Preview1::Context.new(config)
      begin
        linker = Runtime::Linker.new
        WASI::Preview1.link(linker, context)
        yield linker
        build(mod, linker, context)
      rescue ex
        context.close
        raise ex
      end
    end

    private def build(mod : AST::Module, linker : Runtime::Linker, context : WASI::Preview1::Context? = nil) : Instance
      store = Runtime::Store.new
      Instance.new(mod, store, Runtime::ModuleInstance.new(store, mod, linker, @limits), context)
    end

    private def validated(mod : AST::Module) : AST::Module
      Validation::Validator.validate(mod)
      mod
    end
  end
end
