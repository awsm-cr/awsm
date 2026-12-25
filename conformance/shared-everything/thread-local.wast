;; Thread-local globals of the shared-everything-threads proposal, which has no tests
;; of them and does not say how they are encoded. See `Awsm::AST::ProvisionalEncoding`.
;; That threads do not see the values of each other is tested by the specs of
;; awsm-runtime.

(module $M
  (type $s (shared (struct (field (mut i32)))))
  (type $set (shared (func (param i32))))
  (type $get (shared (func (result i32))))
  (global $i32 (export "i32") (thread_local mut i32) (i32.const 0))
  (global $i64 (thread_local mut i64) (i64.const 0))
  (global $f32 (thread_local mut f32) (f32.const 0))
  (global $f64 (thread_local mut f64) (f64.const 0))
  (global $v128 (thread_local mut v128) (v128.const i64x2 0 0))
  (global $ref (thread_local mut (ref null $s)) (ref.null $s))
  (global $constant (export "constant") (thread_local i32) (i32.const 0))

  (func (export "zero") (result i32 i64 f32 f64 v128 i32 i32)
    (global.get $i32) (global.get $i64) (global.get $f32) (global.get $f64) (global.get $v128)
    (ref.is_null (global.get $ref)) (global.get $constant))
  (func (export "set all") (param i32 i64 f32 f64 v128)
    (global.set $i32 (local.get 0)) (global.set $i64 (local.get 1)) (global.set $f32 (local.get 2))
    (global.set $f64 (local.get 3)) (global.set $v128 (local.get 4)) (global.set $ref (struct.new $s (local.get 0))))
  (func (export "get all") (result i32 i64 f32 f64 v128 i32)
    (global.get $i32) (global.get $i64) (global.get $f32) (global.get $f64) (global.get $v128)
    (struct.get $s 0 (global.get $ref)))
  ;; Shared functions can use them.
  (func $set (export "set") (type $set) (global.set $i32 (local.get 0)))
  (func $get (export "get") (type $get) (global.get $i32))
  (func (export "atomics") (result i32 i32 i64 i32)
    (global.atomic.rmw.add seqcst $i32 (i32.const 5))
    (global.atomic.rmw.cmpxchg acqrel $i32 (i32.const 47) (i32.const 3))
    (global.atomic.rmw.xchg seqcst $i64 (i64.const 0))
    (global.atomic.get acqrel $i32))
)
(assert_return (get "i32") (i32.const 0))
(assert_return (invoke "zero") (i32.const 0) (i64.const 0) (f32.const 0) (f64.const 0) (v128.const i64x2 0 0) (i32.const 1) (i32.const 0))
(invoke "set all" (i32.const 42) (i64.const -2) (f32.const 1.5) (f64.const -2.5) (v128.const i64x2 3 -4))
(assert_return (invoke "get all") (i32.const 42) (i64.const -2) (f32.const 1.5) (f64.const -2.5) (v128.const i64x2 3 -4) (i32.const 42))
(assert_return (get "i32") (i32.const 42))
(assert_return (invoke "atomics") (i32.const 42) (i32.const 47) (i64.const -2) (i32.const 3))
(invoke "set" (i32.const 6))
(assert_return (invoke "get") (i32.const 6))

(register "M" $M)
(module
  (global $i32 (import "M" "i32") (thread_local mut i32))
  (global (import "M" "constant") (thread_local i32))
  (func (export "get") (result i32) (global.get $i32)))
(assert_return (invoke "get") (i32.const 6))
(assert_unlinkable (module (import "M" "i32" (global (mut i32)))) "incompatible import type")
(assert_unlinkable (module (import "M" "i32" (global (shared mut i32)))) "incompatible import type")
(assert_unlinkable (module (import "M" "i32" (global (thread_local mut i64)))) "incompatible import type")
(assert_unlinkable (module (import "M" "i32" (global (thread_local i32)))) "incompatible import type")
(assert_unlinkable (module (import "M" "constant" (global i32))) "incompatible import type")
(assert_unlinkable (module (import "spectest" "global_i32" (global (thread_local i32)))) "incompatible import type")

;; Every thread begins with zero or null, so nothing else can be asked for.
(assert_invalid (module (global (thread_local mut i32) (i32.const 1))) "thread-local")
(assert_invalid (module (global (thread_local mut (ref (shared i31))) (ref.i31_shared (i32.const 0)))) "thread-local")
(assert_invalid (module (global (thread_local mut (ref null (shared i31))) (ref.i31_shared (i32.const 0)))) "thread-local")
(assert_invalid (module (global (thread_local mut i32) (i64.const 0))) "type mismatch")
;; References to what belongs to one thread
(assert_invalid (module (global (thread_local mut externref) (ref.null extern))) "shared")
(assert_invalid (module (type $s (struct)) (global (thread_local mut (ref null $s)) (ref.null $s))) "shared")
;; One that never changes has the same value for every thread, so it is constant.
(module (global $l (thread_local i32) (i32.const 0)) (global i32 (global.get $l)))
(assert_invalid (module (global $l (thread_local mut i32) (i32.const 0)) (global i32 (global.get $l))) "constant expression required")
(assert_invalid (module (global $l (thread_local i32) (i32.const 0)) (func (global.set $l (i32.const 0)))) "immutable global")

(assert_malformed (module quote "(global (thread_local shared i32) (i32.const 0))") "unexpected token")
(assert_malformed (module quote "(global thread_local i32 (i32.const 0))") "unexpected token")

;; The bit 0x04 next to the one for mutable globals
(module binary "\00asm" "\01\00\00\00" "\06\0b\02" "\7f\04\41\00\0b" "\7f\05\41\00\0b")
(assert_malformed (module binary "\00asm" "\01\00\00\00" "\06\06\01" "\7f\06\41\00\0b") "malformed mutability")
(assert_malformed (module binary "\00asm" "\01\00\00\00" "\06\06\01" "\7f\08\41\00\0b") "malformed mutability")
