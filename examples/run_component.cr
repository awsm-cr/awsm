# Runs a component that can reach nothing but what the configuration grants.

require "../src/awsm"

engine = Awsm::Engine.new
bytes = File.read(ARGV[0]? || File.join(__DIR__, "component/hello.wasm")).to_slice

exit_code = engine.run_component(engine.load_component(bytes)) do |config|
  config.args = ["guest"]
  config.stdout = STDOUT
end

puts "exit code: #{exit_code}"
