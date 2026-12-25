require "../spec_helper"

private ADD = %[(module (func (export "add") (param i32 i32) (result i32) local.get 0 local.get 1 i32.add))]

private HELLO = File.join(__DIR__, "../../examples/preview1/hello.wasm")

describe Awsm::Engine do
  it "loads binary and text files by content" do
    engine = Awsm::Engine.new
    text = engine.load_wat(ADD)
    {"add.wat" => ADD.to_slice, "add.wasm" => Awsm::Binary::Encoder.encode(text.module)}.each do |name, content|
      path = File.tempname(name)
      File.write(path, content)
      begin
        engine.load_file(path).module.exports.map(&.name).should eq(["add"])
      ensure
        File.delete(path)
      end
    end
  end

  it "returns the same module for the same source" do
    engine = Awsm::Engine.new
    engine.load_wat(ADD).should be(engine.load_wat(ADD))
    bytes = Awsm::Binary::Encoder.encode(engine.load_wat(ADD).module)
    engine.load_bytes(bytes).should be(engine.load_bytes(bytes.dup))
    engine.load_bytes(bytes).should_not be(engine.load_wat(ADD))
  end

  it "keeps no more modules than its cache size" do
    engine = Awsm::Engine.new(cache_size: 1)
    first = engine.load_wat(ADD)
    engine.load_wat("(module)")
    engine.load_wat(ADD).should_not be(first)

    uncached = Awsm::Engine.new(cache_size: 0)
    uncached.load_wat(ADD).should_not be(uncached.load_wat(ADD))
  end

  it "is not affected by changes to loaded bytes" do
    engine = Awsm::Engine.new
    bytes = Awsm::Binary::Encoder.encode(engine.load_wat(ADD).module).dup
    engine.load_bytes(bytes)
    bytes[0] = 1_u8
    expect_raises(Awsm::Error::ParseError) { engine.load_bytes(bytes) }
  end

  it "rejects invalid modules when loading" do
    engine = Awsm::Engine.new
    expect_raises(Awsm::Error::ValidationError) do
      engine.load_wat(%[(module (func (export "f") (result i32) i64.const 1))])
    end
    expect_raises(Awsm::Error::ParseError) { engine.load_bytes(Bytes[0, 0x61, 0x73, 0x6e, 1, 0, 0, 0]) }
  end

  it "links imports defined on the linker" do
    engine = Awsm::Engine.new
    mod = engine.load_file(File.join(__DIR__, "../../examples/preview1/simple_add.wasm"))
    instance = engine.instantiate(mod, &.define("env", "add_ten", ->(x : Int32) { x + 10 }))
    instance.call("double_plus_ten", 7).map(&.as_i32).should eq([24])
    expect_raises(Awsm::Error::ImportError) { engine.instantiate(mod) }
  end

  it "applies its limits" do
    limits = Awsm::Runtime::ExecutionLimits.new(max_instructions: 1000_u64)
    engine = Awsm::Engine.new(limits)
    engine.limits.should eq(limits)
    instance = engine.instantiate(engine.load_wat(%[(module (func (export "spin") loop br 0 end))]))
    expect_raises(Awsm::Runtime::GasExhausted) { instance.call("spin") }
  end

  describe Awsm::Engine::Instance do
    it "passes numbers and values, and checks them" do
      engine = Awsm::Engine.new
      add = engine.instantiate(engine.load_wat(ADD))
      add.call("add", 5, 3).map(&.as_i32).should eq([8])
      add.call("add", Awsm::Value.i32(1), 2).map(&.as_i32).should eq([3])
      expect_raises(Awsm::Error::WrongNumberOfArguments) { add.call("add", 5) }
      expect_raises(Awsm::Error::RuntimeError, "expects") { add.call("add", 5, 3_i64) }
      expect_raises(Awsm::Error::ExportNotFound) { add.call("sub", 1, 2) }

      wide = engine.instantiate(engine.load_wat(<<-WAT))
        (module (memory 1) (export "memory" (memory 0))
          (func (export "all") (param i64 f32 f64) (result f64)
            local.get 0 f64.convert_i64_s local.get 1 f64.promote_f32 local.get 2 f64.add f64.add))
        WAT
      wide.call("all", 1_i64, 2.5_f32, 4.0).map(&.as_f64).should eq([7.5])
      expect_raises(Awsm::Error::NotAFunction) { wide.call("memory") }
      wide.memory?.should_not be_nil
      wide.memory?("other").should be_nil
      wide.exports_function?("all").should be_true
      wide.exports_function?("memory").should be_false
      wide.runtime.exports.keys.should eq(["memory", "all"])
    end

    it "runs a WASI program and returns its exit code" do
      engine = Awsm::Engine.new
      output = IO::Memory.new
      instance = engine.instantiate_wasi(engine.load_file(HELLO)) { |config| config.stdout = output }
      instance.run.should eq(0)
      output.to_s.should eq("Hello, World!\n")

      exit_code = engine.load_wat(<<-WAT)
        (module (import "wasi_snapshot_preview1" "proc_exit" (func (param i32)))
          (memory 1) (export "memory" (memory 0))
          (func i32.const 42 call 0) (export "_start" (func 1)))
        WAT
      engine.instantiate_wasi(exit_code, Awsm::WASI::Config.new).run.should eq(42)
      expect_raises(Awsm::WASI::Exit) { engine.instantiate_wasi(exit_code, Awsm::WASI::Config.new).call("_start") }
    end

    it "falls back to main and reports a missing entry point" do
      engine = Awsm::Engine.new
      engine.instantiate(engine.load_wat(%[(module (func (export "main") (result i32) i32.const 7))])).run.should eq(7)
      expect_raises(Awsm::Error::ExportNotFound) { engine.instantiate(engine.load_wat("(module)")).run }
    end

    it "runs programs with threads if they may have any" do
      engine = Awsm::Engine.new
      mod = engine.load_wat(<<-WAT)
        (module
          (import "env" "memory" (memory 1 1 shared))
          (import "wasi" "thread-spawn" (func $spawn (param i32) (result i32)))
          (func $start (drop (i32.atomic.rmw.add (i32.const 0) (i32.const 100))))
          (start $start)
          (func (export "wasi_thread_start") (param i32 i32)
            (drop (i32.atomic.rmw.add (i32.const 0) (i32.const 1)))
            (drop (memory.atomic.notify (i32.const 0) (i32.const 1)))
            (if (i32.eqz (local.get 1)) (then unreachable)))
          (func (export "run") (param i32) (result i32)
            (drop (call $spawn (local.get 0)))
            (drop (memory.atomic.wait32 (i32.const 4) (i32.const 0) (i64.const 50_000_000)))
            (i32.atomic.load (i32.const 0)))
          (func (export "main") (result i32) (i32.atomic.load (i32.const 0))))
        WAT
      expect_raises(Awsm::Error::ImportError) { engine.instantiate_wasi(mod, Awsm::WASI::Config.new) }
      # An instance for each thread, each of which runs the start function.
      instance = engine.instantiate_wasi(mod, &.max_threads=(1))
      instance.call("run", 1).first.as_i32.should eq(201)
      instance.run.should eq(201)

      instance = engine.instantiate_wasi(mod, &.max_threads=(1))
      expect_raises(Awsm::Error::Trap, "unreachable") { instance.call("run", 0) }
      expect_raises(Awsm::Error::Trap, "unreachable") { instance.run }

      # Modules without threads do not notice.
      engine.instantiate_wasi(engine.load_file(HELLO), &.max_threads=(1)).run.should eq(0)
      no_start = engine.load_wat(%[(module (import "wasi" "thread-spawn" (func (param i32) (result i32))))])
      expect_raises(Awsm::Error::ImportError, "wasi_thread_start") { engine.instantiate_wasi(no_start, &.max_threads=(1)) }
    end

    it "combines WASI with other imports" do
      engine = Awsm::Engine.new
      mod = engine.load_wat(%[(module (import "env" "code" (func (result i32))) (func (result i32) call 0) (export "main" (func 1)))])
      instance = engine.instantiate_wasi(mod, Awsm::WASI::Config.new, &.define("env", "code", -> { 9 }))
      instance.run.should eq(9)
      instance.close
    end
  end

  it "limits the work of loading" do
    engine = Awsm::Engine.new(Awsm::Runtime::ExecutionLimits.new(max_compile_work: 20_000_u64))
    long = "(module (func (export \"f\") #{"nop " * 30_000}))"
    expect_raises(Awsm::Error::WorkLimitExceeded) { engine.load_wat(long) }
    bytes = Awsm::Binary::Encoder.encode(Awsm::Text::Parser.parse(long))
    expect_raises(Awsm::Error::WorkLimitExceeded) { engine.load_bytes(bytes) }
    # Every load may take as much, and nothing is left of the ones that failed.
    3.times { |i| engine.load_wat("(module (func #{"nop " * (4000 + i)}))") }
    expect_raises(Awsm::Error::WorkLimitExceeded) { engine.load_wat(long) }
    # Compiling counts for the store of the instance.
    instance = engine.instantiate(Awsm::Engine.new.load_bytes(bytes))
    expect_raises(Awsm::Error::WorkLimitExceeded) { instance.call("f") }
  end

  it "only allows the shared-everything-threads proposal if told to" do
    text = %[(module (global (export "g") (shared mut i32) (i32.const 1)))]
    bytes = Awsm::Binary::Encoder.encode(Awsm::Text::Parser.parse(text))
    engine = Awsm::Engine.new
    engine.shared_everything?.should be_false
    expect_raises(Awsm::Error::ValidationError, "require the shared-everything-threads proposal") { engine.load_wat(text) }
    expect_raises(Awsm::Error::ValidationError, "require the shared-everything-threads proposal") { engine.load_bytes(bytes) }
    engine = Awsm::Engine.new(shared_everything: true)
    engine.shared_everything?.should be_true
    {engine.load_wat(text), engine.load_bytes(bytes)}.each { |mod| engine.instantiate(mod).runtime.export?("g").should be_a(Awsm::Runtime::Global) }
  end

  it "lets other fibers stop loading" do
    result = Channel(Exception?).new(1)
    Fiber::ExecutionContext::Concurrent.new("load").spawn do
      limit = Awsm::WorkLimit.new
      spawn { limit.interrupt }
      limit.apply { Awsm::Engine.new.load_wat("(module (func #{"nop " * 60_000}))") }
      result.send(nil)
    rescue ex
      result.send(ex)
    end
    result.receive.should be_a(Awsm::Error::WorkInterrupted)
  end

  it "limits the memory of all its instances together" do
    budget = Awsm::Runtime::MemoryBudget.new(10_u64 << 16)
    engine = Awsm::Engine.new(memory_budget: budget)
    engine.memory_budget.should be(budget)
    mod = engine.load_wat("(module (memory 4) (func (export \"_start\")))")
    kept = Array.new(2) { engine.instantiate(mod) }
    budget.used.should eq 8_u64 << 16
    expect_raises(Awsm::Error::RuntimeError, "budget") { engine.instantiate_wasi(mod, Awsm::WASI::Config.new) }
    kept.size.should eq 2

    # Those that ended make room.
    engine = Awsm::Engine.new(memory_budget: Awsm::Runtime::MemoryBudget.new(100_u64 << 16))
    200.times { engine.instantiate_wasi(mod, Awsm::WASI::Config.new).run.should eq 0 }
  end
end
