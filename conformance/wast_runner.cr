# Executes one converted testsuite script and prints a result line per command.
# Driven by run.cr, which fails any command that prints no line. At the end comes a line
# with the instructions of the functions that were called.
#
# `wast_runner convert SCRIPT DIRECTORY` converts a script, and
# `wast_runner instructions SUITE` lists the instructions that a suite has to call.
require "../src/awsm"
require "json"
require "sync/rw_lock"
require "./convert"
require "./instructions"
include Awsm

if ARGV[0] == "convert"
  Conversion.new(ARGV[2]).run(ARGV[1])
  exit
elsif ARGV[0] == "instructions"
  puts Instructions.wanted(ARGV[1]).join('\n')
  exit
end

alias V = Awsm::Runtime::Value
PATH   = ARGV[0]
DIR    = File.dirname(PATH)
MODE   = ARGV[1]? || "default"
LIMITS = Runtime::ExecutionLimits.new(max_instructions: MODE == "metered" ? 1_u64 << 40 : nil)
TIER   = {"baseline" => JIT::Tier::Baseline, "optimized" => JIT::Tier::Optimized, "switching" => JIT::Tier::Synchronous}[MODE]? || JIT::Tier::Automatic
JIT::ModuleCode.optimize_after = 2 if MODE.in?("switching", "background")
# Proposals that are off by default.
SHARED_EVERYTHING = ARGV[2]? == "shared-everything"

OUTPUT = Sync::RWLock.new
# What functions that were called contain.
CALLED = Set(String).new

def rec(type, res, line, msg = "")
  OUTPUT.write do
    puts "CMD\t#{res}\t#{type}\t#{line}\t#{res == "ok" ? "" : msg.scrub.gsub(/\s+/, ' ')[0, 200]}"
    STDOUT.flush
  end
end

class Unsup < Exception; end

def bits32(s) : UInt32
  s.starts_with?("-") ? s.to_i32.unsafe_as(UInt32) : s.to_u32
end

def bits64(s) : UInt64
  s.starts_with?("-") ? s.to_i64.unsafe_as(UInt64) : s.to_u64
end

LB = {"i8" => 8, "i16" => 16, "i32" => 32, "f32" => 32, "i64" => 64, "f64" => 64}

def lanebits(s, w) : UInt64
  v = s.starts_with?("-") ? s.to_i64.unsafe_as(UInt64) : s.to_u64
  w == 64 ? v : v & ((1_u64 << w) - 1)
end

def to_v128(j)
  w = LB[j["lane_type"].as_s]; lo = 0_u64; hi = 0_u64
  j["value"].as_a.each_with_index do |s, i|
    b = lanebits(s.as_s, w); pos = i * w
    pos < 64 ? (lo |= b << pos) : (hi |= b << (pos - 64))
  end
  Awsm::Runtime::V128.new(lo, hi)
end

def arg(j) : V
  t = j["type"].as_s
  v = j["value"]?
  case t
  when "i32"       then V.i32(bits32(v.not_nil!.as_s).unsafe_as(Int32))
  when "i64"       then V.i64(bits64(v.not_nil!.as_s).unsafe_as(Int64))
  when "f32"       then V.f32(bits32(v.not_nil!.as_s).unsafe_as(Float32))
  when "f64"       then V.f64(bits64(v.not_nil!.as_s).unsafe_as(Float64))
  when "v128"      then V.v128(to_v128(j))
  when "externref" then V.extern_ref(v.nil? || v.as_s == "null" ? nil : v.as_s.to_u32)
  when "funcref"   then V.null(V::Kind::FuncRef)
  when "exnref"    then V.null(V::Kind::ExnRef)
  when "anyref"
    # A number stands for a host reference that was converted to `any`.
    v.nil? || v.as_s == "null" ? V.null(V::Kind::AnyRef) : V.reference(V::Kind::AnyRef, V.extern_ref(v.as_s.to_u32).low_bits)
  else raise "Unknown argument type #{t}"
  end
end

def fmatch(s, b : UInt64, w) : Bool
  exp = w == 32 ? 0x7f800000_u64 : 0x7ff0000000000000_u64
  q = w == 32 ? 0x400000_u64 : 0x8000000000000_u64
  sign = w == 32 ? 0x80000000_u64 : 0x8000000000000000_u64
  case s
  when "nan:canonical"  then (b & ~sign) == (exp | q)
  when "nan:arithmetic" then (b & (exp | q)) == (exp | q)
  else                       lanebits(s, w) == b
  end
end

def match(j, a : V) : Bool
  t = j["type"].as_s; v = j["value"]?
  case t
  when "either" then j["values"].as_a.any? { |x| match(x, a) }
  when "i32"    then a.kind.i32? && bits32(v.not_nil!.as_s) == a.as_i32.unsafe_as(UInt32)
  when "i64"    then a.kind.i64? && bits64(v.not_nil!.as_s) == a.as_i64.unsafe_as(UInt64)
  when "f32"    then a.kind.f32? && fmatch(v.not_nil!.as_s, a.as_f32.unsafe_as(UInt32).to_u64, 32)
  when "f64"    then a.kind.f64? && fmatch(v.not_nil!.as_s, a.as_f64.unsafe_as(UInt64), 64)
  when "v128"
    return false unless a.kind.v128?
    w = LB[j["lane_type"].as_s]; x = a.as_v128; fl = j["lane_type"].as_s.starts_with?("f")
    j["value"].as_a.each_with_index.all? do |s, i|
      pos = i * w
      b = pos < 64 ? x.lo >> pos : x.hi >> (pos - 64)
      b &= (1_u64 << w) - 1 if w < 64
      fl ? fmatch(s.as_s, b, w) : lanebits(s.as_s, w) == b
    end
  when "refnull"       then a.null?
  when "nullref"       then a.kind.any_ref? && a.null?
  when "nullfuncref"   then a.kind.func_ref? && a.null?
  when "nullexternref" then a.kind.extern_ref? && a.null?
  when "nullexnref"    then a.kind.exn_ref? && a.null?
  else
    kinds = case t
            when "funcref"                then {V::Kind::FuncRef}
            when "externref"              then {V::Kind::ExternRef}
            when "exnref"                 then {V::Kind::ExnRef}
            when "i31ref", "i31refshared" then {V::Kind::I31Ref}
            when "structref"              then {V::Kind::StructRef}
            when "arrayref"               then {V::Kind::ArrayRef}
            when "eqref"                  then {V::Kind::I31Ref, V::Kind::StructRef, V::Kind::ArrayRef}
            when "anyref"                 then {V::Kind::AnyRef, V::Kind::I31Ref, V::Kind::StructRef, V::Kind::ArrayRef}
            when "waitqueueref"           then {V::Kind::WaitQueueRef}
            else                               raise "Unknown result type #{t}"
            end
    return false unless kinds.includes?(a.kind)
    return !a.null? unless v
    v.as_s == "null" ? a.null? : a.low_bits == V.extern_ref(v.as_s.to_u32).low_bits
  end
end

alias T = Types::ValueType

def spectest(linker) : Nil
  {"print" => [] of T, "print_i32" => [T::I32], "print_i64" => [T::I64], "print_f32" => [T::F32], "print_f64" => [T::F64], "print_i32_f32" => [T::I32, T::F32], "print_f64_f64" => [T::F64, T::F64]}.each do |n, p|
    linker.define_host_function("spectest", n, Types::FuncType.new(p, [] of T)) { [] of V }
  end
  { {"global_i32", T::I32, V.i32(666)}, {"global_i64", T::I64, V.i64(666)}, {"global_f32", T::F32, V.f32(666.6_f32)}, {"global_f64", T::F64, V.f64(666.6)} }.each do |n, t, v|
    linker.define("spectest", n, Runtime::Global.new(Types::GlobalType.new(t, false), v))
  end
  if SHARED_EVERYTHING
    {T::I32 => V.i32(666), T::I64 => V.i64(666), T::F32 => V.f32(666.6_f32), T::F64 => V.f64(666.6)}.each do |t, v|
      linker.define("spectest", "shared_#{t}", Runtime::Global.new(Types::GlobalType.new(t, false, shared: true), v))
    end
  end
  linker.define("spectest", "memory", Runtime::Memory.new(Types::Limits.new(1_u32, 2_u32)))
  {"table" => false, "table64" => true}.each do |name, wide|
    linker.define("spectest", name, Runtime::Table.new(Types::TableType.new(Types::Limits.new(10, 20, memory64: wide), T::FuncRef)))
  end
end

def parse_text(src)
  Text::Parser.parse(src)
end

def load(dir, c)
  file = File.join(dir, c["filename"].as_s)
  return parse_text(File.read(file)) if c["module_type"]?.try(&.as_s) == "text"
  return parse_text(File.read(file.rchop(".wasm") + ".wat")) if MODE == "text" && c["type"].as_s.starts_with?("module")
  mod = Binary::Parser.parse(File.open(file, &.getb_to_end))
  # Prove the encoder is lossless by executing its output instead of the original.
  mod = Binary::Parser.parse(Binary::Encoder.encode(mod)) if MODE == "encode" && c["type"].as_s.starts_with?("module")
  mod
end

def compile(mod) : Runtime::CompiledModule
  Runtime::CompiledModule.new(mod, TIER, shared_everything: SHARED_EVERYTHING)
end

# System threads for the `thread` command, which has to be able to run at the
# same time as the commands after it.
THREADS = Fiber::ExecutionContext::Parallel.new("threads", 4)

# What the commands of a script, or of a thread in one, can refer to.
class Session
  @store = Runtime::Store.new
  @linker = Runtime::Linker.new
  @cur : Runtime::ModuleInstance?
  @defs = {} of String => Runtime::CompiledModule
  @threads = {} of String => Channel(Nil)

  def initialize(@named = {} of String => Runtime::ModuleInstance)
    spectest(@linker)
  end

  # Runs commands in a store of their own. They only know the shared module.
  private def start_thread(c) : Nil
    shared = {} of String => Runtime::ModuleInstance
    c["shared_module"]?.try { |name| shared[name.as_s] = @named[name.as_s] }
    done = @threads[c["name"].as_s] = Channel(Nil).new(1)
    THREADS.spawn do
      Session.new(shared).run(c["commands"].as_a)
    ensure
      done.send(nil)
    end
  end

  # The scripts of wasm-tools are for validation, and import what `spectest` never
  # had. Commands that need such an instance fail.
  private def instantiate(m) : Runtime::ModuleInstance?
    Runtime::ModuleInstance.new(@store, m, @linker, LIMITS)
  rescue e : Error::ImportError
    raise e unless SHARED_EVERYTHING && e.message.to_s.includes?("import spectest.")
  end

  # Few of the scripts call anything.
  private def compile_all(m) : Nil
    code = m.code(metered: MODE == "metered")
    m.module.functions.size.times { |i| code.compile(i + m.info.import_count) }
  end

  def act(c : JSON::Any)
    a = c["action"]
    inst = (m = a["module"]?) ? @named[m.as_s]? : @cur
    raise Unsup.new("no module") unless inst
    if a["type"].as_s == "get"
      [inst.export?(a["field"].as_s).as(Runtime::Global).value]
    else
      inst.call(a["field"].as_s, a["args"].as_a.map { |x| arg(x) }).tap { note(inst, a["field"].as_s) }
    end
  rescue e : Error::Trap | Runtime::WasmException
    note(inst, a["field"].as_s) if inst && a
    raise e
  end

  # Remembers what the function *name* contains.
  private def note(inst : Runtime::ModuleInstance, name : String) : Nil
    mod = inst.compiled.module
    return unless export = mod.exports.find { |candidate| candidate.name == name }
    OUTPUT.write { Instructions.collect(mod, export.index.to_i, CALLED) }
  end

  def run(commands : Array(JSON::Any)) : Nil
    commands.each do |c|
      t = c["type"].as_s; line = c["line"].as_i
      begin
        case t
        when "module", "module_definition"
          begin
            @cur = nil if t == "module"
            m = load(DIR, c)
            m = compile(m)
            if t == "module_definition"
              @defs[c["name"]?.try(&.as_s) || ""] = m
            else
              compile_all(m) if SHARED_EVERYTHING
              @cur = instantiate(m)
              c["name"]?.try { |n| @named[n.as_s] = @cur.not_nil! } if @cur
            end
            rec t, "ok", line
          rescue e
            rec t, "FAIL", line, "#{e.class}: #{e.message}"
          end
        when "module_instance"
          @cur = Runtime::ModuleInstance.new(@store, @defs[c["module"]?.try(&.as_s) || ""], @linker, LIMITS)
          c["instance"]?.try { |n| @named[n.as_s] = @cur.not_nil! }
          rec t, "ok", line
        when "register"
          inst = (n = c["name"]?) ? @named[n.as_s]? : @cur
          raise Unsup.new("no module") unless inst
          @linker.define_instance(c["as"].as_s, inst)
          rec t, "ok", line
        when "action" then act(c); rec t, "ok", line
        when "assert_return"
          r = act(c); ex = c["expected"].as_a
          if r.size == ex.size && ex.each_with_index.all? { |x, i| match(x, r[i]) }
            rec t, "ok", line
          else
            rec t, "WRONG", line, "#{c["action"]["field"]} expected #{ex.to_json} got #{r.map(&.to_s)}"
          end
        when "assert_trap", "assert_exhaustion", "assert_exception"
          begin
            act(c); rec t, "NOTRAP", line, c["text"]?.to_s
          rescue e : Unsup
            rec t, "NOMOD", line
          rescue e
            expected = case t
                       when "assert_exception" then e.is_a?(Runtime::WasmException)
                         # The suite sometimes adds the index of the element.
                       else e.is_a?(Error::Trap) && c["text"].as_s.rstrip(" 0123456789") == e.message
                       end
            expected ? rec(t, "ok", line) : rec(t, "BADERR", line, "#{e.class}: #{e.message} (want #{c["text"]?})")
          end
        when "assert_invalid", "assert_malformed", "assert_malformed_custom", "assert_invalid_custom"
          begin
            m = load(DIR, c)
            Validation::Validator.validate(m, shared_everything: SHARED_EVERYTHING) unless c["module_type"].as_s == "text" && t == "assert_malformed"
            rec t, "ACCEPTED", line, "#{c["module_type"]} #{c["text"]}"
          rescue e
            e.is_a?(Awsm::Error::Base) ? rec(t, "ok", line) : rec(t, "CRASHREJ", line, "#{e.class}: #{e.message}")
          end
        when "assert_unlinkable", "assert_uninstantiable"
          begin
            m = compile(load(DIR, c))
            Runtime::ModuleInstance.new(@store, m, @linker, LIMITS)
            rec t, "ACCEPTED", line, c["text"].to_s
          rescue e
            expected = t == "assert_unlinkable" ? e.is_a?(Error::ImportError) : e.is_a?(Error::Trap)
            matches = expected && e.message.not_nil!.includes?(c["text"].as_s)
            matches ? rec(t, "ok", line) : rec(t, "BADERR", line, "#{e.class}: #{e.message} (want #{c["text"]?})")
          end
        when "thread"
          start_thread(c); rec t, "ok", line
        when "wait"
          @threads[c["thread"].as_s].receive; rec t, "ok", line
        else rec t, "SKIP", line
        end
      rescue e : Unsup
        rec t, "NOMOD", line
      rescue e
        rec t, "ERROR", line, "#{e.class}: #{e.message}"
      end
    end
  end
end

Session.new.run(JSON.parse(File.read(PATH))["commands"].as_a)
OUTPUT.read { puts "CALLED\t#{CALLED.join('\t')}" }
