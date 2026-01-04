(module
  ;; Import WASI proc_exit function
  (import "wasi_snapshot_preview1" "proc_exit" (func $proc_exit (param i32)))

  ;; _start function - exits with code 42
  (func (export "_start")
    i32.const 42
    call $proc_exit
  )

  ;; main function - returns 42
  (func (export "main") (result i32)
    i32.const 42
  )
)
