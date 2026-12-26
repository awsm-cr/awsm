# Security

awsm is meant to run WebAssembly that its host does not trust. This file says what that covers, what it does not, and how to configure awsm for hostile code. It applies to all `awsm-*` shards.

## State of review

**awsm has not had an independent security audit.**

In December 2026, an AI agent working for the project reviewed the sandbox: the code generated for both architectures, the runtime, decoders and validators, the Component Model, WASI, `wasi:http`, the AOT cache, the OCI client and the command line. It was given the task of breaking them, and had not written them. It found holes, among them one that let a module forge references and so escape the sandbox. What it found in these shards was fixed. That is evidence of what was wrong, not proof that nothing else is. The reviewer belonged to the project and used the same kind of tool that wrote much of the code, so expect shared blind spots.

Later that month another AI agent of the project reviewed what the first had left out or could not see yet: the optimizer, the generator and runtime of bindings, the composition of components, debug information and the profiler, threads and shared memories, filters for HTTP, the limits for compiling, and the guards against speculative execution. It found no way out of the sandbox. It did find ways around gas metering for modules that were not validated, small inputs that took gigabytes or minutes, names that forged output on a terminal or changed generated bindings, streams that bindings took for others, and components that raised errors which are not awsm's. These were fixed, and random tests were added for the optimizer, bindings and composition. This was not an independent audit either, and it did not run anything on `x86_64`.

The same agent then reviewed how components are built from Crystal: the downloaded tools, the change that makes programs interruptible, and the garbage collector and fibers that they bring along. It also read what was new since: reserved address space for memories, shared memory budgets, limits for serving, and the unfinished proposal for sharing everything between threads. In components built from Crystal it found four mistakes, all inside of the sandbox. Two let the garbage collector free what was still in use: after an exception that was rescued while another was being raised, and arguments of asynchronous functions that the other component read late, which could give it other data of the caller. Finalizers could follow weak references to objects that were gone, and a caller that cancelled a call could end the instance. These were fixed; components built before need to be built again. In the rest it found one possible mistake, in what is remembered of a memory that could not grow, which no test could provoke; that was fixed, too. Once the change that makes programs interruptible had been rewritten, it reviewed that again, and found that the garbage collector could still free what was in use: where the optimizer kept only an address right before or after an object, as for `pointer[i - 1]` in a loop. That was fixed as well, and the same applies to components built before. Addresses further away, which the optimizer could calculate with an index that is not constant, are not recognized; no test made it do that. Random programs now test that being interrupted changes nothing.

If a breakout would be serious for you, do not make awsm the only barrier. Run it in a process with few privileges, in a container or virtual machine, with limits of the operating system on memory and processor time.

## What is defended

Attackers may control any of these: core modules and components, their WAT, WIT or WAST text, their debug information, the arguments they pass to the host, the timing of their calls, peers on a network that a guest was granted, clients of `awsm serve`, and OCI registries.

They should not be able to:

- read or write memory outside of the guest's own memories, tables and objects, or run machine code that awsm did not generate
- use a file, directory, address, environment variable or handle that was not granted, to the guest or to another component that did not pass it on
- crash the process, or raise anything but an `Awsm::Error::Base` from awsm's own code
- exceed the limits below

A way to do any of this is a vulnerability. So is input that takes far more time or memory to decode, validate or compile than its size explains.

## What is not defended

- **Side channels.** awsm makes the best-known attack of this kind harder and does nothing against others, see [below](#side-channels). Do not keep secrets in a process that runs hostile code.
- **Host functions you define.** They run with all rights of the process. Check every argument, and every address and length that you read from a memory.
- **What you grant.** A guest may do everything to a directory that it can write to, and tell anything it knows to a host that it can reach. Looking up a name can also carry information out.
- **The host's own configuration**: other programs of the same user, who can read the key of the AOT cache, and people who can change awsm's files.
- **Unlimited resources.** Nothing limits instructions, time or storage unless you do.

## Running hostile code

Defaults grant nothing, but they are generous with memory and allow a guest to run forever. Set at least a limit of time and one of memory:

```crystal
require "awsm"

limits = Awsm::Runtime::ExecutionLimits.new(
  max_instructions: 1_000_000_000, # makes code somewhat slower
  max_memory_pages: 1024,          # 64 MiB for each memory
  max_total_memory: 64_u64 << 20,  # for all memories and tables
  max_table_elements: 100_000,
  max_array_size: 16_u64 << 20,
  max_object_memory: 64_u64 << 20,
  max_compile_work: 100_000_000)   # loading, and compiling for each store

# For everything that this engine runs, together.
engine = Awsm::Engine.new(limits, memory_budget: Awsm::Runtime::MemoryBudget.new(1_u64 << 30))

config = Awsm::WASI::Config.new
config.max_descriptors = 64
config.preopen("/scratch", vfs: VFS::FileSystem.new(VFS::MemoryProvider.new(
  max_file_size: 16_i64 << 20, max_total_bytes: 64_i64 << 20, max_entries: 1000)))

begin
  # Everything can fail: loading, instantiating and running.
  mod = engine.load_file("untrusted.wasm")
  instance = engine.instantiate_wasi(mod, config)
  spawn do
    sleep 10.seconds
    instance.runtime.store.interrupt
  end
  puts "exit code: #{instance.run}"
rescue error : Awsm::Error::Base
  puts "failed: #{error.message}"
end
```

### Limits

| Limit | Default | Bounds |
| --- | --- | --- |
| `ExecutionLimits#max_instructions` | none | Work of one call from the host. Bulk operations count by size. Components share it between all their instances, threads and callbacks |
| `Store#interrupt` | | Time, including that of compiling functions when they are first called. Does not stop a host function that is running |
| `ExecutionLimits#max_compile_work` | none | Work of loading one module or component with an `Engine`, and of compiling for all instances of a store. `WorkLimit` does the same for parsing, decoding, validating, printing and compiling, one by one, and for WIT |
| `#max_stack_size` | 1 MiB | Stack of one call |
| `#max_memory_pages`, `#max_table_elements` | 4 GiB, ten million | Each memory or table |
| `#max_total_memory` | 8 GiB | All memories and tables of a store |
| `#max_array_size`, `#max_object_memory` | 1 GiB, 4 GiB | One array; all garbage collected objects of a store |
| `Runtime::MemoryBudget` | none, 2 GiB for `wasi:http` handlers | Memory of all stores that were created with it |
| `Component::Store#max_handles`, `#max_threads`, `#max_instances` | 1,000,000, 10,000, 10,000 | Handles, threads and instances of components |
| `Component::Store#max_call_size` | 256 MiB | Values passed in one call between components or to the host |
| `WASI::Config#max_descriptors` | 1024 | Open files and sockets, calls in progress, and closing connections |
| `WASI::Config#max_listing_memory` | 64 MiB | Names of files that the guest has asked for and not read yet. One directory can always be listed |

Each memory with 32-bit addresses also takes a little more than 4 GiB of address space, but not of memory, even if its maximum is a single page. A process usually has room for about 32,000 of them, and for only about 120 where the system gives it 39 bits of address space. A limit such as `ulimit -v` must leave that much. If there is no room, creating the memory raises an error, and no code runs without this protection. A module can have 100 memories, so a limit of instances alone does not bound this.

Limits are for each store, so share a `MemoryBudget` between them (`Awsm::Engine.new(memory_budget: …)` does it for everything the engine runs), and also limit how many guests run at the same time. Time that a guest spends waiting for the host does not count as instructions: use a time limit as well.

- **Loading and compiling** do not count as instructions. `#max_compile_work` bounds them in units that take some ten to hundred nanoseconds each: a megabyte of ordinary code needs about a million to load and two million more to compile completely, but a hostile module can ask for hundreds of times that. To stop them after some time, load in the block of `WorkLimit#apply` and call `WorkLimit#interrupt` from another fiber or thread. A function whose compilation was stopped is as if it had never been called, and other stores can still use the module. Their memory is not limited, except by the work and the size of the input, so limit that too.
- **Objects** are counted as if none was ever freed. Only when that reaches `#max_object_memory` awsm finds out what is in use, for which it collects the garbage of the whole process and looks at every object. Guests could ask for that all the time, so all that need it wait together until others had three times as long as it takes. A guest that needs nearly as much as it may have is therefore slow, and traps once more than seven eighths are in use after a collection.
- **Gas metering** by `awsm-opt` is for deterministic prices, not a replacement for `max_instructions`. Its counter belongs to an instance, so every thread that a program starts with `wasi-threads` gets a full one. If the module exports its counter, whoever can use the exports can change it.
- **Storage** is not limited, except that a file in a `vfs` may have at most 1 GiB. Files that were deleted while they are open, and are only in memory, may take as much together. Give guests a `vfs` with quotas, as above, or a host directory on a volume of its own.

### Networks

- Leave `Config#tcp` and `#udp` unset unless the guest needs sockets, and set `Config#allow_listen = false` unless it must accept connections.
- `VSock::TCP.system` reaches everything that the host reaches, including `localhost` and the metadata services of clouds. Wrap it in the filtering provider of [`vsock`](https://github.com/virtual-io-cr/vsock), and allow the hosts it needs by name instead of blocking others. Add `block_unlisted_names!`: rules that have only addresses let a guest look up any name, and the query can carry data out. If it needs no names at all, set `Config#allow_name_lookup = false`. `block_private_networks!` covers all special-purpose ranges, including those that carry IPv4 addresses, such as NAT64.
- For HTTP prefer `WASI::HTTP::Policy` with `allowed_hosts`. It checks the address it connects to, and refuses private ones.

### Serving

`awsm serve` and the classes behind it have limits without being told. Each can be changed, or switched off with `none` or `nil`:

| `awsm serve` | In code | Default | Bounds |
| --- | --- | --- | --- |
| `--timeout` | `ComponentHandler#time_limit`, `ComponentFilter#time_limit` | 30 seconds | Time from a request to the end of its response, including compiling, and including a body that comes from another server |
| `--max-total-memory` | `#memory_budget` of both | 2 GiB | Memory of the instances of all requests together. `serve` has one budget for the handler and its filters; in code, give them the same one |
| `--max-memory` | `ExecutionLimits` | 256 MiB, in code 8 GiB | Memory of one instance |
| `--max-connections` | `Server.new` | 256 | Requests at a time. Others wait |
| | `Server#head_timeout` | 10 seconds | Time for the head of a request |
| `--min-rate` | `Server#minimum_rate`, `#idle_timeout` | 240 bytes per second, 60 seconds | Clients slower than this may keep the server waiting for that time altogether, separately for sending and receiving |
| | `Server#max_request_body` | 64 MiB | Body of a request, which is never held in memory as a whole |

- Requests that find no memory left fail with status 500. One that uses a lot can cause that for others, so keep `--max-memory` well below `--max-total-memory`.
- The budget counts memories, tables, objects, and estimates for handles, threads and passed values. It does not count machine code, which all requests share, and the rest of the process. Leave room for that.
- Responses that take longer than the time limit on purpose, such as streams of events and large downloads, need a higher one.
- Nothing limits a single client, which can still use up all connections. Put a reverse proxy in front that does.

### Command line

```bash
awsm run --timeout 10 --fuel 1000000000 --max-memory 64 --max-resources 64 untrusted.wasm
```

### Threads

Everything may be used from several threads. Compiled modules and components, shared memories, and the directories of a `Config` are used in parallel. A store lets one fiber in at a time, whatever thread it is on, and the others when that one waits. This includes the tables, globals and functions in it.

- To run guests in parallel, give each a store of its own.
- A host function that blocks its thread without letting other fibers run, for example in a C library, keeps everyone else out of its store.
- `Memory#read` and `#write` do not wait for the store. They never leave the memory, but on another thread than the guest's they may see or leave a value that is half written.
- Do not resume fibers in other ways than through Crystal's scheduler, `Channel` and the like: a fiber gives up its stores in `Fiber.suspend`.

Guests can only start threads if you set `WASI::Config#max_threads`, or pass `--threads` to `awsm run`. Then:

- `max_instructions` and `max_total_memory` are for all threads of a program together. Each thread notices only after up to 200,000 instructions that others have used up the former.
- `max_stack_size` and `max_object_memory` are for each thread, so multiply them by the number of threads.
- Host functions that you define are called from several threads at once if you set `Config#thread_context`.
- Threads that share memory can build a precise clock, whatever clocks you give the guest, which helps attacks on side channels.

The unfinished proposal shared-everything-threads is off unless you pass `shared_everything: true` or `--shared-everything`. **It is newer and less tested than the rest, so do not allow it for guests that you do not trust.** V8 and Binaryen know parts of it, and CI compares those. For shared functions, waiting for globals, tables and memories with a queue, and thread-local globals there is nobody to compare with. With it, several threads run in one store:

- `max_instructions`, `max_object_memory`, `max_total_memory` and `Component::Store#max_threads` are for all of them together. `max_stack_size` is for each.
- Shared functions of the host are called from several threads at once.
- Waiting in a queue blocks only the fiber. Deadlines, `Store#interrupt` and closing the store end it, and with `max_instructions` it costs one instruction per nanosecond. Without any of these a guest can wait forever.
- Thread-local globals count for `max_total_memory`, for each thread that uses any: 16 bytes for each such global in the store, and up to twice that after it got more of them.
- A guest whose threads race for the same object, table or global gets a value that one of them wrote, never a mixture or an address that is none. What it makes of that is its own affair.
- Threads of components run on after the call that started them, until `Component::Store#close`.

### Signals

Most accesses to a memory have no bounds check in code. The memory reserves all the address space that they can reach, and the processor reports those that hit a part which is not in use. awsm handles the signals `SEGV` and `BUS` for that, in the whole process. The handler only takes what comes from generated code and hits the reservation of the memory in use, and passes everything else to the handler that was there before. A program that replaces the handler dies when a guest goes out of bounds, instead of getting an error. On macOS, a stack overflow in the Crystal code of the main thread also ends the process without Crystal's message from then on: the handler stays off the signal stack there, where the garbage collector would not see what the fiber refers to. If you cannot rule that out, compile with `-Dawsm_explicit_bounds_checks`, which compares every address and touches no signal.

A guest can cause such faults on purpose. Each costs some 50 to 200 µs, like any other trap a guest ends with, and ends the call from the host.

### Side channels

Processors guess how branches go and run ahead. A guest can use that to read what it has no right to, and learn it from how long later accesses take. **Nothing here is complete protection. If other data in the process matters, run hostile guests in a process of their own**, best with one guest, or guests of one owner, in each.

What awsm does by default:

- **Bounds that were guessed wrong (Spectre variant 1).** Every memory with 32-bit addresses owns more than 4 GiB of address space, whatever its size: as much as an address and an offset of up to 32 MiB can lead to. What is not in use of it is inaccessible, so a wrong guess finds nothing there. For higher offsets, memories with 64-bit addresses, tables, arrays, `br_table`, and what bulk instructions copy, the address or index also becomes harmless without a branch: zero, or a place in bounds. Code that needs no check since an earlier one covers it uses the address that one cleared. All of this holds in both tiers and on both architectures.
- **Types that were guessed wrong.** The same is done to references after casts and to caught exceptions, and to functions before indirect calls, after comparing their type and instance.
- **Code after a jump.** Returns and indirect jumps are followed by instructions that processors do not run past.
- **Exact clocks.** WASI's clocks advance in steps of 5 µs. `WASI::Config#clock_resolution` changes that, and one millisecond is enough for most programs. This only slows attacks down: programs can average over many attempts, count in a second thread if they share a memory, look at the times of files in a directory they may write to, or ask a server.
- **Selects.** `select`, integer arithmetic other than division and remainder, comparisons, and bitwise operations take no branch that depends on their operands.

What it does not do:

- It relies on processors not guessing the result of conditional moves. Arm recommends the instruction `csdb` for those that might. It is left out, because it made small loops more than twenty times slower.
- **Indirect jumps and returns that were guessed wrong (variant 2, and return predictors)** are left to the processor and operating system. Generated code has no retpolines, and no landing pads or signed return addresses (BTI, PAC, CET): these stop attackers who can overwrite addresses, which Wasm code has no way to do.
- **Loads that overtake stores (variant 4)**, and leaks through buffers of the processor (Meltdown, L1TF, MDS and their kin), need microcode or settings of the operating system.
- Null references, and running out of stack, are checked with a branch alone. What is read then is near address zero, or something the function wrote itself.
- The rest of the runtime and your host functions are ordinary code. In the runtime, copies to and from memories, tables, arrays and segments are protected, as are tables of handles. If you use a number from a guest as an index into something of your own, nothing protects that.
- Guests can still measure what others do with caches and other shared parts of the processor.
- awsm does not ask the processor for timing that does not depend on data (`DIT` on Arm, `DOITM` on Intel). On Arm, a program can set it for the thread before it calls a guest that does cryptography.

This costs ordinary programs little. Nine small Rust programs took 0.9 percent longer once optimized than without guards on an AMD EPYC 9V74, and 1.9 percent on an Arm Neoverse N2. In baseline code it was 0.6 percent on an EPYC 9V45, and 3.9 percent on the Neoverse, nearly all of it in the one program that calls through tables all the time, which took a third longer. What remains are the guards of indirect calls, tables, arrays and casts: loops that do nothing but cast the same reference took 28 to 60 percent longer. The [benchmark](benchmarks/compare.cr) of this repository measures it. Guards are on by default because awsm is made for code that its host does not trust. Programs that only run code they trust can leave them out with `-Dawsm_no_speculation_guards` when they are compiled. Memories reserve their address space either way.

On macOS, reserving and releasing that much address space takes about 15 µs for each memory, so what up to 64 memories leave behind is used again for others, with new pages.

### Names and messages

Names from a module can contain anything, including control characters. They appear in error messages and backtraces, so escape them before you print them to a terminal or a page. The `awsm` command does that.

### Registries and the AOT cache

- Refer to OCI artifacts by digest if the registry or its users could change a tag. Digests are always verified.
- A registry chooses where its clients ask for tokens, so use credentials that are only valid for that registry.
- Machine code in the AOT cache is only loaded if it was signed with the key of the user who runs awsm. Keep that key out of reach of guests, like everything in your home directory.

### Building components from Crystal

`awsm-bindgen build` compiles what you give it, and macros in Crystal can run any program while it does. Build only sources that you trust, as with `crystal build`. The tools and libraries that it downloads are releases whose SHA-256 hashes are part of `awsm-bindgen`, so it does not depend on the servers. The garbage collector and the fibers of such a component are its own code, inside its sandbox, and so are its pipes and its `HTTP::Server`. Only a program that requires `socket` can import `wasi:sockets`, and what it may do with that is up to the host, see [Networks](#networks).

## How it is tested

- All 65,563 commands of the official WebAssembly testsuite, in both compiler tiers and while functions change from one to the other, with and without instruction counting, on `aarch64` and `x86_64`
- Random modules, whose results must be the same in every configuration and in [wasmtime](https://wasmtime.dev), also while several threads share one that is being optimized
- Generated code of both architectures and tiers, in which a test follows every address to see that nothing unguarded is used
- Mutated modules, components, WAT and WIT, which must be refused properly or run the same in both tiers. Every run of CI uses another seed. See [`conformance`](conformance#broken-input)
- Random modules after `awsm-opt`, which must do the same as before; random components composed in random ways; and bindings for random WIT, for hosts and guests, with names chosen to break them. These are in the directory `conformance` of each shard

## Reporting a vulnerability

Please do not open a public issue. Use **Report a vulnerability** in the *Security* tab of the [repository](https://github.com/awsm-cr/awsm/security/advisories/new), for all shards. Include the module or input, the configuration, the version and the architecture. A crash is worth reporting even if you do not know whether it can be exploited.

Fixes are made for the latest version only.
