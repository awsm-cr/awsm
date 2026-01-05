# awsm

A pretty awsm wasm runner, if I do say so myself.

## Installation

1. Add the dependency to your `shard.yml`:

   ```yaml
   dependencies:
     awsm:
       github: qard/awsm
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
  config.preopen("/app/data", "/host/path/to/data")  # guest_path, host_path

  # Use custom VFS (Virtual File System)
  config.vfs(VFS.memory)  # Isolated in-memory filesystem

  # Use custom VSock (Virtual Socket provider)
  config.vsock(VSock.memory)  # Isolated networking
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

### As a WebAssembly Compiler / Toolchain

AWSM includes a command-line tool for working with WebAssembly files:

#### Running WebAssembly Programs

```bash
# Run a WASM module (auto-detects core module or component)
awsm run -i program.wasm

# Pass arguments to the program
awsm run -i program.wasm arg1 arg2 arg3

# Set environment variables
awsm run -i program.wasm --env DEBUG=1 --env PATH=/usr/bin

# Preopen directories for filesystem access
awsm run -i program.wasm --dir /tmp --dir /app/data

# Verbose output for debugging
awsm run -i program.wasm -v
```

#### Converting Between Binary and Text Formats

```bash
# Disassemble: Convert WASM binary to WAT text format
awsm disassemble -i module.wasm -o module.wat

# Assemble: Convert WAT text to WASM binary
awsm assemble -i module.wat -o module.wasm
```

#### Validating and Inspecting Modules

```bash
# Parse and re-encode a module (validates round-trip)
awsm compile -i module.wasm -o module_copy.wasm

# Inspect a component's structure
awsm inspect -i component.wasm

# Validate a component
awsm validate -i component.wasm
```

#### Working with Components

```bash
# Wrap a core WASM module in a component
awsm component-new -i module.wasm -o component.wasm

# Parse a component binary
awsm parse-component -i component.wasm

# Parse a WIT (WebAssembly Interface Types) file
awsm parse-wit -i interface.wit -o formatted.wit
```

#### Controlling Log Output

AWSM uses Crystal's `Log` framework. Control output verbosity:

```bash
# Show only errors
LOG_LEVEL=ERROR awsm run -i program.wasm

# Show info and errors (default)
LOG_LEVEL=INFO awsm run -i program.wasm

# Show debug output (equivalent to -v flag)
LOG_LEVEL=DEBUG awsm run -i program.wasm
```

## Development

### Prerequisites

- Crystal 1.18.2 or later
- Shards (Crystal's dependency manager)

### Building

Build the AWSM CLI tool:

```bash
# Install dependencies
shards install

# Build the binary
shards build

# The binary will be in ./bin/awsm
./bin/awsm --version
```

For development builds with faster compilation:

```bash
# Build without optimizations (faster compilation)
crystal build src/cli_main.cr -o bin/awsm

# Build with release optimizations
crystal build --release src/cli_main.cr -o bin/awsm
```

### Testing

Run the full test suite:

```bash
# Run all specs
crystal spec

# Run with verbose output
crystal spec --verbose

# Run a specific spec file
crystal spec spec/binary/parser_spec.cr

# Run specs matching a pattern
crystal spec spec/runtime/
```

### Code Quality

Format code according to Crystal style guidelines:

```bash
# Check formatting (doesn't modify files)
crystal tool format --check

# Auto-format all files
crystal tool format
```

### Project Structure

```
src/
├── awsm/
│   ├── ast/              # WebAssembly AST (Abstract Syntax Tree)
│   ├── binary/           # Binary (WASM) format parsing and encoding
│   ├── text/             # Text (WAT) format parsing and printing
│   ├── runtime/          # WebAssembly runtime (interpreter)
│   ├── validation/       # Module validation
│   ├── wasi/             # WASI (WebAssembly System Interface) implementation
│   │   ├── preview1/     # WASI Preview 1 (snapshot_preview1)
│   │   ├── preview2/     # WASI Preview 2 (Component Model interfaces)
│   │   └── common/       # Shared WASI utilities
│   ├── component/        # WebAssembly Component Model
│   │   ├── wit/          # WIT (WebAssembly Interface Types) parser
│   │   └── binary/       # Component binary format
│   ├── engine.cr         # High-level Engine API
│   └── cli.cr            # Command-line interface
├── awsm.cr               # Main library entry point
└── cli_main.cr           # CLI binary entry point

spec/                      # Test suite
```

### Contributing Workflow

1. **Fork and clone** the repository
2. **Create a feature branch**: `git checkout -b my-new-feature`
3. **Make changes** and add tests
4. **Run tests**: `crystal spec`
5. **Format code**: `crystal tool format`
6. **Commit changes**: `git commit -am 'Add some feature'`
7. **Push to branch**: `git push origin my-new-feature`
8. **Create a Pull Request**

### Running Examples

The project includes example WASM files for testing:

```bash
# Run a simple example
awsm run -i examples/hello.wasm

# Run with WASI filesystem access
awsm run -i examples/cat.wasm --dir /tmp file.txt
```

### Debugging

Enable verbose logging to debug issues:

```bash
# Set log level to debug
LOG_LEVEL=DEBUG awsm run -i program.wasm

# Or use the -v flag
awsm run -i program.wasm -v
```

For development debugging, you can add `pp` (pretty print) statements in the code:

```crystal
pp module_ast  # Pretty-print the AST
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

View documentation for the codebase structure at:
https://crystal-lang.org/reference/1.18/syntax_and_semantics/documenting_code.html

## Contributing

1. Fork it (<https://github.com/qard/awsm/fork>)
2. Create your feature branch (`git checkout -b my-new-feature`)
3. Commit your changes (`git commit -am 'Add some feature'`)
4. Push to the branch (`git push origin my-new-feature`)
5. Create a new Pull Request

## Contributors

- [Stephen Belanger](https://github.com/qard) - creator and maintainer
