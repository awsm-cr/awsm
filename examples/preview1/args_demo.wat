(module
  ;; Import WASI functions
  (import "wasi_snapshot_preview1" "proc_exit" (func $proc_exit (param i32)))
  (import "wasi_snapshot_preview1" "fd_write"
    (func $fd_write (param i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "args_sizes_get"
    (func $args_sizes_get (param i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "args_get"
    (func $args_get (param i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "environ_sizes_get"
    (func $environ_sizes_get (param i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "environ_get"
    (func $environ_get (param i32 i32) (result i32)))

  ;; Linear memory (2 pages = 128KB)
  (memory (export "memory") 2)

  ;; Store messages at various offsets
  (data (i32.const 0) "Arguments and Environment Demo\n")
  (data (i32.const 100) "\n")
  (data (i32.const 200) "Arguments:\n")
  (data (i32.const 300) "Environment:\n")

  ;; Helper function to print a string
  ;; Takes: offset, length
  (func $print (param $offset i32) (param $length i32)
    ;; Setup iovec at offset 10000
    ;; buf_ptr
    local.get $offset
    i32.const 10000
    i32.store

    ;; buf_len
    local.get $length
    i32.const 10004
    i32.store

    ;; Call fd_write(stdout=1, iovs=10000, iovs_len=1, nwritten=10100)
    i32.const 1
    i32.const 10000
    i32.const 1
    i32.const 10100
    call $fd_write
    drop
  )

  ;; Main function
  (func (export "_start")
    ;; Print header
    i32.const 0
    i32.const 31
    call $print

    ;; Get args sizes
    i32.const 20000  ;; argc
    i32.const 20004  ;; argv_buf_size
    call $args_sizes_get
    drop

    ;; Get environment sizes
    i32.const 30000  ;; environc
    i32.const 30004  ;; environ_buf_size
    call $environ_sizes_get
    drop

    ;; Print "Arguments:" header
    i32.const 100
    i32.const 1
    call $print

    i32.const 200
    i32.const 11
    call $print

    ;; Print "Environment:" header
    i32.const 100
    i32.const 1
    call $print

    i32.const 300
    i32.const 13
    call $print

    ;; Exit successfully
    i32.const 0
    call $proc_exit
  )
)
