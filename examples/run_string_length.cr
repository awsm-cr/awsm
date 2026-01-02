#!/usr/bin/env crystal

# Example: String Length Calculator with Data Segments
# Demonstrates: Data segment initialization, memory operations, loops

require "../src/awsm"

puts "=== String Length Calculator (Data Segments) ===\n"

# Load and parse the module
wasm_bytes = File.read(File.join(__DIR__, "string_length.wasm")).to_slice
puts "Loaded WASM module (#{wasm_bytes.size} bytes)"

mod = Awsm::Binary::Parser.parse(wasm_bytes)
puts "Parsed successfully"
puts "  Data segments: #{mod.data.size}"

# Validate
Awsm::Validation::Validator.validate(mod)
puts "Validated ✓\n"

# Instantiate
linker = Awsm::Runtime::Linker.new
store = Awsm::Runtime::Store.new
instance = linker.instantiate(store, mod)
puts "Instantiated ✓"

# Show the data segment info
puts "\nData segment contents:"
mod.data.each_with_index do |data, i|
  if data.mode.active?
    offset_expr = data.offset.not_nil!
    # Evaluate offset (simple case: i32.const)
    if offset_expr.size == 1 && offset_expr[0].is_a?(Awsm::AST::I32ConstInstruction)
      offset = offset_expr[0].as(Awsm::AST::I32ConstInstruction).value
      text = String.new(data.init)
      puts "  [#{i}] Active at offset #{offset}: \"#{text}\" (#{data.init.size} bytes)"
    end
  end
end

# Read the string from memory to verify it was loaded
memory = store.memory(0_u32)
loaded_string = Bytes.new(12)
memory.read(0_u32, loaded_string)
puts "\nString loaded in memory at offset 0: \"#{String.new(loaded_string)}\""

# Calculate the string length using the WASM function
puts "\n--- Calculating String Length ---\n"

result = instance.call("strlen", [Awsm::Runtime::Value.i32(0)])
length = result[0].as_i32

puts "strlen(0) = #{length}"
puts "Expected: 12 (\"Hello, WASM!\")"
puts length == 12 ? "✓ Correct!" : "✗ Incorrect"

# Test with additional strings written to memory
puts "\n--- Testing with Additional Strings ---\n"

test_strings = [
  {text: "AWSM", offset: 100},
  {text: "Crystal", offset: 200},
  {text: "WebAssembly", offset: 300},
]

test_strings.each do |test|
  # Write string to memory (with null terminator)
  data = (test[:text] + "\0").to_slice
  memory.write(test[:offset].to_u32, data)

  # Calculate length
  result = instance.call("strlen", [Awsm::Runtime::Value.i32(test[:offset])])
  length = result[0].as_i32

  expected = test[:text].size
  status = length == expected ? "✓" : "✗"
  puts "#{status} strlen(#{test[:offset]}) = #{length} (expected #{expected}) for \"#{test[:text]}\""
end

puts "\n=== Example Complete ===\n"
puts "This example demonstrates:"
puts "- Data segment initialization (pre-loading strings into memory)"
puts "- Memory read operations (i32.load8_u)"
puts "- Loop constructs for iteration"
puts "- String processing in WASM"
