# Runs a WASI program that can reach nothing but what the configuration grants.

require "../src/awsm"

engine = Awsm::Engine.new
mod = engine.load_file(ARGV[0]? || File.join(__DIR__, "preview1/hello.wasm"))

instance = engine.instantiate_wasi(mod) do |config|
  config.args = ["guest"]
  config.stdout = STDOUT
  config.stderr = STDERR
  config.preopen("/", vfs: VFS.memory)
end

puts "exit code: #{instance.run}"
