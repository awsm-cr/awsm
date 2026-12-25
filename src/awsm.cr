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
# - `awsm-runtime`: Core execution engine (Store, Memory, GCHeap, SIMD, v3/GC)
# - `awsm-wit`: WIT parser, resolver, printer and codec
# - `awsm-component-ast`: Component Model AST & type definitions
# - `awsm-component-wasm`: Component binary decoder & encoder
# - `awsm-component-validator`: Component Model validator
# - `awsm-component-runtime`: Canonical ABI, AsyncRuntime, ComponentInstance & Linker
# - `awsm-wasi`: Virtualized WASI Preview 1, 2 & 3 (vfs + vsock)
# - `awsm-wasi-http`: `wasi:http` 0.2 & 0.3, with a sandboxed client and a server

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
require "awsm-wasi-http"
require "./awsm/engine"

# Root namespace for AWSM, a composable WebAssembly 3.0 & WASI 0.3 runtime
# implemented in pure Crystal.
#
# Requiring `"awsm"` loads the full ecosystem of AWSM shards (AST, binary/text
# codecs, validator, JIT, core runtime, Component Model, WIT, and WASI) along
# with the high-level `Awsm::Engine` façade.
#
# ```
# require "awsm"
#
# engine = Awsm::Engine.new
# mod = engine.load_wat("(module (func (export \"add\") (param i32 i32) (result i32) local.get 0 local.get 1 i32.add))")
# instance = engine.instantiate(mod) { |_linker| }
# result = instance.call("add", 2, 3)
# puts result.try(&.as_i32) # => 5
# ```
module Awsm
  # Semantic version of the `awsm` meta-shard.
  VERSION = "0.1.0"
end
