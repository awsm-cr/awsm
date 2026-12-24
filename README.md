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

### As a WebAssembly + WASI Runtime

AWSM provides a high-level `Engine` API for loading and executing WebAssembly modules with automatic WASI integration:

```crystal
require "awsm"

# Create an engine instance
engine = Awsm::Engine.new

# Load a WebAssembly module from a file
mod = engine.load_file("program.wasm")

# Or load from bytes
bytes = File.read("program.wasm").to_slice
mod = engine.load_bytes(bytes)

# Or load from WAT (WebAssembly Text) format
wat_code = File.read("program.wat")
mod = engine.load_wat(wat_code)

# Instantiate with WASI support (auto-detects Preview 1 or Preview 2)
instance = engine.instantiate_wasi(mod) do |config|
  # Configure command-line arguments
  config.args(["arg1", "arg2"])

  # Set environment variables
  config.env({"DEBUG" => "1", "PATH" => "/usr/bin"})

  # Or inherit environment from host
  config.inherit_env

  # Configure stdio
  config.stdin(STDIN)
  config.stdout(STDOUT)
  config.stderr(STDERR)

  # Add preopened directories (for filesystem access)
  config.preopen("/tmp")
  config.preopen("/app/data", "/host/path/to/data") # guest_path, host_path

  # Use custom VFS (Virtual File System)
  config.vfs(VFS.memory) # Isolated in-memory filesystem

  # Use virtualized in-memory networking (VSock)
  config.memory_sockets # Or config.system_sockets / config.tcp(...) / config.udp(...)
end

# Run the module's entry point (_start or main)
exit_code = instance.run
puts "Program exited with code: #{exit_code}"

# Or call a specific exported function
result = instance.call("add", 5, 3)
puts "Result: #{result}"
```

#### Manual Import Configuration

For modules without WASI, you can manually configure imports:

```crystal
instance = engine.instantiate(mod) do |linker|
  # Define a host function
  linker.function("env", "log", FuncType.new([ValueType::I32], [] of ValueType)) do |args|
    value = args[0].as_i32
    puts "Log from WASM: #{value}"
    [] of Runtime::Value
  end

  # Import memory
  memory = Runtime::Memory.new(Runtime::MemoryType.new(Limits.new(1_u32, nil)))
  linker.memory("env", "memory", memory)

  # Import global
  global = Runtime::Global.new(Runtime::GlobalType.new(ValueType::I32, false), Runtime::Value.i32(42))
  linker.global("env", "answer", global)
end

# Call exported functions
instance.call("_start")
```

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
    └── engine.cr         # High-level Engine, WASIConfig, and Instance API

spec/
├── awsm/                 # Integration & external toolchain validation specs
└── conformance/
    └── wasm_core/        # Upstream WebAssembly/spec .wast conformance runner

benchmarks/               # Native multi-tier JIT benchmark suite
examples/                 # Example WASM/WAT/WIT programs
```

### Debugging

For development debugging, you can add `pp` (pretty print) statements in the code:

```crystal
pp module_ast # Pretty-print the AST
pp stack      # Inspect runtime stack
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
