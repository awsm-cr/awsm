require "../spec_helper"

private EXAMPLES = File.join(__DIR__, "../../examples/component")

private def example(name : String) : Bytes
  File.read(File.join(EXAMPLES, "#{name}.wasm")).to_slice
end

private def assemble(text : String) : Bytes
  Awsm::Component::Binary::Encoder.encode(Awsm::Component::Text::Parser.parse(text))
end

# A component whose `run` calls what it imports as *import* and returns its result.
private def command(import : String, version : String = "0.2.0") : Bytes
  assemble(<<-WAT)
    (component
      #{import}
      (core func $core (canon lower (func $code)))
      (core module $program
        (import "" "code" (func (result i32)))
        (func (export "run") (result i32) call 0))
      (core instance $program (instantiate $program (with "" (instance (export "code" (func $core))))))
      (func $run (result (result)) (canon lift (core func $program "run")))
      (instance $command (export "run" (func $run)))
      (export "wasi:cli/run@#{version}" (instance $command)))
    WAT
end

describe Awsm::Engine do
  it "comes with binaries of the current text for its component examples" do
    {"hello", "greeter"}.each do |name|
      (example(name) == assemble(File.read(File.join(EXAMPLES, "#{name}.wat")))).should be_true
    end
  end

  it "runs a component any number of times" do
    engine = Awsm::Engine.new
    component = engine.load_component(example("hello"))
    output = IO::Memory.new
    2.times { engine.run_component(component, &.stdout=(output)).should eq 0 }
    output.to_s.should eq "Hello from a component!\n" * 2
    engine.run_component(component, Awsm::WASI::Config.new).should eq 0
  end

  it "links components with what was added, and returns their exit code" do
    engine = Awsm::Engine.new
    code = 0
    engine.component_linker.func("code") { |_, _| code == 0 ? Awsm::Component::V.ok : Awsm::Component::V.error }
    # Both versions of the world, by their own names.
    {"0.2.0", "0.3.0"}.each do |version|
      component = engine.load_component(command(%[(import "code" (func $code (result (result))))], version))
      code = 0
      engine.run_component(component, Awsm::WASI::Config.new).should eq 0
      code = 1
      engine.run_component(component, Awsm::WASI::Config.new).should eq 1
      expect_raises(Awsm::Component::LinkError) { Awsm::Engine.new.run_component(component, Awsm::WASI::Config.new) }
    end
  end

  it "rejects what is no command, or no component" do
    engine = Awsm::Engine.new
    expect_raises(Awsm::Component::LinkError, "does not export wasi:cli/run") do
      engine.run_component(engine.load_component(assemble("(component)")), Awsm::WASI::Config.new)
    end
    expect_raises(Awsm::Error::ParseError) { engine.load_component("nonsense".to_slice) }
  end

  it "rejects a command that returns something else than a result" do
    engine = Awsm::Engine.new
    component = engine.load_component(assemble(<<-WAT))
      (component
        (core module $program (func (export "run") (result i32) i32.const 7))
        (core instance $program (instantiate $program))
        (func $run (result u32) (canon lift (core func $program "run")))
        (instance $command (export "run" (func $run)))
        (export "wasi:cli/run@0.2.0" (instance $command)))
      WAT
    expect_raises(Awsm::Component::LinkError, "with another type") { engine.run_component(component) { } }
  end

  it "applies its limits to components" do
    engine = Awsm::Engine.new(Awsm::Runtime::ExecutionLimits.new(max_instructions: 3_u64))
    component = engine.load_component(example("hello"))
    expect_raises(Awsm::Runtime::GasExhausted) { engine.run_component(component, Awsm::WASI::Config.new) }
  end

  it "answers HTTP requests with a component" do
    engine = Awsm::Engine.new
    handler = engine.http_handler(engine.load_component(example("greeter")))
    2.times do
      response = handler.call(Awsm::WASI::HTTP::Request.new)
      response.status.should eq 200
      String.new(response.body.read_all).should eq "Hello over HTTP!\n"
      response.close
    end
  end

  it "limits the work of loading components" do
    engine = Awsm::Engine.new(Awsm::Runtime::ExecutionLimits.new(max_compile_work: 20_000_u64))
    bytes = assemble("(component (core module (func #{"nop " * 30_000})))")
    expect_raises(Awsm::Error::WorkLimitExceeded) { engine.load_component(bytes) }
    engine.load_component(assemble("(component (core module (func nop)))"))
  end
end
