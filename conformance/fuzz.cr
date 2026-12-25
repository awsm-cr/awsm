# Gives files that may be malformed to every parser and validator, and runs the
# modules that pass. Driven by run_fuzz.cr.
#
# Prints for each file, separated by tabs: START and the file, then DONE, the
# file, the verdict, a message, the milliseconds it took and the most memory
# the process had until then, in KiB. If the first argument is `--shared-everything`,
# modules may use the shared-everything-threads proposal. Verdicts are `accepted`,
# `rejected` and `BUG`, which is for anything that must never happen.
#
# `fuzz --encode MODULE.wat` writes the module in the binary format to standard output.
require "../src/awsm"

module Fuzz
  extend self
  include Awsm

  class Bug < Exception
  end

  TIERS  = {JIT::Tier::Baseline, JIT::Tier::Optimized}
  LIMITS = Runtime::ExecutionLimits.new(max_instructions: 200_000_u64, max_memory_pages: 64_u64, max_table_elements: 10_000_u64,
    max_array_size: 1_u64 << 20, max_object_memory: 16_u64 << 20, max_total_memory: 16_u64 << 20)
  NUMBERS = {0_u64, 1_u64, UInt64::MAX, 0x8000000080000000_u64, 0x7fffffff7fffffff_u64, 65535_u64}

  # Whether modules may use the shared-everything-threads proposal.
  SHARED_EVERYTHING = ARGV.first? == "--shared-everything"

  def check(file : String) : Nil
    contents = File.open(file, &.getb_to_end)
    case file
    when .ends_with?(".wit")           then Component::WIT.parse(String.new(contents), features: nil)
    when .ends_with?(".component.wat") then check(Component::Text::Parser.parse(String.new(contents)))
    when .ends_with?(".wat")           then check(Text::Parser.parse(String.new(contents)))
    else
      if Component::Binary.component?(contents)
        check(Component::Binary::Parser.parse(contents))
      else
        check(Binary::Parser.parse(contents))
      end
    end
  end

  # What is valid must stay valid when awsm writes it.
  private def check(component : Component::AST::Component) : Nil
    Component::Validator.validate(component)
    claim("encoded component") do
      Component::Validator.validate(Component::Binary::Parser.parse(Component::Binary::Encoder.encode(component)))
    end
  end

  private def check(mod : AST::Module) : Nil
    Validation::Validator.validate(mod, shared_everything: SHARED_EVERYTHING)
    claim("encoded module") do
      Validation::Validator.validate(Binary::Parser.parse(Binary::Encoder.encode(mod)), shared_everything: SHARED_EVERYTHING)
    end
    run(mod)
  end

  # Turns a rejection inside the block into a bug.
  private def claim(what : String, &) : Nil
    yield
  rescue error : Error::Base
    raise Bug.new("#{what} is rejected: #{error.message}")
  end

  # Fills what the next call uses as its stack, so that reading a slot which was
  # not written makes a difference: nothing is mapped at the address.
  private def soil_stack : Nil
    Runtime::ValueStack.use(LIMITS.max_stack_size, 0_u32) do |_, base|
      (Runtime::ValueStack::INITIAL // 8).times { |i| base[i] = 0x4141414141414140_u64 }
    end
  end

  # Runs everything *mod* exports with both tiers, which must agree.
  private def run(mod : AST::Module) : Nil
    outcomes = TIERS.map { |tier| outcome(mod, tier) }
    shorter = outcomes.min_of(&.size)
    difference = (0...shorter).find { |i| outcomes[0][i] != outcomes[1][i] }
    raise Bug.new("baseline: #{outcomes[0][difference]}, optimized: #{outcomes[1][difference]}") if difference
  end

  # What happens, step by step, as far as it does not depend on the tier.
  private def outcome(mod : AST::Module, tier : JIT::Tier) : Array(String)
    steps = [] of String
    instance = nil.as(Runtime::ModuleInstance?)
    step = attempt do
      store = Runtime::Store.new
      instance = Runtime::ModuleInstance.new(store, Runtime::CompiledModule.new(mod, tier, shared_everything: SHARED_EVERYTHING), imports(mod, store), LIMITS)
      "instantiated"
    end
    return steps unless step
    steps << step
    return steps unless instance
    instance.exports.each do |name, export|
      next unless export.is_a?(Runtime::Function)
      NUMBERS.first(3).each_with_index do |_, round|
        next unless arguments = arguments(mod, export.type, round)
        soil_stack
        step = attempt { export.call(arguments).map { |value| show(value) }.join(' ') } || return steps
        steps << "#{name.inspect} #{step} #{state(instance)}"
      end
    end
    steps
  end

  # Returns nil if a limit was hit whose place depends on the tier: the depth of
  # the stack and the number of instructions.
  private def attempt(& : -> String) : String?
    yield
  rescue Runtime::GasExhausted
    nil
  rescue error : Error::Base | Runtime::WasmException
    "#{error.class}: #{error.message}" unless error.message.try(&.ends_with?("stack exhausted"))
  end

  private def arguments(mod : AST::Module, type : Types::FuncType, round : Int32) : Array(Value)?
    type.params.types.map_with_index do |param, i|
      default(mod, param, NUMBERS[(round * 3 + i) % NUMBERS.size]) || return
    end
  end

  private def default(mod : AST::Module, type : Types::ValueType, bits : UInt64 = 0_u64) : Value?
    case type
    when .i32?  then Value.i32(bits.to_i32!)
    when .i64?  then Value.i64(bits.to_i64!)
    when .f32?  then Value.f32(bits.to_f32)
    when .f64?  then Value.f64(bits.to_f64)
    when .v128? then Value.v128(Runtime::V128.new(bits, ~bits))
    else             type.ref_type.try { |reference| null(mod, reference) if reference.nullable? }
    end
  end

  private def null(mod : AST::Module, type : Types::RefType) : Value
    case type.heap_type.abstract_type
    when Nil                           then Value.null(concrete_function?(mod, type) ? Value::Kind::FuncRef : Value::Kind::AnyRef)
    when .func?, .no_func?             then Value.null(:func_ref)
    when .extern?, .no_extern?         then Value.null(:extern_ref)
    when .exn?, .no_exn?               then Value.null(:exn_ref)
    when .wait_queue?, .no_wait_queue? then Value.null(:wait_queue_ref)
    else                                    Value.null(:any_ref)
    end
  end

  private def concrete_function?(mod : AST::Module, type : Types::RefType) : Bool
    index = type.heap_type.type_index
    !index.nil? && !mod.types[index].func_type?.nil?
  end

  private def show(value : Value) : String
    case value.kind
    when .f32?        then value.as_f32.nan? ? "nan" : value.as_f32.unsafe_as(UInt32).to_s
    when .f64?        then value.as_f64.nan? ? "nan" : value.as_f64.unsafe_as(UInt64).to_s
    when .i32?, .i64? then value.low_bits.to_s
    when .v128?       then "#{value.high_bits}:#{value.low_bits}"
    else                   value.null? ? "null" : "reference"
    end
  end

  private def state(instance : Runtime::ModuleInstance) : String
    instance.exports.compact_map do |_, export|
      case export
      when Runtime::Global then show(export.value)
      when Runtime::Table  then export.size.to_s
      when Runtime::Memory
        bytes = Bytes.new(export.byte_size.to_i)
        export.read(0, bytes)
        "#{bytes.size} #{bytes.hash}"
      end
    end.join(' ')
  end

  # Something of the right type for every import.
  private def imports(mod : AST::Module, store : Runtime::Store) : Runtime::Linker
    linker = Runtime::Linker.new
    mod.imports.each do |import|
      case descriptor = import.descriptor
      in AST::Import::FunctionImport
        type = mod.types.func_type(descriptor.type_idx)
        shared = mod.types[descriptor.type_idx].shared?
        linker.define_host_function(import.module_name, import.name, type, shared: shared) do
          type.results.types.map { |result| default(mod, result) || raise Error::Trap.new("no value for import") }
        end
      in AST::Import::TableImport
        linker.define(import.module_name, import.name, Runtime::Table.new(descriptor.table_type))
      in AST::Import::MemoryImport
        linker.define(import.module_name, import.name, Runtime::Memory.new(descriptor.mem_type.limits, LIMITS.max_memory_pages, shared: descriptor.mem_type.shared?))
      in AST::Import::GlobalImport
        global = descriptor.global_type
        if global.thread_local?
          # Others cannot be made by the host.
          next if global.value_type.ref_type.try(&.heap_type.concrete?)
          linker.define(import.module_name, import.name, Runtime::Global.thread_local(store, global.value_type, mutable: global.mutable))
          next
        end
        value = default(mod, global.value_type)
        linker.define(import.module_name, import.name, Runtime::Global.new(global, value)) if value
      in AST::Import::TagImport
      end
    end
    linker
  end

  # Most memory the process has had, in KiB.
  def peak_memory : Int64
    usage = uninitialized LibC::RUsage
    LibC.getrusage(LibC::RUSAGE_SELF, pointerof(usage))
    peak = usage.ru_maxrss.to_i64
    {% if flag?(:darwin) %} peak // 1024 {% else %} peak {% end %}
  end
end

if ARGV.first? == "--encode"
  STDOUT.write(Awsm::Binary::Encoder.encode(Awsm::Text::Parser.parse(File.read(ARGV[1]))))
  exit
end

ARGV.each do |file|
  next if file.starts_with?("--")
  puts "START\t#{file}"
  STDOUT.flush
  started = Time.instant
  verdict, message = begin
    Fuzz.check(file)
    {"accepted", ""}
  rescue error : Awsm::Error::Base
    {"rejected", error.message}
  rescue error
    {"BUG", "#{error.class}: #{error.message} #{error.backtrace?.try(&.first(6))}"}
  end
  elapsed = (Time.instant - started).total_milliseconds.round.to_i
  puts "DONE\t#{file}\t#{verdict}\t#{message.to_s.scrub.gsub(/[\t\r\n]/, ' ')}\t#{elapsed}\t#{Fuzz.peak_memory}"
  STDOUT.flush
end
