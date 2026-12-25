# Compares how fast programs run in several builds, taking turns so that a machine that
# slows down does so for all.
#
#     crystal build --release benchmarks/programs.cr -o a
#     crystal build --release -Dawsm_no_speculation_guards benchmarks/programs.cr -o b
#     crystal run benchmarks/compare.cr -- b a --tier baseline
#
# The first program is what the others are compared with. A cell is the middle of what its
# rounds took relative to it: 103 means 3 percent slower. `programs.c` does the same with
# wasmtime: name it with `wasmtime=PATH`. Needs `rustc` with the target
# wasm32-unknown-unknown.
require "awsm-ast/conformance/driver"

PROGRAMS = %w(hash sort maps matrix text dynamic nbody vectors bytecode)
KERNELS  = %w(fib sieve floats truncate divide loads loads2 loads64 chase brtable indirect array casts)

tier, rounds, runs, markdown = "optimized", 10, 4, false
parser = OptionParser.new do |options|
  options.banner = "Usage: compare [NAME=]PATH... [options]"
  options.on("--tier NAME", "baseline or optimized (default)") { |name| tier = name }
  options.on("--rounds N", "how often the builds take turns (10)") { |number| rounds = number.to_i }
  options.on("--runs N", "runs of a function in each round, of which the fastest counts (4)") { |number| runs = number.to_i }
  options.on("--markdown", "print a table for Markdown") { markdown = true }
end
parser.parse
builds = ARGV.map do |build|
  name, separator, path = build.partition('=')
  separator.empty? ? {File.basename(build), File.expand_path(build)} : {name, File.expand_path(path)}
end
Driver.fail(parser.to_s) if builds.empty?

times = Hash({String, String}, Array(Float64)).new { |hash, key| hash[key] = [] of Float64 }
Driver.locked(File.join(__DIR__, ".work")) do |place|
  wasm = File.join(place, "programs.wasm")
  Driver.run!("rustc", ["--edition=2021", "-O", "-C", "strip=symbols", "--crate-type", "cdylib", "--target", "wasm32-unknown-unknown",
                        "-o", wasm, File.join(__DIR__, "programs.rs")])
  rounds.times do |round|
    { {wasm, PROGRAMS}, {File.join(__DIR__, "kernels.wat"), KERNELS} }.each do |file, functions|
      (round.even? ? builds : builds.reverse).each do |name, path|
        Driver.run!(path, [file, tier, runs.to_s] + functions).output.each_line do |line|
          function, time = line.split
          times[{function, name}] << time.to_f
        end
      end
    end
  end
end

first = builds[0][0]
others = builds.skip(1).map(&.[0])
row = ->(cells : Array(String)) do
  aligned = [cells[0].ljust(10)] + cells.skip(1).map(&.rjust(12))
  puts markdown ? "| #{aligned.join(" | ")} |" : aligned.join("  ")
end
ratio = ->(function : String, name : String) do
  sorted = times[{function, name}].zip(times[{function, first}]).map { |a, b| a / b }.sort!
  (sorted[sorted.size // 2] + sorted[(sorted.size - 1) // 2]) / 2
end
percent = ->(value : Float64) { "%.1f" % (100 * value) }

row.call(["", "#{first}, ms"] + others)
puts "|---#{"|---:" * (others.size + 1)}|" if markdown
{"programs" => PROGRAMS, "kernels" => KERNELS}.each do |title, functions|
  functions.each do |function|
    row.call([function, "%.2f" % (times[{function, first}].min / 1000)] + others.map { |name| percent.call(ratio.call(function, name)) })
  end
  row.call([title, ""] + others.map { |name| percent.call(Math.exp(functions.sum { |function| Math.log(ratio.call(function, name)) } / functions.size)) })
end
