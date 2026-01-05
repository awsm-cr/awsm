#!/usr/bin/env crystal

# This script builds a simple Preview 2 component that writes to stdout
# It demonstrates creating a component programmatically using our AST and encoder

require "../../src/awsm"

# Create a core module that uses WASI Preview 1 to write to stdout
# This demonstrates a component wrapping a working WASI module
core_module = Awsm::AST::Module.new

# Import fd_write from WASI Preview 1
fd_write_type = Awsm::Types::FuncType.new(
  Awsm::Types::ResultType.new([Awsm::Types::ValueType::I32, Awsm::Types::ValueType::I32, Awsm::Types::ValueType::I32, Awsm::Types::ValueType::I32]),
  Awsm::Types::ResultType.new([Awsm::Types::ValueType::I32])
)
core_module.types << fd_write_type

core_module.imports << Awsm::AST::Import.new(
  "wasi_snapshot_preview1",
  "fd_write",
  Awsm::AST::Import::ImportKind::Function,
  Awsm::AST::Import::FunctionImport.new(0_u32)
)

# Add memory
core_module.memories << Awsm::Types::MemType.new(Awsm::Types::Limits.new(1_u32, nil))

# Export memory
core_module.exports << Awsm::AST::Export.new(
  "memory",
  Awsm::Types::ExternalKind::Memory,
  0_u32
)

# Add data segment with our message at address 0
message = "Hello from WASI Preview 2 Component!\n"
offset_expr = [Awsm::AST::I32ConstInstruction.new(0)] of Awsm::AST::Instruction
core_module.data << Awsm::AST::Data.active(
  0_u32,       # memory index
  offset_expr, # offset expression
  message.to_slice
)

# Add iovec structure at address 100
# iovec has: ptr (i32) at 100, len (i32) at 104
iovec_offset = [Awsm::AST::I32ConstInstruction.new(100)] of Awsm::AST::Instruction
iovec_data = Bytes.new(8)
# ptr = 0 (message address) - little endian
iovec_data[0] = 0
iovec_data[1] = 0
iovec_data[2] = 0
iovec_data[3] = 0
# len = message.size - little endian
iovec_data[4] = (message.size & 0xFF).to_u8
iovec_data[5] = ((message.size >> 8) & 0xFF).to_u8
iovec_data[6] = ((message.size >> 16) & 0xFF).to_u8
iovec_data[7] = ((message.size >> 24) & 0xFF).to_u8
core_module.data << Awsm::AST::Data.active(0_u32, iovec_offset, iovec_data)

# Add _start function that calls fd_write
start_type = Awsm::Types::FuncType.new(
  Awsm::Types::ResultType.new([] of Awsm::Types::ValueType),
  Awsm::Types::ResultType.new([] of Awsm::Types::ValueType)
)
core_module.types << start_type

# Create _start function body:
# fd_write(1, 100, 1, 200)  ; stdout, iovec_addr, iovec_count, nwritten_addr
# drop result
start_body = [
  Awsm::AST::I32ConstInstruction.new(1),                     # fd = 1 (stdout)
  Awsm::AST::I32ConstInstruction.new(100),                   # iovs = 100 (iovec address)
  Awsm::AST::I32ConstInstruction.new(1),                     # iovs_len = 1 (one iovec)
  Awsm::AST::I32ConstInstruction.new(200),                   # nwritten = 200 (output address)
  Awsm::AST::CallInstruction.new(0_u32),                     # call fd_write (import index 0)
  Awsm::AST::SimpleInstruction.new(Awsm::AST::Opcode::Drop), # drop result
] of Awsm::AST::Instruction

start_func = Awsm::AST::Function.new(
  type_idx: 1_u32,
  locals: [] of Awsm::Types::ValueType,
  body: start_body
)
core_module.function_types << 1_u32
core_module.functions << start_func

# Export _start function
# Function indices: 0 = fd_write (import), 1 = _start (first defined function)
core_module.exports << Awsm::AST::Export.new(
  "_start",
  Awsm::Types::ExternalKind::Function,
  1_u32 # Function index 1 (imports come first, then defined functions)
)

# Encode the core module
puts "Encoding core module..."
core_bytes = Awsm::Binary::Encoder.encode(core_module)
puts "Core module size: #{core_bytes.size} bytes"

# Now create a component that wraps this core module
puts "Creating component..."
component = Awsm::Component::ComponentAST::Component.new

# Add the core module
component.core_modules << core_bytes

# For now, create a minimal component without WASI imports
# (Full WASI binding requires canonical ABI setup which is complex)

# Encode the component
puts "Encoding component..."
component_bytes = Awsm::Component::Binary::Encoder.encode(component)
puts "Component size: #{component_bytes.size} bytes"

# Write to file
output_path = "examples/preview2/hello_component.wasm"
File.write(output_path, component_bytes)
puts "Wrote component to: #{output_path}"

# Also write the core module for reference
core_output_path = "examples/preview2/hello_core.wasm"
File.write(core_output_path, core_bytes)
puts "Wrote core module to: #{core_output_path}"

puts
puts "Component created successfully!"
puts "You can inspect it with: ./bin/awsm inspect -i #{output_path}"
