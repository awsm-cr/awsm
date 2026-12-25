/* The same as programs.cr for wasmtime, through its C API: programs FILE optimized|baseline RUNS NAME... */
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <wasmtime.h>

static double now(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1e6 + t.tv_nsec / 1e3;
}

static void check(wasmtime_error_t *error, wasm_trap_t *trap) {
  wasm_byte_vec_t text;
  if (!error && !trap) return;
  if (error) wasmtime_error_message(error, &text); else wasm_trap_message(trap, &text);
  fprintf(stderr, "%.*s\n", (int)text.size, text.data);
  exit(1);
}

int main(int argc, char **argv) {
  wasm_config_t *config = wasm_config_new();
  wasmtime_config_wasm_gc_set(config, true);
  wasmtime_config_wasm_function_references_set(config, true);
  wasmtime_config_wasm_memory64_set(config, true);
  wasmtime_config_wasm_multi_memory_set(config, true);
  wasm_engine_t *engine = wasm_engine_new_with_config(config);
  wasmtime_store_t *store = wasmtime_store_new(engine, NULL, NULL);
  wasmtime_context_t *context = wasmtime_store_context(store);

  FILE *file = fopen(argv[1], "rb");
  fseek(file, 0, SEEK_END);
  size_t size = ftell(file);
  rewind(file);
  char *data = malloc(size);
  if (fread(data, 1, size, file) != size) return 1;
  wasm_byte_vec_t code = {size, data};
  if (strstr(argv[1], ".wat")) check(wasmtime_wat2wasm(data, size, &code), NULL);

  wasmtime_module_t *module;
  check(wasmtime_module_new(engine, (uint8_t *)code.data, code.size, &module), NULL);
  wasmtime_instance_t instance;
  wasm_trap_t *trap = NULL;
  wasmtime_error_t *error = wasmtime_instance_new(context, module, NULL, 0, &instance, &trap);
  check(error, trap);

  for (int i = 4; i < argc; i++) {
    wasmtime_extern_t item;
    wasmtime_val_t result;
    if (!wasmtime_instance_export_get(context, &instance, argv[i], strlen(argv[i]), &item)) return 2;
    double best = 1e99;
    for (int run = 0; run <= atoi(argv[3]); run++) {
      sched_yield();
      double start = now();
      error = wasmtime_func_call(context, &item.of.func, NULL, 0, &result, 1, &trap);
      double time = now() - start;
      check(error, trap);
      if (run && time < best) best = time;
    }
    printf("%s %f\n", argv[i], best);
  }
  return 0;
}
