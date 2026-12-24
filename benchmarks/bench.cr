# Times typical work. Run with:
#
#     crystal run --release benchmarks/bench.cr

require "../src/awsm"

# Prints the fastest of a few runs.
def bench(name : String, runs : Int32 = 5, &) : Nil
  best = (1..runs).min_of do
    start = Time.instant
    yield
    Time.instant - start
  end
  puts "#{name.ljust(28)}#{best.total_milliseconds.round(2).to_s.rjust(9)} ms"
end

engine = Awsm::Engine.new

fib = engine.instantiate(engine.load_wat(<<-WAT))
  (module (func $fib (export "fib") (param $n i32) (result i32)
    (if (result i32) (i32.lt_s (local.get $n) (i32.const 2))
      (then (local.get $n))
      (else (i32.add
        (call $fib (i32.sub (local.get $n) (i32.const 1)))
        (call $fib (i32.sub (local.get $n) (i32.const 2))))))))
  WAT
bench("fib(35)") { raise "wrong" unless fib.call("fib", 35).first.as_i32 == 9227465 }

sieve = engine.instantiate(engine.load_wat(<<-WAT))
  (module (memory 16)
    (func (export "count") (param $limit i32) (result i32) (local $i i32) (local $j i32) (local $primes i32)
      (memory.fill (i32.const 0) (i32.const 0) (local.get $limit))
      (local.set $i (i32.const 2))
      (loop $next
        (if (i32.eqz (i32.load8_u (local.get $i))) (then
          (local.set $primes (i32.add (local.get $primes) (i32.const 1)))
          (local.set $j (i32.shl (local.get $i) (i32.const 1)))
          (block $done (loop $mark
            (br_if $done (i32.ge_u (local.get $j) (local.get $limit)))
            (i32.store8 (local.get $j) (i32.const 1))
            (local.set $j (i32.add (local.get $j) (local.get $i)))
            (br $mark)))))
        (br_if $next (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $limit))))
      (local.get $primes)))
  WAT
bench("sieve of 1M numbers") { raise "wrong" unless sieve.call("count", 1_000_000).first.as_i32 == 78498 }

objects = engine.instantiate(engine.load_wat(<<-WAT))
  (module (type $node (struct (field i32) (field (ref null $node))))
    (func (export "allocate") (param $count i32) (local $last (ref null $node))
      (loop $next
        (local.set $last (struct.new $node (local.get $count) (ref.null $node)))
        (br_if $next (local.tee $count (i32.sub (local.get $count) (i32.const 1)))))))
  WAT
bench("1M garbage collected structs") { objects.call("allocate", 1_000_000) }

calls = engine.instantiate(engine.load_wat(<<-WAT), &.define("env", "next", ->(x : Int32) { x - 1 }))
  (module (import "env" "next" (func $next (param i32) (result i32)))
    (func (export "run") (param $count i32)
      (loop $again (br_if $again (local.tee $count (call $next (local.get $count)))))))
  WAT
bench("1M calls to the host") { calls.call("run", 1_000_000) }
bench("100K calls from the host") { 100_000.times { fib.call("fib", 1) } }

small = engine.load_wat(%[(module (memory 1) (func (export "f")))])
bench("10K instances") { 10_000.times { engine.instantiate(small) } }
