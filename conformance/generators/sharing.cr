# Generates modules for what a store can share with the shared-everything-threads
# proposal: atomic instructions on objects and memories, wait queues, and thread-local
# globals. Its functions have no parameters, and each returns a hash of what it saw.
module Generators::Sharing
  # The text of a module for *engine*: "binaryen", "v8", or "awsm" for everything.
  def self.module(random : Random, engine : String) : String
    Generator.new(random, engine).module
  end

  private TYPES = <<-WAT
      (type $s (shared (struct (field $i (mut i32)) (field $l (mut i64)) (field $r (mut (ref null (shared eq)))) (field $b (mut i8)) (field $h (mut i16)) (field $c i32))))
      (type $ai (shared (array (mut i32)))) (type $al (shared (array (mut i64))))
      (type $ar (shared (array (mut (ref null (shared eq)))))) (type $ab (shared (array (mut i8))))
    WAT

  private SETUP = <<-WAT
      (global $s (mut (ref null $s)) (struct.new $s (i32.const 1) (i64.const 2) (ref.null (shared none)) (i32.const 3) (i32.const -1) (i32.const 2)))
      (global $s0 (mut (ref null $s)) (ref.null $s))
      (global $ai (mut (ref null $ai)) (array.new $ai (i32.const 1) (i32.const 3)))
      (global $al (mut (ref null $al)) (array.new $al (i64.const 1) (i32.const 3)))
      (global $ar (mut (ref null $ar)) (array.new_default $ar (i32.const 3)))
      (global $ab (mut (ref null $ab)) (array.new $ab (i32.const 200) (i32.const 3)))
      (global $q (mut (ref null (shared waitqueue))) (waitqueue.new))
      (global $q0 (mut (ref null (shared waitqueue))) (ref.null (shared nowaitqueue)))
      (memory $m 1 1 shared)
      ;; A number that tells references apart as far as they can be compared.
      (func $number (param $r (ref null (shared eq))) (result i64)
        (if (ref.is_null (local.get $r)) (then (return (i64.const 1))))
        (if (ref.test (ref (shared i31)) (local.get $r))
          (then (return (i64.extend_i32_s (i32.add (i32.const 100) (i31.get_s (ref.cast (ref (shared i31)) (local.get $r))))))))
        (i64.add (i64.const 2) (i64.extend_i32_u (ref.eq (local.get $r) (global.get $s)))))
    WAT

  private ONLY_AWSM = <<-WAT
      (global $li (export "li") (thread_local mut i32) (i32.const 0)) (global $ll (thread_local mut i64) (i64.const 0))
      (global $lr (thread_local mut (ref null (shared eq))) (ref.null (shared none)))
      (global $lv (export "lv") (thread_local mut v128) (v128.const i64x2 0 0))
      (global $gi (shared mut i32) (i32.const 1)) (global $gl (shared mut i64) (i64.const 1)) (global $own (mut i32) (i32.const 1))
      (global $gr (shared mut (ref null (shared eq))) (ref.null (shared none)))
      (table $t shared 3 (ref null (shared eq))) (table $u 3 (ref null (shared eq)))
      (memory $n i64 1 1 shared)
    WAT

  # Something in an object: what instructions for it begin with, their immediates, the
  # object, the index in an array, the kind of value ("i32", "i64" or "ref"), and
  # whether that is packed.
  private record Place, prefix : String, immediates : String, object : String, index : String?, kind : String, packed : Bool do
    # The operands, with *queue* where instructions that wait have it.
    def operands(queue : String? = nil) : String
      {object, queue, index}.each.compact_map(&.itself).join(' ')
    end
  end

  private class Generator
    FIELDS = [{"$i", "i32", false}, {"$l", "i64", false}, {"$r", "ref", false}, {"$b", "i32", true}, {"$h", "i32", true}]
    ARRAYS = [{"$ai", "i32", false}, {"$al", "i64", false}, {"$ar", "ref", false}, {"$ab", "i32", true}]
    # Kinds and widths of accesses to memories.
    WIDTHS = [{"i32", 4}, {"i64", 8}, {"i32", 1}, {"i32", 2}, {"i64", 4}]

    def initialize(@random : Random, engine : String)
      @binaryen = engine == "binaryen"
      @everything = engine == "awsm"
    end

    def module : String
      functions = (0...20).map do |number|
        statements = Array.new(1 + @random.rand(6)) { statement }
        %[  (func (export "f#{number}") (result i64) (local $h i64)\n    #{statements.join("\n    ")}\n    (local.get $h))]
      end
      "(module\n#{TYPES}\n#{SETUP}\n#{ONLY_AWSM if @everything}\n#{functions.join('\n')}\n)\n"
    end

    private def statement : String
      case @random.rand(@everything ? 20 : 12)
      when 0...5   then access
      when 5...8   then wait
      when 8...10  then memory
      when 10...12 then other
      else              elsewhere
      end
    end

    private def chance(probability : Float64) : Bool
      @random.rand < probability
    end

    private def pick(*choices : String) : String
      choices[@random.rand(choices.size)]
    end

    private def ordering : String
      pick("seqcst", "acqrel")
    end

    private def i32 : String
      "(i32.const #{pick("0", "1", "1", "2", "3", "-1", "255", "65535", "2147483647", @random.rand(UInt32).to_s)})"
    end

    private def i64 : String
      "(i64.const #{pick("0", "1", "1", "2", "3", "-1", "4294967296", @random.rand(UInt64).to_s)})"
    end

    private def ref : String
      pick("(ref.null (shared none))", "(ref.i31_shared (i32.const 1))", "(ref.i31_shared (i32.const -1))", "(global.get $s)")
    end

    private def value(kind : String) : String
      case kind
      when "i32" then i32
      when "i64" then i64
      else            ref
      end
    end

    private def queue : String
      chance(0.05) ? "(global.get $q0)" : "(global.get $q)"
    end

    private def timeout : String
      # Binaryen cannot wait.
      @binaryen ? "(i64.const 0)" : "(i64.const #{pick("0", "0", "1", "1000")})"
    end

    private def index : String
      number = @random.rand(23)
      "(i32.const #{number < 21 ? number % 3 : number == 21 ? 3 : -1})"
    end

    private def place : Place
      if chance(0.5)
        field, kind, packed = FIELDS.sample(@random)
        return Place.new("struct", "$s #{field}", chance(0.04) ? "(global.get $s0)" : "(global.get $s)", nil, kind, packed)
      end
      type, kind, packed = ARRAYS.sample(@random)
      Place.new("array", type, "(global.get #{type})", index, kind, packed)
    end

    # Adds the result of *code* to the hash.
    private def hash(kind : String, code : String) : String
      number = case kind
               when "i32" then "(i64.extend_i32_s #{code})"
               when "i64" then code
               else            "(call $number #{code})"
               end
      "(local.set $h (i64.xor (i64.rotl (local.get $h) (i64.const 7)) #{number}))"
    end

    private def wait : String
      place = self.place
      while place.packed || (@binaryen && place.index)
        place = self.place
      end
      operands = place.operands(queue)
      # Often what it finds there.
      expected = chance(0.4) ? "(#{place.prefix}.get #{place.immediates} #{place.operands})" : value(place.kind)
      hash("i32", "(#{place.prefix}.wait #{place.immediates} #{operands} #{expected} #{timeout})")
    end

    private def access : String
      place = self.place
      prefix, immediates, operands, kind = place.prefix, place.immediates, place.operands, place.kind
      sign = place.packed ? pick("_s", "_u") : ""
      ways = ["get", "set", "atomic.get", "atomic.set"]
      ways.push("xchg", "cmpxchg") unless place.packed
      ways.push("rmw", "rmw", "rmw") unless place.packed || kind == "ref"
      way = ways.sample(@random)
      order = ordering
      case way
      when "get"        then return hash(kind, "(#{prefix}.get#{sign} #{immediates} #{operands})")
      when "set"        then return "(#{prefix}.set #{immediates} #{operands} #{value(kind)})"
      when "atomic.get" then return hash(kind, "(#{prefix}.atomic.get#{sign} #{order} #{immediates} #{operands})")
      when "atomic.set" then return "(#{prefix}.atomic.set #{order} #{immediates} #{operands} #{value(kind)})"
      when "rmw"        then way = pick("add", "sub", "and", "or", "xor")
      end
      hash(kind, "(#{prefix}.atomic.rmw.#{way} #{order} #{immediates} #{operands} #{values(way, kind)})")
    end

    # The operands of a read-modify-write instruction.
    private def values(way : String, kind : String) : String
      Array.new(way == "cmpxchg" ? 2 : 1) { value(kind) }.join(' ')
    end

    private def memory : String
      kind, width = WIDTHS.sample(@random)
      full = width == (kind == "i32" ? 4 : 8)
      bits, sign = full ? {"", ""} : {(width * 8).to_s, "_u"}
      number = @random.rand(23)
      address = number < 20 ? {0, 8, 16, 65536 - width}[number % 4] : {1, 65536, -8}[number - 20]
      order = chance(0.8) ? ordering : ""
      case way = pick("load", "store", "add", "sub", "and", "or", "xor", "xchg", "cmpxchg")
      when "load"
        hash(kind, "(#{kind}.atomic.load#{bits}#{sign} #{order} offset=8 (i32.const #{address}))")
      when "store"
        "(#{kind}.atomic.store#{bits} #{order} (i32.const #{address}) #{value(kind)})"
      else
        hash(kind, "(#{kind}.atomic.rmw#{bits}.#{way}#{sign} #{order} (i32.const #{address}) #{values(way, kind)})")
      end
    end

    private def new_struct : String
      "(struct.new $s #{i32} #{i64} #{ref} #{i32} #{i32} #{i32})"
    end

    private def other : String
      pick(
        hash("i32", "(waitqueue.notify #{queue} #{i32})"),
        "(atomic.fence #{ordering})",
        hash("i32", "(ref.test (ref (shared waitqueue)) (global.get $q))"),
        hash("i32", "(ref.is_null #{queue})"),
        "(global.set $s #{new_struct})",
        hash("i32", "(struct.get $s $c (global.get $s))"),
        "(global.set $q (waitqueue.new))",
        "(global.set $s (publish #{new_struct}))",
      )
    end

    # What only awsm knows: waiting for other places, and thread-local globals.
    private def elsewhere : String
      order, index, queue, timeout = self.ordering, self.index, self.queue, self.timeout
      local, kind = [{"$li", "i32"}, {"$ll", "i64"}, {"$lr", "ref"}].sample(@random)
      global, of = [{"$gi", "i32"}, {"$gl", "i64"}, {"$gr", "ref"}, {"$li", "i32"}, {"$own", "i32"}].sample(@random)
      pick(
        hash("i32", "(global.wait #{global} #{queue} #{value(of)} #{timeout})"),
        hash("i32", "(table.wait #{pick("$t", "$t", "$u")} #{queue} #{index} #{ref} #{timeout})"),
        hash("i32", "(memory.wait32 $m #{queue} (i32.const #{pick("0", "8", "4", "2", "65536")}) #{i32} #{timeout})"),
        hash("i32", "(memory.wait64 $n #{queue} (i64.const #{pick("0", "8", "4", "65536")}) #{i64} #{timeout})"),
        hash(kind, "(global.get #{local})"),
        "(global.set #{local} #{value(kind)})",
        hash(kind, "(global.atomic.rmw.xchg #{order} #{local} #{value(kind)})"),
        hash(kind, "(global.atomic.rmw.cmpxchg #{order} #{local} #{value(kind)} #{value(kind)})"),
        "(global.set #{global} #{value(of)})",
        "(table.atomic.set #{order} $t #{index} #{ref})",
        "(global.set $lv (i64x2.splat #{i64}))",
        hash("i64", "(i64x2.extract_lane 1 (global.get $lv))"),
      )
    end
  end
end
