# AWSM - Composable WebAssembly 3.0 & WASI 0.3 Runtime in Pure Crystal.
#
# Umbrella meta-shard composing the `awsm-cr` ecosystem:
# - `awsm-ast`: Core types, errors, Value/V128, AST, LEB128
# - `awsm-asm`: General-purpose AArch64 & x86_64 native assemblers + W^X memory
# - `awsm-wasm`: Core binary (.wasm) decoder & encoder
# - `awsm-wat`: Text format (.wat) lexer, parser & printer
# - `awsm-wast`: Spec test script (.wast) AST & parser
# - `awsm-validator`: Core module validator
# - `awsm-jit`: Multi-tier Fiber-cooperative JIT compiler
# - `awsm-runtime`: Core execution engine (Store, Memory, GCHeap, FlatVM, SIMD, v3/GC)
# - `awsm-wit`: WIT 0.3 lexer, AST, parser & printer
# - `awsm-component-ast`: Component Model AST & type definitions
# - `awsm-component-wasm`: Component binary decoder & encoder
# - `awsm-component-validator`: Component Model validator
# - `awsm-component-runtime`: Canonical ABI, AsyncRuntime, ComponentInstance & Linker
# - `awsm-wasi`: Virtualized WASI Preview 1, 2 & 3 (vfs + vsock)

require "awsm-ast"
require "awsm-asm"
require "awsm-wasm"
require "awsm-wat"
require "awsm-wast"
require "awsm-validator"
require "awsm-jit"
require "awsm-runtime"
require "awsm-wit"
require "awsm-component-ast"
require "awsm-component-wasm"
require "awsm-component-validator"
require "awsm-component-runtime"
require "awsm-wasi"
require "./awsm/component"
require "./awsm/engine"

module Awsm
  VERSION = "0.1.0"
end
