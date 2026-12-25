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
require "./generators/dense"

FEATURES = "gc=y,function-references=y,exceptions=y,tail-call=y,memory64=y,multi-memory=y,simd=y,extended-const=y,threads=y,shared-memory=y"
# What wasmtime calls the traps whose names differ.
REASONS = {
  "out of bounds table access" => "table", "indirect call type mismatch" => "type mismatch", "uninitialized element" => "uninitialized",
  "expected shared memory" => "non-shared memory",
}
# Modules for each process.
BATCH = 25

record Call, file : String, function : String, arguments : String, outcome : String do
  def trap? : Bool
    outcome.starts_with?("trap ")
  end
end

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
TOOLS    = Driver.tool("WASM_TOOLS", "wasm-tools")
WASMTIME = Driver.tool("WASMTIME", "wasmtime")

# Writes module *number*, with features chosen by chance.
def generate(directory : String, number : Int32) : String
  path = File.join(directory, "#{number}.wasm")
  if number.odd?
    Driver.run!(TOOLS, ["parse", "-", "-o", path], input: Generators::Dense.module(number))
    return path
  end
  random = Random.new(number.to_u64)
  options = {
    "max-imports" => 0, "export-everything" => true, "canonicalize-nans" => true, "gc-enabled" => random.rand < 0.6,
    "exceptions-enabled" => random.rand < 0.5, "tail-call-enabled" => random.rand < 0.6, "simd-enabled" => random.rand < 0.6,
    "memory64-enabled" => random.rand < 0.3, "allow-start-export" => random.rand < 0.2, "disallow-traps" => random.rand < 0.4,
    "reference-types-enabled" => true, "bulk-memory-enabled" => true, "multi-value-enabled" => true, "extended-const-enabled" => true,
    "relaxed-simd-enabled" => false, "threads-enabled" => random.rand < 0.4, "wide-arithmetic-enabled" => false,
    "custom-page-sizes-enabled" => false, "generate-custom-sections" => false, "min-funcs" => 3, "max-memories" => 3, "max-tables" => 3,
    "max-memory32-bytes" => 2_000_000, "max-memory64-bytes" => 2_000_000, "max-table-elements" => 1000,
    "max-instructions" => {50, 300, 1000}.sample(random),
  }
  Driver.run!(TOOLS, ["smith", "--ensure-termination", "-o", path] + options.map { |name, value| "--#{name}=#{value}" },
    input: random.random_bytes({500, 3000, 12000}.sample(random)))
  path
end

# Runs awsm on *files*. Returns its calls and what went wrong.
def check(runner : String, files : Array(String)) : {Array(Call), Array(String)}
  outcome = Driver.run(runner, files, timeout: 5.minutes)
  calls, problems, done = [] of Call, [] of String, 0
  outcome.output.each_line do |line|
    fields = line.split('\t')
    case fields[0]
    when "DONE" then done += 1
    when "DIFF" then problems << line
    else
      calls << Call.new(fields[0], fields[1], fields[2], fields[3]) if fields.size == 4 && !fields[1].empty?
    end
  end
  if done + problems.count(&.includes?("\t\t\t")) < files.size || !outcome.success?
    problems << "#{files[done]? || files.last}: runner stopped early, #{outcome.ending}: #{outcome.error[-500..]? || outcome.error}"
  end
  {calls, problems}
end

# An argument or result as wasmtime writes it.
def shown(text : String) : String
  kind, _, bits = text.partition(':')
  case kind
  when "i32" then bits.to_u32.to_i32!.to_s
  when "i64" then bits.to_u64.to_i64!.to_s
  when "f32" then bits.to_u32.unsafe_as(Float32).to_s
  when "f64" then bits.to_u64.unsafe_as(Float64).to_s
  else            bits
  end
end

def same?(expected : String, actual : String) : Bool
  kind, _, bits = expected.partition(':')
  return actual.downcase == "nan" if bits == "nan"
  case kind
  when "f32" then actual.to_f32?.try(&.unsafe_as(UInt32)) == bits.to_u32
  when "f64" then actual.to_f64?.try(&.unsafe_as(UInt64)) == bits.to_u64
  else            actual == shown(expected)
  end
end

# Repeats a call in wasmtime. Returns "same", why it cannot be compared, or "different", and the problem.
def compare(call : Call) : {String, String?}
  if call.arguments.includes?("v128") || call.outcome.includes?("ref") || !call.function.each_char.all?(&.printable?) ||
     call.function.starts_with?('-') || call.function.includes?('\u{fffd}')
    return {"not expressible on wasmtime's command line", nil}
  end
  return {"exceeds the runner's array limit", nil} if call.outcome == "trap allocation size too large"
  command = ["run", "-W", FEATURES, "-W", "max-memory-size=6553600,max-table-elements=100000", "--invoke", call.function, call.file]
  outcome = Driver.run(WASMTIME, command + call.arguments.split.map { |argument| shown(argument) }, timeout: 1.minute)
  return {"exceeds wasmtime's heap limit", nil} if outcome.error.includes?("GC heap out of memory")
  agrees = if call.trap? || call.outcome == "exception"
             reason = call.outcome.lchop("trap ")
             reason = reason.includes?("null") ? "null" : REASONS.fetch(reason, reason)
             outcome.status && !outcome.success? && outcome.error.includes?(reason)
           elsif outcome.success?
             actual, expected = outcome.output.split, call.outcome.split
             actual.size == expected.size && expected.zip(actual).all? { |a, b| same?(a, b) }
           end
  return {"same", nil} if agrees
  {"different", "#{call.file} #{call.function.inspect} (#{call.arguments}): awsm #{call.outcome.inspect}, wasmtime " \
                "#{(outcome.output + (outcome.error[-300..]? || outcome.error)).strip.inspect}"}
end

Driver.locked(directory) do |place|
  files = Driver.map(seed...seed + count) { |number| generate(place, number) }
  results = Driver.map(files.in_groups_of(BATCH, filled_up_with: "").map(&.reject(&.empty?))) { |batch| check(File.expand_path(runner), batch) }
  calls, problems = results.flat_map(&.[0]), results.flat_map(&.[1])
  random = Random.new(seed.to_u64)
  # How much fits on the stack depends on the engine.
  trapped, returned = calls.reject(&.outcome.ends_with?("exhausted")).partition(&.trap?)
  chosen = returned.sample(sample * 2 // 3, random)
  chosen += trapped.sample(sample - chosen.size, random)
  compared = Driver.map(chosen) { |call| compare(call) }
  problems.concat(compared.compact_map(&.[1]))
  Driver.report(problems)
  puts "#{files.size} modules, #{calls.size} calls in every configuration, #{problems.size} failures"
  outcomes = compared.map(&.[0]).tally
  puts "wasmtime: #{outcomes.to_a.sort_by { |_, number| -number }.join(", ") { |outcome, number| "#{number} #{outcome}" }}"
  Driver.fail("nothing was compared") unless outcomes.has_key?("same")
  exit 1 unless problems.empty?
end
