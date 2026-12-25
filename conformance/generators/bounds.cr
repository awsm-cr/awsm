require "random"

module Generators
  # Generates modules that access memories, tables and arrays around their ends, use the
  # same address again and again, grow in between, and call and cast what may have the
  # wrong type. A check that is left out by mistake shows as a crash or as a difference
  # between the tiers.
  class Bounds
    LOADS = {
      "i32" => %w(load load8_u load16_s), "i64" => %w(load load32_u load8_s load16_u), "f64" => %w(load),
      "v128" => %w(load load8_splat load32x2_s load64_zero),
    }
    STORES = {"i32" => %w(store store8 store16), "i64" => %w(store store32 store8), "f64" => %w(store), "v128" => %w(store)}
    VALUES = {
      "i32" => "(local.get $x)", "i64" => "(i64.extend_i32_u (local.get $x))", "f64" => "(f64.convert_i32_u (local.get $x))",
      "v128" => "(i32x4.splat (local.get $x))",
    }
    TO_I32   = {"i64" => "i32.wrap_i64", "f64" => "i32.trunc_sat_f64_u", "v128" => "i32x4.extract_lane 0"}
    PAGE     = 65536_u64
    ELEMENTS =         8

    # Addresses close to where accesses begin to fail, the likely ones several times.
    EDGES      = [PAGE] * 12 + [2 * PAGE, 0_u64, 1_u64 << 31, 1_u64 << 32]
    WIDE_EDGES = EDGES + [1_u64 << 63, UInt64::MAX]
    BEFORE     = {1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 15, 16, 17, 20, 32, 33, 64}

    OFFSETS      = (0_u64..8_u64).to_a * 4 + [15_u64, 16_u64, PAGE - 4, UInt32::MAX.to_u64]
    WIDE_OFFSETS = OFFSETS + [1_u64 << 32, UInt64::MAX - 7]

    THINGS = {"(ref.null any)", "(ref.i31 (local.get $x))", "(struct.new $point (local.get $x))", "(struct.new $pixel (local.get $x) (i64.const 5))"}

    # The text of a module that depends only on *seed*.
    def self.module(seed : Int) : String
      new(Random.new(seed.to_u64, 1_u64)).text
    end

    # Whether each memory has 64-bit addresses.
    @memories : Array(Bool)

    private def initialize(@random : Random)
      @memories = Array.new({1, 1, 2, 3}.sample(@random)) { @random.rand < 0.4 }
    end

    protected def text : String
      memories = @memories.map { |wide| "(memory #{wide ? "i64 " : ""}1 #{@random.rand(1..3)})" }
      functions = Array.new(20) { |number| function(number) }
      <<-WAT
        (module
        (type $to_int (sub (func (param i32) (result i32)))) (type $sub_int (sub $to_int (func (param i32) (result i32)))) (type $nothing (func))
        (type $ints (array (mut i32)))
        (type $point (sub (struct (field i32)))) (type $pixel (sub $point (struct (field i32) (field (mut i64)))))
        (table $functions funcref (elem $double $negate $nop $double $negate $double $double))
        (table $things #{ELEMENTS} 20 anyref)
        (global $zero (mut i32) (i32.const 0))
        (func $double (type $to_int) (i32.shl (local.get 0) (i32.const 1)))
        (func $negate (type $sub_int) (i32.sub (i32.const 0) (local.get 0)))
        (func $nop (type $nothing))
        #{(memories + functions).join('\n')}
        )
        WAT
    end

    private def function(number : Int32) : String
      <<-WAT
        (func (export "f#{number}") (param $x i32) (result i32)
          (local $a0 i32) (local $a1 i32) (local $w0 i64) (local $w1 i64) (local $n i32) (local $ints (ref $ints))
          (local.set $a0 #{address(false)}) (local.set $a1 #{address(false)})
          (local.set $w0 #{address(true)}) (local.set $w1 #{address(true)})
          (local.set $ints (array.new $ints (i32.const 9) (i32.const #{{1, 7, 8}.sample(@random)})))
          #{Array.new(@random.rand(3..10)) { statement }.join("\n  ")}
          (local.get $x))
        WAT
    end

    # An address that the compiler does not know.
    private def address(wide : Bool) : String
      edge = (wide ? WIDE_EDGES : EDGES).sample(@random) &- BEFORE.sample(@random)
      return "(i64.add (i64.extend_i32_u (global.get $zero)) (i64.const #{edge}))" if wide
      "(i32.add (global.get $zero) (i32.const #{edge.to_u32!}))"
    end

    # Uses the address in a local, or one next to it, in a way that may trap.
    private def access : String
      memory = @random.rand(@memories.size)
      wide = @memories[memory]
      address = "(local.get $#{wide ? 'w' : 'a'}#{@random.rand(2)})"
      offset = (wide ? WIDE_OFFSETS : OFFSETS).sample(@random)
      kind = LOADS.keys.sample(@random)
      return "(#{kind}.#{STORES[kind].sample(@random)} #{memory} offset=#{offset} #{address} #{VALUES[kind]})" if @random.rand < 0.35
      value = "(#{kind}.#{LOADS[kind].sample(@random)} #{memory} offset=#{offset} #{address})"
      TO_I32[kind]?.try { |conversion| value = "(#{conversion} #{value})" }
      "(local.set $x (i32.add (i32.mul (local.get $x) (i32.const 31)) #{value}))"
    end

    private def statement(depth : Int32 = 2) : String
      chance = @random.rand
      index = "(i32.and (i32.add (local.get $x) (i32.const #{@random.rand(ELEMENTS)})) (i32.const #{{7, 7, 7, 8, 15}.sample(@random)}))"
      case chance
      when ..0.5
        access
      when ..0.62
        wide = @random.next_bool
        "(local.set $#{wide ? 'w' : 'a'}#{@random.rand(2)} #{address(wide)})"
      when ..0.66
        memory = @random.rand(@memories.size)
        "(drop (memory.grow #{memory} (#{@memories[memory] ? "i64" : "i32"}.const #{{0, 1, 1, 3, -1}.sample(@random)})))"
      when ..0.7
        "(local.set $x (array.get $ints (local.get $ints) #{index}))"
      when ..0.74
        "(array.set $ints (local.get $ints) #{index} (local.get $x))"
      when ..0.78
        "(local.set $x (call_indirect $functions (type $#{{"to_int", "sub_int"}.sample(@random)}) (local.get $x) #{index}))"
      when ..0.82
        type = {"point", "pixel"}.sample(@random)
        "(local.set $x (struct.get $#{type} 0 (ref.cast (ref $#{type}) (table.get $things #{index}))))"
      when ..0.85
        "(table.set $things #{index} #{THINGS.sample(@random)})"
      when ..0.86
        "(struct.set $pixel 1 (ref.cast (ref $pixel) (table.get $things #{index})) (i64.extend_i32_u (local.get $x)))"
      when ..0.88
        "(drop (table.grow $things (ref.null any) (i32.const #{{0, 1, 7, -1}.sample(@random)})))"
      else
        return "(nop)" if depth == 0
        inside = Array.new(@random.rand(1..5)) { statement(depth - 1) }.join(' ')
        return "(if (i32.and (local.get $x) (i32.const #{{1, 2, 4}.sample(@random)})) (then #{inside}))" if chance < 0.95
        "(local.set $n (i32.const 0)) (loop $l#{depth} #{inside} " \
        "(br_if $l#{depth} (i32.lt_u (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 3))))"
      end
    end
  end
end
