require "../src/awsm"

# Simple WASM module with an add function:
# (module
#   (func $add (param $a i32) (param $b i32) (result i32)
#     local.get $a
#     local.get $b
#     i32.add
#   )
#   (export "add" (func $add))
# )

wasm_bytes = Bytes[
  0x00, 0x61, 0x73, 0x6D, # Magic: \0asm
  0x01, 0x00, 0x00, 0x00, # Version: 1

  # Type section
  0x01,             # Section ID: Type
  0x07,             # Section size: 7 bytes
  0x01,             # 1 type
  0x60,             # func type tag
  0x02, 0x7F, 0x7F, # 2 params: i32, i32
  0x01, 0x7F,       # 1 result: i32

  # Function section
  0x03, # Section ID: Function
  0x02, # Section size: 2 bytes
  0x01, # 1 function
  0x00, # type index 0

  # Export section
  0x07,             # Section ID: Export
  0x07,             # Section size: 7 bytes
  0x01,             # 1 export
  0x03,             # name length: 3
  0x61, 0x64, 0x64, # name: "add"
  0x00,             # kind: function
  0x00,             # index: 0

  # Code section
  0x0A,       # Section ID: Code
  0x09,       # Section size: 9 bytes
  0x01,       # 1 function body
  0x07,       # body size: 7 bytes
  0x00,       # 0 locals
  0x20, 0x00, # local.get 0 (param $a)
  0x20, 0x01, # local.get 1 (param $b)
  0x6A,       # i32.add
  0x0B,       # end
]

puts "=" * 60
puts "AWSM - WebAssembly Module Inspector"
puts "=" * 60
puts

# Parse the module
puts "Parsing WASM module..."
mod = Awsm::Binary::Parser.parse(wasm_bytes)
puts "✓ Successfully parsed!\n"

# Display module information
puts "Module Information:"
puts "-" * 60

# Types
puts "\nFunction Types (#{mod.types.size}):"
mod.types.each_with_index do |func_type, i|
  puts "  [#{i}] #{func_type}"
end

# Imports
if mod.imports.empty?
  puts "\nImports: None"
else
  puts "\nImports (#{mod.imports.size}):"
  mod.imports.each do |import|
    puts "  #{import.module_name}.#{import.name} (#{import.kind})"
  end
end

# Functions
puts "\nFunctions (#{mod.functions.size}):"
mod.functions.each_with_index do |func, i|
  func_type = mod.types[func.type_idx]
  puts "  [#{i}] type=#{func.type_idx} #{func_type}"
  puts "      locals: #{func.locals.size}"
  puts "      instructions: #{func.body.size}"

  # Show instructions
  puts "      body:"
  func.body.each do |instr|
    case instr
    when Awsm::AST::VarInstruction
      puts "        #{instr.opcode} #{instr.index}"
    when Awsm::AST::I32ConstInstruction
      puts "        i32.const #{instr.value}"
    when Awsm::AST::I64ConstInstruction
      puts "        i64.const #{instr.value}"
    when Awsm::AST::F32ConstInstruction
      puts "        f32.const #{instr.value}"
    when Awsm::AST::F64ConstInstruction
      puts "        f64.const #{instr.value}"
    when Awsm::AST::SimpleInstruction
      puts "        #{instr.opcode}"
    else
      puts "        #{instr.class.name.split("::").last}"
    end
  end
end

# Exports
puts "\nExports (#{mod.exports.size}):"
mod.exports.each do |export|
  puts "  \"#{export.name}\" -> #{export.kind} [#{export.index}]"
end

# Tables
if mod.tables.empty?
  puts "\nTables: None"
else
  puts "\nTables (#{mod.tables.size}):"
  mod.tables.each_with_index do |table, i|
    puts "  [#{i}] #{table}"
  end
end

# Memories
if mod.memories.empty?
  puts "\nMemories: None"
else
  puts "\nMemories (#{mod.memories.size}):"
  mod.memories.each_with_index do |memory, i|
    puts "  [#{i}] #{memory}"
  end
end

# Globals
if mod.globals.empty?
  puts "\nGlobals: None"
else
  puts "\nGlobals (#{mod.globals.size}):"
  mod.globals.each_with_index do |global, i|
    puts "  [#{i}] #{global.global_type}"
  end
end

# Start function
if start_idx = mod.start
  puts "\nStart Function: #{start_idx}"
else
  puts "\nStart Function: None"
end

puts
puts "=" * 60
puts "Module structure is valid!"
puts "=" * 60
