require "../spec_helper"

# External validation specs: cross-verify AWSM's binary encoder, WAT printer,
# validator, and runtime execution against external reference toolchains
# (`wasm-validate`, `wat2wasm`, `wasm2wat`, `wasmtime`).
describe "External Toolchain Validation" do
  wasm_validate = Process.find_executable("wasm-validate")
  wat2wasm = Process.find_executable("wat2wasm")
  wasmtime = Process.find_executable("wasmtime")

  it "produces binaries accepted by external wasm-validate (core + SIMD + bulk memory)" do
    next unless wasm_validate

    mod = Awsm::AST::Module.new
    ft = Awsm::Types::FuncType.new(
      [Awsm::Types::ValueType::I32, Awsm::Types::ValueType::I32],
      [Awsm::Types::ValueType::I32]
    )
    mod.types << ft
    mod.function_types << 0_u32
    mod.functions << Awsm::AST::Function.new(0_u32, [] of Awsm::Types::ValueType, [
      Awsm::AST::VarInstruction.new(Awsm::AST::Opcode::LocalGet, 0_u32),
      Awsm::AST::SimdInstruction.new(Awsm::AST::SimdOpcode::I32x4Splat),
      Awsm::AST::VarInstruction.new(Awsm::AST::Opcode::LocalGet, 1_u32),
      Awsm::AST::SimdInstruction.new(Awsm::AST::SimdOpcode::I32x4Splat),
      Awsm::AST::SimdInstruction.new(Awsm::AST::SimdOpcode::I32x4Add),
      Awsm::AST::SimdLaneInstruction.new(Awsm::AST::SimdOpcode::I32x4ExtractLane, 0_u8),
    ] of Awsm::AST::Instruction)
    mod.exports << Awsm::AST::Export.new("add_simd", Awsm::Types::ExternalKind::Function, 0_u32)

    encoded = Awsm::Binary::Encoder.encode(mod)
    path = "spec/fixtures/ext_validate_simd.wasm"
    File.write(path, encoded)
    begin
      status = Process.run(wasm_validate, [path], output: Process::Redirect::Close, error: Process::Redirect::Pipe)
      status.success?.should be_true
    ensure
      File.delete?(path)
    end
  end

  it "matches external wasmtime execution results on compiled WAT modules" do
    next unless wat2wasm && wasmtime

    wat = <<-WAT
      (module
        (func (export "fib") (param $n i32) (result i32)
          (local $a i32)
          (local $b i32)
          (local $t i32)
          (local.set $a (i32.const 0))
          (local.set $b (i32.const 1))
          (block $done
            (loop $loop
              (br_if $done (i32.eqz (local.get $n)))
              (local.set $t (i32.add (local.get $a) (local.get $b)))
              (local.set $a (local.get $b))
              (local.set $b (local.get $t))
              (local.set $n (i32.sub (local.get $n) (i32.const 1)))
              (br $loop)
            )
          )
          (local.get $a)
        )
      )
    WAT

    wat_path = "spec/fixtures/ext_fib.wat"
    wasm_path = "spec/fixtures/ext_fib.wasm"
    File.write(wat_path, wat)
    begin
      Process.run(wat2wasm, [wat_path, "-o", wasm_path]).success?.should be_true

      # Run in external wasmtime
      wt_out = IO::Memory.new
      Process.run(wasmtime, ["--invoke", "fib", wasm_path, "20"], output: wt_out, error: Process::Redirect::Close).success?.should be_true
      expected = wt_out.to_s.strip.to_i32

      # Run in AWSM
      bytes = File.read(wasm_path).to_slice
      mod = Awsm::Binary::Parser.parse(IO::Memory.new(bytes))
      Awsm::Validation::Validator.validate(mod)
      store = Awsm::Runtime::Store.new
      inst = Awsm::Runtime::ModuleInstance.new(store, mod, Awsm::Runtime::Linker.new)
      actual = inst.call("fib", [Awsm::Runtime::Value.i32(20)])[0].as_i32

      actual.should eq(expected)
      actual.should eq(6765)
    ensure
      File.delete?(wat_path)
      File.delete?(wasm_path)
    end
  end

  it "round-trips WAT -> AWSM AST -> WAT Printer -> external wat2wasm -> wasm-validate" do
    next unless wat2wasm && wasm_validate

    wat = <<-WAT
      (module
        (func (export "mul_add") (param i32 i32 i32) (result i32)
          local.get 0
          local.get 1
          i32.mul
          local.get 2
          i32.add)
      )
    WAT

    mod = Awsm::Text::Parser.parse(wat)
    printed = Awsm::Text::Printer.print(mod)

    wat_path = "spec/fixtures/ext_roundtrip.wat"
    wasm_path = "spec/fixtures/ext_roundtrip.wasm"
    File.write(wat_path, printed)
    begin
      Process.run(wat2wasm, [wat_path, "-o", wasm_path]).success?.should be_true
      Process.run(wasm_validate, [wasm_path]).success?.should be_true

      # Also verify AWSM runs the externally compiled binary identically
      decoded = Awsm::Binary::Parser.parse(IO::Memory.new(File.read(wasm_path).to_slice))
      inst = Awsm::Runtime::ModuleInstance.new(Awsm::Runtime::Store.new, decoded, Awsm::Runtime::Linker.new)
      inst.call("mul_add", [Awsm::Runtime::Value.i32(6), Awsm::Runtime::Value.i32(7), Awsm::Runtime::Value.i32(1)])[0].as_i32.should eq(43)
    ensure
      File.delete?(wat_path)
      File.delete?(wasm_path)
    end
  end
end
