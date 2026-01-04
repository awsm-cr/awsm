;; String length calculator with data segments
;; Demonstrates: data segments, memory operations, loops

(module
  ;; Memory with 1 page (64KB)
  (memory (export "memory") 1)

  ;; Data segment: Store "Hello, WASM!" at offset 0
  (data (i32.const 0) "Hello, WASM!")

  ;; Function to calculate string length
  ;; Takes offset and returns length
  (func $strlen (export "strlen") (param $offset i32) (result i32)
    (local $len i32)
    (local $current_byte i32)

    ;; Initialize length to 0
    (local.set $len (i32.const 0))

    ;; Loop until we find a null byte (0)
    (block $done
      (loop $continue
        ;; Load byte at current position
        (local.set $current_byte
          (i32.load8_u (i32.add (local.get $offset) (local.get $len))))

        ;; If byte is 0, we're done
        (br_if $done (i32.eqz (local.get $current_byte)))

        ;; Increment length
        (local.set $len (i32.add (local.get $len) (i32.const 1)))

        ;; Continue loop
        (br $continue)
      )
    )

    ;; Return the length
    (local.get $len)
  )
)
