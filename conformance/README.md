# Conformance

`run.cr` runs the official [WebAssembly testsuite](https://github.com/WebAssembly/spec/tree/main/test/core), pinned by commit, through the whole stack. `wasm-tools` converts the scripts, so awsm is judged by an independent toolchain.

```sh
crystal build --release conformance/wast_runner.cr -o wast_runner
crystal run conformance/run.cr -- ./wast_runner
```

`--suite custom` runs the tests that the specification has for [annotations and custom sections](https://github.com/WebAssembly/spec/tree/main/test/custom). awsm converts these scripts itself. The specification has tests for the older exception instructions too, in `test/legacy`. They are left out, since WebAssembly 3.0 does not have these instructions, and awsm rejects them.

`--suite threads` runs the testsuite of the [threads proposal](https://github.com/WebAssembly/threads), which is not part of WebAssembly 3.0. It includes the core testsuite as it was some years ago. 30 of its assertions expect modules to be rejected that WebAssembly 3.0 accepts or rejects for another reason; `suites.cr` lists each with the reason, and fails if one of them passes.

`--suite shared-everything` runs the tests of the unfinished [shared-everything-threads proposal](https://github.com/WebAssembly/shared-everything-threads) and those that `wasm-tools` has for it, also with the proposal turned off. Few of them run anything. `suites.cr` lists the scripts it leaves out, with the reasons, and one assertion that the proposal has overtaken. The last release of `wasm-tools` encodes two kinds of instructions like an older version of the proposal, which `run.cr` corrects.

`wasm-tools` knows neither wait queues, nor thread-local globals, nor orderings of accesses to memories. For these, the suite has the tests of the proposal for [acquire-release atomics](https://github.com/WebAssembly/acquire-release-atomics), those of [Binaryen](https://github.com/WebAssembly/binaryen) for shared types and wait queues, and our own in `shared-everything`, which fill the gaps. awsm itself converts these scripts, so they check behaviour, but encodings only where a script spells out the bytes. [Other engines](#shared-everything-threads-in-other-engines) check them.

It needs [`wasm-tools`](https://github.com/bytecodealliance/wasm-tools) 1.264.0. `--mode` selects what is tested:

| Mode | |
| --- | --- |
| `default` | as users run it |
| `metered` | with instruction counting |
| `baseline`, `optimized` | everything compiled with that tier |
| `switching` | functions optimized when they ran twice, also in the middle of loops |
| `background` | the same on another thread, while they run |
| `encode` | modules decoded and encoded again by awsm first |
| `text` | modules printed as text by `wasm-tools` and parsed by awsm |

Every command of every script must pass, including the text of trap messages. There is no list of known failures: a command that is not run, a crash and a timeout all count as failures. So does an instruction that is in none of the functions which the scripts call; `never_called` in `suites.cr` lists four that the official testsuite leaves out. `--filter` and `-v` help to investigate.

Files that are fetched or generated go to `conformance/.work`. [`driver.cr`](https://github.com/awsm-cr/awsm-ast/blob/main/conformance/driver.cr) in awsm-ast has what the programs that run tests have in common, in all shards.

## Random modules

`run_differential.cr` finds what the testsuite does not cover. It generates modules, half of them with `wasm-tools smith` and half with `Generators::Dense`, whose functions compute with few locals like compiled programs do, and calls every function they export with random arguments. Both tiers and changing from one to the other, with and without metering, must return the same and leave the same state behind. So must four threads that share a module while it is compiled and optimized, for one module in eight. Half of the modules of `Generators::Dense` use atomic instructions, and some of `wasm-tools smith` do. A sample of the calls is repeated in [`wasmtime`](https://github.com/bytecodealliance/wasmtime) 52.0.1, which must agree on results and trap reasons.

```sh
crystal build --release conformance/differential.cr -o differential
crystal run conformance/run_differential.cr -- ./differential --seed 1
```

## Shared-everything threads in other engines

`engines/compare.cr` generates modules that use shared objects, atomic instructions and wait queues, and compares the results, including traps, with those of V8 and Binaryen, which read what awsm encoded. In V8, several threads also have to wake each other up. It lists what neither of them knows, and fails once one of them learns it.

```sh
crystal build conformance/engines/run.cr -o engines
crystal build conformance/engines/compare.cr -o compare_engines
./compare_engines ./engines --d8 v8/d8 --binaryen binaryen-version_134.a/bin
```

It was tested with [d8 16.2.85](https://storage.googleapis.com/chromium-v8/official/canary/v8-linux64-rel-16.2.85.zip) and [Binaryen 134.a](https://github.com/WebAssembly/binaryen/releases/tag/version_134.a).

## Broken input

`run_fuzz.cr` tries what nobody would write: modules, components, text and WIT from the testsuite and from `wasm-tools smith`, with a few bytes, tokens or expressions changed. For each file

- awsm must accept it or raise `Awsm::Error::Base`, within limits of time and memory. Anything else is a bug.
- awsm must accept it if and only if `wasm-tools validate` does. Known differences are explained in `disagreements.cr`, all of them in favour of the specification or without effect on programs.
- if it is accepted, it must do the same in both tiers, and leave the same state behind after every call.

```sh
crystal build conformance/fuzz.cr -o fuzz
crystal run --release conformance/run_fuzz.cr -- ./fuzz --seed 1 --seeds conformance/.work/json --keep broken
crystal run --release conformance/run_fuzz.cr -- ./fuzz --shared-everything --seed 1 --seeds conformance/.work/shared-everything-json --keep broken
```

With `--shared-everything`, modules and WAT may use the shared-everything-threads proposal. `wasm-tools` 1.264.0 is behind it in some places, which `disagreements.cr` lists.

Some of the modules it starts from are written for this. Those of `Generators::Unwinding` keep references in locals while exceptions pass, and those of `Generators::Bounds` access memories, tables and arrays near their ends, or call and cast with nearly the right type. The value stack is filled with a recognizable address before each call, so that a value nobody has written is not taken for null. All files are in `conformance/.work` until the next run. `--keep` copies those that fail.

## CI

CI runs all suites in all modes, new random modules and new broken files on `aarch64` and `x86_64`, for this shard and for those it consists of. They use the reusable workflow [`conformance.yml`](../.github/workflows/conformance.yml), which tests a change to one shard together with the current state of the others.
