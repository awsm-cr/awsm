# AWSM: WebAssembly Runtime for Crystal

## Project Goal

Build a WebAssembly runtime interpreter in Crystal that:
- Works seamlessly with Crystal's fiber scheduler (wasmer and similar solutions don't)
- Supports function import/export with fiber-aware blocking
- Implements WASI Component Model (preview2) with fiber-safe I/O
- Is multi-threading ready (-Dmt) from the start
- Starts with interpreter (LLVM JIT is future work, out of scope)

## Architecture

### Module Structure

```
src/awsm/
├── errors.cr              # Exception hierarchy
├── leb128.cr              # LEB128 encoding/decoding
├── types.cr               # Core WASM types
├── binary/                # Binary format parsing
│   ├── reader.cr          # Binary reader with position tracking
│   ├── instruction_parser.cr
│   ├── section_parser.cr
│   └── parser.cr          # Main module parser
├── ast/                   # Abstract syntax tree
│   ├── instruction.cr     # All WASM opcodes (~200)
│   └── module.cr          # Module structure
├── validation/            # Type validation
│   ├── context.cr         # Validation context with type/control stacks
│   └── validator.cr       # Instruction type checker
├── runtime/               # Execution engine
│   ├── value.cr           # Runtime value representation
│   ├── store.cr           # Runtime store (MT-ready)
│   ├── memory.cr          # Linear memory (64KB pages)
│   ├── stack.cr           # Operand and control stacks
│   ├── context.cr         # Execution context
│   ├── interpreter.cr     # Main interpreter loop
│   └── executor.cr        # Instruction executors
├── host/                  # Host integration
│   ├── function.cr        # Host function interface
│   └── imports.cr         # Import resolution
├── component/             # Component Model support
│   ├── wit/               # WIT parser
│   ├── canonical.cr       # Canonical ABI
│   └── linker.cr          # Component linking
└── wasi/                  # WASI implementation
    ├── preview2/          # Component Model WASI
    ├── io.cr              # I/O interfaces
    ├── filesystem.cr      # Filesystem interfaces
    ├── network.cr         # Network interfaces
    └── clocks.cr          # Clock interfaces
```

## Key Design Decisions

### 1. Fiber Integration

Crystal's fiber system handles concurrency transparently. Key insight: **Crystal I/O already yields to the scheduler**. This means:

- Host functions can use normal Crystal I/O without special handling
- Fiber yielding happens automatically during blocking operations
- No need to manually yield in most cases
- WASM execution appears to block while Crystal fibers handle concurrency

**Pattern:**
```crystal
# Host function - just use normal Crystal I/O
def host_read(fd : Int32, buffer : Bytes) : Int32
  # This automatically yields the fiber if it would block
  File.new(fd).read(buffer)
end
```

### 2. Multi-Threading Ready

Use conditional compilation for MT support:

```crystal
{% if flag?(:mt) %}
  @mutex = Mutex.new

  def thread_safe_access
    @mutex.synchronize do
      # critical section
    end
  end
{% else %}
  def thread_safe_access
    # no locking needed in single-threaded mode
  end
{% end %}
```

### 3. WASI Component Model (Preview2)

Using the newer Component Model instead of preview1:

- **WIT (WebAssembly Interface Types)** for interface definitions
- **Canonical ABI** for type mapping
- **Interfaces not just functions** - richer composition model
- **Resource types** for managing host objects
- More complex but future-proof

### 4. Value Representation

Union-based tagged value type for efficiency:

```crystal
struct Value
  enum Kind : UInt8
    I32; I64; F32; F64; FuncRef; ExternRef
  end

  @[Flags]
  private union Data
    i32 : Int32
    i64 : Int64
    f32 : Float32
    f64 : Float64
    func_ref : UInt32?
    extern_ref : UInt32?
  end

  getter kind : Kind
  @data : Data
end
```

## Implementation Phases

### ✅ Phase 1: Core WASM Foundation (COMPLETED)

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

### ✅ Phase 2: Core Validation (COMPLETED)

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

### ✅ Phase 3: Core Interpreter (MT-Ready) (COMPLETE)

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

### ✅ Phase 4: Full Core Instruction Set (COMPLETED)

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

### ✅ Phase 5: Host Function Integration (COMPLETED)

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

### Phase 6: Component Model Foundation (IN PROGRESS)

**Goal:** Basic Component Model infrastructure

**Tasks:**
- [x] WIT lexer (tokenization for WebAssembly Interface Types)
- [x] WIT parser (parsing WIT syntax into AST)
- [x] WIT AST structures (Document, Interface, World, Type definitions)
- [x] Type definitions (resources, variants, records, enums, flags)
- [x] Function and parameter definitions
- [x] Package declarations with versioning
- [ ] Component binary format parser
- [ ] Instance representation
- [ ] Component validation
- [ ] Basic component tests

**Tests:** 216 tests passing (45 new WIT tests: 26 lexer + 19 parser)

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
- `src/awsm/component/wit.cr` - Module entry point
- `spec/awsm/component/wit/lexer_spec.cr` - 26 lexer tests
- `spec/awsm/component/wit/parser_spec.cr` - 19 parser tests

### Phase 7: Canonical ABI

**Goal:** Type mapping between WASM and host

**Tasks:**
- [ ] Lifting (WASM values → Crystal values)
- [ ] Lowering (Crystal values → WASM values)
- [ ] String handling (UTF-8, UTF-16)
- [ ] List/array mapping
- [ ] Record/struct mapping
- [ ] Variant/enum mapping
- [ ] Resource handle management
- [ ] Canonical ABI tests

### Phase 8: Component Linking

**Goal:** Connect components together

**Tasks:**
- [ ] Component instance creation
- [ ] Import/export resolution
- [ ] Resource type matching
- [ ] Instance linking
- [ ] Composition tests

### Phase 9: WASI Core Interfaces (Preview2)

**Goal:** Essential WASI functionality

**Tasks:**
- [ ] wasi:io/streams (fiber-aware read/write)
- [ ] wasi:filesystem/types
- [ ] wasi:filesystem/preopens
- [ ] wasi:cli/environment
- [ ] wasi:cli/exit
- [ ] wasi:cli/stdin, stdout, stderr
- [ ] WASI integration tests

**Key Implementation:**
- All I/O operations must work with Crystal's fiber scheduler
- Use Crystal's standard library for actual I/O (it's already fiber-aware)

### Phase 10: Extended WASI Interfaces

**Goal:** Full WASI Component Model support

**Tasks:**
- [ ] wasi:clocks/monotonic-clock
- [ ] wasi:clocks/wall-clock
- [ ] wasi:random/random
- [ ] wasi:sockets (fiber-aware networking)
- [ ] wasi:http (if applicable)
- [ ] Full WASI test suite

### Phase 11: Polish and Optimization

**Goal:** Production readiness

**Tasks:**
- [ ] Performance profiling
- [ ] Memory optimization
- [ ] Error message improvement
- [ ] Documentation
- [ ] Example programs
- [ ] Benchmark suite
- [ ] Official WASM spec test suite integration
- [ ] CI/CD with GitHub Actions

## Testing Strategy

### Two-Pronged Approach:

1. **Custom Tests** (TDD approach):
   - Unit tests for each component
   - Integration tests for full programs
   - Real WASM bytecode in tests
   - Fiber-specific tests (blocking I/O, concurrency)

2. **Official WASM Spec Test Suite**:
   - Full compliance testing
   - Automated regression testing
   - Integration in later phases

### Test Organization:
```
spec/
├── awsm/
│   ├── leb128_spec.cr
│   ├── binary/
│   │   ├── reader_spec.cr
│   │   └── parser_spec.cr
│   ├── validation/
│   │   └── validator_spec.cr
│   ├── runtime/
│   │   ├── interpreter_spec.cr
│   │   ├── memory_spec.cr
│   │   └── fiber_integration_spec.cr
│   ├── component/
│   │   └── ...
│   └── wasi/
│       └── ...
└── spec_helper.cr
```

## Current Status

- **Phase 1:** ✅ Complete (Binary parsing with 39 tests)
- **Phase 2:** ✅ Complete (Validation with 47 tests total)
- **Phase 3:** ✅ Complete (Core Interpreter)
  - ✅ Runtime value type
  - ✅ Linear memory (64KB pages, MT-ready)
  - ✅ Runtime store (functions, tables, memories, globals, types)
  - ✅ Execution stacks (operand and control)
  - ✅ Executor with basic numeric instructions
  - ✅ Complete control flow (block, loop, if/else, br, br_if, br_table, return)
  - ✅ End-to-end tests: loops, factorial, fibonacci
  - ✅ ModuleInstance class for proper instantiation (created, not fully integrated)
- **Phase 4:** ✅ Complete (Full Core Instruction Set)
  - ✅ All memory load/store instructions (24 variants)
  - ✅ All numeric operations (i32/i64 arithmetic, bitwise, comparison)
  - ✅ All float operations (f32/f64 unary, binary, comparison)
  - ✅ All type conversions (wrap, extend, trunc, convert, promote, demote, reinterpret)
  - ✅ Reference instructions (ref.null, ref.func, ref.is_null)
  - ✅ Table instructions (table.get, table.set)
  - ✅ Indirect calls (call_indirect with type checking)
- **Phase 5:** ✅ Complete (Host Function Integration & WASM→WASM Calls - 171 tests passing, 0 pending)
  - ✅ Linker class for import management
  - ✅ Host function registration with convenient APIs
  - ✅ Automatic fiber yielding (Crystal I/O handles transparently)
  - ✅ Import resolution for all import types
  - ✅ Comprehensive fiber integration tests (11 tests)
  - ✅ Real-world examples with file I/O, async operations, state management
  - ✅ Demonstrated concurrent WASM→host calls with proper yielding
  - ✅ **WASM→WASM function calls with proper execution context management**
  - ✅ **Recursion support (tested with factorial calculator)**
  - ✅ **Data segment initialization** (pre-loading memory with static data)
  - ✅ **Element segment initialization** (pre-loading tables with function references)
  - ✅ **Start function support** (automatic execution on instantiation)
  - ✅ Fixed Import parsing bug (descriptor was not being read from binary)
  - ✅ Fixed Executor.call to handle both WasmFunction and HostFunction
  - ✅ Fixed program counter (PC) save/restore for recursive calls
  - ✅ Fixed funcref/externref indexing bug (0 conflicted with null, now uses 1-based internal representation)
- **Phase 6:** 🔄 In Progress (Component Model Foundation)
  - ✅ WIT lexer and tokenizer (26 tests)
  - ✅ WIT parser with full grammar support (19 tests)
  - ✅ Complete WIT AST structures (Document, Interface, World, all type definitions)
  - ✅ Package declarations with versioning
  - ⏳ Component binary format parser
  - ⏳ Instance representation
  - ⏳ Component validation
- **Phases 7-11:** ⏳ Not started

**Next Up:** Phase 6 (continued) - Component binary format parser and validation

**Note:** All essential WASM 1.0 runtime features are now complete! The runtime can execute real-world WASM programs with imports, exports, recursion, memory initialization, table initialization, and start functions.

## Notes

- Interpreter first, JIT later (out of current scope)
- MT-ready from start using conditional compilation
- Fiber integration via Crystal's transparent I/O yielding
- WASI Component Model (preview2) not preview1
- Full WASI implementation, not minimal subset
- TDD approach throughout
