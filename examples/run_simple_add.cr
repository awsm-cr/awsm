#!/usr/bin/env crystal

# Example: Loading and running a WASM module with host function imports
# This demonstrates the complete flow of:
# 1. Loading a WASM module
# 2. Registering host functions via Linker
# 3. Instantiating the module with imports
# 4. Calling exported WASM functions

require "../src/awsm"

puts "=== WASM Module with Imports Example ===\n"

# Load the WASM module
wasm_bytes = File.read("examples/simple_add.wasm").to_slice
puts "Loaded WASM module (#{wasm_bytes.size} bytes)"

# Parse the module
mod = Awsm::Binary::Parser.parse(wasm_bytes)
puts "Parsed module successfully"
puts "  Types: #{mod.types.size}"
puts "  Imports: #{mod.imports.size}"
puts "  Functions: #{mod.functions.size}"
puts "  Exports: #{mod.exports.size}"

# Show import details
puts "\nImport details:"
mod.imports.each do |import|
  puts "  #{import.module_name}.#{import.name} (#{import.kind})"
end

# Validate the module
Awsm::Validation::Validator.validate(mod)
puts "\nModule validated successfully"

# Create a linker and register the required host function
puts "\nRegistering host functions..."
linker = Awsm::Runtime::Linker.new

linker.define_func_i32_i32("env", "add_ten") do |x|
  puts "  Host function called with: #{x}"
  result = x + 10
  puts "  Host function returning: #{result}"
  result
end

puts "Host function 'env.add_ten' registered"

# Instantiate the module
puts "\nInstantiating module..."
store = Awsm::Runtime::Store.new
instance = linker.instantiate(store, mod)
puts "Module instantiated successfully"

# Show exports
puts "\nAvailable exports:"
mod.exports.each do |export|
  puts "  #{export.name} (#{export.kind})"
end

# Call the exported function
puts "\n--- Calling exported function 'double_plus_ten' ---"
puts "Input: 7"
puts ""

results = instance.call("double_plus_ten", [Awsm::Runtime::Value.i32(7)])

puts ""
puts "Result: #{results[0].as_i32}"
puts "\nExpected: 7 * 2 + 10 = 24"

# Verify
if results[0].as_i32 == 24
  puts "\n✓ Success! The WASM module correctly used the host function."
else
  puts "\n✗ Error: Got #{results[0].as_i32}, expected 24"
end

# Try a few more values
puts "\n--- Testing more values ---"
test_cases = [
  {input: 0, expected: 10},
  {input: 5, expected: 20},
  {input: 100, expected: 210},
]

test_cases.each do |test|
  result = instance.call("double_plus_ten", [Awsm::Runtime::Value.i32(test[:input])])
  actual = result[0].as_i32
  status = actual == test[:expected] ? "✓" : "✗"
  puts "#{status} double_plus_ten(#{test[:input]}) = #{actual} (expected #{test[:expected]})"
end

puts "\n=== Example Complete ==="
