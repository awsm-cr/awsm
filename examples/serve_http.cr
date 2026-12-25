# Answers HTTP requests with a component, on a network that only exists in memory.

require "../src/awsm"

engine = Awsm::Engine.new
bytes = File.read(File.join(__DIR__, "component/greeter.wasm")).to_slice
handler = engine.http_handler(engine.load_component(bytes))

# Use VSock::TCP.system for the real network.
network = VSock::TCP.memory
server = Awsm::WASI::HTTP::Server.new(network.server.new("127.0.0.1", 8080)) { |request| handler.call(request) }
spawn { server.listen }

client = network.socket.new("127.0.0.1", 8080)
client << "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"
response = HTTP::Client::Response.from_io(client)
puts response.status_code, response.body
server.close
