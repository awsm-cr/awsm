require "../spec_helper"

describe "WASM Integration" do
  describe "simple add function" do
    it "parses, validates, and executes" do
      # WASM module with a simple add function: (i32, i32) -> i32
      wasm_bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D, # Magic
        0x01, 0x00, 0x00, 0x00, # Version

        # Type section
        0x01,             # Section ID
        0x07,             # Size
        0x01,             # 1 type
        0x60,             # func
        0x02, 0x7F, 0x7F, # 2 params: i32, i32
        0x01, 0x7F,       # 1 result: i32

        # Function section
        0x03, 0x02, 0x01, 0x00, # 1 function, type 0

        # Export section
        0x07,             # Section ID
        0x07,             # Size
        0x01,             # 1 export
        0x03,             # Name length
        0x61, 0x64, 0x64, # "add"
        0x00,             # Export kind: function
        0x00,             # Function index 0

        # Code section
        0x0A,       # Section ID
        0x09,       # Size
        0x01,       # 1 function
        0x07,       # Body size
        0x00,       # 0 locals
        0x20, 0x00, # local.get 0
        0x20, 0x01, # local.get 1
        0x6A,       # i32.add
        0x0B,       # end
      ]

      # Parse the module
      mod = Awsm::Binary::Parser.parse(wasm_bytes)

      # Validate the module
      Awsm::Validation::Validator.validate(mod)

      # Create runtime store
      store = Awsm::Runtime::Store.new

      # Add the function to the store
      func_type = mod.types[0]
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      func_idx = store.add_function(wasm_func)

      # Create executor and execute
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
      # WASM module: () -> i32
      # Sets a local to 42 and returns it
      wasm_bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: () -> i32
        0x01, 0x05, 0x01, 0x60, 0x00, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code with local variable
        0x0A,       # Section ID
        0x0A,       # Size
        0x01,       # 1 function
        0x08,       # Body size
        0x01,       # 1 local declaration
        0x01, 0x7F, # 1 local of type i32
        0x41, 0x2A, # i32.const 42
        0x21, 0x00, # local.set 0
        0x20, 0x00, # local.get 0
        0x0B,       # end
      ]

      mod = Awsm::Binary::Parser.parse(wasm_bytes)
      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types[0]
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
      # WASM module: (i32, i32) -> i32
      # Computes (a + b) * 2
      wasm_bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: (i32, i32) -> i32
        0x01, 0x06, 0x01, 0x60, 0x02, 0x7F, 0x7F, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code section
        0x0A,       # Section ID
        0x0C,       # Size
        0x01,       # 1 function
        0x0A,       # Body size
        0x00,       # 0 locals
        0x20, 0x00, # local.get 0
        0x20, 0x01, # local.get 1
        0x6A,       # i32.add
        0x41, 0x02, # i32.const 2
        0x6C,       # i32.mul
        0x0B,       # end
      ]

      mod = Awsm::Binary::Parser.parse(wasm_bytes)
      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types[0]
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
      # WASM module: (i32, i32) -> i32
      # Returns 1 if a < b, else 0
      wasm_bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: (i32, i32) -> i32
        0x01, 0x06, 0x01, 0x60, 0x02, 0x7F, 0x7F, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code section
        0x0A,       # Section ID
        0x09,       # Size
        0x01,       # 1 function
        0x07,       # Body size
        0x00,       # 0 locals
        0x20, 0x00, # local.get 0
        0x20, 0x01, # local.get 1
        0x48,       # i32.lt_s
        0x0B,       # end
      ]

      mod = Awsm::Binary::Parser.parse(wasm_bytes)
      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types[0]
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
      # WASM module with memory: stores a value and reads it back
      wasm_bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: () -> i32
        0x01, 0x05, 0x01, 0x60, 0x00, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Memory section
        0x05, 0x03, 0x01, 0x00, 0x01, # 1 memory, min=1 page

        # Code section
        0x0A,             # Section ID
        0x11,             # Size
        0x01,             # 1 function
        0x0F,             # Body size
        0x00,             # 0 locals
        0x41, 0x00,       # i32.const 0 (address)
        0x41, 0x2A,       # i32.const 42 (value)
        0x36, 0x02, 0x00, # i32.store align=2 offset=0
        0x41, 0x00,       # i32.const 0 (address)
        0x28, 0x02, 0x00, # i32.load align=2 offset=0
        0x0B,             # end
      ]

      mod = Awsm::Binary::Parser.parse(wasm_bytes)
      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new

      # Add memory to store
      limits = Awsm::Types::Limits.new(min: 1_u32, max: nil)
      memory = Awsm::Runtime::Memory.new(limits)
      store.add_memory(memory)

      # Add function to store
      func_type = mod.types[0]
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)
      results = executor.execute_function(wasm_func, [] of Awsm::Runtime::Value)

      results[0].as_i32.should eq(42)
    end
  end

  describe "control flow" do
    it "executes loop with br_if" do
      # WASM module: () -> i32
      # Loop that counts from 0 to 10
      wasm_bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: () -> i32
        0x01, 0x05, 0x01, 0x60, 0x00, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code section
        0x0A,       # Section ID
        0x14,       # Size (20 bytes)
        0x01,       # 1 function
        0x12,       # Body size (18 bytes)
        0x01,       # 1 local declaration
        0x01, 0x7F, # 1 local of type i32
        0x41, 0x00, # i32.const 0
        0x21, 0x00, # local.set 0
        0x03, 0x40, # loop (empty block type)
        0x20, 0x00, # local.get 0
        0x41, 0x01, # i32.const 1
        0x6A,       # i32.add
        0x22, 0x00, # local.tee 0
        0x41, 0x0A, # i32.const 10
        0x48,       # i32.lt_s
        0x0D, 0x00, # br_if 0
        0x0B,       # end (loop)
        0x20, 0x00, # local.get 0
        0x0B,       # end (function)
      ]

      mod = Awsm::Binary::Parser.parse(wasm_bytes)
      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types[0]
      wasm_func = Awsm::Runtime::Store::WasmFunction.new(func_type, mod.functions[0])
      store.add_function(wasm_func)

      executor = Awsm::Runtime::Executor.new(store)
      results = executor.execute_function(wasm_func, [] of Awsm::Runtime::Value)

      results.size.should eq(1)
      results[0].as_i32.should eq(10)
    end

    it "executes if/else conditionals" do
      # WASM module: (i32) -> i32
      # Returns 42 if input >= 5, otherwise returns input * 2
      wasm_bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: (i32) -> i32
        0x01, 0x06, 0x01, 0x60, 0x01, 0x7F, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code section
        0x0A,       # Section ID
        0x15,       # Size (21 bytes)
        0x01,       # 1 function
        0x13,       # Body size (19 bytes)
        0x00,       # 0 locals
        0x20, 0x00, # local.get 0
        0x41, 0x05, # i32.const 5
        0x4E,       # i32.ge_s
        0x04, 0x7F, # if (result i32)
        0x41, 0x2A, # i32.const 42
        0x05,       # else
        0x20, 0x00, # local.get 0
        0x41, 0x02, # i32.const 2
        0x6C,       # i32.mul
        0x0B,       # end (if)
        0x0B,       # end (function)
      ]

      mod = Awsm::Binary::Parser.parse(wasm_bytes)
      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types[0]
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
      # WASM module: (i32) -> i32
      # Computes factorial using a loop with early return for n < 2
      wasm_bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: (i32) -> i32
        0x01, 0x06, 0x01, 0x60, 0x01, 0x7F, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code section
        0x0A,       # Section ID
        0x26,       # Size (38 bytes)
        0x01,       # 1 function
        0x24,       # Body size (36 bytes)
        0x01,       # 1 local declaration
        0x01, 0x7F, # 1 local of type i32 (accumulator)
        0x20, 0x00, # local.get 0
        0x41, 0x02, # i32.const 2
        0x48,       # i32.lt_s (n < 2?)
        0x04, 0x7F, # if (result i32)
        0x41, 0x01, # i32.const 1
        0x05,       # else
        0x41, 0x01, # i32.const 1
        0x21, 0x01, # local.set 1 (acc = 1)
        0x03, 0x40, # loop
        0x20, 0x01, # local.get 1
        0x20, 0x00, # local.get 0
        0x6C,       # i32.mul
        0x21, 0x01, # local.set 1 (acc *= n)
        0x20, 0x00, # local.get 0
        0x41, 0x01, # i32.const 1
        0x6B,       # i32.sub
        0x22, 0x00, # local.tee 0 (n--)
        0x41, 0x01, # i32.const 1
        0x4A,       # i32.gt_s (n > 1?)
        0x0D, 0x00, # br_if 0
        0x0B,       # end (loop)
        0x20, 0x01, # local.get 1
        0x0B,       # end (if)
        0x0B,       # end (function)
      ]

      mod = Awsm::Binary::Parser.parse(wasm_bytes)
      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types[0]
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
      # WASM module: (i32) -> i32
      # Computes nth fibonacci number with proper base cases
      wasm_bytes = Bytes[
        0x00, 0x61, 0x73, 0x6D,
        0x01, 0x00, 0x00, 0x00,

        # Type: (i32) -> i32
        0x01, 0x06, 0x01, 0x60, 0x01, 0x7F, 0x01, 0x7F,

        # Function section
        0x03, 0x02, 0x01, 0x00,

        # Code section
        0x0A,       # Section ID
        0x33,       # Size (51 bytes)
        0x01,       # 1 function
        0x31,       # Body size (49 bytes)
        0x02,       # 2 local declarations
        0x01, 0x7F, # 1 local of type i32 (a)
        0x01, 0x7F, # 1 local of type i32 (b)
        # Check if n <= 1
        0x20, 0x00, # local.get 0
        0x41, 0x01, # i32.const 1
        0x4C,       # i32.le_s (n <= 1?)
        0x04, 0x7F, # if (result i32)
        0x20, 0x00, # local.get 0 (return n)
        0x05,       # else
        # Initialize: a=0, b=1
        0x41, 0x00, # i32.const 0
        0x21, 0x01, # local.set 1 (a = 0)
        0x41, 0x01, # i32.const 1
        0x21, 0x02, # local.set 2 (b = 1)
        # Loop n-1 times
        0x20, 0x00, # local.get 0
        0x41, 0x01, # i32.const 1
        0x6B,       # i32.sub
        0x21, 0x00, # local.set 0 (n = n-1)
        0x03, 0x40, # loop
        0x20, 0x01, # local.get 1
        0x20, 0x02, # local.get 2
        0x6A,       # i32.add (a + b)
        0x20, 0x02, # local.get 2
        0x21, 0x01, # local.set 1 (a = b)
        0x21, 0x02, # local.set 2 (b = a + b)
        0x20, 0x00, # local.get 0
        0x41, 0x01, # i32.const 1
        0x6B,       # i32.sub
        0x22, 0x00, # local.tee 0 (n--)
        0x41, 0x00, # i32.const 0
        0x4A,       # i32.gt_s (n > 0?)
        0x0D, 0x00, # br_if 0
        0x0B,       # end (loop)
        0x20, 0x02, # local.get 2 (return b)
        0x0B,       # end (if)
        0x0B,       # end (function)
      ]

      mod = Awsm::Binary::Parser.parse(wasm_bytes)
      Awsm::Validation::Validator.validate(mod)

      store = Awsm::Runtime::Store.new
      func_type = mod.types[0]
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
