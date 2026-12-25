require "../spec_helper"

# What wabt, an independent implementation, makes of our output.
private module Wabt
  def self.run(tool : String, *args : String) : Nil
    path = Process.find_executable(tool) || pending!("wabt is not installed")
    error = IO::Memory.new
    status = Process.run(path, args.to_a, error: error)
    fail "#{tool}: #{error}" unless status.success?
  end
end

private def with_files(& : String, String ->) : Nil
  directory = File.tempname("awsm-wabt")
  Dir.mkdir(directory)
  begin
    yield File.join(directory, "module.wat"), File.join(directory, "module.wasm")
  ensure
    FileUtils.rm_rf(directory)
  end
end

private MODULE = <<-WAT
  (module
    (memory 1)
    (data "abc")
    (func (export "mul_add") (param i32 i32 i32) (result i32)
      local.get 0 i32x4.splat local.get 1 i32x4.splat i32x4.mul i32x4.extract_lane 0
      local.get 2 i32.add)
    (func (export "init") i32.const 0 i32.const 0 i32.const 3 memory.init 0))
  WAT

describe "wabt" do
  it "accepts the binaries of modules" do
    with_files do |_, binary|
      File.write(binary, Awsm::Binary::Encoder.encode(Awsm::Text::Parser.parse(MODULE)))
      Wabt.run("wasm-validate", binary)
    end
  end

  it "reads the text of modules as the same module" do
    with_files do |text, binary|
      File.write(text, Awsm::Text::Printer.print(Awsm::Text::Parser.parse(MODULE)))
      Wabt.run("wat2wasm", text, "-o", binary)
      engine = Awsm::Engine.new
      instance = engine.instantiate(engine.load_file(binary))
      instance.call("mul_add", 6, 7, 1).map(&.as_i32).should eq [43]
    end
  end
end
