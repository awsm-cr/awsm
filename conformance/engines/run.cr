# The part of run.py that runs awsm. Usage:
#
#     run DIRECTORY
#
# Writes every module X.wat in DIRECTORY as X.wasm for the other engines, calls its
# exports with both tiers, and prints a line for each with the same columns as run.js:
# module, tier, export and result. A module X.threads.wat is used by several threads
# at once instead. With ENCODE_ONLY in the environment, nothing runs.
require "../../src/awsm"
include Awsm

THREADS = 4
TIERS   = {"baseline" => JIT::Tier::Baseline, "optimized" => JIT::Tier::Optimized}

def result(& : -> Array(Awsm::Value)) : String
  yield.map do |value|
    value.kind.i64? ? value.as_i64.to_u64!.to_s : value.as_i32.to_u32!.to_s
  end.join(' ')
rescue error : Error::Trap
  "trap: #{error.message}"
end

# Calls the export *name* on *THREADS* threads, each with its number.
def on_threads(instance : Runtime::ModuleInstance, name : String, object : Awsm::Value) : String
  context = Fiber::ExecutionContext::Parallel.new("engines", THREADS)
  results = Channel({Int32, String}).new(THREADS)
  function = instance.exports[name].as(Runtime::Function)
  THREADS.times do |i|
    context.spawn { results.send({i, result { function.call([object, Awsm::Value.i32(i)]) }}) }
  end
  Array.new(THREADS) { results.receive }.sort!.map(&.[1]).join(' ')
end

directory = ARGV[0]
Dir.glob(File.join(directory, "*.wat")).sort!.each do |path|
  mod = Text::Parser.parse(File.read(path))
  bytes = Binary::Encoder.encode(mod)
  File.write(path.rchop(".wat") + ".wasm", bytes)
  next if ENV["ENCODE_ONLY"]?
  name = File.basename(path, ".wat")
  TIERS.each do |tier_name, tier|
    code = Runtime::CompiledModule.new(Binary::Parser.parse(bytes), tier, shared_everything: true)
    instance = Runtime::ModuleInstance.new(Runtime::Store.new, code)
    if name.ends_with?(".threads")
      object = instance.call("make")[0]
      puts "#{name}\t#{tier_name}\trun\t#{on_threads(instance, "run", object)}"
      puts "#{name}\t#{tier_name}\tcheck\t#{result { instance.call("check", [object]) }}"
      next
    end
    mod.exports.each do |export|
      puts "#{name}\t#{tier_name}\t#{export.name}\t#{result { instance.call(export.name) }}"
    end
  end
end
