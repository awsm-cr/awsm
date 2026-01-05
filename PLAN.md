# AWSM Conformance & Coverage Plan (WASM + WASI)

This document replaces the previous plan and is focused on identifying and closing gaps in **spec conformance** and **test coverage** for the AWSM runtime and tooling (binary/text parsing/printing, validation, interpreter, component model, WASI Preview 1 & 2).

It is organized as **prioritized tasks**. Each task includes: **goal**, **scope**, **acceptance criteria**, and **notes/risks**.

---

## 0) Guiding Principles (Read First)

1. **Correctness > features**: prefer spec-correct behavior over broad but incorrect support.
2. **Conformance is proven by tests**: prioritize integrating upstream test suites over adding more bespoke tests.
3. **Validator is the gate**: if a feature is unsupported, it should fail validation/instantiation cleanly, with actionable errors.
4. **No silent divergence**: avoid “best-effort” semantics that accept invalid modules or return plausible-but-wrong behavior.
5. **Determinism and sandboxing**: WASI + runtime limits must remain deterministic and safe across platforms.

---

## 1) P0 — Spec Conformance Blockers (Highest Priority)

### P0.1 Integrate Official WASM Core Spec Tests (Conformance Harness)
**Goal:** Demonstrate core spec conformance beyond internal unit tests.

**Scope:**
- Add a test harness capable of executing upstream WebAssembly core spec tests (e.g., `.wast` / JSON-based harness depending on chosen suite).
- Cover: parsing, validation, instantiation, execution semantics (trap behavior, NaN rules where applicable, edge cases).

**Acceptance Criteria:**
- A reproducible test command runs a meaningful subset of official tests and reports pass/fail.
- Failures are categorized (unsupported proposal vs bug).
- CI runs the suite (or a curated subset if runtime constraints require it).

**Notes/Risks:**
- Upstream test harness integration can be time-consuming; mitigate by initially supporting a curated subset and iterating.

---

### P0.2 Integrate Official WASI Test Suites (Preview 1 and/or Preview 2 as applicable)
**Goal:** Replace “it seems to work” with “it passes standard tests”.

**Scope:**
- Add testsuite integration for:
  - WASI Preview 1 (`wasi_snapshot_preview1`)
  - WASI Preview 2 component interfaces as implemented

**Acceptance Criteria:**
- Ability to run WASI tests in an isolated environment (VFS-based).
- Clear reporting of missing imports/unsupported calls.
- CI gate for a selected testsuite subset.

**Notes/Risks:**
- Some WASI tests assume real OS semantics; use VFS sandbox and/or implement required behaviors.

---

### P0.3 WASI Preview 1: Implement Missing High-Impact APIs (Real-World Compatibility)
**Goal:** Enable typical WASI Preview 1 programs to run without patching.

**Scope (prioritize):**
1. **`poll_oneoff`**
2. Directory iteration: **`fd_readdir`**
3. Positioned I/O: **`fd_pread`**, **`fd_pwrite`**
4. Sync behaviors: **`fd_sync`**, **`fd_datasync`**
5. File allocation/advice (may be stubbed with correct errors if unsupported): **`fd_allocate`**, **`fd_advise`**
6. Metadata mutation:
   - **`fd_filestat_set_size`**
   - **`fd_filestat_set_times`**
7. Rights/flags setters:
   - **`fd_fdstat_set_flags`**
   - **`fd_fdstat_set_rights`**
8. Descriptor management:
   - **`fd_renumber`**

**Acceptance Criteria:**
- Imports resolve and behave per WASI Preview 1 spec (including error codes and rights checks).
- Tests cover success and common error cases (bad fd, rights violations, invalid offsets).
- Documented constraints (e.g., if `fd_advise` is a no-op, it must return correct status).

**Notes/Risks:**
- Rights/flags and prestat behavior are common bug sources—lean on testsuite expectations.

---

### P0.4 WASI Preview 2: Make `wasi:io/poll` and Clock Subscriptions Spec-Meaningful (Not Spin-Wait)
**Goal:** Ensure polling semantics are correct and not a CPU-bound busy loop.

**Scope:**
- Replace simplistic “spin/yield” readiness loops with a correct fiber-/scheduler-aware model.
- Ensure clock subscriptions and pollables integrate with readiness and timeouts properly.

**Acceptance Criteria:**
- Polling does not busy-wait under load (measurable).
- Poll returns correct readiness sets; respects timeouts.
- Clock subscriptions do not drift excessively and do not require constant yielding to progress.
- Tests validate:
  - single pollable readiness
  - multiple pollables
  - timeout behavior
  - clock subscription triggering

**Notes/Risks:**
- Crystal scheduling semantics may require careful design; keep a platform-neutral abstraction.

---

## 2) P1 — Core WASM Feature Coverage (Modern Ecosystem Compatibility)

### P1.1 SIMD (0xFD) Support or Explicit Non-Support
**Goal:** Address modern toolchain defaults (SIMD often enabled) and define behavior.

**Scope Options (choose one path explicitly):**
- **Implement SIMD**: add `v128` instructions across:
  - binary parsing/encoding
  - text parsing/printing (WAT)
  - validation
  - runtime execution
- **Or**: explicitly reject SIMD modules with a precise error at validation/parse time.

**Acceptance Criteria (if implemented):**
- Full opcode coverage per SIMD proposal subset targeted.
- Pass SIMD-related upstream tests.
- Correct lane operations and bit-exact behavior.

**Acceptance Criteria (if rejected):**
- Deterministic and clear error: “SIMD not supported” with opcode/context.
- Tests confirm rejection behavior.

**Notes/Risks:**
- Full SIMD is large (hundreds of opcodes). Consider phased implementation or targeted subsets.

---

### P1.2 Threads/Atomics (0xFE) Support or Explicit Non-Support
**Goal:** Prevent ambiguous behavior for shared memory and atomic ops.

**Scope:**
- Either implement:
  - shared memories
  - atomic load/store/RMW/CAS
  - `memory.atomic.wait*` / `notify`
  - validation rules for shared memory
- Or reject with precise errors.

**Acceptance Criteria:**
- If implemented: pass atomics tests; ensure correct memory ordering semantics as required.
- If rejected: validator rejects atomics/shared memory deterministically.

**Notes/Risks:**
- Correct atomics are difficult for an interpreter; may be deferred but must be explicit.

---

### P1.3 Exception Handling Proposal Support or Explicit Non-Support
**Goal:** Avoid unclear behavior for `try`, `catch`, `throw`, etc.

**Scope:**
- Implement proper CFG and stack unwinding semantics if supported.
- Otherwise, reject.

**Acceptance Criteria:**
- Implemented: passes proposal tests and traps/unwinds correctly.
- Rejected: consistent validation errors when encountering related opcodes/sections.

---

### P1.4 Tail Calls Proposal Support or Explicit Non-Support
**Goal:** Compatibility with tail-call-enabled modules.

**Scope:**
- `return_call`, `return_call_indirect` in:
  - binary parsing/encoding
  - WAT parsing/printing
  - validation
  - runtime execution (no extra stack growth semantics)

**Acceptance Criteria:**
- Implemented: correct call stack behavior and results.
- Rejected: clear validation error.

---

### P1.5 Memory64 Support or Explicit Non-Support
**Goal:** Prepare for 64-bit addressing or clearly reject.

**Scope:**
- Validation gating for memory64 features.
- Runtime memory addressing changes if implemented (major).

**Acceptance Criteria:**
- Implemented: passes memory64 tests; correct bounds checks.
- Rejected: deterministic validation errors.

---

### P1.6 GC Proposal Support (Defer; Must Be Explicit)
**Goal:** Avoid partial/incorrect support for GC types.

**Scope:**
- Explicitly state unsupported unless actively implementing.
- Ensure validator rejects GC type usage.

**Acceptance Criteria:**
- No silent acceptance of GC-related constructs.
- Clear error messaging and tests.

---

## 3) P2 — Parser/Printer/Validator Fidelity Improvements

### P2.1 WAT Hex Float Parsing Completion
**Goal:** Make text parsing accept valid WAT numeric literals used by spec tests and tools.

**Scope:**
- Complete support for hex float syntax edge cases.
- Ensure round-trip (parse → print or parse → encode) for representative inputs.

**Acceptance Criteria:**
- Upstream and internal WAT cases covering:
  - `nan:0x...` payloads (as allowed)
  - `+/-inf`
  - subnormals
  - exponent edge cases
- Parsing failures are precise and point to source locations.

---

### P2.2 Validation: Memory Alignment Rules (Complete, Spec-Correct)
**Goal:** Avoid accepting invalid modules and improve error quality.

**Scope:**
- Implement full alignment validation per memory instruction rules.
- Ensure correctness across load/store variants and any proposal additions.

**Acceptance Criteria:**
- Validator rejects invalid alignments with spec-aligned error messages.
- Tests cover:
  - valid alignments
  - invalid alignments
  - boundary cases

---

### P2.3 Name Section: Structured Decode/Encode (Tooling Parity)
**Goal:** Improve debugging/tooling without affecting runtime semantics.

**Scope:**
- Properly parse and emit the standard name subsections:
  - module name
  - function names
  - local names
  - (optionally) type/table/memory/global names if desired
- Persist structured names in AST representation.

**Acceptance Criteria:**
- Round-trip: modules with name section preserve it across parse/encode.
- Printing/debug output uses names where available.
- Tests validate decoding and re-encoding.

---

## 4) P3 — WASI Preview 2 Surface Area Expansion

### P3.1 Sockets Interfaces (wasi:sockets/*)
**Goal:** Enable network-capable components or explicitly sandbox.

**Scope:**
- Implement interfaces:
  - `wasi:sockets/network`
  - `wasi:sockets/tcp`
  - `wasi:sockets/udp`
  - `wasi:sockets/ip-name-lookup`
- Integrate with a host abstraction (e.g., provider-based) that can be:
  - system-backed
  - memory-backed (for tests/sandbox)

**Acceptance Criteria:**
- Correct resource lifecycle behavior.
- Correct error mapping and non-blocking behavior with `wasi:io/poll`.
- Tests cover:
  - connect/listen/accept
  - send/recv
  - DNS lookup
  - shutdown behavior
  - polling readiness

**Notes/Risks:**
- Networking semantics are complex; start with TCP connect + basic IO then iterate.

---

### P3.2 Filesystem Preopens Interface Completion (wasi:filesystem/preopens)
**Goal:** Align with Preview 2 expectations for preopened directory discovery.

**Scope:**
- Provide the standard preopens enumeration interface (as required).
- Ensure mapping between guest and host paths is correct and secure.

**Acceptance Criteria:**
- Components can query preopens and use them successfully.
- Tests verify isolation and enforcement.

---

### P3.3 HTTP Interfaces (wasi:http/*) — Optional / Future
**Goal:** Optional parity with ecosystem; not required for WASI core.

**Scope:**
- `wasi:http/types`
- `wasi:http/incoming-handler`
- `wasi:http/outgoing-handler`

**Acceptance Criteria:**
- Only if pursued; must be provider-based and testable without real network.

---

## 5) P4 — Runtime Correctness, Limits, and Diagnostics

### P4.1 Deterministic Traps and Error Mapping
**Goal:** Ensure spec-aligned trap conditions and consistent error reporting.

**Scope:**
- Standardize error types and messages for:
  - out-of-bounds memory/table
  - invalid conversion traps
  - division by zero
  - unreachable executed
- Ensure these align with test harness expectations where applicable.

**Acceptance Criteria:**
- Tests confirm consistent trap classification across interpreter paths.
- Clear differentiation between validation errors vs runtime traps.

---

### P4.2 Execution Limits: Ensure They Don’t Break Spec Semantics
**Goal:** Keep gas/limits as a sandbox feature without violating correctness.

**Scope:**
- Confirm instruction counting is consistent (per-instruction step).
- Confirm call depth limits behave predictably.
- Ensure exhaustion errors are distinct and surfaced cleanly.

**Acceptance Criteria:**
- Tests show limits can be enabled/disabled and yield expected failures.
- Limits do not cause partial state corruption.

---

### P4.3 Component Model: Expand Test Coverage with Real Components
**Goal:** Reduce risk of edge-case divergence in component linking and Canonical ABI.

**Scope:**
- Add component fixtures from real toolchains where possible.
- Focus on:
  - canonical lifting/lowering edge cases
  - resource handles
  - string/list encoding edge cases

**Acceptance Criteria:**
- A suite of “real-world” component fixtures passes.
- Failures are actionable when toolchain versions differ.

---

## 6) Execution Plan (Suggested Order)

1. **P0.1** WASM spec tests harness (even partial) to illuminate real gaps.
2. **P0.3** WASI Preview 1 missing functions (start with `poll_oneoff`, `fd_readdir`, `fd_pread/pwrite`).
3. **P0.4** Make Preview 2 `wasi:io/poll` / clock subscriptions non-spin and spec-meaningful.
4. **P0.2** WASI testsuite integration to lock down behavior.
5. **P2.2 / P2.1** Validator alignment completion + WAT hex float parsing (unblocks more spec tests).
6. **P1.1 / P1.2** Decide: implement vs explicitly reject SIMD and Atomics. Prefer explicit rejection if not implementing soon.
7. **P2.3** Name section improvements.
8. **P3** Preview 2 sockets and additional interfaces.
9. **P1.3 / P1.4 / P1.5 / P1.6** remaining proposals: EH, tail calls, memory64, GC (explicit reject or implement).

---

## 7) Definition of Done (DoD)

A change set is “done” when:
- It has **tests** (ideally upstream suite coverage) proving behavior.
- It has **clear errors** for unsupported features.
- It does not introduce performance pathologies (e.g., busy-wait polling).
- It is documented (at least in code comments and this plan) with constraints and supported versions.

---

## 8) Current Known Gaps (Snapshot)

This snapshot reflects observed/project-stated gaps that should be addressed by the tasks above:

- Upstream **WASM core spec tests not integrated**
- Upstream **WASI testsuites not integrated**
- **WASI Preview 1** incomplete (notably `poll_oneoff`, `fd_readdir`, `fd_pread`, `fd_pwrite`, etc.)
- **WASI Preview 2** polling exists but is not event-driven (spin/yield) and needs hardening
- Missing/unsupported proposals:
  - **SIMD (0xFD)**
  - **Threads/Atomics (0xFE)**
  - **Exception handling**
  - **Tail calls**
  - **Memory64**
  - **GC**
- **WAT hex float parsing** incomplete
- **Validation alignment checks** partial
- **Name section** parsing/handling is not fully structured

---