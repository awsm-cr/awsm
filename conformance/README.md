# Conformance

`run.py` runs the official [WebAssembly testsuite](https://github.com/WebAssembly/spec/tree/main/test/core), pinned by commit, through the whole stack. `wasm-tools` converts the scripts, so awsm is judged by an independent toolchain.

```sh
crystal build conformance/wast_runner.cr -o wast_runner
python3 conformance/run.py ./wast_runner                  # binary parser, validator, JIT
python3 conformance/run.py ./wast_runner --mode default   # the same, with gas metering
python3 conformance/run.py ./wast_runner --mode encode    # every module re-encoded by awsm first
python3 conformance/run.py ./wast_runner --mode text      # every module parsed from WAT by awsm
```

Every command must pass or be listed in `known_failures_<mode>.txt`. New failures and stale entries both fail the run, so the lists can only shrink. An empty list is 100% coverage. Use `--filter`, `--only`, `-v` to narrow down and `--update` to rewrite a list.
