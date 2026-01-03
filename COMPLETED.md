# AWSM: Completed Work

This document tracks completed phases of the AWSM project. See PLAN.md for upcoming work.

---

## ✅ Phase 1: Core WASM Foundation (COMPLETED)

**Goal:** Parse and represent WASM binary modules

**Tasks:**
- [x] LEB128 encoding/decoding with tests
- [x] Core type system (ValueType, FuncType, etc.)
- [x] Binary reader with position tracking
- [x] Instruction opcodes (all ~200)
- [x] Module AST structure
- [x] Instruction parser
- [x] Section parsers (all 12 types)
- [x] Main module parser
- [x] Basic parse tests with real WASM bytecode

**Tests:** 39 tests passing

**Files Created:**
- `src/awsm/leb128.cr`
- `src/awsm/errors.cr`
- `src/awsm/types.cr`
- `src/awsm/binary/reader.cr`
- `src/awsm/ast/instruction.cr`
- `src/awsm/ast/module.cr`
- `src/awsm/binary/instruction_parser.cr`
- `src/awsm/binary/section_parser.cr`
- `src/awsm/binary/parser.cr`
- `examples/inspect_module.cr`

---

## ✅ Phase 2: Core Validation (COMPLETED)

**Goal:** Type-check WASM modules

**Tasks:**
- [x] Validation context with type stack
- [x] Control frame stack
- [x] Instruction type checking (all opcodes)
- [x] Unreachable code handling
- [x] Validation tests (type errors, control flow, etc.)

**Tests:** 47 tests total, all passing

**Files Created:**
- `src/awsm/validation/context.cr`
- `src/awsm/validation/validator.cr`
- `spec/awsm/validation/validator_spec.cr`

**Key Implementation Details:**
- Type stack for operand type tracking
- Control stack for block/loop/if nesting
- Polymorphic types in unreachable code regions
- Comprehensive error messages

---

## ✅ Phase 3: Core Interpreter (MT-Ready) (COMPLETED)

**Goal:** Execute basic WASM programs

**Tasks:**
- [x] Implement runtime value type
- [x] Create runtime store (MT-ready with conditional Mutex)
- [x] Implement linear memory (64KB pages, lazy growth)
- [x] Build execution stacks (operand stack, control stack)
- [x] Create execution context (executor)
- [x] Implement basic numeric instructions (i32/i64/f32/f64 ops)
- [x] Add complete control flow execution (block, loop, if, br, br_if, br_table, return)
- [x] Write end-to-end interpreter tests
- [x] Test complex programs (factorial, fibonacci with loops and conditionals)

**Files Created:**
- [x] `src/awsm/runtime/value.cr` - Tagged union value representation
- [x] `src/awsm/runtime/store.cr` - MT-safe runtime store
- [x] `src/awsm/runtime/memory.cr` - 64KB page-based memory
- [x] `src/awsm/runtime/stack.cr` - Operand and control stacks
- [x] `src/awsm/runtime/executor.cr` - Instruction executor with full control flow
- [x] `src/awsm/runtime/instance.cr` - Module instantiation (created, integration pending)
- [x] All corresponding spec files
- [x] `spec/awsm/integration_spec.cr` - End-to-end tests

**Test Coverage:** 137 tests passing (1 pending for imports)
- Value operations
- Memory operations (23 tests)
- Store operations (21 tests)
- Stack operations (22 tests)
- Executor operations (14 tests)
- Integration tests (9 tests): simple add, locals, multiple ops, comparisons, memory ops, loops, conditionals, factorial, fibonacci
- All arithmetic, comparison, and bitwise operations implemented
- Complete control flow: block, loop, if/else, br, br_if, br_table, return

**MT Design Pattern:**
```crystal
class Store
  {% if flag?(:mt) %}
    @mutex = Mutex.new

    def with_lock(&block)
      @mutex.synchronize { yield }
    end
  {% else %}
    def with_lock(&block)
      yield
    end
  {% end %}

  def get_function(idx : UInt32)
    with_lock { @functions[idx] }
  end
end
```

---

## ✅ Phase 4: Full Core Instruction Set (COMPLETED)

**Goal:** Complete all WASM 1.0 instructions

**Tasks:**
- [x] Memory instructions (all 24 load/store variants with alignment)
- [x] Table instructions (table.get, table.set)
- [x] Reference instructions (ref.null, ref.func, ref.is_null)
- [x] Parametric instructions (drop, select) - already implemented
- [x] Extended control flow (br_table, call_indirect)
- [x] Conversion instructions (wrap, extend, convert, reinterpret)
- [x] Comprehensive test suite (149 tests passing)

**Tests:** 149 tests passing, 1 pending (imports)

**Implementation Details:**
- All numeric operations: i32/i64 (arithmetic, bitwise, comparison), f32/f64 (unary, binary, comparison)
- All memory operations: i32/i64 load/store with 8/16/32-bit variants, sign/zero extension
- All type conversions: wrap, extend, trunc, convert, promote, demote, reinterpret
- Reference types: funcref, externref with null checks
- Table operations: get/set with type checking
- Indirect calls: call_indirect with runtime type verification
- Store extended with type management for call_indirect support

---

## ✅ Phase 5: Host Function Integration (COMPLETED)

**Goal:** Allow calling Crystal code from WASM (fiber-aware)

**Tasks:**
- [x] Host function signature mapping (Linker class)
- [x] Automatic fiber yielding in host calls (Crystal I/O handles automatically)
- [x] Host function registration API (Linker with helper methods)
- [x] Import resolution (ModuleInstance integration)
- [x] Test host functions with blocking I/O (11 comprehensive tests)
- [x] Verify fiber scheduler integration (demonstrated with examples)

**Tests:** 160 tests passing (11 new fiber integration tests)

**Implementation:**
- **Linker Class**: Flexible import management system
  - `define_function` - Generic function registration with blocks
  - `define_func_i32_i32`, `define_func_i32_i32__i32`, etc. - Convenience methods
  - `define_table`, `define_memory`, `define_global` - Full import support
  - `instantiate` - Create module instances with imports
- **ModuleInstance**: Updated for Linker integration
  - Type instantiation in Store
  - Proper import resolution for all import kinds
  - Type-safe validation with helpful errors
- **Fiber Integration**: Transparent yielding without special handling
  - Crystal I/O automatically yields (File, HTTP, etc.)
  - Concurrent WASM→host calls work correctly
  - Stateful operations maintain correctness across yields
  - Demonstrated with realistic examples

**Example API:**
```crystal
# Create linker and register host functions
linker = Awsm::Runtime::Linker.new

# Simple convenience method
linker.define_func_i32_i32("env", "double") do |x|
  x * 2  # Crystal code called from WASM!
end

# Host function with I/O (automatically fiber-aware)
linker.define_func__i32("env", "read_file") do
  File.read("data.txt").to_i32  # Yields fiber if I/O would block
end

# Instantiate module with imports
store = Awsm::Runtime::Store.new
instance = linker.instantiate(store, parsed_module)

# Call exported functions
results = instance.call("main", args)
```

**Key Achievement**: Host functions can use Crystal's entire standard library
(File I/O, HTTP, etc.) without any special runtime support. Fiber yielding
happens transparently, enabling truly concurrent WASM execution.

---

## ✅ Phase 6: Component Model Foundation (COMPLETED)

**Goal:** Basic Component Model infrastructure

**Tasks:**
- [x] WIT lexer (tokenization for WebAssembly Interface Types)
- [x] WIT parser (parsing WIT syntax into AST)
- [x] WIT printer (WIT text generation from AST)
- [x] WIT AST structures (Document, Interface, World, Type definitions)
- [x] Type definitions (resources, variants, records, enums, flags)
- [x] Function and parameter definitions
- [x] Package declarations with versioning
- [x] Component binary format parser (all 13 sections)
- [x] Instance representation
- [x] Component validation
- [x] Component tests

**Tests:** 339 tests passing (65 component tests: 26 lexer + 19 parser + 19 printer + 1 binary parser per section)

**Implementation Details:**
- **WIT Lexer**: Full tokenization support for WIT syntax
  - Keywords: interface, world, type, record, variant, enum, flags, resource, func, use, import, export, package
  - Built-in types: bool, u8-u64, s8-s64, f32, f64, char, string, list, option, result, tuple
  - Symbols: colon, semicolon, comma, equals, arrow, braces, parens, angles
  - Identifiers: kebab-case with optional % escaping
  - Comments: doc comments (///) and regular comments
  - Version strings: numeric with dots (e.g., 0.1.0)

- **WIT Parser**: Recursive descent parser for complete WIT grammar
  - Package declarations: namespace:name@version
  - Interface definitions with types and functions
  - World definitions with imports and exports
  - Type definitions: primitives, lists, options, results, tuples, type references
  - Record types with fields
  - Variant types with optional associated types
  - Enum types (simple case lists)
  - Flags types (bitfield representations)
  - Resource types with methods
  - Function signatures with parameters and results
  - Doc comment preservation

- **WIT AST**: Complete AST representation
  - Document (package + top-level items)
  - Interfaces, Worlds, Type definitions
  - All WIT type constructs represented
  - Position tracking for error messages

**Files Created:**
- `src/awsm/component/wit/token.cr` - Token types and structures
- `src/awsm/component/wit/lexer.cr` - WIT lexer implementation
- `src/awsm/component/wit/ast.cr` - WIT AST structures
- `src/awsm/component/wit/parser.cr` - WIT parser implementation
- `src/awsm/component/wit/printer.cr` - WIT text generator (AST → WIT)
- `src/awsm/component/wit.cr` - Module entry point
- `src/awsm/component/binary/parser.cr` - Component binary parser (13 sections)
- `src/awsm/component/binary/reader.cr` - Component binary reader
- `src/awsm/component/binary/type_decoder.cr` - Component type decoder
- `src/awsm/component/component_ast.cr` - Component AST structures
- `src/awsm/component/validator.cr` - Component validation
- `src/awsm/cli.cr` - CLI tool for AWSM
- `spec/awsm/component/wit/lexer_spec.cr` - 26 lexer tests
- `spec/awsm/component/wit/parser_spec.cr` - 19 parser tests
- `spec/awsm/component/wit/printer_spec.cr` - 19 printer tests
- `spec/awsm/component/binary/*_spec.cr` - Binary parser tests for all sections
- `spec/awsm/component/validator_spec.cr` - 18 validation tests
- `spec/awsm/cli_spec.cr` - 20 CLI tests

---

## ✅ Phase 7: Canonical ABI (COMPLETED)

**Goal:** Type mapping between WASM and host

**Tasks:**
- [x] Size calculations for all component types
- [x] Alignment calculations for all component types
- [x] Record layout with padding
- [x] Variant layout with discriminants
- [x] Tuple layout
- [x] Flags packing (1/2/4/8 bytes)
- [x] Enum discriminant sizing
- [x] Option layout
- [x] Result layout
- [x] Resource handle representation
- [x] Canonical ABI tests

**Tests:** 359 tests passing (18 new Canonical ABI tests)

**Implementation Details:**
- **Size Calculation**: Computes size in bytes for all component types
  - Primitives: bool(1), u8-u64, s8-s64, f32(4), f64(8), char(4), string(8)
  - Constructed types: records, variants, tuples with proper padding
  - Flags: optimized packing (1/2/4/N*4 bytes based on flag count)
  - Options: discriminant + payload
  - Results: discriminant + max(ok_size, err_size)
  - Resources: handle (4 bytes)

- **Alignment Calculation**: Computes alignment requirements
  - Primitives: natural alignment (1/2/4/8)
  - Records: max of field alignments
  - Variants: max of discriminant and case alignments
  - Tuples: max of element alignments
  - Proper padding between fields

**Files Created:**
- `src/awsm/component/canonical_abi.cr` - Size and alignment calculations
- `spec/awsm/component/canonical_abi_spec.cr` - 18 comprehensive tests

---

## ✅ Phase 7.5: CLI Tool (COMPLETED)

**Goal:** Command-line interface for AWSM tools

**Tasks:**
- [x] CLI framework with OptionParser
- [x] parse-wit command (parse and format WIT files)
- [x] parse-component command (parse component binaries)
- [x] validate command (validate components)
- [x] inspect command (detailed component inspection)
- [x] version and help commands
- [x] Testable design (return exit codes)
- [x] Comprehensive CLI tests
- [x] Build system integration

**Tests:** 359 tests passing (20 CLI tests)

**Implementation Details:**
- **CLI Commands**:
  - `parse-wit -i file.wit [-o output.wit]` - Parse and optionally format WIT files
  - `parse-component -i file.wasm` - Parse component binary and show structure
  - `validate -i file.wasm` - Validate component binary
  - `inspect -i file.wasm` - Detailed component inspection with validation
  - `version` - Show version information
  - `help` - Show help message

- **Design**: Returns exit codes instead of calling `exit()` for testability
  - Uses `EarlyExit` exception for option parser callbacks
  - All commands fully testable without spawning processes

**Files Created:**
- `src/awsm/cli.cr` - CLI implementation
- `src/cli_main.cr` - Executable entry point
- `bin/awsm` - Development executable
- `spec/awsm/cli_spec.cr` - 20 comprehensive CLI tests
- Updated `shard.yml` with executable target

**Usage:**
```bash
./bin/awsm --help
./bin/awsm parse-wit -i interface.wit -o formatted.wit
./bin/awsm validate -i component.wasm
./bin/awsm inspect -i component.wasm
```

---

## ✅ Phase 8: Component Linking (COMPLETED)

**Goal:** Connect components together

**Tasks:**
- [x] Component instance creation
- [x] Import/export resolution
- [x] Resource type matching
- [x] Instance linking
- [x] Composition tests

**Tests:** 371 tests passing (12 new component linking tests)

**Implementation Details:**
- **ComponentInstance**: Runtime representation of instantiated components
  - Separate index spaces for all component item types (core modules, core instances, components, instances, functions, values, types)
  - Export management with type information
  - Methods for adding and retrieving items from each index space

- **ComponentLinker**: Import/export resolution and instantiation
  - Define imports by name with kind and value
  - Get registered imports
  - Instantiate components with full import resolution
  - Recursive instantiation for nested components
  - Type instantiation, import resolution, component/instance instantiation, and export processing

**Files Created:**
- `src/awsm/component/instance.cr` - Component instance representation
- `src/awsm/component/linker.cr` - Component linking implementation
- `spec/awsm/component/linker_spec.cr` - 12 comprehensive linking tests

---

## ✅ Phase 9: WASI Core Interfaces (Preview2) (COMPLETED)

**Goal:** Essential WASI functionality with fiber-aware I/O

**Tasks:**
- [x] wasi:io/streams (fiber-aware read/write)
- [x] wasi:filesystem/types
- [x] wasi:filesystem/preopens
- [x] wasi:cli/environment
- [x] wasi:cli/exit
- [x] wasi:cli/stdin, stdout, stderr
- [x] WASI integration tests

**Tests:** 418 tests passing (47 new WASI tests: 10 resource table + 10 I/O + 8 CLI + 6 context + 13 filesystem)

**Implementation Details:**
- **WASI Types**: Core types and Result type for error handling
  - `Errno` enum with all WASI error codes
  - `StreamError` enum for I/O errors
  - `Result(T, E)` struct similar to Rust's Result type
  - Type aliases for file descriptors, sizes, timestamps

- **Resource Table**: MT-safe resource handle management
  - Generic `ResourceTable(T)` for managing any resource type
  - Conditional mutex for MT support
  - Handle allocation, retrieval, removal
  - Used for streams, file descriptors, etc.

- **I/O Streams**: Fiber-aware input/output streams
  - `InputStream`: read, blocking_read, skip operations
  - `OutputStream`: write, blocking_write, flush operations
  - All operations work with Crystal's fiber scheduler automatically
  - Error handling with Result types

- **CLI Interfaces**:
  - `Environment`: Environment variable and argument management
  - `StandardStreams`: stdin, stdout, stderr management with resource tables
  - `Exit`: Process exit functionality

- **Filesystem**:
  - `FileDescriptor`: File and directory operations
  - File types (regular, directory, symlink, device, socket)
  - File descriptors with open/read/write/stat/readdir operations
  - Preopened directories for sandboxing
  - File metadata with FileStat structure
  - Directory entry listing

- **WASI Context**: Main WASI context providing all functionality
  - Environment and CLI support
  - Stream I/O operations
  - Filesystem operations (open, read, write, stat, readdir, close)
  - Preopen management
  - All operations return Result types for proper error handling

**Files Created:**
- `src/awsm/wasi/types.cr` - Core WASI types and Result type
- `src/awsm/wasi/resource_table.cr` - MT-safe resource management
- `src/awsm/wasi/io.cr` - Fiber-aware I/O streams
- `src/awsm/wasi/cli.cr` - CLI environment interfaces
- `src/awsm/wasi/filesystem.cr` - Filesystem types and operations
- `src/awsm/wasi.cr` - Main WASI context
- `spec/awsm/wasi/resource_table_spec.cr` - 10 resource table tests
- `spec/awsm/wasi/io_spec.cr` - 10 I/O stream tests
- `spec/awsm/wasi/cli_spec.cr` - 8 CLI tests
- `spec/awsm/wasi/context_spec.cr` - 6 WASI context tests
- `spec/awsm/wasi/filesystem_spec.cr` - 13 filesystem tests

**Key Features:**
- ✅ Automatic fiber yielding during I/O (Crystal standard library integration)
- ✅ Result types for consistent error handling
- ✅ MT-ready design with conditional compilation
- ✅ WASI Preview 2 interfaces
- ✅ Full filesystem support with preopens for sandboxing

---

## ✅ Phase 10.5: CLI Run Command (COMPLETED)

**Goal:** Execute WASM files directly from CLI

**Tasks:**
- [x] Add 'run' command to CLI
- [x] Integrate with core interpreter for module execution
- [x] Integrate with WASI for component execution
- [x] Support command-line arguments
- [x] Support environment variable passing
- [x] Support stdin/stdout/stderr redirection
- [x] Handle exit codes properly
- [x] Add tests for run command

**Tests:** 427 tests passing (9 new CLI run command tests)

**Implementation Details:**
- **CLI Run Command**: Execute WebAssembly modules from command line
  - Parses and validates WASM files
  - Creates WASI context with args, env, and preopens
  - Sets up WASI imports (proc_exit, fd_write, args_sizes_get, environ_sizes_get)
  - Instantiates modules with runtime and linker
  - Calls _start or main export
  - Returns proper exit codes

- **Command-line Options**:
  - `-i, --input FILE` - Specify WASM file to execute
  - `--env KEY=VALUE` - Set environment variables (can be repeated)
  - `--dir PATH` - Preopen directories for filesystem access (can be repeated)
  - `-v, --verbose` - Verbose execution output
  - Arguments after the command are passed to the WASM module

- **Error Handling**:
  - WASI exit exceptions caught and converted to exit codes
  - Missing exports handled gracefully
  - Invalid WASM files rejected with clear error messages
  - File not found errors
  - Invalid magic number detection

- **Exit Code Handling**:
  - proc_exit calls from WASM raise ExitException
  - ExitException caught by CLI and returned as exit code
  - main function returns used as exit code if present
  - 0 for successful execution, 1 for errors

**Files Modified:**
- `src/awsm/cli.cr` - Added run command and WASI integration
- `src/awsm/wasi/cli.cr` - Added ExitException for controlled exits
- `src/awsm/runtime/instance.cr` - Changed export not found to use KeyError
- `spec/awsm/cli_spec.cr` - 9 comprehensive tests for run command

**Usage Examples:**
```bash
# Run a WASM module
awsm run -i program.wasm

# Pass arguments to the WASM program
awsm run -i program.wasm arg1 arg2 arg3

# Set environment variables
awsm run -i program.wasm --env FOO=bar --env BAZ=qux

# Preopen directories for filesystem access
awsm run -i program.wasm --dir /tmp --dir /home/user/data

# Combine options with verbose output
awsm run -i program.wasm --env PATH=/usr/bin --dir /tmp arg1 arg2 -v
```

**Key Features:**
- ✅ Full WASM module execution
- ✅ WASI context integration
- ✅ Command-line argument passing
- ✅ Environment variable support
- ✅ Preopened directory support
- ✅ Proper exit code handling
- ✅ Error reporting with stack traces in verbose mode

---

## Summary

**Total Tests:** 427 passing
**Phases Completed:** 1, 2, 3, 4, 5, 6, 7, 7.5, 8, 9, 10.5

**Key Achievements:**
- ✅ Full WASM 1.0 runtime with all instructions
- ✅ Fiber-aware host function integration
- ✅ Complete Component Model parsing and validation
- ✅ Component linking and instantiation
- ✅ WIT parser, printer, and AST
- ✅ Canonical ABI size/alignment calculations
- ✅ CLI tool for component inspection, validation, and execution
- ✅ WASI Preview 2 core interfaces (I/O, filesystem, CLI)
- ✅ Direct WASM module execution from CLI
- ✅ MT-ready design throughout
- ✅ 427 tests with comprehensive coverage
