# AWSM Project Guidelines

This is a WebAssembly runtime and compiler written in Crystal.

## Testing

### Conformance Tests
- The WASM conformance test runner is in `spec/conformance/wasm_core/runner_spec.cr`
- **Do NOT use environment variables** to configure test patterns when developing
- Instead, modify `DEFAULT_TEST_GLOB` in the runner file directly
- Tests that should be skipped are listed in `SKIP_WAST_SOURCES` - add entries there for tests that use unsupported proposals
- Enable conformance tests with `AWSM_WASM_SPEC_AUTO_FETCH=1` when running

### Running Tests
```bash
# Unit tests
crystal spec

# Conformance tests (auto-fetches upstream spec)
AWSM_WASM_SPEC_AUTO_FETCH=1 crystal spec spec/conformance/
```

## Architecture

- `src/awsm/binary/` - Binary format parser and encoder
- `src/awsm/text/` - WAT text format parser and printer
- `src/awsm/runtime/` - Runtime execution (store, memory, executor)
- `src/awsm/validation/` - Module validation
- `src/awsm/component/` - Component Model support
- `src/awsm/wasi/` - WASI Preview 1 and Preview 2 implementations
- `src/awsm/cli.cr` - CLI entry point with WASI function registration
