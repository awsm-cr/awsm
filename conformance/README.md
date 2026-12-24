# Conformance

`run.py` runs the official [WebAssembly testsuite](https://github.com/WebAssembly/spec/tree/main/test/core), pinned by commit, through the whole stack. `wasm-tools` converts the scripts, so awsm is judged by an independent toolchain.

```sh
crystal build --release conformance/wast_runner.cr -o wast_runner
python3 conformance/run.py ./wast_runner
```

It needs [`wasm-tools`](https://github.com/bytecodealliance/wasm-tools) 1.264.0. `--mode` selects what is tested:

| Mode | |
| --- | --- |
| `default` | as users run it |
| `metered` | with instruction counting |
| `baseline`, `optimized` | everything compiled with that tier |
| `encode` | modules decoded and encoded again by awsm first |
| `text` | modules printed as text by `wasm-tools` and parsed by awsm |

Every command of every script must pass, including the text of trap messages. There is no list of known failures: a command that is not run, a crash and a timeout all count as failures. `--filter` and `-v` help to investigate.

CI runs all modes on `aarch64` and `x86_64`, for this shard and for those it consists of. They use the reusable workflow [`conformance.yml`](../.github/workflows/conformance.yml), which tests a change to one shard together with the current state of the others.
