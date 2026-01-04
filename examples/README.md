# AWSM Examples

This directory contains example WebAssembly modules and components demonstrating various features of AWSM.

## Directory Structure

- **preview1/** - WASI Preview 1 examples (core modules with `wasi_snapshot_preview1` imports)
- **preview2/** - WASI Preview 2 examples (components with typed WIT interfaces)

## WASI Preview 1 Examples

Located in `preview1/`, these are traditional WebAssembly core modules using the WASI Preview 1 API.

### Running Preview 1 Examples

```bash
# Run a simple hello world
awsm run -i examples/preview1/hello.wasm

# Run with command-line arguments
awsm run -i examples/preview1/args_demo.wasm arg1 arg2 arg3

# Run with environment variables
awsm run -i examples/preview1/hello.wasm --env FOO=bar --env BAZ=qux

# Run with specific exit code
awsm run -i examples/preview1/exit_code.wasm
echo $?  # Should print 42
```

### Available Preview 1 Examples

- **hello.wasm** - Simple "Hello, World!" using fd_write
- **args_demo.wasm** - Demonstrates command-line argument access
- **exit_code.wasm** - Demonstrates proc_exit with custom exit code
- **factorial.wasm** - Computes factorial (demonstrates basic arithmetic)
- **simple_add.wasm** - Simple addition function
- **string_length.wasm** - String length calculation

### Compiling Your Own WAT Files

```bash
# Assemble WAT to WASM
awsm assemble -i examples/preview1/hello.wat -o hello.wasm

# Disassemble WASM to WAT
awsm disassemble -i examples/preview1/hello.wasm -o hello.wat

# Compile (parse and re-encode, validates roundtrip)
awsm compile -i examples/preview1/hello.wasm -o hello_copy.wasm
```

## WASI Preview 2 Examples

Located in `preview2/`, these are WebAssembly components using the Component Model with typed WIT interfaces.

### Component Model Features

Preview 2 components use:
- **Typed interfaces** - WIT (WebAssembly Interface Types) for type-safe imports/exports
- **Resources** - First-class resource handles with lifecycle management
- **Canonical ABI** - Standardized lifting/lowering between core WASM and component types
- **Composition** - Components can import and export typed interfaces

### Running Preview 2 Examples

```bash
# Run a Preview 2 component (writes to stdout!)
awsm run -i examples/preview2/hello_component.wasm

# Run with verbose output to see component execution details
awsm run -i examples/preview2/hello_component.wasm -v

# Test all Preview 2 interfaces (stdout, stderr, environment, clocks, random)
crystal run examples/preview2/test_stdout.cr

# Build a component programmatically
crystal run examples/preview2/build_hello_component.cr

# Inspect the generated component
awsm inspect -i examples/preview2/hello_component.wasm
```

### Available Preview 2 Examples

✅ **Working Examples:**
- **test_stdout.cr** - Comprehensive test of all WASI Preview 2 interfaces
  - Demonstrates stdout/stderr writing
  - Shows environment and argument access
  - Tests clock and random number interfaces
- **build_hello_component.cr** - Creates a component programmatically
  - Shows how to use the component AST and encoder
  - Generates `hello_component.wasm` and `hello_core.wasm`
- **hello_component.wasm** - A minimal valid component binary
  - Can be parsed, validated, and inspected
  - Contains embedded core module with memory and data

**See `preview2/README.md` and `preview2/DEMO.md` for detailed documentation.**

### Preview 2 Status

✅ **Fully Implemented:**
- All WASI Preview 2 interfaces (streams, environment, clocks, random)
- Component parsing, validation, and encoding
- Canonical ABI lift/lower operations
- Resource table management
- **Component execution with stdout/stderr writing**
- Core module extraction and instantiation from components

🚧 **Future Enhancements:**
- Direct Preview 2 interface binding via Canonical ABI adapters
- Component-to-component linking
- Resource handle management across component boundaries

## Building Components

```bash
# Wrap a core module in a component shell
awsm component-new -i examples/preview1/hello.wasm -o examples/preview2/hello_component.wasm

# Inspect component structure
awsm inspect -i examples/preview2/hello_component.wasm

# Validate component
awsm validate -i examples/preview2/hello_component.wasm

# Parse and display component
awsm parse-component -i examples/preview2/hello_component.wasm
```

## Development Workflow

### 1. Write WAT (WebAssembly Text Format)

```wat
(module
  (import "wasi_snapshot_preview1" "fd_write"
    (func $fd_write (param i32 i32 i32 i32) (result i32)))

  (memory (export "memory") 1)
  (data (i32.const 0) "Hello, World!\n")

  (func (export "_start")
    ;; Write to stdout (fd=1)
    ;; ... implementation ...
  )
)
```

### 2. Assemble to WASM

```bash
awsm assemble -i hello.wat -o hello.wasm
```

### 3. Run and Test

```bash
awsm run -i hello.wasm
```

### 4. Validate Roundtrip

```bash
# Ensure encoding/decoding is lossless
awsm compile -i hello.wasm -o hello_copy.wasm
diff hello.wasm hello_copy.wasm  # Should be identical
```

## Testing

All examples are tested as part of the AWSM test suite:

```bash
# Run all tests
crystal spec

# Run just CLI tests (includes example execution)
crystal spec spec/awsm/cli_spec.cr
```

## Further Reading

- [WebAssembly Core Specification](https://webassembly.github.io/spec/core/)
- [WASI Preview 1](https://github.com/WebAssembly/WASI/blob/main/legacy/preview1/docs.md)
- [WASI Preview 2 (Component Model)](https://github.com/WebAssembly/component-model/)
- [WIT Format](https://component-model.bytecodealliance.org/design/wit.html)
