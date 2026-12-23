# awsm

[![CI](https://github.com/awsm-cr/awsm/actions/workflows/ci.yml/badge.svg)](https://github.com/awsm-cr/awsm/actions/workflows/ci.yml)

A pure-Crystal WebAssembly 3.0 & WASI 0.3 runtime with a multi-tier sandboxed, Fiber-cooperative JIT compiler (`aarch64` & `x86_64`), full Component Model support, and virtualized I/O via [`vfs`](https://github.com/virtual-io-cr/vfs) and [`vsock`](https://github.com/virtual-io-cr/vsock).

`awsm` is the umbrella meta-shard for the [`awsm-cr`](https://github.com/awsm-cr) ecosystem — require `awsm` for the complete batteries-included stack, or pick only the individual `awsm-*` shards you need.

## Composable Shards (`awsm-cr`)

| Shard | Purpose |
| --- | --- |
| [`awsm-ast`](https://github.com/awsm-cr/awsm-ast) | Core WebAssembly 3.0 types, errors, `Value`/`V128`, AST, and LEB128 |
| [`awsm-asm`](https://github.com/awsm-cr/awsm-asm) | General-purpose pure-Crystal AArch64 & x86_64 assemblers + W^X executable memory |
| [`awsm-wasm`](https://github.com/awsm-cr/awsm-wasm) | Core binary format (`.wasm`) reader, writer, decoder, and encoder |
| [`awsm-wat`](https://github.com/awsm-cr/awsm-wat) | Text format (`.wat`) lexer, parser, and printer |
| [`awsm-wast`](https://github.com/awsm-cr/awsm-wast) | Spec test script (`.wast`) AST and parser |
| [`awsm-validator`](https://github.com/awsm-cr/awsm-validator) | Static WebAssembly 3.0 module validator |
| [`awsm-jit`](https://github.com/awsm-cr/awsm-jit) | Multi-tier (`Baseline` → `Optimized`) Fiber-cooperative JIT compiler (`aarch64` & `x86_64`) |
| [`awsm-runtime`](https://github.com/awsm-cr/awsm-runtime) | Core execution engine (`Store`, `Memory`, `GCHeap`, `FlatVM`, SIMD, v3/GC, `Linker`) |
| [`awsm-wit`](https://github.com/awsm-cr/awsm-wit) | Standalone WIT 0.3 lexer, AST, parser, and printer |
| [`awsm-component-ast`](https://github.com/awsm-cr/awsm-component-ast) | Component Model AST and type definitions |
| [`awsm-component-wasm`](https://github.com/awsm-cr/awsm-component-wasm) | Component Model binary decoder and encoder |
| [`awsm-component-validator`](https://github.com/awsm-cr/awsm-component-validator) | Component Model static validator |
| [`awsm-component-runtime`](https://github.com/awsm-cr/awsm-component-runtime) | Canonical ABI, Fiber-native `AsyncRuntime`, `ComponentInstance`, and `ComponentLinker` |
| [`awsm-wasi`](https://github.com/awsm-cr/awsm-wasi) | Virtualized WASI Preview 1, Preview 2, and Preview 3 (`vfs` + `vsock`) |
| [`awsm-cli`](https://github.com/awsm-cr/awsm-cli) | Standalone `awsm` CLI executable |

## Installation

Add `awsm` to your `shard.yml`:

```yaml
dependencies:
  awsm:
    github: awsm-cr/awsm
```

Run `shards install`.

## Usage

```crystal
require "awsm"

engine = Awsm::Engine.new
mod = engine.load_file("program.wasm")

instance = engine.instantiate_wasi(mod) do |config|
  config.args(["arg1", "arg2"])
  config.env({"DEBUG" => "1"})
  config.vfs(VFS.memory)   # Isolated in-memory filesystem
  config.memory_sockets    # Isolated in-memory networking
  config.preopen("/tmp")
end

exit_code = instance.run
puts "Exited with code: #{exit_code}"
```

## Conformance & Benchmarks

```bash
# Run integration tests
crystal spec

# Run upstream WebAssembly/spec .wast conformance tests (auto-fetched on demand)
AWSM_WASM_SPEC_AUTO_FETCH=1 crystal spec spec/conformance/wasm_core/runner_spec.cr

# Run release JIT benchmarks
crystal run --release benchmarks/bench.cr
```

## License

MIT — see [LICENSE](LICENSE).
