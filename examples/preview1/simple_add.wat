;; Simple WASM module that imports a host function and uses it
(module
  ;; Import a host function that adds 10 to a number
  (import "env" "add_ten" (func $add_ten (param i32) (result i32)))

  ;; Define our own function that uses the imported function
  (func $double_plus_ten (param $x i32) (result i32)
    ;; First double the input
    local.get $x
    local.get $x
    i32.add

    ;; Then add 10 using the host function
    call $add_ten
  )

  ;; Export our function
  (export "double_plus_ten" (func $double_plus_ten))
)
