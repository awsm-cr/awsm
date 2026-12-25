require "awsm-component-runtime"
require "awsm-wasi"
require "awsm-wasi-http"

module Awsm
  class Engine
    # The definitions components are linked with: all of WASI 0.2 and 0.3,
    # including `wasi:http`. Add your own to let components import them.
    getter component_linker : Component::Linker = Component::Linker.new.tap { |linker|
      WASI::Preview2.link(linker)
      WASI::Preview3.link(linker)
      WASI::HTTP.link(linker)
    }

    # Exports of the `wasi:cli/command` worlds, newest first.
    private RUN = {"wasi:cli/run@#{WASI::Preview3::VERSION}#run", "wasi:cli/run@#{WASI::Preview2::VERSION}#run"}

    # Decodes and validates a component. It can be run any number of times.
    # Raises `Error::ParseError` or `Error::ValidationError`.
    def load_component(bytes : Bytes) : Component::CompiledComponent
      limited { Component.load(bytes, shared_everything: shared_everything?) }
    end

    # Yields a WASI configuration that grants nothing, then runs *component*.
    #
    # ```
    # component = engine.load_component(File.read("tool.wasm").to_slice)
    # exit_code = engine.run_component(component) do |config|
    #   config.args = ["tool", "--verbose"]
    #   config.stdout = STDOUT
    # end
    # ```
    def run_component(component : Component::CompiledComponent, & : WASI::Config ->) : Int32
      config = WASI::Config.new
      yield config
      run_component(component, config)
    end

    # Runs a component of the `wasi:cli/command` world and returns its exit code.
    # *http* sends its HTTP requests, which are denied without one.
    # Raises `Component::LinkError` if an import is missing or it has no `run` function.
    def run_component(component : Component::CompiledComponent, config : WASI::Config, http : WASI::HTTP::Client? = nil) : Int32
      store = Component::Store.new(@limits, @memory_budget, thread_context: config.thread_context)
      host = store.attach(WASI::Host.new(config))
      store.attach(WASI::HTTP::Access.new(http))
      begin
        instance = component_linker.instantiate(store, component)
        name = RUN.find { |export| instance.func?(export) }
        raise Component::LinkError.new("component does not export wasi:cli/run") unless name
        returned = instance.call(name)
        Component.interpret(name) { returned.as(Component::Values::Result).ok? ? 0 : 1 }
      rescue exit : WASI::Exit
        exit.code.to_i32!
      ensure
        host.close
        store.close
      end
    end

    # Answers HTTP requests with a component of the `wasi:http/service` or
    # `wasi:http/proxy` world. Has limits of time and memory of its own, unless
    # the engine has a `#memory_budget`.
    #
    # ```
    # handler = engine.http_handler(engine.load_component(bytes))
    # listener = VSock::TCP.system.server.new("127.0.0.1", 8080)
    # Awsm::WASI::HTTP::Server.new(listener) { |request| handler.call(request) }.listen
    # ```
    def http_handler(component : Component::CompiledComponent, config : WASI::Config = WASI::Config.new, http : WASI::HTTP::Client? = nil) : WASI::HTTP::ComponentHandler
      handler = WASI::HTTP::ComponentHandler.new(component_linker, component, config, http, @limits)
      @memory_budget.try { |budget| handler.memory_budget = budget }
      handler
    end

    # Lets a component of the `wasi:http/filter` world change what another
    # handler receives and answers.
    #
    # ```
    # filter = engine.http_filter(engine.load_component(bytes))
    # Awsm::WASI::HTTP::Server.new(listener) do |request|
    #   filter.call(request) { |filtered| handler.call(filtered) }
    # end
    # ```
    def http_filter(component : Component::CompiledComponent, config : WASI::Config = WASI::Config.new, http : WASI::HTTP::Client? = nil) : WASI::HTTP::ComponentFilter
      filter = WASI::HTTP::ComponentFilter.new(component_linker, component, config, http, @limits)
      @memory_budget.try { |budget| filter.memory_budget = budget }
      filter
    end
  end
end
