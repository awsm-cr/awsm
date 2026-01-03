# AWSM Examples

This directory contains practical examples demonstrating various features of the AWSM WebAssembly runtime.

## Quick Start: Run Command ⚡

The easiest way to execute WebAssembly modules is with the `awsm run` command:

```bash
# Build the CLI
crystal build src/cli_main.cr -o bin/awsm

# Run a WASM module
./bin/awsm run -i examples/hello.wasm

# With arguments and environment
./bin/awsm run -i examples/hello.wasm --env FOO=bar arg1 arg2
```

**📖 See [RUN_EXAMPLES.md](RUN_EXAMPLES.md) for complete run command documentation and examples.**

## Running Programmatic Examples

For examples that demonstrate the API, run them from the project root directory:

```bash
crystal run examples/example_name.cr
```

## Available Examples

### 1. `run_factorial.cr` - Recursive Factorial Calculator ⭐

**Demonstrates:**
- WASM→WASM function calls (recursion)
- Proper execution context management
- Conditional branching (if/then/else)
- Integer arithmetic operations

**WASM Module:** `factorial.wat` / `factorial.wasm`
- Pure WASM module with no imports
- Recursive function that calculates factorial(n)
- Uses conditional branching and multiplication

**Output:**
```
=== Recursive Factorial Calculator ===
...
✓ factorial(0) = 1 (expected 1)
✓ factorial(1) = 1 (expected 1)
✓ factorial(5) = 120 (expected 120)
✓ factorial(10) = 3628800 (expected 3628800)
```

**Why This Matters:** Recursion is fundamental to WASM programs. This example proves that function calls, stack management, and execution context switching work correctly.

### 2. `run_string_length.cr` - String Length Calculator with Data Segments

**Demonstrates:**
- Data segment initialization (pre-loading strings into memory)
- Memory read operations (i32.load8_u)
- Loop constructs for iteration
- String processing in WASM

**WASM Module:** `string_length.wat` / `string_length.wasm`
- Contains a data segment with "Hello, WASM!" pre-loaded at offset 0
- Exports `strlen` function that counts bytes until null terminator
- Demonstrates both pre-loaded and runtime-written strings

**Output:**
```
=== String Length Calculator (Data Segments) ===
...
String loaded in memory at offset 0: "Hello, WASM!"
strlen(0) = 12
✓ Correct!
✓ strlen(100) = 4 (expected 4) for "AWSM"
✓ strlen(200) = 7 (expected 7) for "Crystal"
```

**Why This Matters:** Data segments are how WASM modules include constants, string literals, and initialized data. This is essential for real-world programs.

### 3. `run_simple_add.cr` - WASM Module with Host Function Imports

**Demonstrates:**
- Loading and parsing WASM binary modules
- Registering host functions via the Linker API
- Module instantiation with imports
- Calling exported WASM functions
- WASM→host function calls

**WASM Module:** `simple_add.wat` / `simple_add.wasm`
- Imports a host function `env.add_ten` that adds 10 to a number
- Exports `double_plus_ten` which doubles input and adds 10 using the host function

**Output:**
```
=== WASM Module with Imports Example ===
...
Host function called with: 14
Host function returning: 24
Result: 24
✓ Success! The WASM module correctly used the host function.
```

### 4. `fiber_demo.cr` - Fiber-Aware Host Functions

**Demonstrates:**
- Crystal's fiber scheduler integration
- Concurrent WASM→host function calls
- Automatic fiber yielding during I/O operations
- Stateful operations across yield points
- Real file I/O, simulated network requests
- Resource management with async operations

**Key Feature:** Shows how host functions can use Crystal's standard library (File I/O, channels, etc.) without any special runtime support. Fiber yielding happens automatically.

**Demos Included:**
1. Basic fiber yielding with async operations
2. Real file I/O (concurrent file reads)
3. Simulated network requests (HTTP-like operations)
4. Stateful resource management

**Output:**
```
=== AWSM Fiber Integration Demo ===
...
Key Takeaways:
1. Host functions can perform I/O operations that yield the fiber
2. Multiple WASM→host calls run concurrently without blocking each other
3. Crystal's standard library I/O (File, HTTP, etc.) just works
```

### 5. `inspect_module.cr` - Module Inspection Tool

**Demonstrates:**
- Binary format parsing
- Module structure inspection
- Examining sections, imports, exports
- Instruction disassembly

**Usage:**
```bash
crystal run examples/inspect_module.cr
```

## WAT Files

The examples include WebAssembly Text format (`.wat`) files alongside their compiled binary (`.wasm`) versions:

- `factorial.wat` - Recursive factorial calculator
- `string_length.wat` - String processing with data segments
- `simple_add.wat` - Host function import example

To recompile WAT files to WASM, use the `wat2wasm` tool from the [WebAssembly Binary Toolkit (WABT)](https://github.com/WebAssembly/wabt):

```bash
wat2wasm examples/factorial.wat -o examples/factorial.wasm
```

## Creating Your Own Examples

### Template for Pure WASM Module (No Imports)

```crystal
#!/usr/bin/env crystal

require "../src/awsm"

# Load and parse
wasm_bytes = File.read(File.join(__DIR__, "your_module.wasm")).to_slice
mod = Awsm::Binary::Parser.parse(wasm_bytes)

# Validate
Awsm::Validation::Validator.validate(mod)

# Instantiate
linker = Awsm::Runtime::Linker.new
store = Awsm::Runtime::Store.new
instance = linker.instantiate(store, mod)

# Call exported function
result = instance.call("function_name", [Awsm::Runtime::Value.i32(42)])
puts "Result: #{result[0].as_i32}"
```

### Template for Module with Host Functions

```crystal
#!/usr/bin/env crystal

require "../src/awsm"

# Load and parse
wasm_bytes = File.read(File.join(__DIR__, "your_module.wasm")).to_slice
mod = Awsm::Binary::Parser.parse(wasm_bytes)

# Validate
Awsm::Validation::Validator.validate(mod)

# Create linker and register host functions
linker = Awsm::Runtime::Linker.new

# Register a host function: (i32) -> (i32)
linker.define_func_i32_i32("env", "my_function") do |x|
  x * 2  # Your host code here
end

# Or use the generic method for other signatures
func_type = Awsm::FuncType.new(
  Awsm::ResultType.new([Awsm::ValueType::I32, Awsm::ValueType::I32]),
  Awsm::ResultType.new([Awsm::ValueType::I32])
)
linker.define_function("env", "add", func_type) do |args|
  result = args[0].as_i32 + args[1].as_i32
  [Awsm::Runtime::Value.i32(result)]
end

# Instantiate
store = Awsm::Runtime::Store.new
instance = linker.instantiate(store, mod)

# Call exported function
result = instance.call("exported_func", [Awsm::Runtime::Value.i32(42)])
puts "Result: #{result[0].as_i32}"
```

## What's Implemented

The AWSM runtime currently supports:

✅ **Phase 1: Core WASM Foundation**
- Full WASM binary format parser
- All instruction types (200+ opcodes)
- Module validation

✅ **Phase 2: Validation**
- Type checking
- Control flow validation
- Unreachable code handling

✅ **Phase 3: Core Interpreter**
- All numeric instructions (i32/i64/f32/f64)
- Memory operations (load/store)
- Control flow (block, loop, if, br, br_if, br_table, return)
- **WASM→WASM function calls (including recursion)**

✅ **Phase 4: Full Core Instruction Set**
- Table operations (table.get, table.set)
- Reference types (funcref, externref)
- Indirect calls (call_indirect)
- Type conversions

✅ **Phase 5: Host Function Integration**
- Linker API for import management
- Fiber-aware host functions
- Crystal standard library integration
- Concurrent execution support

## Testing Your Examples

When creating examples, ensure they:

1. Handle errors gracefully
2. Validate modules before execution
3. Include expected output in comments
4. Demonstrate a specific feature clearly
5. Work when run from the project root

## Common Patterns

### Error Handling

```crystal
begin
  result = instance.call("function", args)
  puts "Success: #{result[0].as_i32}"
rescue ex : Awsm::WrongNumberOfArguments
  puts "Error: Wrong number of arguments"
rescue ex : Awsm::TypeMismatch
  puts "Error: Type mismatch"
rescue ex : Awsm::DivisionByZero
  puts "Error: Division by zero"
end
```

### Working with Different Value Types

```crystal
# i32
value_i32 = Awsm::Runtime::Value.i32(42)

# i64
value_i64 = Awsm::Runtime::Value.i64(1234567890_i64)

# f32
value_f32 = Awsm::Runtime::Value.f32(3.14_f32)

# f64
value_f64 = Awsm::Runtime::Value.f64(2.718281828)

# Extract values
result = instance.call("function", [value_i32])
number = result[0].as_i32
```

### Memory Operations

```crystal
# Get memory from instance
memory = store.memory(0_u32)

# Write data
data = "Hello, WASM!".to_slice
memory.write(0_u32, data)

# Read data
bytes = Bytes.new(12)
memory.read(0_u32, bytes)
puts String.new(bytes)
```

## Contributing Examples

When adding new examples:

1. Create both the runner script (`.cr`) and any required WASM files
2. Include the WAT source for transparency
3. Document what the example demonstrates
4. Include expected output in the file comments
5. Test from the project root directory
6. Update this README with your example

## Next Steps

Future enhancements planned:

- Data segment initialization (loading initial memory)
- Element segment initialization (loading initial tables)
- Start function support (auto-run on instantiation)
- Component Model support (WIT, Canonical ABI)
- WASI implementation (filesystem, networking, etc.)
