# Runs the exported functions of modules with random arguments in every
# configuration of the compiler. Driven by run_differential.cr.
#
# Prints one line per call, with tabs between file, function, arguments and
# result, and one that starts with DIFF if configurations disagree. Each call gets a
# new instance. Numbers are printed as `type:bits`.
#
# Some modules are then compiled once more and shared by several threads, which
# repeat all calls until the functions were replaced by optimized ones.
require "../src/awsm"
include Awsm

record Configuration, tier : JIT::Tier, metered : Bool do
  def limits : Runtime::ExecutionLimits
    Runtime::ExecutionLimits.new(max_instructions: metered ? 1_u64 << 40 : nil, max_memory_pages: 100_u64, max_table_elements: 100_000_u64, max_array_size: 1_u64 << 20)
  end
end

# Few enough that most loops go on with optimized code at some time.
JIT::ModuleCode.optimize_after = 2

CONFIGURATIONS = [JIT::Tier::Baseline, JIT::Tier::Optimized, JIT::Tier::Synchronous, JIT::Tier::Automatic].flat_map do |tier|
  [Configuration.new(tier, false), Configuration.new(tier, true)]
end

INTERESTING = {0_u64, 1_u64, UInt64::MAX, 0x8000000080000000_u64, 0x7fffffff7fffffff_u64}

def argument(type : Types::ValueType, random : Random) : Awsm::Value
  bits = random.rand(3) == 0 ? random.rand(UInt64) : random.rand(2) == 0 ? random.rand(200_u64) : INTERESTING.sample(random)
  case type
  when .i32?  then Awsm::Value.i32(bits.to_i32!)
  when .i64?  then Awsm::Value.i64(bits.to_i64!)
  when .f32?  then Awsm::Value.f32({0_f32, 1.5_f32, -0_f32, Float32::INFINITY, bits.to_f32}.sample(random))
  when .f64?  then Awsm::Value.f64({0_f64, 1.5, -0_f64, Float64::INFINITY, bits.to_f64}.sample(random))
  when .v128? then Awsm::Value.v128(Runtime::V128.new(bits, random.rand(UInt64)))
  else             raise "BUG: unexpected #{type}"
  end
end

def show(value : Awsm::Value) : String
  case value.kind
  when .i32?  then "i32:#{value.as_i32.to_u32!}"
  when .i64?  then "i64:#{value.as_i64.to_u64!}"
  when .f32?  then value.as_f32.nan? ? "f32:nan" : "f32:#{value.as_f32.unsafe_as(UInt32)}"
  when .f64?  then value.as_f64.nan? ? "f64:nan" : "f64:#{value.as_f64.unsafe_as(UInt64)}"
  when .v128? then "v128:#{value.high_bits.to_u128 << 64 | value.low_bits}"
  else             value.null? ? "ref:null" : "ref:#{value.kind}"
  end
end

# What a call may have changed.
def state(instance : Runtime::ModuleInstance) : String
  instance.exports.compact_map do |_, export|
    case export
    when Runtime::Global then show(export.value)
    when Runtime::Table  then export.size.to_s
    when Runtime::Memory
      bytes = Bytes.new(export.byte_size.to_i)
      export.read(0, bytes)
      bytes.hash.to_s
    end
  end.join(' ')
end

def attempt(& : -> String) : String
  yield
rescue Runtime::WasmException
  "exception"
rescue ex : Error::Trap
  "trap #{ex.message}"
end

def instantiate(compiled : Runtime::CompiledModule, configuration : Configuration) : Runtime::ModuleInstance
  Runtime::ModuleInstance.new(Runtime::Store.new, compiled, Runtime::Linker.new, configuration.limits)
end

# Collects garbage and overwrites the memory that became free, so that an object
# the collector could not see is noticed.
def overwrite_garbage : Nil
  GC.collect
  {16, 32, 48, 64, 128, 256}.each do |size|
    500.times { GC.malloc_atomic(size).as(UInt8*).fill(size, 0xaa_u8) }
  end
end

record Repeat, name : String, arguments : Array(Awsm::Value), outcome : {String, String}

def outcome(instance : Runtime::ModuleInstance, name : String, arguments : Array(Awsm::Value)) : {String, String}
  result = attempt { instance.call(name, arguments).map { |value| show(value) }.join(' ') }
  # How much fits on the stack depends on the tier.
  {result, result.ends_with?("exhausted") ? "" : state(instance)}
end

THREADS = 4
CONTEXT = Fiber::ExecutionContext::Parallel.new("differential", THREADS)
ROUNDS  = 130

# Yields what went wrong on each thread.
def share(mod : AST::Module, calls : Array(Repeat), & : String ->) : Nil
  shared = Runtime::CompiledModule.new(mod)
  problems = Channel(String?).new
  THREADS.times do |thread|
    CONTEXT.spawn do
      problem = nil
      ROUNDS.times do |round|
        configuration = Configuration.new(JIT::Tier::Automatic, (thread + round) % 4 == 0)
        calls.each do |call|
          found = outcome(instantiate(shared, configuration), call.name, call.arguments)
          problem ||= "#{call.name}\t\tthreads\t#{found}\t#{call.outcome}" unless found == call.outcome
        end
      end
      problems.send(problem)
    rescue ex
      problems.send("\t\tthreads\t#{ex.class}: #{ex.message}")
    end
  end
  THREADS.times { problems.receive.try { |problem| yield problem } }
end

def check(file : String) : Nil
  mod = Binary::Parser.parse(File.open(file, &.getb_to_end))
  compiled = CONFIGURATIONS.map { |configuration| Runtime::CompiledModule.new(mod, configuration.tier) }
  number = File.basename(file, ".wasm").to_u64
  random = Random.new(number)
  calls = [] of Repeat
  failure = attempt { instantiate(compiled[0], CONFIGURATIONS[0]); "" }
  return puts "#{file}\t\t\t#{failure}" unless failure.empty?
  mod.exports.select(&.kind.function?).each do |export|
    type = instantiate(compiled[0], CONFIGURATIONS[0]).export?(export.name).as(Runtime::Function).type
    next if type.params.types.any?(&.ref_type)
    2.times do
      arguments = type.params.types.map { |param| argument(param, random) }
      shown = arguments.map { |value| show(value) }.join(' ')
      instances = CONFIGURATIONS.zip(compiled).map { |configuration, code| instantiate(code, configuration) }
      overwrite_garbage
      outcomes = instances.map { |instance| outcome(instance, export.name, arguments) }
      calls << Repeat.new(export.name, arguments, outcomes[0])
      puts "#{file}\t#{export.name}\t#{shown}\t#{outcomes[0][0]}"
      outcomes.zip(CONFIGURATIONS) do |outcome, configuration|
        puts "DIFF\t#{file}\t#{export.name}\t#{shown}\t#{configuration}\t#{outcome}\t#{outcomes[0]}" unless outcome == outcomes[0]
      end
    end
  end
  share(mod, calls) { |problem| puts "DIFF\t#{file}\t#{problem}" } if number % 16 < 2
end

ARGV.each do |file|
  check(file)
  puts "DONE\t#{file}"
rescue ex
  puts "DIFF\t#{file}\t\t\t#{ex.class}: #{ex.message}"
ensure
  STDOUT.flush
end
