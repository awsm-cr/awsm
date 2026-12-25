# Tries to break awsm with input that is almost right.
#
#     crystal build conformance/fuzz.cr -o fuzz
#     crystal run --release conformance/run_fuzz.cr -- ./fuzz --seed 1 --seeds conformance/.work/json
#
# Changes modules, components, WAT and WIT at random and gives them to every parser and
# validator. awsm must accept or reject each within bounds on time and memory. What it
# accepts must still be valid after awsm encodes it, and modules must run the same with
# both tiers. `wasm-tools` must agree about what is valid.
#
# Starts from files that `wasm-tools smith` and our own generators make, and from those in
# the directories given with --seeds. Input depends only on --seed and on them. With
# --shared-everything, all of it allows the shared-everything-threads proposal, which only
# modules and WAT are tried with.
#
# Needs `wasm-tools` on PATH (or WASM_TOOLS).
require "awsm-ast/conformance/driver"
require "./disagreements"
require "./generators/*"

# Files of each kind to start from.
MAX_SEEDS = 3000
# Files for each process.
BATCH = 50
# Bounds for one file. Machines that run CI are slow and have other things to do.
SECONDS   =   20
MEGABYTES = 1500

enum Kind
  Core
  Component
  Wat
  ComponentWat
  Wit

  def extension : String
    case self
    in .core?, .component? then "wasm"
    in .wat?               then "wat"
    in .component_wat?     then "component.wat"
    in .wit?               then "wit"
    end
  end

  # What files are called, and the option.
  def label : String
    to_s.underscore.tr("_", ".")
  end

  def for_components? : Bool
    self == Component || self == ComponentWat
  end

  def self.of(name : String, data : Bytes) : Kind
    return Wit if name.ends_with?(".wit")
    return data[4, 4] == Bytes[1, 0, 0, 0] ? Core : Component if name.ends_with?(".wasm")
    String.new(data).scrub.matches?(/\A\s*(;;[^\n]*\s*)*\(component/) ? ComponentWat : Wat
  end
end

# A file that was tried: where it is, what it has and what awsm said.
record Try, path : String, kind : Kind, data : Bytes
record Verdict, name : String, message : String

class Fuzz
  # What a run found.
  getter failures = [] of {String, String}
  getter counts = Hash({String, String}, Int32).new(0)

  @tools : String
  @directory : String
  @seeds = Hash(Kind, Array(Bytes)).new { |hash, kind| hash[kind] = [] of Bytes }

  def initialize(@runner : String, @directory, @seed : Int32, @shared_everything : Bool, @jobs : Int32)
    @tools = Driver.tool("WASM_TOOLS", "wasm-tools")
    @disagreements = Disagreements.new(@tools, @shared_everything)
  end

  def run(directories : Array(String), generate : Int32, kinds : Array(Kind), count : Int32) : Nil
    directories.each { |directory| gather(directory) }
    generate(generate)
    print_binaries
    keep_valid
    missing = kinds.select { |kind| @seeds[kind].empty? }
    Driver.fail("nothing to start from for #{missing.join(", ", &.label)}") unless missing.empty?
    puts "starting from #{kinds.join(", ") { |kind| "#{@seeds[kind].size} #{kind.label}" }}"
    STDOUT.flush
    tries = Array.new(count) { |number| change(kinds[number % kinds.size], number) }
    verdicts = verdicts(tries)
    Driver.map(tries, @jobs) { |try| judge(try, verdicts[try.path]) }
  end

  # Files of a directory to start from.
  private def gather(directory : String) : Nil
    Driver.fail("there is no directory #{directory}") unless Dir.exists?(directory)
    Dir.glob(File.join(directory, "**", "*.{wasm,wat,wit}")).sort!.each do |path|
      next unless 8 < File.size(path) < 20_000
      data = File.open(path, &.getb_to_end)
      @seeds[Kind.of(path, data)] << data
    end
  end

  private def generate(count : Int32) : Nil
    modules = Driver.map(0...count, @jobs) { |number| smith(Driver.random(@seed, "module", number)) }
    @seeds[Kind::Core].concat(modules.compact)
    packages = Driver.map(0...count, @jobs) { |number| smith_package(Driver.random(@seed, "package", number), number) }
    packages.each do |text, component|
      @seeds[Kind::Wit] << text if text
      @seeds[Kind::Component] << component if component
    end
    (count // 4).times do |number|
      seed = @seed + number
      texts = [Generators::Dense.module(seed), Generators::Bounds.module(seed), Generators::Unwinding.module(seed)]
      if @shared_everything
        texts << Generators::Sharing.module(Driver.random(@seed, "sharing", number), "awsm")
        # wasm-tools could not encode it.
        path = File.join(@directory, "sharing.wat")
        File.write(path, texts.last)
        @seeds[Kind::Core] << Driver.run!(@runner, ["--encode", path]).bytes
      end
      texts.each { |text| @seeds[Kind::Wat] << text.to_slice }
    end
  end

  # A random module, some of whose functions are sometimes invalid.
  private def smith(random : Random) : Bytes?
    outcome = Driver.run(@tools, [
      "smith", "--ensure-termination", "--gc-enabled=true", "--exceptions-enabled=true", "--tail-call-enabled=true", "--memory64-enabled=true",
      "--threads-enabled=true", "--relaxed-simd-enabled=true", "--custom-page-sizes-enabled=false", "--wide-arithmetic-enabled=false",
      "--export-everything=true", "--canonicalize-nans=true", "--max-memories=3", "--max-tables=3",
      "--shared-everything-threads-enabled=#{@shared_everything}", "--allow-invalid-funcs=#{random.rand < 0.3}",
      "--max-instructions=#{{30, 200}.sample(random)}",
    ], input: random.random_bytes({200, 1000, 4000}.sample(random)))
    outcome.bytes if outcome.success?
  end

  # The text of random WIT packages, and a component for one of their worlds.
  private def smith_package(random : Random, number : Int32) : {Bytes?, Bytes?}
    package, mod = {"package", "module"}.map { |name| File.join(@directory, "#{name}#{number}.wasm") }
    return {nil, nil} unless Driver.run(@tools, ["wit-smith", "-o", package], input: random.random_bytes(3000)).success?
    text = tool(["component", "wit", package])
    world = text.try { |bytes| String.new(bytes).match(/^world ([\w-]+)/m) }
    return {text, nil} unless world
    return {text, nil} unless tool(["component", "embed", "--dummy", "-w", world[1], package, "-o", mod])
    component = tool(["component", "new", mod])
    # What is in annotations does not matter to awsm, but does to wasm-tools.
    {text, component && tool(["strip", "-"], component)}
  end

  private def tool(arguments : Array(String), input : Bytes? = nil) : Bytes?
    outcome = Driver.run(@tools, arguments, input: input)
    outcome.bytes if outcome.success?
  end

  # Adds the text of binary files to those of text.
  private def print_binaries : Nil
    { {Kind::Core, Kind::Wat}, {Kind::Component, Kind::ComponentWat} }.each do |kind, target|
      all = @seeds[kind]
      some = all.each_step({1, all.size // 1000}.max).to_a
      texts = Driver.map(some, @jobs) { |data| tool(["print", "-"], @disagreements.for_tools(data)) }
      @seeds[target].concat(texts.compact.reject(&.empty?))
    end
  end

  # Drops most of the invalid files, from which few steps lead anywhere new.
  private def keep_valid : Nil
    random = Driver.random(@seed)
    tries = @seeds.to_a.sort_by(&.[0]).flat_map do |kind, files|
      files.sample(MAX_SEEDS, random).map_with_index { |data, number| write("seed#{number}", kind, data) }
    end
    @seeds.clear
    verdicts = verdicts(tries)
    tries.each do |try|
      verdict = verdicts[try.path]
      failures << {try.path, verdict.message} if verdict.name == "BUG"
      @seeds[try.kind] << try.data if verdict.name != "rejected" || try.data.size % 10 == 0
    end
  end

  private def write(name : String, kind : Kind, data : Bytes) : Try
    path = File.join(@directory, "#{name}-#{kind.for_components? ? "component" : kind.label}.#{kind.extension}")
    File.write(path, data)
    Try.new(path, kind, data)
  end

  private def change(kind : Kind, number : Int32) : Try
    random = Driver.random(@seed, kind, number)
    mutation = Generators::Mutation.new(random)
    data, other = @seeds[kind].sample(random), @seeds[kind].sample(random)
    if kind.extension == "wasm"
      {1, 1, 2, 3}.sample(random).times { data = mutation.binary(data, other) }
    else
      data = mutation.text(String.new(data).scrub, String.new(other).scrub, wat: !kind.wit?).to_slice
    end
    write(number.to_s, kind, data)
  end

  private def verdicts(tries : Array(Try)) : Hash(String, Verdict)
    batches = tries.map(&.path).each_slice(BATCH).to_a
    Driver.map(batches, @jobs) { |batch| ask(batch) }.reduce({} of String => Verdict) { |all, some| all.merge!(some) }
  end

  # Runs awsm on *paths*, again without the ones that stop it.
  private def ask(paths : Array(String)) : Hash(String, Verdict)
    found = {} of String => Verdict
    until paths.empty?
      arguments = @shared_everything ? ["--shared-everything"] + paths : paths
      outcome = Driver.run(@runner, arguments, timeout: (SECONDS + 2 * paths.size).seconds)
      ending = outcome.status ? "#{outcome.ending}: #{outcome.error[-400..]? || outcome.error}" : "takes too long"
      current = read(outcome.output, found)
      remaining = paths.reject { |path| found.has_key?(path) }
      if current
        found[current] = Verdict.new("BUG", ending)
        remaining.delete(current)
      end
      Driver.fail("The runner does not work: #{ending}") if remaining.size == paths.size
      paths = remaining
    end
    found
  end

  # Reads what the runner printed. Returns the file it had not finished.
  private def read(output : String, found : Hash(String, Verdict)) : String?
    current, peak = nil, 0
    output.each_line do |line|
      fields = line.split('\t')
      if fields[0] == "START" && fields.size == 2
        current = fields[1]
      elsif fields[0] == "DONE" && fields.size == 6
        elapsed, memory = fields[4].to_i, fields[5].to_i // 1024
        verdict = Verdict.new(fields[2], fields[3])
        verdict = Verdict.new("BUG", "took #{elapsed} ms") if elapsed > SECONDS * 1000
        verdict = Verdict.new("BUG", "took #{memory - peak} MB") if memory - peak > MEGABYTES
        peak = {peak, memory}.max
        found[fields[1]] = verdict
        current = nil
      end
    end
    current
  end

  # Compares what awsm said with wasm-tools.
  private def judge(try : Try, verdict : Verdict) : Nil
    problem = validate(try)
    counts[{try.kind.label, verdict.name}] += 1
    if verdict.name == "BUG"
      failures << {try.path, verdict.message}
    elsif (verdict.name == "accepted") != problem.nil?
      if @disagreements.explained?(try.path, try.data, problem, verdict.message)
        counts[{"explained", "difference"}] += 1
      elsif problem
        failures << {try.path, "accepted, but wasm-tools says: #{problem}"}
      else
        failures << {try.path, "rejected, but wasm-tools accepts it: #{verdict.message}"}
      end
    end
  end

  # What is wrong with a file for wasm-tools. Nil if it is valid.
  private def validate(try : Try) : String?
    outcome = if try.kind.wit?
                Driver.run(@tools, ["component", "wit", "--all-features", try.path], timeout: 1.minute)
              else
                features = try.kind.for_components? ? "all" : "wasm3,threads#{",shared-everything-threads" if @shared_everything}"
                Driver.run(@tools, ["validate", "--features", features, "-"], input: @disagreements.for_tools(try.data), timeout: 1.minute)
              end
    return if outcome.success?
    outcome.status ? outcome.error.gsub(/\s+/, ' ')[0, 300] : "timeout"
  end
end

seed, count, generate, show, jobs = 1, 5000, 200, 40, System.cpu_count.to_i
kinds, directories, keep, shared_everything = [] of Kind, [] of String, nil.as(String?), false
work = File.join(__DIR__, ".work", "fuzz")
parser = OptionParser.new do |options|
  options.banner = "Usage: run_fuzz RUNNER [options], where RUNNER is built from conformance/fuzz.cr"
  options.on("--seed N", "what the input depends on (1)") { |number| seed = number.to_i }
  options.on("--count N", "files to try (5000)") { |number| count = number.to_i }
  options.on("--kinds NAMES", "what to try, of #{Kind.values.join(",", &.label)}") do |names|
    kinds = names.split(',').map { |name| Kind.values.find { |kind| kind.label == name } || Driver.fail("no kind #{name}") }
  end
  options.on("--shared-everything", "allow the shared-everything-threads proposal") { shared_everything = true }
  options.on("--seeds DIRECTORY", "files to start from; can be repeated") { |directory| directories << directory }
  options.on("--generate N", "modules to generate to start from (200)") { |number| generate = number.to_i }
  options.on("--keep DIRECTORY", "where to copy the files that fail") { |directory| keep = directory }
  options.on("--work DIRECTORY", "where all files go") { |directory| work = directory }
  options.on("--show N", "failures to print (40)") { |number| show = number.to_i }
  options.on("-j N", "processes at a time") { |number| jobs = number.to_i }
end
parser.parse
runner = File.expand_path(ARGV[0]? || Driver.fail(parser.to_s))
kinds = shared_everything ? [Kind::Core, Kind::Wat] : Kind.values if kinds.empty?

Driver.locked(work) do |place|
  fuzz = Fuzz.new(runner, place, seed, shared_everything, jobs)
  fuzz.run(directories, generate, kinds, count)
  keep.try do |directory|
    Dir.mkdir_p(directory) unless fuzz.failures.empty?
    fuzz.failures.each { |path, _| File.copy(path, File.join(directory, File.basename(path))) }
  end
  Driver.report(fuzz.failures.map { |path, message| "#{File.basename(path)} #{message}" }, show)
  fuzz.counts.to_a.sort.each { |(name, verdict), number| puts "%-26s%-10s%8d" % {name, verdict, number} }
  puts "#{count} files, #{fuzz.failures.size} failures, seed #{seed}"
  exit 1 unless fuzz.failures.empty?
end
