# Runs an official WebAssembly testsuite against awsm and enforces the result.
#
#     crystal build --release conformance/wast_runner.cr -o wast_runner
#     crystal run conformance/run.cr -- ./wast_runner
#
# `--suite core` is the one of the specification. `--suite threads` is that of the threads
# proposal, which includes the core testsuite as it was some years ago. What 3.0 has
# changed since is in `Suite::THREADS`. `--suite shared-everything` has the tests of the
# shared-everything-threads proposal and those that wasm-tools and others have for it,
# except for scripts of components, which awsm-component-runtime runs.
#
# Every command in every .wast file is accounted for. Each file runs in its own process, so
# a crash or hang fails that file's remaining commands instead of hiding them. The run
# fails unless every command passes. There is deliberately no list of known failures. It
# also fails if no function that the scripts of the suite call contains some instruction,
# except for those in `never_called`.
#
# Needs `wasm-tools` on PATH (or WASM_TOOLS). The suites are pinned in suites.cr.
require "json"
require "awsm-ast/conformance/driver"
require "./suites"

MODES = {
  "default"    => "as users run it",
  "metered"    => "count instructions",
  "baseline"   => "compile everything with that tier",
  "optimized"  => "compile everything with that tier",
  "switching"  => "optimize functions, also in the middle of loops, when they ran twice",
  "background" => "the same on another thread, while they run",
  "encode"     => "re-encode every module with awsm and run the result",
  "text"       => "compile modules that wasm-tools printed, or awsm for converted scripts, with awsm's WAT parser",
}

# A command of a script: its type and line.
record Command, type : String, line : Int64

record Failure, command : Command, result : String, message : String

suite, mode, filter, removed = Suite::ALL["core"], "default", "", [] of String
timeout, jobs, verbose, work = 30.seconds, System.cpu_count.to_i, false, File.join(__DIR__, ".work")
parser = OptionParser.new do |options|
  options.banner = "Usage: run RUNNER [options], where RUNNER is built from conformance/wast_runner.cr"
  options.on("--suite NAME", Suite::ALL.keys.join(", ")) { |name| suite = Suite::ALL[name]? || Driver.fail("no suite #{name}") }
  options.on("--mode NAME", "one of these:\n#{MODES.join('\n') { |name, meaning| "#{name}: #{meaning}" }}") do |name|
    mode = MODES.has_key?(name) ? name : Driver.fail("no mode #{name}")
  end
  options.on("--filter TEXT", "only files whose name contains this") { |text| filter = text }
  options.on("--removed NAMES", "comma-separated instructions that this runner removes from modules, such as nop for an optimizer: that they are not called is no failure") { |names| removed = names.split(',') }
  options.on("--timeout SECONDS", "for each file (30)") { |seconds| timeout = seconds.to_f.seconds }
  options.on("--work DIRECTORY", "where scripts and modules go") { |directory| work = directory }
  options.on("-j N", "files at a time") { |number| jobs = number.to_i }
  options.on("-v", "print each failure") { verbose = true }
end
parser.parse
runner = File.expand_path(ARGV[0]? || Driver.fail(parser.to_s))
TOOLS         = Driver.tool("WASM_TOOLS", "wasm-tools")
TOOLS_VERSION = Driver.run!(TOOLS, ["--version"]).output.strip

# Every command of a converted script, including those of its threads.
def commands(path : String) : Array(JSON::Any)
  all = [] of JSON::Any
  collect(JSON.parse(File.read(path)), all)
  all
end

def collect(script : JSON::Any, all : Array(JSON::Any)) : Nil
  script["commands"]?.try &.as_a.each do |command|
    all << command
    collect(command, all)
  end
end

# Converts a script with wasm-tools, unless that was done before with the same tool, from
# the same commits.
def convert(suite : Suite, name : String, script : String, directory : String) : String
  place = File.join(directory, name.gsub('/', '_'))
  json, origin = File.join(place, "t.json"), File.join(place, "origin")
  current = "#{TOOLS_VERSION}\n#{suite.sources.join('\n', &.commit)}\n"
  return json if File.exists?(json) && File.exists?(origin) && File.read(origin) == current
  Dir.mkdir_p(place)
  if spellings = suite.spellings
    text = File.read(script)
    script = File.join(place, File.basename(script))
    File.write(script, spellings.reduce(text) { |changed, (old, new)| changed.gsub(old, new) })
  end
  Driver.run!(TOOLS, ["json-from-wast", script, "-o", "#{json}.tmp", "--wasm-dir", place])
  if suite.spellings
    # Before wasm-tools cannot read them any more.
    print_modules("#{json}.tmp")
    Dir.glob(File.join(place, "*.wasm")) { |file| update_encoding(file) }
  end
  File.rename("#{json}.tmp", json)
  File.write(origin, current)
  json
end

# wasm-tools 1.264 writes the ordering of a read-modify-write instruction on objects once,
# while the proposal, and newer versions, have it twice. It also has an older number for
# `ref.i31_shared`.
def update_encoding(file : String) : Nil
  bytes = File.open(file, &.getb_to_end)
  changed = false
  (0...bytes.size - 1).each do |i|
    next unless bytes[i] == 0xfe
    case bytes[i + 1]
    when 0x72
      bytes[i], bytes[i + 1] = 0xfb_u8, 0x1f_u8
    when 0x51..0x57, 0x5a, 0x5b, 0x60..0x66, 0x6b..0x71
      next unless bytes[i + 2]? == 1
      bytes[i + 2] = 0x11_u8
    else next
    end
    changed = true
  end
  File.write(file, bytes) if changed
end

# Converts a script with awsm, every time, because the result depends on it.
def convert_ourselves(runner : String, name : String, script : String, directory : String) : String
  place = File.join(directory, name.gsub('/', '_'))
  Dir.mkdir_p(place)
  text = (Suite::OUR_SPELLINGS[name]? || [] of {Regex, String}).reduce(File.read(script)) { |changed, (old, new)| changed.gsub(old, new) }
  File.write(File.join(place, "script.wast"), text)
  Driver.run!(runner, ["convert", File.join(place, "script.wast"), place])
  File.join(place, "t.json")
end

# Has wasm-tools print the modules of a converted script as text.
def print_modules(json : String) : Nil
  commands(json).each do |command|
    file = command["filename"]?.try(&.as_s)
    next unless file && file.ends_with?(".wasm") && command["type"].as_s.starts_with?("module")
    binary = File.join(File.dirname(json), file)
    text = binary.rchop(".wasm") + ".wat"
    Driver.run!(TOOLS, ["print", binary, "-o", text]) unless File.exists?(text)
  end
end

# What went wrong in a script. Adds the instructions that it called to *called*.
def check(runner : String, arguments : Array(String), expected : Array(Command), timeout : Time::Span, called : Set(String)) : Array(Failure)
  outcome = Driver.run(runner, arguments, timeout: timeout)
  failures, missing = [] of Failure, expected.tally
  outcome.output.each_line do |line|
    fields = line.split('\t')
    called.concat(fields.skip(1)) if fields[0] == "CALLED"
    next unless fields[0] == "CMD" && fields.size >= 4
    command = Command.new(fields[2], fields[3].to_i64)
    missing.update(command) { |count| count - 1 } if missing.has_key?(command)
    failures << Failure.new(command, fields[1], fields[4]? || "") unless fields[1] == "ok"
  end
  missing.each { |command, count| count.times { failures << Failure.new(command, "NOTRUN", "process ended early (#{outcome.ending})") } }
  failures << Failure.new(Command.new("process", 0), "EXIT", outcome.ending) if failures.empty? && !outcome.success?
  failures
end

files = Driver.locked(work) do |place|
  scripts = suite.scripts(place)
  converted = scripts.reject { |name, _| suite.converted?(name) }
  directory = File.join(place, suite.name == "core" ? "json" : "#{suite.name}-json")
  results = Driver.map(converted) do |name, script|
    json = convert(suite, name, script, directory)
    print_modules(json) if mode == "text"
    {name, json}
  end
  results.to_h
end

# Runs with the same runner and mode take turns. Others can run at the same time.
Driver.locked(File.join(work, "ours", "#{File.basename(runner)}-#{mode}")) do |place|
  ours = suite.scripts(File.expand_path(work)).select { |name, _| suite.converted?(name) }
  files.merge!(Driver.map(ours) { |name, script| {name, convert_ourselves(runner, name, script, place)} }.to_h)
  files.select! { |name, _| name.includes?(filter) } unless filter.empty?
  superseded = suite.superseded.values.flat_map(&.split).select { |assertion| files.has_key?(assertion.rpartition(':')[0]) }.to_set
  called = Set(String).new
  problems = [] of String
  total, failed, results = Hash(String, Int32).new(0), Hash(String, Int32).new(0), Hash(String, Int32).new(0)
  left_out = clean = 0

  ran = Driver.map(files.to_a.sort, jobs) do |name, json|
    expected = commands(json).map { |command| Command.new(command["type"].as_s, command["line"].as_i64) }
    arguments = [json, mode]
    arguments << "shared-everything" if suite.shared_everything?(name)
    {name, expected, check(runner, arguments, expected, timeout, called)}
  end
  ran.each do |name, expected, failures|
    expected.each { |command| total[command.type] += 1 }
    old, failures = failures.partition { |failure| failure.result == "ACCEPTED" && superseded.delete("#{name}:#{failure.command.line}") }
    old.each { |failure| total[failure.command.type] -= 1 }
    left_out += old.size
    clean += 1 if failures.empty?
    failures.each do |failure|
      failed[failure.command.type] += 1
      results[failure.result] += 1
      problems << "#{name}:#{failure.command.line} #{failure.command.type} #{failure.result} #{failure.message}"
    end
  end

  share = ->(name : String, all : Int32, bad : Int32) { "%-22s%7d/%-7d%6.1f%%" % {name, all - bad, all, 100 * (all - bad) / {all, 1}.max} }
  total.to_a.sort.each { |type, count| puts share.call(type, count, failed[type]) unless count == 0 }
  puts "#{share.call("TOTAL", total.values.sum, failed.values.sum)}   files clean #{clean}/#{files.size}  #{results.to_a.sort.join(", ") { |result, count| "#{count} #{result}" }}"
  Driver.fail("no commands were run") if total.values.sum == 0
  suite.left_out.each { |name, reason| puts "left out: #{name}, which #{reason}" }
  puts "#{left_out} superseded assertions left out" unless suite.superseded.empty?
  superseded.each { |assertion| problems << "#{assertion} is listed as superseded but passes" }
  if filter.empty?
    wanted = Driver.run!(runner, ["instructions", suite.name]).output.split.to_set - removed
    problems.concat((wanted - called - suite.never_called).map { |name| "no script calls #{name}" }.sort!)
    suite.never_called.each { |name| problems << "#{name} is listed as never called but is" if called.includes?(name) }
    puts "#{(wanted & called).size}/#{wanted.size} instructions called"
  end
  Driver.report(problems, verbose ? Int32::MAX : 40)
  puts problems.empty? ? "OK" : "#{problems.size} failures"
  exit 1 unless problems.empty?
end
