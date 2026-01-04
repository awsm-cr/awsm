(module
  ;; Import WASI proc_exit function
  (import "wasi_snapshot_preview1" "proc_exit" (func $proc_exit (param i32)))

  ;; Import WASI fd_write function (for stdout)
  (import "wasi_snapshot_preview1" "fd_write"
    (func $fd_write (param i32 i32 i32 i32) (result i32)))

  ;; Linear memory
  (memory (export "memory") 1)

  ;; Store "Hello, World!\n" at memory offset 0
  (data (i32.const 0) "Hello, World!\n")

  ;; Store iovec structure at offset 100
  ;; iovec { buf_ptr: u32, buf_len: u32 }
  (data (i32.const 100) "\00\00\00\00")  ;; buf_ptr = 0 (pointer to hello string)
  (data (i32.const 104) "\0e\00\00\00")  ;; buf_len = 14 (length of "Hello, World!\n")

  ;; _start function - WASI entry point
  (func (export "_start")
    ;; Call fd_write(stdout=1, iovs=100, iovs_len=1, nwritten=200)
    i32.const 1      ;; fd = 1 (stdout)
    i32.const 100    ;; iovs = pointer to iovec array
    i32.const 1      ;; iovs_len = 1 (one iovec)
    i32.const 200    ;; nwritten = pointer to store bytes written
    call $fd_write
    drop             ;; ignore return value

    ;; Exit with code 0 (success)
    i32.const 0
    call $proc_exit
  )

  ;; Alternative main function that returns exit code
  (func (export "main") (result i32)
    ;; Call fd_write(stdout=1, iovs=100, iovs_len=1, nwritten=200)
    i32.const 1      ;; fd = 1 (stdout)
    i32.const 100    ;; iovs = pointer to iovec array
    i32.const 1      ;; iovs_len = 1 (one iovec)
    i32.const 200    ;; nwritten = pointer to store bytes written
    call $fd_write
    drop             ;; ignore return value

    ;; Return 0 (success)
    i32.const 0
  )
)
