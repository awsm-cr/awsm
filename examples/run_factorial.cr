# Calls a recursive WebAssembly function.

require "../src/awsm"

engine = Awsm::Engine.new
mod = engine.load_file(File.join(__DIR__, "preview1/factorial.wasm"))
instance = engine.instantiate(mod)

{0, 1, 5, 10}.each do |n|
  puts "factorial(#{n}) = #{instance.call("factorial", n).first.as_i32}"
end
