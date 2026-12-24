require "../spec_helper"

private def compile_module(wat : String) : Awsm::AST::Module
  mod = Awsm::Text::Parser.parse(wat)
  # Normalize through the binary encoder/decoder so these specs exercise the same
  # binary parsing path as real fixtures (without hand-maintaining byte sizes).
  bytes = Awsm::Binary::Encoder.encode(mod)
  Awsm::Binary::Parser.parse(bytes)
end

describe "WASM Integration" do
  describe "simple add function" do
    it "parses, validates, and executes" do
      mod = compile_module(<<-WAT
      (module
        (func (export "add") (param i32 i32) (result i32)
          local.get 0
          local.get 1
          i32.add))
      WAT
      )

      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types.func_type(0)
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)
      args = [
        Awsm::Runtime::Value.i32(10),
        Awsm::Runtime::Value.i32(32),
      ]

      results = executor.execute_function(wasm_func, args)
      results.size.should eq(1)
      results[0].as_i32.should eq(42)
    end
  end

  describe "function with locals" do
    it "executes function with local variables" do
      mod = compile_module(<<-WAT
      (module
        (func (result i32)
          (local i32)
          i32.const 42
          local.set 0
          local.get 0))
      WAT
      )

      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types.func_type(0)
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)
      results = executor.execute_function(wasm_func, [] of Awsm::Runtime::Value)
      results.size.should eq(1)
      results[0].as_i32.should eq(42)
    end
  end

  describe "multiple operations" do
    it "executes multiple arithmetic operations" do
      mod = compile_module(<<-WAT
      (module
        (func (param i32 i32) (result i32)
          local.get 0
          local.get 1
          i32.add
          i32.const 2
          i32.mul))
      WAT
      )

      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types.func_type(0)
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)
      args = [
        Awsm::Runtime::Value.i32(5),
        Awsm::Runtime::Value.i32(10),
      ]
      results = executor.execute_function(wasm_func, args)

      results[0].as_i32.should eq(30) # (5 + 10) * 2 = 30
    end
  end

  describe "comparison operations" do
    it "executes comparison and returns boolean as i32" do
      mod = compile_module(<<-WAT
      (module
        (func (param i32 i32) (result i32)
          local.get 0
          local.get 1
          i32.lt_s))
      WAT
      )

      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types.func_type(0)
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)

      # Test 5 < 10 (should be true = 1)
      args = [
        Awsm::Runtime::Value.i32(5),
        Awsm::Runtime::Value.i32(10),
      ]
      results = executor.execute_function(wasm_func, args)
      results[0].as_i32.should eq(1)

      # Test 10 < 5 (should be false = 0)
      args = [
        Awsm::Runtime::Value.i32(10),
        Awsm::Runtime::Value.i32(5),
      ]
      results = executor.execute_function(wasm_func, args)
      results[0].as_i32.should eq(0)
    end
  end

  describe "memory operations" do
    it "reads and writes to linear memory" do
      mod = compile_module(<<-WAT
      (module
        (memory 1)
        (func (result i32)
          i32.const 0
          i32.const 42
          i32.store
          i32.const 0
          i32.load
          )
        )
      WAT
      )

      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new

      # Runtime instantiation isn’t wired up here yet, so supply memory explicitly.
      limits = Awsm::Types::Limits.new(min: 1_u32, max: nil)
      memory = Awsm::Runtime::Memory.new(limits)
      store.add_memory(memory)

      func_type = mod.types.func_type(0)
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)
      executor.set_instance_addrs(memory_addrs: [0_u32], current_module: mod)
      results = executor.execute_function(wasm_func, [] of Awsm::Runtime::Value)

      results[0].as_i32.should eq(42)
    end
  end

  describe "control flow" do
    it "executes loop with br_if" do
      mod = compile_module(<<-WAT
      (module
        (func (result i32)
          (local i32)
          i32.const 0
          local.set 0
          loop
            block
              local.get 0
              i32.const 1
              i32.add
              local.tee 0
              i32.const 10
              i32.lt_s
              br_if 1
            end
          end
          local.get 0))
      WAT
      )

      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types.func_type(0)
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)
      results = executor.execute_function(wasm_func, [] of Awsm::Runtime::Value)

      results.size.should eq(1)
      results[0].as_i32.should eq(10)
    end

    it "executes if/else conditionals" do
      mod = compile_module(<<-WAT
      (module
        (func (param i32) (result i32)
          local.get 0
          i32.const 5
          i32.ge_s
          if (result i32)
            i32.const 42
            else
              local.get 0
              i32.const 2
              i32.mul
            end))
      WAT
      )

      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types.func_type(0)
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)

      # Test with input < 5
      results = executor.execute_function(wasm_func, [Awsm::Runtime::Value.i32(3)])
      results[0].as_i32.should eq(6) # 3 * 2

      # Test with input >= 5
      results = executor.execute_function(wasm_func, [Awsm::Runtime::Value.i32(7)])
      results[0].as_i32.should eq(42)
    end
  end

  describe "factorial" do
    it "computes factorial iteratively" do
      mod = compile_module(<<-WAT
      (module
        (func (param i32) (result i32)
          (local i32)
          local.get 0
          i32.const 2
          i32.lt_s
          if (result i32)
            i32.const 1
            else
              i32.const 1
              local.set 1
              loop
                local.get 1
                local.get 0
                i32.mul
                local.set 1
                local.get 0
                i32.const 1
                i32.sub
                local.tee 0
                i32.const 1
                i32.gt_s
                br_if 0
              end
              local.get 1
             end))
      WAT
      )

      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types.func_type(0)
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)

      # Test factorial of 5
      results = executor.execute_function(wasm_func, [Awsm::Runtime::Value.i32(5)])
      results[0].as_i32.should eq(120) # 5! = 120

      # Test factorial of 0
      results = executor.execute_function(wasm_func, [Awsm::Runtime::Value.i32(0)])
      results[0].as_i32.should eq(1)

      # Test factorial of 7
      results = executor.execute_function(wasm_func, [Awsm::Runtime::Value.i32(7)])
      results[0].as_i32.should eq(5040) # 7! = 5040
    end
  end

  describe "fibonacci" do
    it "computes fibonacci iteratively" do
      mod = compile_module(<<-WAT
      (module
        (func (param i32) (result i32)
          (local i32 i32)
          local.get 0
          i32.const 1
          i32.le_s
          if (result i32)
            local.get 0
            else
              i32.const 0
              local.set 1
              i32.const 1
              local.set 2
              local.get 0
              i32.const 1
              i32.sub
              local.set 0
              loop
                local.get 1
                local.get 2
                i32.add
                local.get 2
                local.set 1
                local.set 2
                local.get 0
                i32.const 1
                i32.sub
                local.tee 0
                i32.const 0
                i32.gt_s
                br_if 0
              end
              local.get 2
            end
        )
      )
      WAT
      )

      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types.func_type(0)
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)

      # Test fib(0) = 0
      results = executor.execute_function(wasm_func, [Awsm::Runtime::Value.i32(0)])
      results[0].as_i32.should eq(0)

      # Test fib(1) = 1
      results = executor.execute_function(wasm_func, [Awsm::Runtime::Value.i32(1)])
      results[0].as_i32.should eq(1)

      # Test fib(10) = 55
      results = executor.execute_function(wasm_func, [Awsm::Runtime::Value.i32(10)])
      results[0].as_i32.should eq(55)
    end
  end

  describe "host function calls" do
    it "calls host function from WASM" do
      # For now, test the linker API directly without full module instantiation
      # This validates Phase 5 core functionality
      store = Awsm::Runtime::Store.new

      # Create a simple function type
      func_type = Awsm::Types::FuncType.new(
        Awsm::Types::ResultType.new([Awsm::Types::ValueType::I32]),
        Awsm::Types::ResultType.new([Awsm::Types::ValueType::I32])
      )

      # Create a linker and define a host function
      linker = Awsm::Runtime::Linker.new
      linker.define_func_i32_i32("env", "double") do |x|
        x * 2
      end

      # Verify we can retrieve the import
      import_value = linker.get("env", "double")
      import_value.should_not be_nil

      if func = import_value.as?(Awsm::Runtime::Store::HostFunction)
        # Call the host function directly
        result = func.invoke([Awsm::Runtime::Value.i32(21)])
        result[0].as_i32.should eq(42)
      else
        fail "Expected HostFunction"
      end
    end
  end
end
