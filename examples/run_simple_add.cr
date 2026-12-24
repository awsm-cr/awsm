# Gives a module a host function to import.

require "../src/awsm"

engine = Awsm::Engine.new
mod = engine.load_file(File.join(__DIR__, "preview1/simple_add.wasm"))

instance = engine.instantiate(mod) do |linker|
  linker.define_func_i32_i32("env", "add_ten") do |x|
    puts "host: add_ten(#{x})"
    x + 10
  end
end

{0, 7, 100}.each do |n|
  puts "double_plus_ten(#{n}) = #{instance.call("double_plus_ten", n).first.as_i32}"
end
