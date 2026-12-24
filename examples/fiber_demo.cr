# Host functions may block: only the calling fiber waits, so several guests make
# progress at the same time.

require "../src/awsm"

SOURCE = <<-WAT
  (module
    (import "env" "fetch" (func (param i32) (result i32)))
    (func (param i32) (result i32) local.get 0 call 0)
    (export "run" (func 1)))
  WAT

engine = Awsm::Engine.new
mod = engine.load_wat(SOURCE)
results = Channel(Int32).new

3.times do |number|
  spawn do
    instance = engine.instantiate(mod) do |linker|
      linker.define_func_i32_i32("env", "fetch") do |n|
        puts "guest #{n} waits"
        sleep (30 * (3 - n)).milliseconds
        n * 100
      end
    end
    results.send(instance.call("run", number).first.as_i32)
  end
end

3.times { puts "result: #{results.receive}" }
