#!/usr/bin/env python3
"""Compares awsm with itself and with wasmtime on random modules.

`wasm-tools smith` generates half of the modules and dense.py the others. Every function they export runs with random
arguments, compiled by each tier, with and without metering. Results, traps and
the state left behind must agree. A sample of the calls is repeated in wasmtime,
which must return the same or trap for the same reason.

Modules depend only on --seed, so failures can be reproduced. Needs `wasm-tools`
and `wasmtime` on PATH (or WASM_TOOLS and WASMTIME).
"""
import argparse, collections, concurrent.futures as futures, os, random, shutil, struct, subprocess, sys, tempfile

import dense

FEATURES = "gc=y,function-references=y,exceptions=y,tail-call=y,memory64=y,multi-memory=y,simd=y,extended-const=y,threads=y,shared-memory=y"
# What wasmtime calls the traps whose names differ.
REASONS = {"exception": "exception", "out of bounds table access": "table", "indirect call type mismatch": "type mismatch",
           "uninitialized element": "uninitialized", "unaligned atomic": "unaligned atomic",
           "expected shared memory": "non-shared memory"}


def tool(variable, name):
    return os.environ.get(variable) or shutil.which(name) or sys.exit(f"{name} not found")


def generate(tools, directory, number):
    """Writes module *number*, with features chosen by chance."""
    pick = random.Random(number)
    path = os.path.join(directory, f"{number}.wasm")
    if number % 2:
        subprocess.run([tools, "parse", "-", "-o", path], input=dense.module(number).encode(), check=True)
        return path
    chance = lambda probability: str(pick.random() < probability).lower()
    command = [
        tools, "smith", "--ensure-termination", "-o", path, "--max-imports=0", "--export-everything=true", "--canonicalize-nans=true",
        "--gc-enabled=" + chance(.6), "--exceptions-enabled=" + chance(.5), "--tail-call-enabled=" + chance(.6),
        "--simd-enabled=" + chance(.6), "--memory64-enabled=" + chance(.3), "--allow-start-export=" + chance(.2),
        "--disallow-traps=" + chance(.4), "--reference-types-enabled=true", "--bulk-memory-enabled=true", "--multi-value-enabled=true",
        "--extended-const-enabled=true", "--relaxed-simd-enabled=false", "--threads-enabled=" + chance(.4), "--wide-arithmetic-enabled=false",
        "--custom-page-sizes-enabled=false", "--generate-custom-sections=false", "--min-funcs=3", "--max-memories=3", "--max-tables=3",
        "--max-memory32-bytes=2000000", "--max-memory64-bytes=2000000", "--max-table-elements=1000",
        f"--max-instructions={pick.choice([50, 300, 1000])}"]
    subprocess.run(command, input=pick.randbytes(pick.choice([500, 3000, 12000])), check=True, capture_output=True)
    return path


def run(runner, paths):
    """Runs awsm on *paths*. Returns its calls and what went wrong."""
    try:
        process = subprocess.run([runner, *paths], capture_output=True, timeout=300)
        output, end = process.stdout, f"exit status {process.returncode}: {process.stderr.decode('utf8', 'replace')[-500:]}"
    except subprocess.TimeoutExpired as error:
        output, end = error.stdout or b"", "timeout"
    calls, problems, done = [], [], 0
    for line in output.decode("utf8", "replace").split("\n"):
        fields = line.split("\t")
        if fields[0] == "DONE":
            done += 1
        elif fields[0] == "DIFF":
            problems.append(line)
        elif len(fields) == 4 and fields[1]:
            calls.append(fields)
    if done + sum(1 for line in problems if "\t\t\t" in line) < len(paths):
        problems.append(f"{paths[done] if done < len(paths) else paths[-1]}: runner stopped early, {end}")
    return calls, problems


def argument(text):
    kind, bits = text.split(":")
    bits = int(bits)
    if kind == "f32":
        return repr(struct.unpack("<f", struct.pack("<I", bits))[0])
    if kind == "f64":
        return repr(struct.unpack("<d", struct.pack("<Q", bits))[0])
    width = {"i32": 32, "i64": 64}.get(kind)
    return str(bits - (1 << width) if width and bits >> (width - 1) else bits)


def same(expected, actual):
    kind, bits = expected.split(":")
    if bits == "nan":
        return actual.lower() == "nan"
    if kind == "v128":
        return actual == bits
    if kind in ("i32", "i64"):
        return actual == argument(expected)
    format, whole = ("<f", "<I") if kind == "f32" else ("<d", "<Q")
    return struct.pack(format, float(actual)) == struct.pack(whole, int(bits))


def compare(wasmtime, call):
    """Repeats a call in wasmtime. Returns "same", why it cannot be compared, or a problem."""
    path, name, arguments, expected = call
    if "v128" in arguments or "ref" in expected or not name.isprintable() or name.startswith("-") or "\ufffd" in name:
        return "not expressible on wasmtime's command line", None
    command = [wasmtime, "run", "-W", FEATURES, "-W", "max-memory-size=6553600,max-table-elements=100000", "--invoke", name, path]
    process = subprocess.run(command + [argument(text) for text in arguments.split()], capture_output=True, timeout=60)
    output, error = process.stdout.decode("utf8", "replace"), process.stderr.decode("utf8", "replace")
    if "GC heap out of memory" in error:
        return "exceeds wasmtime's heap limit", None
    if expected == "trap allocation size too large":
        return "exceeds the runner's array limit", None
    if expected == "exception" or expected.startswith("trap "):
        reason = expected.removeprefix("trap ")
        if "null" in reason:
            reason = "null"
        if process.returncode and REASONS.get(reason, reason) in error:
            return "same", None
    elif process.returncode == 0:
        actual = output.split()
        if len(actual) == len(expected.split()) and all(map(same, expected.split(), actual)):
            return "same", None
    return "different", f"{path} {name!r} ({arguments}): awsm {expected!r}, wasmtime {(output + error[-300:]).strip()!r}"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("runner", help="binary built from conformance/differential.cr")
    parser.add_argument("--seed", type=int, default=1, help="number of the first module")
    parser.add_argument("--count", type=int, default=3000, help="modules to generate")
    parser.add_argument("--sample", type=int, default=3000, help="calls to repeat in wasmtime")
    parser.add_argument("--keep", help="directory for the modules, instead of a temporary one")
    options = parser.parse_args()
    tools, wasmtime, runner = tool("WASM_TOOLS", "wasm-tools"), tool("WASMTIME", "wasmtime"), os.path.abspath(options.runner)
    with tempfile.TemporaryDirectory() as temporary, futures.ThreadPoolExecutor() as pool:
        directory = options.keep or temporary
        os.makedirs(directory, exist_ok=True)
        numbers = range(options.seed, options.seed + options.count)
        paths = list(pool.map(lambda number: generate(tools, directory, number), numbers))
        batches = [paths[i:i + 25] for i in range(0, len(paths), 25)]
        calls, problems = [], []
        for some, bad in pool.map(lambda batch: run(runner, batch), batches):
            calls += some
            problems += bad
        returned = [call for call in calls if not call[3].startswith("trap ")]
        trapped = [call for call in calls if call[3].startswith("trap ") and not call[3].endswith("exhausted")]
        pick = random.Random(options.seed)
        sample = pick.sample(returned, min(len(returned), options.sample * 2 // 3))
        sample += pick.sample(trapped, min(len(trapped), options.sample - len(sample)))
        outcomes = collections.Counter()
        for outcome, problem in pool.map(lambda call: compare(wasmtime, call), sample):
            outcomes[outcome] += 1
            if problem:
                problems.append(problem)
    for problem in problems[:40]:
        print("FAILED", problem)
    print(f"{len(paths)} modules, {len(calls)} calls in every configuration, {len(problems)} failures")
    print("wasmtime:", ", ".join(f"{count} {outcome}" for outcome, count in outcomes.most_common()))
    if not outcomes["same"]:
        sys.exit("nothing was compared")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
