# Executes one converted testsuite script and prints a result line per command.
# Driven by run.py, which fails any command that prints no line.
require "awsm"
require "json"
include Awsm
alias V = Awsm::Runtime::Value
path = ARGV[0]; dir = File.dirname(path)
MODE   = ARGV[1]? || "unlimited"
LIMITS = MODE == "default" ? Runtime::ExecutionLimits.default : Runtime::ExecutionLimits.new(max_call_depth: 256_u32, max_memories: 100_u32, max_tables: 100_u32)

def rec(type, res, line, msg = "")
  puts "CMD\t#{res}\t#{type}\t#{line}\t#{res == "ok" ? "" : msg.scrub.gsub(/\s+/, ' ')[0, 200]}"
  STDOUT.flush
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
  when "externref" then (v.nil? || v.as_s == "null") ? V.extern_ref(nil) : V.extern_ref(v.as_s.to_u32)
  when "funcref"   then V.func_ref(nil)
  else                  V.null_ref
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
  else
    return false if a.kind.i32? || a.kind.i64? || a.kind.f32? || a.kind.f64? || a.kind.v128?
    if t.starts_with?("null") && t != "nullref" || t == "refnull" || t == "nullref" || (v && v.as_s == "null")
      a.is_null_ref?
    elsif v && t == "externref"
      a.kind.extern_ref? && a.as_extern_ref == v.as_s.to_u32
    else
      !a.is_null_ref?
    end
  end
end

store = Runtime::Store.new; linker = Runtime::Linker.new
alias T = Types::ValueType
{"print" => [] of T, "print_i32" => [T::I32], "print_i64" => [T::I64], "print_f32" => [T::F32], "print_f64" => [T::F64], "print_i32_f32" => [T::I32, T::F32], "print_f64_f64" => [T::F64, T::F64]}.each do |n, p|
  linker.define_function("spectest", n, Types::FuncType.new(p, [] of T)) { |_| [] of V }
end
{ {"global_i32", T::I32, V.i32(666)}, {"global_i64", T::I64, V.i64(666)}, {"global_f32", T::F32, V.f32(666.6_f32)}, {"global_f64", T::F64, V.f64(666.6)} }.each do |n, t, v|
  linker.define_global("spectest", n, Runtime::Store::GlobalInstance.new(Types::GlobalType.new(t, false), v))
end
linker.define_memory("spectest", "memory", Runtime::Memory.new(Types::Limits.new(1_u32, 2_u32)))
linker.define_table("spectest", "table", Runtime::Store::TableInstance.new(Types::TableType.new(Types::Limits.new(10_u32, 20_u32), T::FuncRef)))

# Quoted text modules may omit the `(module ...)` wrapper.
def parse_text(src)
  Text::Parser.parse(src.lstrip =~ /\A\(\s*module\b/ ? src : "(module #{src})")
end

def load(dir, c)
  file = File.join(dir, c["filename"].as_s)
  return parse_text(File.read(file)) if c["module_type"]?.try(&.as_s) == "text"
  return parse_text(File.read(file.rchop(".wasm") + ".wat")) if MODE == "text" && c["type"].as_s.starts_with?("module")
  mod = Binary::Parser.parse(IO::Memory.new(File.read(file)))
  # Prove the encoder is lossless by executing its output instead of the original.
  mod = Binary::Parser.parse(IO::Memory.new(Binary::Encoder.encode(mod))) if MODE == "encode" && c["type"].as_s.starts_with?("module")
  mod
end

cur = nil.as(Runtime::ModuleInstance?); named = {} of String => Runtime::ModuleInstance
defs = {} of String => AST::Module
act = ->(c : JSON::Any) {
  a = c["action"]
  inst = (m = a["module"]?) ? named[m.as_s]? : cur
  raise Unsup.new("no module") unless inst
  if a["type"].as_s == "get"
    e = inst.module.exports.find { |x| x.name == a["field"].as_s }.not_nil!
    [store.global(inst.global_addrs[e.index]).get]
  else
    inst.call(a["field"].as_s, a["args"].as_a.map { |x| arg(x) })
  end
}
bad = ->(e : Exception) { !e.is_a?(Awsm::Error::Base) || (e.message || "") =~ /unsupported|JIT comp|not implemented|KeyError/i }
JSON.parse(File.read(path))["commands"].as_a.each do |c|
  t = c["type"].as_s; line = c["line"].as_i
  begin
    case t
    when "module", "module_definition"
      begin
        cur = nil if t == "module"
        m = load(dir, c)
        Validation::Validator.validate(m)
        if t == "module_definition"
          defs[c["name"]?.try(&.as_s) || ""] = m
        else
          cur = Runtime::ModuleInstance.new(store, m, linker, LIMITS)
          c["name"]?.try { |n| named[n.as_s] = cur.not_nil! }
        end
        rec t, "ok", line
      rescue e
        rec t, "FAIL", line, "#{e.class}: #{e.message}"
      end
    when "module_instance"
      cur = Runtime::ModuleInstance.new(store, defs[c["module"]?.try(&.as_s) || ""], linker, LIMITS)
      c["instance"]?.try { |n| named[n.as_s] = cur.not_nil! }
      rec t, "ok", line
    when "register"
      inst = (n = c["name"]?) ? named[n.as_s]? : cur
      raise Unsup.new("no module") unless inst
      ns = c["as"].as_s
      inst.module.exports.each do |x|
        case x.kind
        when .function? then linker.define_function(ns, x.name, store.function(inst.function_addrs[x.index]))
        when .memory?   then linker.define_memory(ns, x.name, store.memory(inst.memory_addrs[x.index]))
        when .table?    then linker.define_table(ns, x.name, store.table(inst.table_addrs[x.index]))
        when .global?   then linker.define_global(ns, x.name, store.global(inst.global_addrs[x.index]))
        end
      end
      rec t, "ok", line
    when "action" then act.call(c); rec t, "ok", line
    when "assert_return"
      r = act.call(c); ex = c["expected"].as_a
      if r.size == ex.size && ex.each_with_index.all? { |x, i| match(x, r[i]) }
        rec t, "ok", line
      else
        rec t, "WRONG", line, "#{c["action"]["field"]} expected #{ex.to_json} got #{r.map(&.to_s)}"
      end
    when "assert_trap", "assert_exhaustion", "assert_exception"
      begin
        act.call(c); rec t, "NOTRAP", line, c["text"]?.to_s
      rescue e : Unsup
        rec t, "NOMOD", line
      rescue e
        bad.call(e) ? rec(t, "BADERR", line, "#{e.class}: #{e.message} (want #{c["text"]?})") : rec(t, "ok", line)
      end
    when "assert_invalid", "assert_malformed"
      begin
        m = load(dir, c)
        Validation::Validator.validate(m) unless c["module_type"].as_s == "text" && t == "assert_malformed"
        rec t, "ACCEPTED", line, "#{c["module_type"]} #{c["text"]}"
      rescue e
        e.is_a?(Awsm::Error::Base) ? rec(t, "ok", line) : rec(t, "CRASHREJ", line, "#{e.class}: #{e.message}")
      end
    when "assert_unlinkable", "assert_uninstantiable"
      begin
        m = load(dir, c); Validation::Validator.validate(m)
        Runtime::ModuleInstance.new(store, m, linker, LIMITS)
        rec t, "ACCEPTED", line, c["text"].to_s
      rescue e
        bad.call(e) ? rec(t, "BADERR", line, "#{e.class}: #{e.message}") : rec(t, "ok", line)
      end
    else rec t, "SKIP", line
    end
  rescue e : Unsup
    rec t, "NOMOD", line
  rescue e
    rec t, "ERROR", line, "#{e.class}: #{e.message}"
  end
end
