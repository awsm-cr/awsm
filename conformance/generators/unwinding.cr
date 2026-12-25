require "random"

module Generators
  # Generates modules that throw and catch a lot while references are in locals.
  #
  # What a handler sees of the locals is decided by the register allocator, and a wrong
  # reference is a way out of the sandbox. Functions only call those before them and loops
  # count down, so everything ends.
  module Unwinding
    INTS = 4
    REFS = 4

    # The text of a module that depends only on *seed*.
    def self.module(seed : Int) : String
      random = Random.new(seed.to_u64, 2_u64)
      functions = Array.new(random.rand(2..5)) { |index| Function.new(random, index).text }
      <<-WAT
        (module
        (type $s (struct (field $value i32) (field $next (ref null $s))))
        (tag $number (param i32)) (tag $reference (param (ref null $s) i32))
        (global $fuel (mut i32) (i32.const 300))
        (func $value (param (ref null $s)) (result i32)
          (if (result i32) (ref.is_null (local.get 0)) (then (i32.const 3)) (else (struct.get $s $value (local.get 0)))))
        (func $next (param (ref null $s)) (result (ref null $s))
          (if (result (ref null $s)) (ref.is_null (local.get 0)) (then (ref.null $s)) (else (struct.get $s $next (local.get 0)))))
        (func $collect (drop (struct.new $s (i32.const 1) (struct.new $s (i32.const 2) (ref.null $s)))))
        #{functions.join('\n')}
        )
        WAT
    end

    private class Function
      SIMPLE = %w(int int ref ref float throw throw_ref call call)
      NESTED = SIMPLE + %w(if loop catch catch catch_reference catch_all rethrow)

      @labels = 0

      def initialize(@random : Random, @index : Int32)
      end

      def text : String
        result = "(local.get $i0)"
        (1...INTS).each { |n| result = "(i32.add (i32.mul #{result} (i32.const 31)) (local.get $i#{n}))" }
        REFS.times { |n| result = "(i32.add (i32.mul #{result} (i32.const 31)) (call $value (local.get $r#{n})))" }
        body = body(3, 6)
        # Handlers that are reached before anything is assigned.
        body = "(block $end (try_table (catch_all $end) #{body}))" if @random.rand < 0.6
        locals = (1...INTS).map { |n| "(local $i#{n} i32)" } + (1...REFS).map { |n| "(local $r#{n} (ref null $s))" }
        %[(func $f#{@index} (export "f#{@index}") (param $i0 i32) (param $r0 (ref null $s)) (result i32) ] +
          "#{locals.join(' ')} (local $f f64) (local $x exnref)\n  #{body}\n  #{result})"
      end

      private def label : String
        "$l#{@labels += 1}"
      end

      private def int(depth : Int32 = 2) : String
        case depth == 0 ? @random.rand(2) : @random.rand(6)
        when 0 then "(local.get $i#{@random.rand(INTS)})"
        when 1 then "(i32.const #{{0, 1, -1, 7, 1 << 30}.sample(@random)})"
        when 2 then "(i32.#{{"add", "sub", "mul", "xor", "lt_s", "eq"}.sample(@random)} #{int(depth - 1)} #{int(depth - 1)})"
        when 3 then "(call $value #{ref(depth - 1)})"
        when 4 then "(ref.eq #{ref(depth - 1)} #{ref(depth - 1)})"
        else        "(i32.trunc_sat_f64_s (f64.add (local.get $f) (f64.convert_i32_s #{int(depth - 1)})))"
        end
      end

      private def ref(depth : Int32 = 1) : String
        case depth == 0 ? @random.rand(4) : @random.rand(6)
        when 0..2 then "(local.get $r#{@random.rand(REFS)})"
        when 3    then "(ref.null $s)"
        when 4    then "(struct.new $s #{int(depth - 1)} #{ref(depth - 1)})"
        else           "(call $next #{ref(depth - 1)})"
        end
      end

      private def body(depth : Int32, size : Int32 = @random.rand(1..4)) : String
        Array.new(size) { statement(depth) }.join(' ')
      end

      private def statement(depth : Int32) : String
        i, r = @random.rand(INTS), @random.rand(REFS)
        case kind = (depth == 0 ? SIMPLE : NESTED).sample(@random)
        when "int"       then "(local.set $i#{i} #{int})"
        when "ref"       then "(local.set $r#{r} #{ref(2)})"
        when "float"     then "(local.set $f (f64.convert_i32_s #{int}))"
        when "throw"     then "(if #{int} (then (throw $number #{int})))"
        when "throw_ref" then "(if #{int} (then (throw $reference #{ref} #{int})))"
        when "call"
          @index == 0 ? "(call $collect)" : "(local.set $i#{i} (call $f#{@random.rand(@index)} #{int} #{ref}))"
        when "if"
          "(if #{int} (then #{body(depth - 1)}) (else #{body(depth - 1)}))"
        else
          nested(kind, depth, i, r)
        end
      end

      private def nested(kind : String, depth : Int32, i : Int32, r : Int32) : String
        label = label()
        inside = body(depth - 1)
        case kind
        when "loop"
          again = "(i32.and (i32.gt_s (global.get $fuel) (i32.const 0)) #{int})"
          "(loop #{label} (global.set $fuel (i32.sub (global.get $fuel) (i32.const 1))) #{inside} (br_if #{label} #{again}))"
        when "catch"
          "(local.set $i#{i} (block #{label} (result i32) (try_table (catch $number #{label}) #{inside}) #{int}))"
        when "catch_reference"
          "(block #{label} (result (ref null $s) i32) (try_table (catch $reference #{label}) #{inside}) #{ref} #{int}) (local.set $i#{i}) (local.set $r#{r})"
        when "catch_all"
          "(block #{label} (try_table (catch_all #{label}) #{inside}))"
        else
          "(local.set $x (block #{label} (result exnref) (try_table (catch_all_ref #{label}) #{inside}) (ref.null exn))) " \
          "(if (i32.and (i32.eqz (ref.is_null (local.get $x))) #{int}) (then (throw_ref (local.get $x))))"
        end
      end
    end
  end
end
