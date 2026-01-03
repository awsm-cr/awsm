# AWSM Run Command Examples

This directory contains examples demonstrating the `awsm run` command, which executes WebAssembly modules directly from the command line.

## Prerequisites

Build the AWSM CLI:
```bash
crystal build src/cli_main.cr -o bin/awsm
```

Or use during development:
```bash
crystal run src/cli_main.cr -- run [options]
```

## Basic Examples

### 1. Hello World

A simple module that writes "Hello, World!" to stdout and exits successfully:

```bash
./bin/awsm run -i examples/hello.wasm
# Output: Hello, World!
echo $?  # Should print: 0
```

With verbose output to see the execution details:
```bash
./bin/awsm run -i examples/hello.wasm -v
# Shows: parsing, instantiation, and execution steps
# Plus: Hello, World!
```

This example demonstrates:
- Writing to stdout using WASI `fd_write`
- Proper iovec structure usage
- Memory data segments
- Exiting with `proc_exit`

### 2. Exit Codes

Demonstrates custom exit codes:

```bash
./bin/awsm run -i examples/exit_code.wasm
echo $?  # Should print: 42
```

This module returns exit code 42, which is captured and returned by the CLI.

### 3. Simple Math (Existing Example)

The simple_add.wasm module exports a function that adds two numbers:

```bash
./bin/awsm run -i examples/simple_add.wasm
```

### 4. Factorial (Existing Example)

The factorial.wasm module computes factorials:

```bash
./bin/awsm run -i examples/factorial.wasm
```

## Advanced Usage

### Passing Arguments

Arguments after the input file are passed to the WASM module:

```bash
./bin/awsm run -i examples/hello.wasm arg1 arg2 arg3
```

*Note: The WASI implementation currently has minimal argument handling. Full argument passing will be implemented in Phase 10 (Extended WASI Interfaces).*

### Setting Environment Variables

Use `--env` to set environment variables for the WASM module:

```bash
./bin/awsm run -i examples/hello.wasm --env FOO=bar --env BAZ=qux
```

You can set multiple environment variables by repeating the `--env` flag.

### Preopening Directories

Use `--dir` to grant the WASM module access to specific directories:

```bash
./bin/awsm run -i examples/hello.wasm --dir /tmp --dir /home/user/data
```

This implements WASI's security model where modules only have access to explicitly granted directories.

### Combining Options

All options can be combined:

```bash
./bin/awsm run -i examples/hello.wasm \
  --env PATH=/usr/bin \
  --env HOME=/home/user \
  --dir /tmp \
  --dir /home/user \
  arg1 arg2 arg3 \
  -v
```

## Testing Exit Codes

You can verify that exit codes are properly handled:

```bash
# Success (exit code 0)
./bin/awsm run -i examples/hello.wasm
echo "Exit code: $?"

# Custom exit code (42)
./bin/awsm run -i examples/exit_code.wasm
echo "Exit code: $?"

# Error case (no exports)
./bin/awsm run -i examples/simple_add.wasm
echo "Exit code: $?"  # Should be 1 (error)
```

## WASI Support

The current implementation includes **fully functional** WASI Preview 1 support for essential functions:

### I/O Functions
- ✅ `fd_write(fd, iovs, iovs_len, nwritten) -> errno` - Write to file descriptors
  - Reads iovec structures from WASM memory
  - Supports writing to stdout (fd=1) and stderr (fd=2)
  - Writes the total bytes written back to memory
  - Properly handles multiple iovecs in a single call

### Process Functions
- ✅ `proc_exit(code) -> !` - Exit with code (raises ExitException)

### Argument Functions
- ✅ `args_sizes_get(argc_ptr, argv_buf_size_ptr) -> errno` - Get argument count and buffer size
  - Writes actual argument count to memory
  - Calculates and writes total buffer size needed
- ✅ `args_get(argv_ptr, argv_buf_ptr) -> errno` - Get arguments
  - Writes array of pointers to arguments
  - Writes null-terminated argument strings to buffer

### Environment Functions
- ✅ `environ_sizes_get(environc_ptr, environ_buf_size_ptr) -> errno` - Get env var count and buffer size
  - Writes actual environment variable count to memory
  - Calculates and writes total buffer size needed
- ✅ `environ_get(environ_ptr, environ_buf_ptr) -> errno` - Get environment variables
  - Writes array of pointers to KEY=VALUE strings
  - Writes null-terminated environment strings to buffer

All functions properly read/write to WASM linear memory and return correct WASI errno values.

Additional WASI interfaces (stdin, file operations, clocks, networking) will be added in Phase 10 (Extended WASI Interfaces).

## Creating Your Own Examples

### WAT Format

Write WebAssembly in text format (WAT):

```wat
(module
  (import "wasi_snapshot_preview1" "proc_exit" (func $proc_exit (param i32)))

  (func (export "_start")
    i32.const 0
    call $proc_exit
  )
)
```

### Compile to WASM

Use wat2wasm from WABT:

```bash
wat2wasm my_module.wat -o my_module.wasm
```

### Run with AWSM

```bash
./bin/awsm run -i my_module.wasm
```

## Entry Points

AWSM looks for these exports in order:

1. **`_start`** - WASI entry point (function with no parameters, no return)
2. **`main`** - Alternative entry point (function returning i32 as exit code)

If neither is found, the run command will exit with an error.

## Example Source Code

The WAT source code for the examples is included:

- `hello.wat` - Simple hello world
- `exit_code.wat` - Demonstrates exit codes
- `simple_add.wat` - Math operations (existing)
- `factorial.wat` - Recursive factorial (existing)

## Troubleshooting

### "No _start or main export found"

Your WASM module must export either `_start` or `main`:

```wat
(func (export "_start")
  ;; your code
)
```

### "Invalid WASM magic number"

Make sure you're running a compiled `.wasm` file, not a `.wat` text file.

### "Export not found"

If you see this error, check that your function is properly exported in the WAT file.

## Next Steps

Try modifying the examples or creating your own WASM modules! The run command provides a complete environment for executing WebAssembly with WASI support.

For more advanced examples, see the other files in this directory that demonstrate:
- Fiber-aware execution (`fiber_demo.cr`)
- Direct runtime usage (`run_factorial.cr`, `run_simple_add.cr`)
- Module inspection (`inspect_module.cr`)
