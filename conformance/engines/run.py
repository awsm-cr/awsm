#!/usr/bin/env python3
"""Compares what awsm does with shared-everything threads with V8 and Binaryen.

    run.py RUNNER --d8 D8 --binaryen DIRECTORY [--seed N] [--count N]

RUNNER is built from run.cr. It writes random modules in WebAssembly's text format as
binaries, which the other engines have to read. So this checks encodings as well as
results. There are two kinds of modules:

- One thread uses atomic instructions on shared structures, arrays and memories, waits
  in managed queues, and notifies them, often where that traps. V8 runs all modules,
  and Binaryen's interpreter those that wait for no time only, as it cannot do more.
- Several threads wait for each other and wake each other up, for example with a mutex.
  Only V8 has threads.

Neither engine knows everything. `UNSUPPORTED` says what has no comparison. It is tried
as well, and fails this script once an engine accepts it, so that nobody forgets to
compare that.

Tested with V8 16.2.85 and version 134.a of Binaryen, both from official builds.
"""
import argparse, collections, os, random, re, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.dirname(HERE))
import sharing

# Modules that an engine rejects: what is in them, and which engines do.
UNSUPPORTED = {
    "global.wait": ("v8 binaryen", "(global $g (mut i32) (i32.const 0)) (func (drop (global.wait $g (waitqueue.new) (i32.const 1) (i64.const 0))))"),
    "table.wait": ("v8 binaryen", "(table $t 1 (ref null (shared eq))) (func (drop (table.wait $t (waitqueue.new) (i32.const 0) (ref.null (shared eq)) (i64.const 0))))"),
    "memory.wait32": ("v8 binaryen", "(memory 1 1 shared) (func (drop (memory.wait32 (waitqueue.new) (i32.const 0) (i32.const 1) (i64.const 0))))"),
    "memory.wait64": ("v8 binaryen", "(memory 1 1 shared) (func (drop (memory.wait64 (waitqueue.new) (i32.const 0) (i64.const 1) (i64.const 0))))"),
    "thread-local globals": ("v8 binaryen", "(global (thread_local mut i32) (i32.const 0))"),
    "shared functions": ("v8", "(type $f (shared (func))) (func (type $f))"),
    # V8 has not followed the proposal since that gave these a second ordering.
    "acqrel for read-modify-write instructions on objects": ("v8", "(type $s (shared (struct (field (mut i32))))) (func (drop (struct.atomic.rmw.add acqrel $s 0 (ref.null $s) (i32.const 1))))"),
    "array.wait": ("binaryen", "(type $a (shared (array (mut i32)))) (func (drop (array.wait $a (ref.null $a) (waitqueue.new) (i32.const 0) (i32.const 0) (i64.const 0))))"),
}

# Every thread calls `run` with the same object and its number. awsm runs functions of
# several threads at the same time only if they are shared, which V8 does not know yet.
# So KIND(...) differs between them.
MUTEX = """(module
  (type $m (shared (struct (field $state (mut i32)) (field $count (mut i32)) (field $queue (ref (shared waitqueue))))))
  (type $run KIND((func (param (ref null $m) i32) (result i32))))
  (type $plain KIND((func (param (ref null $m)))))
  (func (export "make") (result (ref null $m)) (struct.new $m (i32.const 0) (i32.const 0) (waitqueue.new)))
  (func $lock (type $plain) (local $seen i32)
    (local.set $seen (struct.atomic.rmw.cmpxchg ORDER $m $state (local.get 0) (i32.const 0) (i32.const 1)))
    (block $done (loop $again
      (br_if $done (i32.eqz (local.get $seen)))
      (if (i32.or (i32.eq (local.get $seen) (i32.const 2)) (struct.atomic.rmw.cmpxchg ORDER $m $state (local.get 0) (i32.const 1) (i32.const 2)))
        (then (drop (struct.wait $m $state (local.get 0) (struct.get $m $queue (local.get 0)) (i32.const 2) (i64.const -1)))))
      (local.set $seen (struct.atomic.rmw.cmpxchg ORDER $m $state (local.get 0) (i32.const 0) (i32.const 2)))
      (br $again))))
  (func $unlock (type $plain)
    (if (i32.eq (struct.atomic.rmw.xchg ORDER $m $state (local.get 0) (i32.const 0)) (i32.const 2))
      (then (drop (waitqueue.notify (struct.get $m $queue (local.get 0)) (i32.const 1))))))
  (func (export "run") (type $run) (local $n i32)
    (loop $l
      (call $lock (local.get 0))
      (struct.set $m $count (local.get 0) (i32.add (struct.get $m $count (local.get 0)) (i32.const ADDEND)))
      (call $unlock (local.get 0))
      (br_if $l (i32.lt_u (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const ROUNDS))))
    (local.get $n))
  (func (export "check") (param (ref null $m)) (result i32) (struct.get $m $count (local.get 0))))
"""
# Threads take turns in the order of their numbers, waiting for an element of an array.
TURNS = """(module
  (type $a (shared (array (mut i64))))
  (type $t (shared (struct (field $turn (ref $a)) (field $queue (ref (shared waitqueue))) (field $hash (mut i64)))))
  (type $run KIND((func (param (ref null $t) i32) (result i32))))
  (func (export "make") (result (ref null $t)) (struct.new $t (array.new_default $a (i32.const 2)) (waitqueue.new) (i64.const ADDEND)))
  (func (export "run") (type $run) (local $n i32) (local $turn i64) (local $seen i64)
    (local.set $turn (i64.extend_i32_u (local.get 1)))
    (loop $l
      (block $mine (loop $again
        (local.set $seen (array.atomic.get ORDER $a (struct.get $t $turn (local.get 0)) (i32.const 1)))
        (br_if $mine (i64.eq (local.get $seen) (local.get $turn)))
        (drop (array.wait $a (struct.get $t $turn (local.get 0)) (struct.get $t $queue (local.get 0)) (i32.const 1) (local.get $seen) (i64.const -1)))
        (br $again)))
      (struct.set $t $hash (local.get 0) (i64.xor (i64.mul (struct.get $t $hash (local.get 0)) (i64.const 0x100000001b3)) (i64.extend_i32_u (local.get 1))))
      (array.atomic.set ORDER $a (struct.get $t $turn (local.get 0)) (i32.const 1) (i64.add (local.get $turn) (i64.const 1)))
      (drop (waitqueue.notify (struct.get $t $queue (local.get 0)) (i32.const -1)))
      (local.set $turn (i64.add (local.get $turn) (i64.const 4)))
      (br_if $l (i32.lt_u (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const ROUNDS))))
    (local.get $n))
  (func (export "check") (param (ref null $t)) (result i64) (struct.get $t $hash (local.get 0))))
"""

def threaded(rng, template, shared):
    text = template.replace("ORDER", "acqrel").replace("ADDEND", str(rng.randrange(1, 1000))).replace("ROUNDS", str(rng.randrange(500, 1500)))
    return re.sub(r"KIND\((.*)\)\)$", lambda m: f"(shared {m[1]}))" if shared else f"{m[1]})", text, flags=re.M)

def for_v8(text):
    """The same with what V8 lacks replaced by what gives the same results."""
    return re.sub(r"((struct|array)\.atomic\.rmw\.\w+) acqrel", r"\1 seqcst", text)

KINDS = [("null", r"null"), ("bounds", r"out of bounds|oob|length|> memory"), ("unaligned", r"unaligned"), ("cast", r"cast")]
def normalized(result):
    """Engines have different words for traps."""
    if not result.startswith("trap"): return result
    for kind, pattern in KINDS:
        if re.search(pattern, result, re.I): return "trap: " + kind
    return result

def run(*command, **options):
    try: return subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=300, **options)
    except subprocess.TimeoutExpired: sys.exit(f"{command[0]} takes too long")

def results(output, command):
    table = {}
    for line in output.stdout.decode().splitlines():
        parts = line.split("\t")
        if len(parts) == 4: table.setdefault(parts[1], {})[parts[0], parts[2]] = normalized(parts[3])
        else: sys.exit(f"{command} says: {line}")
    if output.returncode: sys.exit(f"{command} failed: {output.stderr.decode()[-2000:]}")
    return table

def with_binaryen(tool, directory, name):
    process = run(tool, "-all", os.path.join(directory, name + ".wasm"), "--fuzz-exec-before", "-q"); out = process.stdout.decode()
    if process.returncode: sys.exit(f"Binaryen failed with {name}: {process.stderr.decode()[-2000:]}")
    table = {}; trap = None
    for line in out.splitlines():
        if m := re.match(r"\[fuzz-exec\] export (\w+)", line): current = m[1]; table[name, current] = None
        elif m := re.match(r"\[trap (.*)\]", line): table[name, current] = normalized("trap: " + m[1])
        elif m := re.match(r"\[fuzz-exec\] note result: (\w+) => (-?\d+)", line): table[name, m[1]] = str(int(m[2]) % 2**64)
        elif not line.startswith("[fuzz-exec]"): sys.exit(f"Binaryen says about {name}: {out[-2000:]}")
    return table

def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("runner"); a.add_argument("--d8", required=True); a.add_argument("--binaryen", required=True, help="directory with wasm-opt")
    a.add_argument("--seed", type=int, default=1); a.add_argument("--count", type=int, default=200); a.add_argument("--keep", help="write the modules here")
    o = a.parse_args(); rng = random.Random(o.seed); print(f"seed {o.seed}")
    d8 = [os.path.abspath(o.d8), "--wasm-shared", "--wasm-acquire-release", os.path.join(HERE, "run.js"), "--"]
    binaryen = os.path.join(o.binaryen, "wasm-opt"); failures = 0
    with tempfile.TemporaryDirectory() as temporary:
        base = o.keep or temporary; ours, theirs, new = (os.path.join(base, d) for d in ("awsm", "v8", "unsupported"))
        for d in (ours, theirs, new): os.makedirs(d, exist_ok=True)
        def write(directory, name, text):
            with open(os.path.join(directory, name + ".wat"), "w") as f: f.write(text)
        names = []; for_binaryen = []
        for i in range(o.count):
            engine = "binaryen" if i % 2 else "v8"; names.append(f"m{i}"); text = sharing.module(rng, engine)
            write(ours, names[-1], text); write(theirs, names[-1], for_v8(text))
            if engine == "binaryen": for_binaryen.append(names[-1])
        for i in range(max(o.count // 20, 2)):
            seed = rng.random(); names.append(f"t{i}.threads")
            write(ours, names[-1], threaded(random.Random(seed), [MUTEX, TURNS][i % 2], True))
            write(theirs, names[-1], for_v8(threaded(random.Random(seed), [MUTEX, TURNS][i % 2], False)))
        for i, (what, (_, code)) in enumerate(UNSUPPORTED.items()): write(new, f"u{i}", f"(module {code})")

        tables = results(run(o.runner, ours), "awsm")
        for directory in (theirs, new):
            if out := run(o.runner, directory, env={**os.environ, "ENCODE_ONLY": "1"}).stderr: sys.exit(out.decode())
        tables.update(results(run(*d8, theirs, *names), "d8"))
        tables["binaryen"] = {}
        for name in for_binaryen: tables["binaryen"].update(with_binaryen(binaryen, ours, name))

        expected = tables["baseline"]
        for engine, table in tables.items():
            for key, result in table.items():
                if result != expected.get(key): failures += 1; print(f"{key[0]} {key[1]}: {engine} has {result}, but baseline {expected.get(key)}")
            wanted = [k for k in expected if engine != "binaryen" or k[0] in for_binaryen]
            if missing := [k for k in wanted if k not in table]: failures += 1; print(f"{engine} lacks {missing[:5]}")
            kinds = collections.Counter(r if r.startswith("trap") else "result" for r in table.values() if r)
            print(f"{engine}: {len(table)} calls, " + ", ".join(f"{n} {k}" for k, n in sorted(kinds.items())))

        for i, (what, (engines, _)) in enumerate(UNSUPPORTED.items()):
            path = os.path.join(new, f"u{i}")
            accepts = {"v8": run(*d8, new, f"u{i}").returncode == 0, "binaryen": run(binaryen, "-all", path + ".wasm", "-q").returncode == 0}
            for engine, accepted in accepts.items():
                if accepted == (engine in engines.split()): failures += 1; print(f"{engine} {'now knows' if accepted else 'does not know'} {what}")
            print(f"not compared with {engines.replace(' ', ' and ')}: {what}")
    print("OK" if not failures else f"{failures} differences"); return 1 if failures else 0
sys.exit(main())
