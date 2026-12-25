# Examples

Crystal programs embedding the runtime. Each runs with `crystal run examples/NAME.cr`:

| Program | Shows |
| --- | --- |
| `run_factorial.cr` | Calling an exported function |
| `run_simple_add.cr` | Defining a host function for a module to import |
| `run_string_length.cr` | Passing strings through exported memory |
| `run_wasi.cr` | Running a WASI program in a sandbox |
| `run_component.cr` | Running a component |
| `serve_http.cr` | Answering HTTP requests with a component |
| `fiber_demo.cr` | Host functions that wait without blocking other guests |
| `inspect_module.cr` | Reading a parsed module |

`preview1/` and `component/` hold the modules and components they use, as text and binary. The [`awsm`](https://github.com/awsm-cr/awsm-cli) command runs them too:

```bash
awsm run examples/preview1/hello.wasm
awsm run examples/component/hello.wasm
awsm serve examples/component/greeter.wasm
awsm run --invoke factorial examples/preview1/factorial.wasm 5
```

`spec/examples_spec.cr` runs every program here and checks its output.
