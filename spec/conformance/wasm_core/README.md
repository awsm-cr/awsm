# WASM Core Conformance (Upstream Spec Tests)

This directory hosts the harness and generated artifacts for running the **official WebAssembly core spec tests** against AWSM.

AWSM’s existing `spec/` suite is valuable, but upstream spec tests are the best signal for true conformance (parsing, validation, traps, edge cases, and script semantics).

## Overview

The WebAssembly spec repository provides tests in the “spec test format” (`.wast`), which can be converted into JSON plus per-module `.wasm` binaries using **WABT**’s `wast2json`.

This harness follows that model:

1. Convert a `.wast` into:
   - a `.json` script description (commands/assertions)
   - one or more `.wasm` module binaries referenced by the JSON
2. Execute the JSON commands against AWSM:
   - instantiate modules
   - invoke exports
   - check results/traps

Generated artifacts are written under `generated/` and should generally be treated as build outputs.

## Prerequisites

### 1) Install WABT (for `wast2json`)

You must have `wast2json` available on your PATH.

Common installation options:

- macOS (Homebrew):
  - `brew install wabt`
- Linux:
  - use your system package manager, or build WABT from source
- Windows:
  - install WABT binaries and ensure `wast2json.exe` is on PATH

Verify:

- `wast2json --help`

### 2) Obtain the official WebAssembly spec tests

You need a local checkout of the upstream spec tests repository (commonly `WebAssembly/spec`).

This harness expects you to provide the path to the upstream `.wast` files at runtime rather than vendoring them into this repo.

## Running

This harness is designed to be invoked via `crystal spec` once the runner exists (see `runner_spec.cr`).

Typical flow:

1. Convert:
   - `wast2json <path/to/test.wast> -o <out.json>`
2. Run:
   - `crystal spec spec/conformance/wasm_core/runner_spec.cr`

### Generated Outputs

By default, conversions should go into:

- `awsm/spec/conformance/wasm_core/generated/`

Example output set:

- `generated/i32.json`
- `generated/i32.0.wasm`
- `generated/i32.1.wasm`
- ...

These files are *not* necessarily stable across WABT versions.

## Feature Flags / Proposals

WABT’s `wast2json` supports toggling proposal features. If you target “everything Wasmtime default supports”, you’ll likely want to ensure WABT is run with a compatible set of proposal enablement.

Examples of `wast2json` flags you may see:

- `--enable-exceptions`
- `--disable-simd`
- etc.

This harness should:
- treat tests that require unsupported proposals as **skipped** (with a clear reason), or
- treat them as **failures** if we claim support.

Which behavior is correct is driven by AWSM’s declared conformance target.

## What “Pass” Means

A test is considered passing if:
- AWSM loads/validates modules as the spec expects
- invocations return the expected values
- traps occur when expected (with correct trap category)
- “script semantics” operations (registering modules, named modules, etc.) behave correctly

## Notes

- The upstream `.wast` language contains a richer “script” syntax than plain WAT modules.
  A full conformance runner must implement script behaviors like:
  - multiple modules per file
  - named modules, `register`, and imports between them
  - malformed/invalid module assertions
  - `assert_trap` and other assert forms
- Not all runs need to be “all tests”. It’s often faster to start with a curated subset and expand.

## Directory Layout

- `README.md` — this document
- `generated/` — WABT conversion outputs (JSON + `.wasm` modules)
- (planned) `runner_spec.cr` — spec runner entrypoint
- (planned) support code under `spec/conformance/wasm_core/` for parsing JSON scripts and driving AWSM