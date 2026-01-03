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
│   ├── executor.cr        # Instruction executor
│   ├── linker.cr          # Import/export linking
│   └── instance.cr        # Module instantiation
├── component/             # Component Model support
│   ├── wit/               # WIT parser/printer
│   ├── binary/            # Component binary parser
│   ├── canonical_abi.cr   # Canonical ABI
│   ├── validator.cr       # Component validation
│   └── linker.cr          # Component linking
├── cli.cr                 # CLI tool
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

## Completed Work

**See [COMPLETED.md](COMPLETED.md) for details on finished phases.**

- ✅ Phase 1: Core WASM Foundation
- ✅ Phase 2: Core Validation
- ✅ Phase 3: Core Interpreter
- ✅ Phase 4: Full Core Instruction Set
- ✅ Phase 5: Host Function Integration
- ✅ Phase 6: Component Model Foundation
- ✅ Phase 7: Canonical ABI
- ✅ Phase 7.5: CLI Tool
- ✅ Phase 8: Component Linking
- ✅ Phase 9: WASI Core Interfaces (Preview2)
- ✅ Phase 10.5: CLI Run Command

**Current Test Count:** 427 passing

---

## Remaining Work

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

## Current Status

- **Phases 1-9, 10.5:** ✅ Complete (427 tests passing)
- **Phase 10:** ⏳ Not started (Extended WASI Interfaces)
- **Phase 11:** ⏳ Not started (Polish and Optimization)

**Next Up:** Phase 10 (Extended WASI Interfaces) or Phase 11 (Polish and Optimization)

**Note:** WASM 1.0 runtime, Component Model linking, WASI Preview 2 core interfaces, and CLI execution are all complete! The runtime can execute WASM programs from the command line with full component model support, fiber-aware I/O, WASI filesystem/CLI interfaces, and proper argument/environment handling.

## Notes

- Interpreter first, JIT later (out of current scope)
- MT-ready from start using conditional compilation
- Fiber integration via Crystal's transparent I/O yielding
- WASI Component Model (preview2) not preview1
- Full WASI implementation, not minimal subset
- TDD approach throughout
