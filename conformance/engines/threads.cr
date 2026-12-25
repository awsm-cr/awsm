# Modules whose threads wait for each other. Every thread calls `run` with the same object
# and its number.
module Threads
  # Threads count with a mutex, which is not free as long as any of them has it.
  MUTEX = <<-'WAT'
    (module
      (type $m (shared (struct (field $state (mut i32)) (field $count (mut i32)) (field $queue (ref (shared waitqueue))))))
      (type $run OPEN(func (param (ref null $m) i32) (result i32))CLOSE)
      (type $plain OPEN(func (param (ref null $m)))CLOSE)
      (func (export "make") (result (ref null $m)) (struct.new $m (i32.const 0) (i32.const 0) (waitqueue.new)))
      (func $lock (type $plain) (local $seen i32)
        (local.set $seen (struct.atomic.rmw.cmpxchg ORDER $m $state (local.get 0) (i32.const 0) (i32.const 1)))
        (block $done (loop $again
          (br_if $done (i32.eqz (local.get $seen)))
          (if (i32.or (i32.eq (local.get $seen) (i32.const 2)) (struct.atomic.rmw.cmpxchg ORDER $m $state (local.get 0) (i32.const 1) (i32.const 2)))
            (then (drop (struct.wait $m $state (local.get 0) (struct.get $m $queue (local.get 0)) (i32.const 2) (i64.const -1)))))
          (local.set $seen (struct.atomic.rmw.cmpxchg ORDER $m $state (local.get 0) (i32.const 0) (i32.const 2)))
          (br $again))))
      (func $unlock (type $plain)
        (if (i32.eq (struct.atomic.rmw.xchg ORDER $m $state (local.get 0) (i32.const 0)) (i32.const 2))
          (then (drop (waitqueue.notify (struct.get $m $queue (local.get 0)) (i32.const 1))))))
      (func (export "run") (type $run) (local $n i32)
        (loop $l
          (call $lock (local.get 0))
          (struct.set $m $count (local.get 0) (i32.add (struct.get $m $count (local.get 0)) (i32.const ADDEND)))
          (call $unlock (local.get 0))
          (br_if $l (i32.lt_u (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const ROUNDS))))
        (local.get $n))
      (func (export "check") (param (ref null $m)) (result i32) (struct.get $m $count (local.get 0))))
    WAT

  # Threads take turns in the order of their numbers, waiting for an element of an array.
  TURNS = <<-'WAT'
    (module
      (type $a (shared (array (mut i64))))
      (type $t (shared (struct (field $turn (ref $a)) (field $queue (ref (shared waitqueue))) (field $hash (mut i64)))))
      (type $run OPEN(func (param (ref null $t) i32) (result i32))CLOSE)
      (func (export "make") (result (ref null $t)) (struct.new $t (array.new_default $a (i32.const 2)) (waitqueue.new) (i64.const ADDEND)))
      (func (export "run") (type $run) (local $n i32) (local $turn i64) (local $seen i64)
        (local.set $turn (i64.extend_i32_u (local.get 1)))
        (loop $l
          (block $mine (loop $again
            (local.set $seen (array.atomic.get ORDER $a (struct.get $t $turn (local.get 0)) (i32.const 1)))
            (br_if $mine (i64.eq (local.get $seen) (local.get $turn)))
            (drop (array.wait $a (struct.get $t $turn (local.get 0)) (struct.get $t $queue (local.get 0)) (i32.const 1) (local.get $seen) (i64.const -1)))
            (br $again)))
          (struct.set $t $hash (local.get 0) (i64.xor (i64.mul (struct.get $t $hash (local.get 0)) (i64.const 0x100000001b3)) (i64.extend_i32_u (local.get 1))))
          (array.atomic.set ORDER $a (struct.get $t $turn (local.get 0)) (i32.const 1) (i64.add (local.get $turn) (i64.const 1)))
          (drop (waitqueue.notify (struct.get $t $queue (local.get 0)) (i32.const -1)))
          (local.set $turn (i64.add (local.get $turn) (i64.const 4)))
          (br_if $l (i32.lt_u (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const ROUNDS))))
        (local.get $n))
      (func (export "check") (param (ref null $t)) (result i64) (struct.get $t $hash (local.get 0))))
    WAT

  # Fills in one of these. awsm runs functions of several threads at the same time only if
  # they are *shared*, which V8 does not know yet.
  def self.module(template : String, addend : Int32, rounds : Int32, *, shared : Bool) : String
    template.gsub("ORDER", "acqrel").gsub("ADDEND", addend).gsub("ROUNDS", rounds)
      .gsub("OPEN", shared ? "(shared " : "").gsub("CLOSE", shared ? ")" : "")
  end
end
