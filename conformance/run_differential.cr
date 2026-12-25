# Compares awsm with itself and with wasmtime on random modules.
#
#     crystal build --release conformance/differential.cr -o differential
#     crystal run conformance/run_differential.cr -- ./differential --seed 1
#
# `wasm-tools smith` generates half of the modules and `Generators::Dense` the others.
# Every function they export runs with random arguments, compiled by each tier, with and
# without metering. Results, traps and the state left behind must agree. A sample of the
# calls is repeated in wasmtime, which must return the same or trap for the same reason.
#
# Modules depend only on --seed, so failures can be reproduced. Needs `wasm-tools` and
# `wasmtime` on PATH (or WASM_TOOLS and WASMTIME).
require "awsm-ast/conformance/driver"
require "./random_modules"
require "./wasmtime"

# Modules for each process.
BATCH = 25

seed, count, sample = 1, 3000, 3000
directory = File.join(__DIR__, ".work", "differential")
parser = OptionParser.new do |options|
  options.banner = "Usage: run_differential RUNNER [options], where RUNNER is built from conformance/differential.cr"
  options.on("--seed N", "number of the first module (1)") { |value| seed = value.to_i }
  options.on("--count N", "modules to generate (3000)") { |value| count = value.to_i }
  options.on("--sample N", "calls to repeat in wasmtime (3000)") { |value| sample = value.to_i }
  options.on("--work DIRECTORY", "where the modules go") { |value| directory = value }
end
parser.parse
runner = ARGV[0]? || Driver.fail(parser.to_s)
modules = RandomModules.new(Driver.tool("WASM_TOOLS", "wasm-tools"))
wasmtime = Wasmtime.new(Driver.tool("WASMTIME", "wasmtime"))

# Runs awsm on *files*. Returns its calls and what went wrong.
def check(runner : String, files : Array(String)) : {Array(Wasmtime::Call), Array(String)}
  outcome = Driver.run(runner, files, timeout: 5.minutes)
  calls, problems, done = [] of Wasmtime::Call, [] of String, 0
  outcome.output.each_line do |line|
    fields = line.split('\t')
    case fields[0]
    when "DONE" then done += 1
    when "DIFF" then problems << line
    else
      calls << Wasmtime::Call.new(fields[0], fields[1], fields[2], fields[3]) if fields.size == 4 && !fields[1].empty?
    end
  end
  if done + problems.count(&.includes?("\t\t\t")) < files.size || !outcome.success?
    problems << "#{files[done]? || files.last}: runner stopped early, #{outcome.ending}: #{outcome.error[-500..]? || outcome.error}"
  end
  {calls, problems}
end

Driver.locked(directory) do |place|
  files = Driver.map(seed...seed + count) { |number| modules.write(place, number) }
  results = Driver.map(files.in_groups_of(BATCH, filled_up_with: "").map(&.reject(&.empty?))) { |batch| check(File.expand_path(runner), batch) }
  calls, problems = results.flat_map(&.[0]), results.flat_map(&.[1])
  random = Random.new(seed.to_u64)
  # How much fits on the stack depends on the engine.
  trapped, returned = calls.reject(&.outcome.ends_with?("exhausted")).partition(&.trap?)
  chosen = returned.sample(sample * 2 // 3, random)
  chosen += trapped.sample(sample - chosen.size, random)
  compared = Driver.map(chosen) { |call| wasmtime.compare(call) }
  problems.concat(compared.compact_map(&.[1]))
  Driver.report(problems)
  puts "#{files.size} modules, #{calls.size} calls in every configuration, #{problems.size} failures"
  outcomes = compared.map(&.[0]).tally
  puts "wasmtime: #{outcomes.to_a.sort_by { |_, number| -number }.join(", ") { |outcome, number| "#{number} #{outcome}" }}"
  Driver.fail("nothing was compared") unless outcomes.has_key?("same")
  exit 1 unless problems.empty?
end
