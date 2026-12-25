# Compares what awsm does with shared-everything threads with V8 and Binaryen.
#
#     compare RUNNER --d8 D8 --binaryen DIRECTORY [--seed N] [--count N]
#
# RUNNER is built from run.cr. It writes random modules in WebAssembly's text format as
# binaries, which the other engines have to read. So this checks encodings as well as
# results. There are two kinds of modules:
#
# - One thread uses atomic instructions on shared structures, arrays and memories, waits
#   in managed queues, and notifies them, often where that traps. V8 runs all modules,
#   and Binaryen's interpreter those that wait for no time only, as it cannot do more.
# - Several threads wait for each other and wake each other up, for example with a mutex.
#   Only V8 has threads.
#
# Neither engine knows everything. `UNSUPPORTED` says what has no comparison. It is tried
# as well, and fails this program once an engine accepts it, so that nobody forgets to
# compare that.
#
# Tested with V8 16.2.85 and version 134.a of Binaryen, both from official builds.
require "awsm-ast/conformance/driver"
require "../generators/sharing"
require "./threads"

# Something that some engines reject.
record Unsupported, what : String, engines : Array(String), code : String

UNSUPPORTED = [
  Unsupported.new("global.wait", ["v8", "binaryen"], "(global $g (mut i32) (i32.const 0)) (func (drop (global.wait $g (waitqueue.new) (i32.const 1) (i64.const 0))))"),
  Unsupported.new("table.wait", ["v8", "binaryen"], "(table $t 1 (ref null (shared eq))) (func (drop (table.wait $t (waitqueue.new) (i32.const 0) (ref.null (shared eq)) (i64.const 0))))"),
  Unsupported.new("memory.wait32", ["v8", "binaryen"], "(memory 1 1 shared) (func (drop (memory.wait32 (waitqueue.new) (i32.const 0) (i32.const 1) (i64.const 0))))"),
  Unsupported.new("memory.wait64", ["v8", "binaryen"], "(memory 1 1 shared) (func (drop (memory.wait64 (waitqueue.new) (i32.const 0) (i64.const 1) (i64.const 0))))"),
  Unsupported.new("thread-local globals", ["v8", "binaryen"], "(global (thread_local mut i32) (i32.const 0))"),
  Unsupported.new("shared functions", ["v8"], "(type $f (shared (func))) (func (type $f))"),
  # V8 has not followed the proposal since that gave these a second ordering.
  Unsupported.new("acqrel for read-modify-write instructions on objects", ["v8"], "(type $s (shared (struct (field (mut i32))))) (func (drop (struct.atomic.rmw.add acqrel $s 0 (ref.null $s) (i32.const 1))))"),
  Unsupported.new("array.wait", ["binaryen"], "(type $a (shared (array (mut i32)))) (func (drop (array.wait $a (ref.null $a) (waitqueue.new) (i32.const 0) (i32.const 0) (i64.const 0))))"),
]

# What calls returned, by module and export.
alias Table = Hash({String, String}, String)

class Comparison
  TIME = 5.minutes

  # Engines have different words for traps.
  TRAPS = {"null" => /null/i, "bounds" => /out of bounds|oob|length|> memory/i, "unaligned" => /unaligned/i, "cast" => /cast/i}

  @names = [] of String
  @for_binaryen = [] of String
  @failures = 0
  # Directories with the modules for awsm and Binaryen, for V8, and those of `UNSUPPORTED`.
  @ours : String
  @theirs : String
  @new : String

  def initialize(@runner : String, @d8 : String, @binaryen : String, @random : Random, @count : Int32, directory : String)
    @ours, @theirs, @new = {"awsm", "v8", "unsupported"}.map do |name|
      File.join(directory, name).tap { |path| Dir.mkdir_p(path) }
    end
  end

  # Returns the number of differences.
  def run : Int32
    generate
    tables = results("awsm", @runner, [@ours] + @names)
    {@theirs => @names, @new => UNSUPPORTED.map_with_index { |_, i| "u#{i}" }}.each do |directory, names|
      Driver.run!(@runner, [directory] + names, env: {"ENCODE_ONLY" => "1"}, timeout: TIME)
    end
    tables.merge!(results("d8", @d8, v8_arguments(@theirs, @names)))
    tables["binaryen"] = Driver.map(@for_binaryen, 4) { |name| with_binaryen(name) }.reduce(Table.new) { |all, some| all.merge!(some) }
    compare(tables)
    UNSUPPORTED.each_with_index { |unsupported, i| try(unsupported, "u#{i}") }
    @failures
  end

  private def generate : Nil
    @count.times do |i|
      engine = i.odd? ? "binaryen" : "v8"
      text = Generators::Sharing.module(@random, engine)
      @names << "m#{i}"
      write(@ours, @names.last, text)
      write(@theirs, @names.last, for_v8(text))
      @for_binaryen << @names.last if engine == "binaryen"
    end
    Math.max(@count // 20, 2).times do |i|
      template = i.odd? ? Threads::TURNS : Threads::MUTEX
      addend, rounds = @random.rand(1...1000), @random.rand(500...1500)
      @names << "t#{i}.threads"
      write(@ours, @names.last, Threads.module(template, addend, rounds, shared: true))
      write(@theirs, @names.last, for_v8(Threads.module(template, addend, rounds, shared: false)))
    end
    UNSUPPORTED.each_with_index { |unsupported, i| write(@new, "u#{i}", "(module #{unsupported.code})") }
  end

  private def write(directory : String, name : String, text : String) : Nil
    File.write(File.join(directory, "#{name}.wat"), text)
  end

  # The same with what V8 lacks replaced by what gives the same results.
  private def for_v8(text : String) : String
    text.gsub(/((?:struct|array)\.atomic\.rmw\.\w+) acqrel/, "\\1 seqcst")
  end

  private def v8_arguments(directory : String, names : Array(String)) : Array(String)
    ["--wasm-shared", "--wasm-acquire-release", File.join(__DIR__, "run.js"), "--", directory] + names
  end

  private def normalized(result : String) : String
    return result unless result.starts_with?("trap")
    kind = TRAPS.find { |_, pattern| result.matches?(pattern) }
    kind ? "trap: #{kind[0]}" : result
  end

  # Runs run.cr or run.js. Returns a table for each tier or engine.
  private def results(name : String, command : String, arguments : Array(String)) : Hash(String, Table)
    tables = {} of String => Table
    Driver.run!(command, arguments, timeout: TIME).output.each_line do |line|
      parts = line.split('\t')
      Driver.fail("#{name} says: #{line}") unless parts.size == 4
      (tables[parts[1]] ||= Table.new)[{parts[0], parts[2]}] = normalized(parts[3])
    end
    tables
  end

  private def with_binaryen(name : String) : Table
    output = Driver.run!(@binaryen, ["-all", File.join(@ours, "#{name}.wasm"), "--fuzz-exec-before", "-q"], timeout: TIME).output
    table = Table.new
    current = ""
    output.each_line do |line|
      case line
      when /^\[fuzz-exec\] export (\w+)/
        current = $1
        table[{name, current}] = "nothing"
      when /^\[trap (.*)\]/
        table[{name, current}] = normalized("trap: #{$1}")
      when /^\[fuzz-exec\] note result: (\w+) => (-?\d+)/
        table[{name, $1}] = $2.to_i128.to_u64!.to_s
      else
        Driver.fail("Binaryen says about #{name}: #{output[-2000..]? || output}") unless line.starts_with?("[fuzz-exec]")
      end
    end
    table
  end

  private def compare(tables : Hash(String, Table)) : Nil
    expected = tables["baseline"]
    tables.each do |engine, table|
      table.each do |(name, export), result|
        wanted = expected[{name, export}]?
        failure("#{name} #{export}: #{engine} has #{result}, but baseline #{wanted || "nothing"}") unless result == wanted
      end
      missing = expected.keys.reject { |key| table.has_key?(key) || (engine == "binaryen" && !@for_binaryen.includes?(key[0])) }
      failure("#{engine} lacks #{missing.first(5)}") unless missing.empty?
      kinds = table.values.tally_by { |result| result.starts_with?("trap") ? result : "result" }
      puts "#{engine}: #{table.size} calls, #{kinds.to_a.sort!.join(", ") { |kind, number| "#{number} #{kind}" }}"
    end
  end

  # Checks that exactly those engines reject it that are said to.
  private def try(unsupported : Unsupported, name : String) : Nil
    accepted = {
      "v8"       => Driver.run(@d8, v8_arguments(@new, [name]), timeout: TIME),
      "binaryen" => Driver.run(@binaryen, ["-all", File.join(@new, "#{name}.wasm"), "-q"], timeout: TIME),
    }
    accepted.each do |engine, outcome|
      Driver.fail("#{engine} takes too long with #{unsupported.what}") unless outcome.status
      next unless outcome.success? == unsupported.engines.includes?(engine)
      failure("#{engine} #{outcome.success? ? "now knows" : "does not know"} #{unsupported.what}")
    end
    puts "not compared with #{unsupported.engines.join(" and ")}: #{unsupported.what}"
  end

  private def failure(message : String) : Nil
    @failures += 1
    puts "FAILED #{message}"
  end
end

d8 = binaryen = nil
seed, count, work = 1, 200, File.join(__DIR__, "..", ".work", "engines")
OptionParser.parse do |options|
  options.banner = "Usage: compare RUNNER --d8 D8 --binaryen DIRECTORY [options]"
  options.on("--d8 PATH", "V8's shell") { |path| d8 = File.expand_path(path) }
  options.on("--binaryen DIRECTORY", "where wasm-opt is") { |path| binaryen = File.expand_path("wasm-opt", path) }
  options.on("--seed N", "what the modules depend on") { |number| seed = number.to_i }
  options.on("--count N", "modules for one thread, 200 by default") { |number| count = number.to_i }
  options.on("--work DIRECTORY", "where the modules go, conformance/.work/engines by default") { |path| work = path }
end
unless (runner = ARGV[0]?) && (v8 = d8) && (wasm_opt = binaryen)
  Driver.fail("RUNNER, --d8 and --binaryen are needed")
end
puts "seed #{seed}"
failures = Driver.locked(work) do |directory|
  Comparison.new(File.expand_path(runner), v8, wasm_opt, Driver.random("engines", seed), count, directory).run
end
puts failures == 0 ? "OK" : "#{failures} differences"
exit(failures == 0 ? 0 : 1)
