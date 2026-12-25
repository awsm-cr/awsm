require "random"

module Generators
  # Generates modules like those compilers for real languages produce: functions that
  # compute with a few locals over and over, in straight lines, branches and loops.
  # `wasm-tools smith` rarely uses a local as both operand and result, or has more values
  # alive than there are registers.
  #
  # The bits of a NaN may differ between machines and tiers. So wherever they could be
  # seen, NaNs are replaced by zero.
  module Dense
    TYPES         = %w(i32 i64 f32 f64 v128)
    INT           = %w(add sub mul and or xor shl shr_s shr_u rotl rotr)
    DIVISION      = %w(div_s div_u rem_s rem_u)
    COMPARE       = %w(eq ne lt_s lt_u gt_s gt_u le_s le_u ge_s ge_u)
    FLOAT         = %w(add sub mul div min max)
    FLOAT_COMPARE = %w(eq ne lt gt le ge)
    ROUND         = %w(abs neg ceil floor trunc nearest sqrt)
    ATOMIC        = %w(add sub and or xor xchg cmpxchg load)
    # Bits that atomic instructions of a type may access; none for all.
    WIDTHS = {"i32" => ["", "8", "16"], "i64" => ["", "8", "16", "32"]}

    record Operation, name : String, result : String, operands : Array(String)

    OPERATIONS = [] of Operation

    # Instructions with a NaN as result, if one of their operands is one.
    ARITHMETIC = %w(f32x4 f64x2).flat_map do |shape|
      %w(add sub mul div min max ceil floor trunc nearest sqrt).map { |name| "#{shape}.#{name}" }
    end.to_set

    private def self.add(result : String, operands : Array(String), names : Array(String), prefix : String? = nil) : Nil
      names.each { |name| OPERATIONS << Operation.new(prefix ? "#{prefix}.#{name}" : name, result, operands) }
    end

    {"i32", "i64"}.each do |t|
      add(t, [t, t], INT, t)
      add("i32", [t, t], COMPARE, t)
      add(t, [t], %w(clz ctz popcnt extend8_s extend16_s), t)
      add("i32", [t], %w(eqz), t)
      add(t, ["f32"], %w(trunc_sat_f32_s trunc_sat_f32_u), t)
      add(t, ["f64"], %w(trunc_sat_f64_s trunc_sat_f64_u), t)
      {"f32", "f64"}.each { |f| add(f, [t], ["convert_#{t}_s", "convert_#{t}_u"], f) }
    end
    add("i32", ["i64"], ["i32.wrap_i64"])
    add("i64", ["i32"], ["i64.extend_i32_s", "i64.extend_i32_u"])
    add("i64", ["i64"], ["i64.extend32_s"])
    {"f32", "f64"}.each do |t|
      add(t, [t, t], FLOAT, t)
      add("i32", [t, t], FLOAT_COMPARE, t)
      add(t, [t], ROUND, t)
    end
    add("f32", ["f64"], ["f32.demote_f64"])
    add("f64", ["f32"], ["f64.promote_f32"])
    add("v128", ["v128", "v128"], ["v128.and", "v128.andnot", "v128.or", "v128.xor", "i8x16.swizzle", "i32x4.dot_i16x8_s", "i16x8.q15mulr_sat_s",
                                   "i8x16.narrow_i16x8_s", "i8x16.narrow_i16x8_u", "i16x8.narrow_i32x4_s", "i16x8.narrow_i32x4_u", "i8x16.avgr_u",
                                   "i16x8.avgr_u", "i8x16.shuffle 3 17 1 30 9 0 31 16 5 5 22 8 14 2 29 11"])
    add("v128", ["v128", "v128", "v128"], ["v128.bitselect"])
    add("v128", ["v128"], %w(v128.not i8x16.popcnt i32x4.trunc_sat_f32x4_s i32x4.trunc_sat_f32x4_u f32x4.convert_i32x4_s f32x4.convert_i32x4_u
      f64x2.convert_low_i32x4_u i32x4.trunc_sat_f64x2_s_zero f64x2.promote_low_f32x4 f32x4.demote_f64x2_zero))
    add("i32", ["v128"], %w(v128.any_true i8x16.bitmask i64x2.all_true i32x4.all_true))
    { {"i8x16", "i32"}, {"i16x8", "i32"}, {"i32x4", "i32"}, {"i64x2", "i64"} }.each do |shape, t|
      add("v128", ["v128", "v128"], %w(add sub eq lt_s ge_s), shape)
      add("v128", ["v128", "i32"], %w(shl shr_s shr_u), shape)
      add("v128", ["v128"], %w(abs neg), shape)
      add("v128", [t], ["splat"], shape)
      add("v128", ["v128", t], ["replace_lane 1"], shape)
      add("v128", ["v128", "v128"], ["mul"], shape) unless shape == "i8x16"
      add("v128", ["v128", "v128"], %w(min_u max_s gt_u), shape) unless shape == "i64x2"
      add(t, ["v128"], [shape.in?("i8x16", "i16x8") ? "extract_lane_s 1" : "extract_lane 1"], shape)
    end
    { {"f32x4", "f32"}, {"f64x2", "f64"} }.each do |shape, t|
      add("v128", ["v128", "v128"], %w(add sub mul div min max pmin pmax lt ne), shape)
      add("v128", ["v128"], ROUND, shape)
      add("v128", [t], ["splat"], shape)
      add("v128", ["v128", t], ["replace_lane 1"], shape)
      add(t, ["v128"], ["extract_lane 1"], shape)
    end

    BY_RESULT = OPERATIONS.group_by(&.result)

    # The text of a module that depends only on *seed*.
    def self.module(seed : Int) : String
      random = Random.new(seed.to_u64)
      functions = [] of Function
      atomic, shared = random.next_bool, random.next_bool
      texts = Array.new(random.rand(1..4)) do |index|
        function = Function.new(random, functions.dup, atomic, shared)
        functions << function
        function.text("f#{index}")
      end
      %[(module (memory (export "memory") #{shared ? "2 3 shared" : "2"})\n#{texts.join('\n')})]
    end

    # A function that calls only the given ones, so that everything terminates.
    class Function
      getter params : Array(String)
      getter result : String
      @types : Array(String)
      @locals : Array(String)
      @counters = 0

      def initialize(@random : Random, @callees : Array(Function), @atomic : Bool, @shared : Bool)
        @types = [["i32"], ["i32", "i64"], ["i32", "f64", "f32"], ["i32", "v128"], TYPES].sample(@random)
        @locals = @types.flat_map { |type| Array.new({2, 3, 5, 12}.sample(@random), type) }.shuffle(@random)
        # The other locals start as zero.
        @params = @locals.first(@random.rand(1..{8, @locals.size}.min))
        @result = @types.sample(@random)
      end

      def text(name : String) : String
        body = "#{statements(3)}\n#{statements(3)}"
        # What it computed is visible in memory.
        stores = @locals.map_with_index { |type, i| "(#{type}.store offset=#{i * 16} (i32.const 0) #{without_nan(type, "(local.get #{i})")})" }
        String.build do |io|
          io << %[(func (export "#{name}") ]
          @params.each { |type| io << "(param #{type})" }
          io << " (result #{@result}) "
          @locals.skip(@params.size).each { |type| io << "(local #{type})" }
          @counters.times { |i| io << "(local $n#{i} i32)" }
          io << "(local $nan_f32 f32)(local $nan_f64 f64)(local $nan_v128 v128)\n"
          io << body << '\n' << stores.join('\n') << '\n' << get(@result) << ')'
        end
      end

      private def local(type : String) : Int32
        @locals.each_index.select { |i| @locals[i] == type }.to_a.sample(@random)
      end

      private def get(type : String) : String
        "(local.get #{local(type)})"
      end

      private def constant(type : String) : String
        number = {0, 1, 2, -1, 31, 255, 4096, 65535, Int32::MIN, Int32::MAX, @random.rand(Int32::MAX)}.sample(@random)
        type == "v128" ? "(v128.const i32x4 #{number} 1 -1 7)" : "(#{type}.const #{number})"
      end

      private def without_nan(type : String, value : String) : String
        return value unless type.in?("f32", "f64")
        "(select (local.tee $nan_#{type} #{value}) (#{type}.const 0) (#{type}.eq (local.get $nan_#{type}) (local.get $nan_#{type})))"
      end

      private def value(type : String, depth : Int32) : String
        chance = @random.rand
        return constant(type) if !@types.includes?(type) || chance < 0.06
        return get(type) if depth <= 0 || chance < 0.3
        return atomic_value(type, depth) if @atomic && WIDTHS.has_key?(type) && @random.rand < 0.3
        if chance < 0.5
          "(select #{value(type, depth - 1)} #{value(type, depth - 1)} #{value("i32", depth - 1)})"
        elsif chance < 0.56
          "(local.tee #{local(type)} #{value(type, depth - 1)})"
        elsif chance < 0.62
          "(#{type}.load offset=#{{0, 8, 1000}.sample(@random)} #{address(depth - 1)})"
        elsif chance < 0.64 && type.in?("i32", "i64")
          "(#{type}.#{DIVISION.sample(@random)} #{value(type, depth - 1)} (#{type}.or #{value(type, depth - 1)} (#{type}.const 2)))"
        elsif chance < 0.67 && @callees.any? { |callee| callee.result == type }
          callee = @callees.each_index.select { |i| @callees[i].result == type }.to_a.sample(@random)
          "(call #{callee} #{@callees[callee].params.join(' ') { |param| value(param, 0) }})"
        else
          operation(BY_RESULT[type].sample(@random), depth)
        end
      end

      private def operation(operation : Operation, depth : Int32) : String
        values = operation.operands.map do |operand|
          value = value(operand, depth - 1)
          operation.result == "v128" ? without_nan(operand, value) : value
        end
        text = "(#{operation.name} #{values.join(' ')})"
        return text unless ARITHMETIC.includes?(operation.name) || operation.name.includes?("promote_low") || operation.name.includes?("demote_f64x2")
        shape = operation.name.split('.').first
        "(v128.and (local.tee $nan_v128 #{text}) (#{shape}.eq (local.get $nan_v128) (local.get $nan_v128)))"
      end

      # An offset and address, which are aligned nearly always.
      private def atomic_address(depth : Int32) : String
        offset = @random.rand < 0.01 ? 1 : {0, 8, 1000, 40000}.sample(@random)
        "offset=#{offset} #{address(depth)}"
      end

      private def atomic_value(type : String, depth : Int32) : String
        width = WIDTHS[type].sample(@random)
        return wait_or_notify(depth) if type == "i32" && @random.rand < 0.15
        operation = @random.rand < 0.3 ? "cmpxchg" : ATOMIC.sample(@random)
        unsigned = width.empty? ? "" : "_u"
        load = "#{type}.atomic.load#{width}#{unsigned}"
        return "(#{load} #{atomic_address(depth - 1)})" if operation == "load"
        name = "#{type}.atomic.rmw#{width}.#{operation}#{unsigned}"
        if @random.rand < 0.7
          # Shows what was read and what was written. An exchange expects what is there,
          # but for bits that a narrow access ignores.
          place = "(i32.const #{8 * @random.rand(64)})"
          ignored = width.empty? ? 0 : {0, 1_i64 << (type == "i64" ? 40 : 30)}.sample(@random)
          expected = operation == "cmpxchg" ? "(#{type}.or (#{load} #{place}) (#{type}.const #{ignored}))" : ""
          return "(#{type}.xor (#{name} #{place} #{expected} #{value(type, depth - 1)}) (#{load} #{place}))"
        end
        operands = Array.new(operation == "cmpxchg" ? 2 : 1) { value(type, depth - 1) }
        "(#{name} #{atomic_address(depth - 1)} #{operands.join(' ')})"
      end

      private def wait_or_notify(depth : Int32) : String
        if @shared && @random.next_bool
          bits = {32, 64}.sample(@random)
          # Nothing notifies it, so it is not equal or times out.
          return "(memory.atomic.wait#{bits} #{atomic_address(0)} #{value("i#{bits}", 0)} (i64.const #{{0, 1000}.sample(@random)}))"
        end
        "(memory.atomic.notify #{atomic_address(depth - 1)} #{value("i32", depth - 1)})"
      end

      private def address(depth : Int32) : String
        "(i32.and #{value("i32", depth)} (i32.const 65520))"
      end

      private def statements(nesting : Int32) : String
        Array.new(@random.rand(1..6)) { statement(nesting) }.join('\n')
      end

      private def statement(nesting : Int32) : String
        chance = @random.rand
        if chance < 0.25 && nesting > 0
          return "(if #{value("i32", 2)} (then #{statements(nesting - 1)}) (else #{statements(nesting - 1)}))" if chance < 0.12
          return repeat(nesting) if chance < 0.2
          return "(block $b#{nesting} #{statements(nesting - 1)} (br_if $b#{nesting} #{value("i32", 2)}) #{statements(nesting - 1)})"
        end
        type = @types.sample(@random)
        if @atomic && (widths = WIDTHS[type]?) && @random.rand < 0.1
          return "(atomic.fence)" if @random.next_bool
          return "(#{type}.atomic.store#{widths.sample(@random)} #{atomic_address(2)} #{value(type, 2)})"
        end
        if chance < 0.32
          "(#{type}.store #{address(2)} #{without_nan(type, value(type, 2))})"
        elsif chance < 0.4
          a, b = local(type), local(type)
          "(local.get #{a}) (local.get #{b}) (local.set #{a}) (local.set #{b})"
        else
          "(local.set #{local(type)} #{value(type, @random.rand(1..3))})"
        end
      end

      private def repeat(nesting : Int32) : String
        number = @counters
        @counters += 1
        "(local.set $n#{number} (i32.const #{@random.rand(1..5)})) (loop $l#{number} #{statements(nesting - 1)} " \
        "(br_if $l#{number} (local.tee $n#{number} (i32.sub (local.get $n#{number}) (i32.const 1)))))"
      end
    end
  end
end
