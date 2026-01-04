#!/usr/bin/env crystal

# Demonstration of WASI Preview 2 stdout interface
# This shows that the Preview 2 interfaces are functional

require "../../src/awsm"

puts "=== WASI Preview 2 Stdout Interface Test ==="
puts

# Create a Preview 2 context
ctx = Awsm::WASI::Preview2::Context.build
  .inherit_stdio
  .args(["test", "arg1", "arg2"])
  .env({"FOO" => "bar", "BAZ" => "qux"})
  .build

# Test stdout interface
puts "Testing stdout.write()..."
message = "Hello from WASI Preview 2!\n"
result = ctx.stdout.write(message.to_slice)
if result.ok?
  puts "Wrote #{result.unwrap} bytes"
else
  puts "Error writing: #{result.unwrap_err}"
end
puts

# Test stderr interface
puts "Testing stderr.write()..."
error_msg = "This is stderr from Preview 2\n"
result = ctx.stderr.write(error_msg.to_slice)
if result.ok?
  puts "Wrote #{result.unwrap} bytes to stderr"
else
  puts "Error writing to stderr: #{result.unwrap_err}"
end
puts

# Test environment interface
puts "Testing environment.get_environment()..."
env_vars = ctx.environment.get_environment
puts "Environment variables:"
env_vars.each do |key, value|
  puts "  #{key} = #{value}"
end
puts

# Test arguments interface
puts "Testing environment.get_arguments()..."
args = ctx.environment.get_arguments
puts "Arguments: #{args.inspect}"
puts

# Test clocks
puts "Testing clocks..."
monotonic_time = Awsm::WASI::Preview2::Interfaces::Clocks::MonotonicClock.now
wall_time = Awsm::WASI::Preview2::Interfaces::Clocks::WallClock.now
puts "Monotonic clock: #{monotonic_time} nanoseconds"
puts "Wall clock: #{wall_time.seconds} seconds, #{wall_time.nanoseconds} nanoseconds"
puts

# Test random
puts "Testing random..."
random_bytes = Awsm::WASI::Preview2::Interfaces::Random::Random.get_random_bytes(16_u64)
random_u64 = Awsm::WASI::Preview2::Interfaces::Random::Random.get_random_u64
puts "Random bytes (16): #{random_bytes.hexstring}"
puts "Random u64: #{random_u64}"
puts

puts "=== All Preview 2 interfaces working! ==="
