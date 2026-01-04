# WASI Preview 2 Examples

This directory contains examples demonstrating WASI Preview 2 (Component Model) features in AWSM.

## Overview

WASI Preview 2 uses the WebAssembly Component Model, which provides:
- **Typed Interfaces**: WIT (WebAssembly Interface Types) for type-safe imports/exports
- **Resources**: First-class resource handles with lifecycle management
- **Canonical ABI**: Standardized lifting/lowering between core WASM and component types
- **Composition**: Components can import and export typed interfaces

## Current Implementation Status

✅ **Implemented:**
- Component binary parsing and validation
- Component encoding (can create components programmatically)
- WASI Preview 2 interfaces:
  - `wasi:io/streams` - Input/output streams
  - `wasi:cli/stdin` - Standard input
  - `wasi:cli/stdout` - Standard output
  - `wasi:cli/stderr` - Standard error
  - `wasi:cli/environment` - Environment variables and arguments
  - `wasi:cli/exit` - Process exit
  - `wasi:clocks/monotonic-clock` - Monotonic time measurement
  - `wasi:clocks/wall-clock` - Wall clock time
  - `wasi:random/random` - Random number generation
- Canonical ABI lift/lower operations
- Resource tables for managing component resources

🚧 **In Progress:**
- Full component execution with WASI binding
- Canonical ABI adapters for interface calls

## Examples

### test_stdout.cr

A standalone Crystal script that demonstrates all WASI Preview 2 interfaces working:

```bash
crystal run examples/preview2/test_stdout.cr
```

This shows:
- Writing to stdout and stderr
- Reading environment variables
- Getting command-line arguments
- Using monotonic and wall clocks
- Generating random numbers

**Output:**
```
=== WASI Preview 2 Stdout Interface Test ===

Testing stdout.write()...
Hello from WASI Preview 2!
Wrote 27 bytes

Testing stderr.write()...
Wrote 30 bytes to stderr

Testing environment.get_environment()...
Environment variables:
  FOO = bar
  BAZ = qux

Testing environment.get_arguments()...
Arguments: ["test", "arg1", "arg2"]

Testing clocks...
Monotonic clock: 2963866517212250 nanoseconds
Wall clock: 1767519624 seconds, 113065000 nanoseconds

Testing random...
Random bytes (16): 57c7b7ebf82f3a6d02e9087ca3c1ee1a
Random u64: 14393571776968184680

=== All Preview 2 interfaces working! ===
```

### build_hello_component.cr

A script that creates a component programmatically using AWSM's component AST and encoder:

```bash
crystal run examples/preview2/build_hello_component.cr
```

This creates:
- `hello_component.wasm` - A WebAssembly component
- `hello_core.wasm` - The core module wrapped in the component

You can inspect the component:
```bash
./bin/awsm inspect -i examples/preview2/hello_component.wasm
```

### hello_component.wasm

A simple component binary created by `build_hello_component.cr`. This demonstrates:
- Component binary format
- Embedding a core module in a component
- Component validation

## Interface Details

### wasi:io/streams@0.2.0

```crystal
# Output stream - writing to stdout/stderr
ctx = WASI::Preview2::Context.build.inherit_stdio.build
result = ctx.stdout.write("Hello!\n".to_slice)
if result.ok?
  puts "Wrote #{result.unwrap} bytes"
end

# Input stream - reading from stdin
result = ctx.stdin.read(1024_u64)
if result.ok?
  data = result.unwrap
  puts "Read #{data.size} bytes"
end
```

### wasi:cli/environment@0.2.0

```crystal
ctx = WASI::Preview2::Context.build
  .args(["arg1", "arg2"])
  .env({"KEY" => "value"})
  .build

# Get environment variables
env_vars = ctx.environment.get_environment  # Hash(String, String)

# Get command-line arguments
args = ctx.environment.get_arguments  # Array(String)
```

### wasi:clocks/monotonic-clock@0.2.0

```crystal
# Get monotonic time (for measuring elapsed time)
time_ns = Awsm::WASI::Preview2::Interfaces::Clocks::MonotonicClock.now
resolution = Awsm::WASI::Preview2::Interfaces::Clocks::MonotonicClock.resolution
```

### wasi:clocks/wall-clock@0.2.0

```crystal
# Get wall clock time (calendar time)
datetime = Awsm::WASI::Preview2::Interfaces::Clocks::WallClock.now
puts "Seconds: #{datetime.seconds}, Nanoseconds: #{datetime.nanoseconds}"

# Convert to/from Crystal Time
time = datetime.to_time
datetime2 = Awsm::WASI::Preview2::Interfaces::Clocks::WallClock::Datetime.from_time(time)
```

### wasi:random/random@0.2.0

```crystal
# Get cryptographically secure random bytes
bytes = Awsm::WASI::Preview2::Interfaces::Random::Random.get_random_bytes(16_u64)

# Get random u64
value = Awsm::WASI::Preview2::Interfaces::Random::Random.get_random_u64

# Insecure random (faster, but not cryptographically secure)
bytes = Awsm::WASI::Preview2::Interfaces::Random::Random.get_insecure_random_bytes(16_u64)
value = Awsm::WASI::Preview2::Interfaces::Random::Random.get_insecure_random_u64
```

## Building Components

Components can be created programmatically using AWSM's API:

```crystal
require "awsm"

# Create a core module
core_module = Awsm::AST::Module.new
# ... add functions, memory, etc ...

# Encode the core module
core_bytes = Awsm::Binary::Encoder.encode(core_module)

# Create a component
component = Awsm::Component::ComponentAST::Component.new
component.core_modules << core_bytes

# Encode the component
component_bytes = Awsm::Component::Binary::Encoder.encode(component)

# Write to file
File.write("my_component.wasm", component_bytes)
```

## Differences from Preview 1

| Feature | Preview 1 | Preview 2 |
|---------|-----------|-----------|
| **Format** | Core WASM modules | WebAssembly components |
| **Imports** | `wasi_snapshot_preview1` functions | `wasi:cli/*`, `wasi:io/*` interfaces |
| **Types** | Raw function signatures | Typed WIT interfaces |
| **Memory** | iovec-based manual marshaling | Canonical ABI automatic marshaling |
| **Resources** | File descriptors (u32) | Typed resource handles |
| **Streams** | `fd_write(fd, iovs, iovs_len, nwritten)` | `output-stream.write(data) -> result<u64>` |
| **Environment** | `environ_get`, `environ_sizes_get` | `get-environment() -> list<tuple<string,string>>` |
| **Arguments** | `args_get`, `args_sizes_get` | `get-arguments() -> list<string>` |

## Further Reading

- [WASI Preview 2 Specification](https://github.com/WebAssembly/WASI/tree/main/preview2)
- [WebAssembly Component Model](https://github.com/WebAssembly/component-model/)
- [WIT Format](https://component-model.bytecodealliance.org/design/wit.html)
- [Canonical ABI](https://github.com/WebAssembly/component-model/blob/main/design/mvp/CanonicalABI.md)
