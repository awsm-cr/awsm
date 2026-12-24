# Passes strings through a module's exported memory.

require "../src/awsm"

engine = Awsm::Engine.new
mod = engine.load_file(File.join(__DIR__, "preview1/string_length.wasm"))
instance = engine.instantiate(mod)
memory = instance.memory? || abort "the module exports no memory"

# The module's data segment put "Hello, WASM!" at address 0.
puts "strlen(0) = #{instance.call("strlen", 0).first.as_i32}"

{"AWSM", "Crystal", "WebAssembly"}.each_with_index(1) do |text, index|
  address = index * 100
  memory.write(address.to_u32, "#{text}\0".to_slice)
  puts "strlen(#{text.inspect}) = #{instance.call("strlen", address).first.as_i32}"
end
