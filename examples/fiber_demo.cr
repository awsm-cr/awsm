#!/usr/bin/env crystal

# Fiber-Aware Host Functions Demo
# This demonstrates how AWSM's integration with Crystal's fiber scheduler
# allows host functions to perform async I/O without blocking other fibers

require "../src/awsm"

puts "=== AWSM Fiber Integration Demo ===\n"

# Demo 1: Basic fiber yielding
puts "\n--- Demo 1: Basic Fiber Yielding ---"
puts "Calling host functions that yield the fiber during I/O operations...\n"

linker = Awsm::Runtime::Linker.new

# Define a host function that simulates async I/O
call_count = 0
linker.define_func_i32_i32("env", "async_double") do |value|
  call_count += 1
  call_number = call_count
  puts "[Call #{call_number}] Starting async operation for value #{value}"

  # Simulate async I/O by spawning a background fiber and waiting
  result_channel = Channel(Int32).new
  spawn do
    sleep (3 - call_number).milliseconds # Stagger completion times
    result_channel.send(value * 2)
  end

  # This receive yields the current fiber until the result is ready
  result = result_channel.receive
  puts "[Call #{call_number}] Async operation completed! Result: #{result}"
  result
end

func = linker.get("env", "async_double").as(Awsm::Runtime::Store::HostFunction)

# Launch multiple concurrent calls
results = Channel(Int32).new
puts "Launching 3 concurrent calls...\n"

3.times do |i|
  spawn do
    r = func.invoke([Awsm::Runtime::Value.i32(10 + i)])
    results.send(r[0].as_i32)
  end
end

# Collect results - note they complete in reverse order due to sleep times
3.times do
  result = results.receive
  puts "Main: Received result #{result}"
end

# Demo 2: Real file I/O
puts "\n--- Demo 2: Real File I/O ---"
puts "Host functions using Crystal's file I/O (automatically fiber-aware)...\n"

# Create temp files
files = (1..3).map do |i|
  path = File.tempname("awsm_demo_#{i}")
  File.write(path, (i * 100).to_s)
  path
end

puts "Created #{files.size} temp files"

# Define a host function that reads a file
current_file_index = 0
linker.define_func__i32("env", "read_next_file") do
  file_path = files[current_file_index % files.size]
  current_file_index += 1

  puts "Reading file: #{File.basename(file_path)}"

  # File.read automatically yields the fiber if I/O would block
  content = File.read(file_path)
  value = content.to_i32

  puts "Read value: #{value}"
  value
end

read_func = linker.get("env", "read_next_file").as(Awsm::Runtime::Store::HostFunction)

# Launch concurrent file reads
puts "\nLaunching #{files.size} concurrent file reads...\n"
file_results = Channel(Int32).new

files.size.times do
  spawn do
    r = read_func.invoke([] of Awsm::Runtime::Value)
    file_results.send(r[0].as_i32)
  end
end

# Collect all results
total = 0
files.size.times do
  result = file_results.receive
  total += result
end

puts "\nTotal from all files: #{total}"

# Cleanup
files.each { |f| File.delete(f) }

# Demo 3: Simulating network I/O
puts "\n--- Demo 3: Simulated Network Requests ---"
puts "Multiple concurrent 'network' requests from WASM to host...\n"

request_id = 0
linker.define_func_i32_i32("env", "http_get") do |endpoint|
  request_id += 1
  current_id = request_id

  puts "[Request #{current_id}] Fetching endpoint #{endpoint}..."

  # Simulate network latency
  response_channel = Channel(Int32).new
  spawn do
    sleep Random.rand(1..5).milliseconds
    response_channel.send(endpoint * 10 + 200) # Simulate HTTP 200 + data
  end

  response = response_channel.receive
  puts "[Request #{current_id}] Response received: #{response}"
  response
end

http_func = linker.get("env", "http_get").as(Awsm::Runtime::Store::HostFunction)

# Make 5 concurrent "HTTP" requests
puts "Making 5 concurrent requests...\n"
http_results = [] of Int32
done = Channel(Nil).new

start_time = Time.monotonic

5.times do |i|
  spawn do
    r = http_func.invoke([Awsm::Runtime::Value.i32(i)])
    http_results << r[0].as_i32
    done.send(nil)
  end
end

5.times { done.receive }
elapsed = (Time.monotonic - start_time).total_milliseconds

puts "\nAll #{http_results.size} requests completed in #{elapsed.round(2)}ms"
puts "Results: #{http_results.sort}"
puts "\nWith blocking I/O, this would have taken ~15ms (sequential)"
puts "With fiber yielding, it ran concurrently!"

# Demo 4: Stateful async operations
puts "\n--- Demo 4: Stateful Async Operations ---"
puts "Host functions maintaining state across async yields...\n"

# Simulate a connection pool or resource manager
class ResourceManager
  def initialize
    @resources = Hash(Int32, String).new
    @next_id = 0
  end

  def allocate : Int32
    id = @next_id
    @next_id += 1

    # Simulate async allocation
    spawn do
      sleep 1.millisecond
      @resources[id] = "Resource-#{id}"
    end

    # Wait for allocation to complete
    sleep 2.milliseconds # Yields fiber
    id
  end

  def get(id : Int32) : String
    @resources[id]
  end

  def size : Int32
    @resources.size
  end
end

manager = ResourceManager.new

linker.define_func__i32("env", "allocate_resource") do
  id = manager.allocate
  puts "Allocated resource ID: #{id}"
  id
end

alloc_func = linker.get("env", "allocate_resource").as(Awsm::Runtime::Store::HostFunction)

# Allocate multiple resources concurrently
puts "Allocating 3 resources concurrently...\n"
resource_ids = Channel(Int32).new

3.times do
  spawn do
    r = alloc_func.invoke([] of Awsm::Runtime::Value)
    resource_ids.send(r[0].as_i32)
  end
end

ids = [] of Int32
3.times { ids << resource_ids.receive }

puts "\nAllocated resource IDs: #{ids.sort}"
puts "Resource manager now has #{manager.size} resources"

puts "\n=== Demo Complete ==="
puts "\nKey Takeaways:"
puts "1. Host functions can perform I/O operations that yield the fiber"
puts "2. Multiple WASM→host calls run concurrently without blocking each other"
puts "3. Crystal's standard library I/O (File, HTTP, etc.) just works"
puts "4. No special runtime support needed - Crystal handles fiber scheduling"
puts "5. Stateful operations work correctly across yield points"
