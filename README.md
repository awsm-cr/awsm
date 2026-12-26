# awsm

[![CI](https://github.com/awsm-cr/awsm/actions/workflows/ci.yml/badge.svg)](https://github.com/awsm-cr/awsm/actions/workflows/ci.yml)

A WebAssembly 3.0 and WASI runtime in pure Crystal, with a tiered JIT compiler for `aarch64` and `x86_64`, Component Model support, and virtualized I/O via [`vfs`](https://github.com/virtual-io-cr/vfs) and [`vsock`](https://github.com/virtual-io-cr/vsock).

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
| [`awsm-jit`](https://github.com/awsm-cr/awsm-jit) | Tiered compiler to `aarch64` and `x86_64` machine code |
| [`awsm-runtime`](https://github.com/awsm-cr/awsm-runtime) | Links, instantiates and runs core modules |
| [`awsm-wit`](https://github.com/awsm-cr/awsm-wit) | WIT parser, resolver and printer, and conversion from and to components |
| [`awsm-component-ast`](https://github.com/awsm-cr/awsm-component-ast) | Component Model AST and type definitions |
| [`awsm-component-wasm`](https://github.com/awsm-cr/awsm-component-wasm) | Component Model binary decoder and encoder |
| [`awsm-component-validator`](https://github.com/awsm-cr/awsm-component-validator) | Component Model static validator |
| [`awsm-component-runtime`](https://github.com/awsm-cr/awsm-component-runtime) | Links and runs components (Canonical ABI) |
| [`awsm-wasi`](https://github.com/awsm-cr/awsm-wasi) | Virtualized WASI preview 1, 0.2 and 0.3 (`vfs` + `vsock`) |
| [`awsm-cli`](https://github.com/awsm-cr/awsm-cli) | Standalone `awsm` CLI executable |

### Ecosystem & Tooling Shards

Optional standalone shards for HTTP, codegen, component composition, binary optimization, AOT caching, OCI registries, and debugging:

| Shard | Purpose |
| --- | --- |
| [`awsm-wasi-http`](https://github.com/awsm-cr/awsm-wasi-http) | `wasi:http` 0.2 and 0.3: a server for components, and a client that only reaches what a policy allows |
| [`awsm-bindgen`](https://github.com/awsm-cr/awsm-bindgen) | Generates typed Crystal bindings from WIT, for hosts of components and for components written in Crystal |
| [`awsm-compose`](https://github.com/awsm-cr/awsm-compose) | WebAssembly Component Model composer and `plug`-style auto-wiring tool |
| [`awsm-opt`](https://github.com/awsm-cr/awsm-opt) | Wasm-to-Wasm binary optimizer (`O0`–`Oz`), dead-function elimination, custom-section stripping, and gas metering |
| [`awsm-aot`](https://github.com/awsm-cr/awsm-aot) | Content-addressed AOT compiled machine-code cache (`.awsm-aot`) and Fiber-safe `DiskCache` for `awsm-jit` |
| [`awsm-oci`](https://github.com/awsm-cr/awsm-oci) | Zero-dependency OCI Distribution Spec v1.1 registry client for pulling & pushing Wasm modules and components |
| [`awsm-debug`](https://github.com/awsm-cr/awsm-debug) | Wasm `name` custom section parser/encoder, DWARF `.debug_line` symbolizer, and Fiber-safe `Profiler` |

## Status

Every change is tested on Linux with `aarch64` and `x86_64` against the [official WebAssembly testsuite](conformance), of which all 65,563 commands must pass. awsm is new and has not had an independent audit: read [SECURITY.md](SECURITY.md) before you run modules you do not trust.

## Installation

1. Add the dependency to your `shard.yml`:

   ```yaml
   dependencies:
     awsm:
       github: awsm-cr/awsm
       version: ~> 0.1.0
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

### Running a component

Components of WASI 0.2 and 0.3 get the same configuration, and may import `wasi:http`:

```crystal
require "awsm"

engine = Awsm::Engine.new
component = engine.load_component(File.read("component.wasm").to_slice)

exit_code = engine.run_component(component) do |config|
  config.stdout = STDOUT
end
puts "exit code: #{exit_code}"
```

`Engine#http_handler` answers HTTP requests with a component, see [`examples/serve_http.cr`](examples/serve_http.cr). To give components more to import, define it on `Engine#component_linker`.

### Unfinished proposals

`Awsm::Engine.new(shared_everything: true)` allows modules and components to use [shared-everything-threads](https://github.com/WebAssembly/shared-everything-threads): functions that run on several threads in one store, objects, tables and globals that these share, queues in which they wait for each other, globals that each has its own of, and built-ins that let components start threads, which run in `WASI::Config#thread_context`. So does `awsm run --shared-everything`. The proposal may still change, and what uses it may stop working with any new version. [awsm-runtime](https://github.com/awsm-cr/awsm-runtime#shared-functions-and-objects) says what is provisional.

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
offset = Awsm::Runtime::Global.new(Awsm::Types::GlobalType.new(i32, false), Awsm::Value.i32(42))

instance = engine.instantiate(mod) do |linker|
  linker.define("env", "log", ->(value : Int32) { puts "guest: #{value}" })
  linker.define("env", "memory", memory)
  linker.define("env", "offset", offset)
end

puts instance.call("add", 5, 3).first.as_i32
```

A trapping guest raises `Awsm::Error::Trap`. Pass `Awsm::Runtime::ExecutionLimits` to `Awsm::Engine.new` to limit instructions, compiling, stack, memories, tables and garbage collected objects.

More programs are in [`examples/`](examples).

### Command-Line Interface

For the standalone `awsm` CLI tool (running modules/components, assembling/disassembling WAT/WASM, inspecting, validating, and parsing WIT), see [`awsm-cli`](https://github.com/awsm-cr/awsm-cli).

## Development

### Prerequisites

- Crystal 1.22 or later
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

`shard.yml` asks for released versions. To use the `main` branches of all shards instead, like CI does, run `SHARDS_OVERRIDE=.github/main.yml shards install`.

### Testing & Conformance

```bash
# Run umbrella integration specs
crystal spec

# Run with verbose output
crystal spec --verbose

# Run the official WebAssembly testsuite, see conformance/README.md
crystal build --release conformance/wast_runner.cr -o wast_runner
crystal run conformance/run.cr -- ./wast_runner

# Run benchmarks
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
    └── engine/           # Instances, module cache and components

spec/
└── awsm/                 # Integration & external toolchain validation specs

conformance/              # Runs the official WebAssembly testsuite

benchmarks/               # Timings of typical work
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
