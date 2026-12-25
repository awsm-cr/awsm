;; publish, and orderings of atomic accesses to memories, which the proposal takes from
;; acquire-release-atomics. These are what the tests of that one, which run as well,
;; leave out.

(module
  (type $s (shared (struct (field i32))))
  (type $f (shared (func (param i32) (result (ref $s)))))
  (memory $m 1 1 shared)
  (memory $n i64 1 1 shared)
  (func $publish (type $f) (publish (struct.new $s (local.get 0))))
  (func (export "publish") (param i32) (result i32) (struct.get $s 0 (call $publish (local.get 0))))
  (func (export "publish i31") (result i32) (i31.get_u (publish (ref.i31 (i32.const 3)))))
  (func (export "publish null") (result i32) (ref.is_null (publish (ref.null $s))))
  ;; Its result has the type of its operand.
  (func (param (ref null $s)) (result (ref null $s)) (publish (local.get 0)))
  (func (param eqref) (result eqref) (publish (local.get 0)))
  (func (param externref) (result externref) (publish (local.get 0)))
  (func (param funcref) (result funcref) (publish (local.get 0)))
  (func (result i32) (ref.is_null (publish (unreachable))))
  (func (export "memories") (result i32 i64 i64)
    (i32.atomic.store $m acqrel offset=4 align=4 (i32.const 0) (i32.const 7))
    (i64.atomic.store $n seqcst offset=8 (i64.const 0) (i64.const 8))
    (atomic.fence acqrel) (atomic.fence seqcst) (atomic.fence)
    (i32.atomic.rmw.add $m acqrel offset=4 (i32.const 0) (i32.const 1))
    (i64.atomic.rmw.cmpxchg $n acqrel offset=8 (i64.const 0) (i64.const 8) (i64.const 9))
    (i64.atomic.load $n acqrel offset=8 (i64.const 0)))
)
(assert_return (invoke "publish" (i32.const 5)) (i32.const 5))
(assert_return (invoke "publish i31") (i32.const 3))
(assert_return (invoke "publish null") (i32.const 1))
(assert_return (invoke "memories") (i32.const 7) (i64.const 8) (i64.const 9))

(assert_invalid (module (func (drop (publish (i32.const 0))))) "type mismatch")
(assert_invalid (module (func (param anyref) (result eqref) (publish (local.get 0)))) "type mismatch")
(assert_invalid (module (func (publish))) "type mismatch")

(assert_malformed (module quote "(memory 1) (func (drop (i32.atomic.load relaxed (i32.const 0))))") "unexpected token")
(assert_malformed (module quote "(memory 1) (func (drop (i32.atomic.load offset=4 acqrel (i32.const 0))))") "unexpected token")
(assert_malformed (module quote "(memory 1) (func (drop (i32.load acqrel (i32.const 0))))") "unexpected token")
(assert_malformed (module quote "(memory 1) (func (drop (memory.atomic.notify acqrel (i32.const 0) (i32.const 0))))") "unexpected token")

;; An ordering that a read-modify-write instruction has twice, and that is the same
(module binary "\00asm" "\01\00\00\00" "\01\04\01\60\00\00" "\03\02\01\00" "\05\04\01\03\01\01"
  "\0a\0e\01\0c\00" "\41\00\41\00" "\fe\1e\12\11\00" "\1a" "\0b")
(assert_malformed
  (module binary "\00asm" "\01\00\00\00" "\01\04\01\60\00\00" "\03\02\01\00" "\05\04\01\03\01\01"
    "\0a\0e\01\0c\00" "\41\00\41\00" "\fe\1e\12\01\00" "\1a" "\0b")
  "malformed memory ordering")
(assert_malformed
  (module binary "\00asm" "\01\00\00\00" "\01\04\01\60\00\00" "\03\02\01\00" "\0a\07\01\05\00\fe\03\02\0b")
  "malformed memory ordering")
