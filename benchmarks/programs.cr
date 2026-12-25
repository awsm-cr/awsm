# Runs exported functions of a module and prints how long each took. `compare.cr` starts it:
#
#     programs FILE optimized|baseline RUNS NAME...
require "awsm-runtime"
require "awsm-wasm"
require "awsm-wat"

include Awsm::Runtime

lib LibC
  fun sched_yield : Int
end

path, tier, runs = ARGV.shift(3)
code = path.ends_with?(".wat") ? Awsm::Text::Parser.parse(File.read(path)) : Awsm::Binary::Parser.parse(File.open(path, &.getb_to_end))
instance = ModuleInstance.new(Store.new, CompiledModule.new(code, Awsm::JIT::Tier.parse(tier)), Linker.new)
ARGV.each do |name|
  instance.call(name)
  best = (1..runs.to_i).min_of do
    LibC.sched_yield
    start = Time.instant
    instance.call(name)
    Time.instant - start
  end
  puts "#{name} #{best.total_microseconds}"
end
