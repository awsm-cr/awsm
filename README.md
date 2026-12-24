# awsm

> [!WARNING]
> **Experimental.** The latest release does **not** pass the full WebAssembly 3.0 testsuite, and has known memory-safety bugs. **Do not run untrusted WebAssembly with it.** Progress is tracked by the [conformance suite](https://github.com/awsm-cr/awsm/tree/main/conformance).

[![CI](https://github.com/awsm-cr/awsm/actions/workflows/ci.yml/badge.svg)](https://github.com/awsm-cr/awsm/actions/workflows/ci.yml)

A pretty awsm pure-Crystal WebAssembly 3.0 & WASI 0.3 runner with a multi-tier sandboxed, Fiber-cooperative JIT compiler (`aarch64` & `x86_64`), full Component Model support, and virtualized I/O via [`vfs`](https://github.com/virtual-io-cr/vfs) and [`vsock`](https://github.com/virtual-io-cr/vsock).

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
| [`awsm-runtime`](https://github.com/awsm-cr/awsm-runtime) | Core 100% JIT-only execution engine (`Store`, `Memory`, `GCHeap`, `Linker`, `ModuleInstance`, `ExecutionLimits`) |
| [`awsm-wit`](https://github.com/awsm-cr/awsm-wit) | Standalone WIT 0.2 & 0.3 lexer, AST, parser, and printer |
| [`awsm-component-ast`](https://github.com/awsm-cr/awsm-component-ast) | Component Model AST and type definitions |
| [`awsm-component-wasm`](https://github.com/awsm-cr/awsm-component-wasm) | Component Model binary decoder and encoder |
| [`awsm-component-validator`](https://github.com/awsm-cr/awsm-component-validator) | Component Model static validator |
| [`awsm-component-runtime`](https://github.com/awsm-cr/awsm-component-runtime) | Canonical ABI, Fiber-native `AsyncRuntime`, `ComponentInstance`, and `ComponentLinker` |
| [`awsm-wasi`](https://github.com/awsm-cr/awsm-wasi) | Virtualized WASI Preview 1, Preview 2, and Preview 3 (`vfs` + `vsock`) |
| [`awsm-cli`](https://github.com/awsm-cr/awsm-cli) | Standalone `awsm` CLI executable |

### Ecosystem & Tooling Shards

Optional standalone shards for HTTP, codegen, component composition, binary optimization, AOT caching, OCI registries, and debugging:

| Shard | Purpose |
| --- | --- |
| [`awsm-wasi-http`](https://github.com/awsm-cr/awsm-wasi-http) | `wasi:http@0.2` & `0.3` with Crystal `HTTP::Handler` adapter, sandboxed `OutgoingHandler`, and SSRF protection |
| [`awsm-bindgen`](https://github.com/awsm-cr/awsm-bindgen) | WIT-to-Crystal strongly-typed bindings generator (`record`, `enum`, `flags`, `variant`, `resource`, `stream`/`future`) |
| [`awsm-compose`](https://github.com/awsm-cr/awsm-compose) | WebAssembly Component Model composer and `plug`-style auto-wiring tool |
| [`awsm-opt`](https://github.com/awsm-cr/awsm-opt) | Wasm-to-Wasm binary optimizer (`O0`–`Oz`), dead-function elimination, custom-section stripping, and gas metering |
| [`awsm-aot`](https://github.com/awsm-cr/awsm-aot) | Content-addressed AOT compiled machine-code cache (`.awsm-aot`) and Fiber-safe `DiskCache` for `awsm-jit` |
| [`awsm-oci`](https://github.com/awsm-cr/awsm-oci) | Zero-dependency OCI Distribution Spec v1.1 registry client for pulling & pushing Wasm modules and components |
| [`awsm-debug`](https://github.com/awsm-cr/awsm-debug) | Wasm `name` custom section parser/encoder, DWARF `.debug_line` symbolizer, and Fiber-safe `Profiler` |

## Installation

1. Add the dependency to your `shard.yml`:

   ```yaml
   dependencies:
     awsm:
       github: awsm-cr/awsm
   ```

2. Run `shards install`

## Usage

### Running a WASI program

`Awsm::Engine` loads, validates and instantiates modules. A WASI guest starts with nothing: no arguments, environment, files or network, and its output is discarded. Grant what it needs:

```crystal
require "awsm"

engine = Awsm::Engine.new

# Also: engine.load_bytes(bytes) and engine.load_wat(text)
mod = engine.load_file("program.wasm")

instance = engine.instantiate_wasi(mod) do |config|
  # The first argument is the program's own name.
  config.args = ["program", "--verbose"]
  config.env["DEBUG"] = "1"

  config.stdin = STDIN
  config.stdout = STDOUT
  config.stderr = STDERR

  # A host directory, and one that only exists in memory.
  config.preopen("/data", host: "./data", read_only: true)
  config.preopen("/scratch", vfs: VFS.memory)
end

exit_code = instance.run
puts "exit code: #{exit_code}"
```

### Calling functions and defining imports

```crystal
require "awsm"

engine = Awsm::Engine.new
mod = engine.load_wat(<<-WAT)
  (module
    (import "env" "log" (func (param i32)))
    (import "env" "memory" (memory 1))
    (import "env" "offset" (global i32))
    (func (param i32 i32) (result i32)
      global.get 0
      call 0
      local.get 0
      local.get 1
      i32.add)
    (export "add" (func 1)))
  WAT

i32 = Awsm::Types::ValueType::I32
memory = Awsm::Runtime::Memory.new(Awsm::Types::Limits.new(1_u32))
offset = Awsm::Runtime::Store::GlobalInstance.new(Awsm::Types::GlobalType.new(i32, false), Awsm::Value.i32(42))
log_type = Awsm::Types::FuncType.new(Awsm::Types::ResultType.new([i32]), Awsm::Types::ResultType.empty)

instance = engine.instantiate(mod) do |linker|
  linker.define_function("env", "log", log_type) do |args|
    puts "guest: #{args[0].as_i32}"
    [] of Awsm::Value
  end
  linker.define_memory("env", "memory", memory)
  linker.define_global("env", "offset", offset)
end

puts instance.call("add", 5, 3).first.as_i32
```

A trapping guest raises a subclass of `Awsm::Error::Trap`. Pass `Awsm::Runtime::ExecutionLimits` to `Awsm::Engine.new` to limit instructions, call depth and memory.

More programs are in [`examples/`](examples).

### Command-Line Interface

For the standalone `awsm` CLI tool (running modules/components, assembling/disassembling WAT/WASM, inspecting, validating, and parsing WIT), see [`awsm-cli`](https://github.com/awsm-cr/awsm-cli).

## Development

### Prerequisites

- Crystal 1.18.2 or later
- Shards (Crystal's dependency manager)

### Local Multi-Shard Development

When developing across multiple sibling `awsm-*` shards locally, add a gitignored `shard.override.yml` pointing to your local checkouts:

```yaml
dependencies:
  awsm-ast:
    path: ../awsm-ast
  awsm-runtime:
    path: ../awsm-runtime
```

Then run `shards install` to link local paths without modifying `shard.yml`.

### Testing & Conformance

```bash
# Run umbrella integration specs
crystal spec

# Run with verbose output
crystal spec --verbose

# Run upstream WebAssembly/spec .wast conformance tests (auto-fetched on demand)
AWSM_WASM_SPEC_AUTO_FETCH=1 crystal spec spec/conformance/wasm_core/runner_spec.cr

# Run release JIT benchmarks
crystal run --release benchmarks/bench.cr
```

### Code Quality

Format code according to Crystal style guidelines:

```bash
# Check formatting (doesn't modify files)
crystal tool format --check

# Auto-format all files
crystal tool format
```

### Repository Structure

```
src/
├── awsm.cr               # Umbrella meta-shard composing all awsm-cr/* shards
└── awsm/
    ├── engine.cr         # Loads and instantiates modules
    └── engine/           # Instance and module cache

spec/
├── awsm/                 # Integration & external toolchain validation specs
└── conformance/
    └── wasm_core/        # Upstream WebAssembly/spec .wast conformance runner

benchmarks/               # Native multi-tier JIT benchmark suite
examples/                 # Example WASM/WAT/WIT programs
```

### Documentation

Generate API documentation:

```bash
# Generate HTML docs
crystal docs

# Open in browser (macOS)
open docs/index.html
```

## Contributing

1. Fork it (<https://github.com/awsm-cr/awsm/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

## Contributors

- [Stephen Belanger](https://github.com/qard) - creator and maintainer

## License

MIT — see [LICENSE](LICENSE).
