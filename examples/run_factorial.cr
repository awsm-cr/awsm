#!/usr/bin/env crystal

# Example: Recursive Factorial Calculator
# Demonstrates: WASM→WASM function calls, recursion, conditionals

require "../src/awsm"

puts "=== Recursive Factorial Calculator ===\n"

# Load and parse the module
wasm_bytes = File.read(File.join(__DIR__, "factorial.wasm")).to_slice
puts "Loaded WASM module (#{wasm_bytes.size} bytes)"

mod = Awsm::Binary::Parser.parse(wasm_bytes)
puts "Parsed successfully"

# Validate
Awsm::Validation::Validator.validate(mod)
puts "Validated ✓\n"

# Instantiate (no imports needed)
linker = Awsm::Runtime::Linker.new
store = Awsm::Runtime::Store.new
instance = linker.instantiate(store, mod)
puts "Instantiated ✓\n"

# Calculate factorials
puts "--- Calculating Factorials ---\n"

test_cases = [
  {n: 0, expected: 1},
  {n: 1, expected: 1},
  {n: 5, expected: 120},
  {n: 10, expected: 3628800},
]

test_cases.each do |test|
  result = instance.call("factorial", [Awsm::Runtime::Value.i32(test[:n])])
  factorial = result[0].as_i32
  status = factorial == test[:expected] ? "✓" : "✗"
  puts "#{status} factorial(#{test[:n]}) = #{factorial} (expected #{test[:expected]})"
end

puts "\n=== Example Complete ===\n"
puts "This example demonstrates:"
puts "- Recursive function calls (WASM→WASM)"
puts "- Proper execution context management"
puts "- Conditional branching (if/then/else)"
puts "- Integer arithmetic operations"
