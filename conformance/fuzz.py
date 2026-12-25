#!/usr/bin/env python3
"""Tries to break awsm with input that is almost right.

Changes modules, components, WAT and WIT at random and gives them to every parser and
validator. awsm must accept or reject each within bounds on time and memory. What
it accepts must still be valid after awsm encodes it, and modules must run the
same with both tiers. `wasm-tools` must agree about what is valid.

Starts from files that `wasm-tools smith`, dense.py, unwinding.py, bounds.py and sharing.py generate, and from those in
the directories given with --seeds. Input depends only on --seed and on them.
With --shared-everything, all of it allows the shared-everything-threads proposal,
which only modules and WAT are tried with.
Needs `wasm-tools` on PATH (or WASM_TOOLS).
"""
import argparse, collections, concurrent.futures as futures, os, random, re, shutil, subprocess, sys, tempfile, time

import bounds, dense, mutate, sharing, unwinding

KINDS = ["core", "component", "wat", "component.wat", "wit"]
# What awsm implements.
FEATURES = {"core": "wasm3,threads", "component": "all"}
# Read-modify-write instructions of shared-everything-threads on objects, after the
# prefix 0xFE. wasm-tools 1.264 has their ordering once, the proposal twice.
MODIFY = rb"\xFE[\x51-\x57\x5A\x5B\x60-\x66\x6B-\x71]"
# Where wasm-tools is known to differ from the specification or from what awsm
# promises: the extension, what the file has to contain and why that is fine.
DIFFERENCES = [
    (".wat", rb"\A[^(]*\Z", "a file without fields, which is a module because the parentheses around fields may be left out"),
    (".wat", rb"\((data|elem)(\s|\(;.*?;\)|\$\S+)*\d", "a bare index in an active segment, from before there was `(memory 0)`"),
    (".wat", rb"\\u\{[0-9a-fA-F_]*(__|_\})|\\u\{_", "misplaced underscores in an escaped character"),
    (".wat", rb"""\(@[^\s"();]+\"""", "a string right after the name of an annotation, which the specification allows"),
    (".component.wat", rb"\A(\s|;;[^\n]*|\(;.*?;\))*(\((?!component)|\Z)", "what is not in `(component)` is a core module to wasm-tools"),
    (".component.wat", rb"\(type \w+\) \((param|result)", "a function type written twice, differently, in the type of a module"),
    (".component.wat", rb"\(canon lower [$\d]", "an index that is not in `(func)`, as the grammar of components has it"),
    (".wit", rb"package\s+[^;{]*:[^;{]*:", "nested namespaces, which wasm-tools does not know"),
    (".wit", rb"@\d+\.\d+\.\d+[-+][;\s{/]", "an empty pre-release or build, which semantic versions cannot have"),
    (".wit", rb"[@=]\s*\d+\.\d+\.\d+[-+][\w.+-]*\.[a-z]\w*", "a word after a dot in the pre-release of a version, which wasm-tools takes for something else"),
    (".wit", rb"@external-id\([^)]*\)\s*use\b", "an external id on `use`, which wasm-tools ignores"),
]
# Files of each kind to start from.
MAX_SEEDS = 3000
# Bounds for one file. Machines that run CI are slow and have other things to do.
SECONDS, MEGABYTES = 20, 1500

# What wasm-tools 1.264 rejects, but the overview of shared-everything-threads and
# newer versions allow: its message, the instruction there and what is allowed.
OLDER = [
    (r"only allows (`i32`, `i64` and )?subtypes of `(any|eq)ref`", rb"\xFE[\x4F\x50\x56-\x5C\x5F\x65-\x67\x6A\x70\x71]", "references to shared and to unshared objects anywhere"),
    (r"type mismatch: expected \(ref null \$type\), found (\((ref|shared)|eqref|i31ref|structref|arrayref|nullref)", rb"\xFE[\x57\x5B\x66\x71]", "comparing with any `eqref`"),
    (r"indirect calls must go through a table with type <= funcref", rb"[\x11\x13]", "indirect calls through a table of shared functions"),
    (r"shared functions cannot access unshared functions", rb"[\x02-\x04\x06\x1F]", "unshared types for blocks in shared functions"),
]
# The other way around, what awsm says about locals, which have to be shared in shared
# functions, and about what shared globals start with. The overview does not mention
# the latter. awsm treats it like shared segments in the tests of the proposal.
UNCHECKED = r"^function \d+: something shared or thread-local must have a shared type|^shared functions cannot use the unshared global"

# What wasm-tools 1.264 does not know at all, in the text format and as bytes: wait
# queues, `publish`, thread-local globals, and orderings of accesses to memories. The
# bytes can also mean something else, so they count only if it has one of these problems.
UNREADABLE = r"invalid value type|unknown 0xfe|illegal opcode|unknown opcode|heap type|leading byte|mutability|memop|memory order|unexpected"
UNKNOWN = [
    (".wat", rb"waitqueue|thread_local|\bpublish\b|\b(struct|array|global|table)\.wait\b|\bmemory\.wait(32|64)\b"
             rb"|\b(i32|i64)\.atomic\.[\w.]+(\s|\(;.*?;\)|\$\S+)+(acqrel|seqcst)|\batomic\.fence(\s|\(;.*?;\))+(acqrel|seqcst)"),
    (".wasm", rb"[\x5B\x5C]|\xFE[\x05-\x0C\x0F]|\xFE\x03\x01|\xFE[\x10-\x4E][\x10-\x1F\x50-\x5F]|[\x64-\x7F][\x04\x05]"),
]


def kind_of(name, data):
    if name.endswith(".wit"):
        return "wit"
    if name.endswith((".wat", ".wast")):
        return "component.wat" if re.match(rb"\s*(;;[^\n]*\s*)*\(component", data) else "wat"
    return "core" if data[4:8] == b"\1\0\0\0" else "component"


def for_tools(data):
    """*data*, a module as awsm reads it, with the older encodings that wasm-tools 1.264 has for shared-everything-threads."""
    if "shared-everything-threads" not in FEATURES["core"] or data[4:8] != b"\1\0\0\0":
        return data
    data = re.sub(b"(" + MODIFY + rb")\x11", b"\\1\x01", data, flags=re.S)
    return data.replace(b"\xFB\x1F", b"\xFE\x72")


def smith(tools, pick):
    """A random module, some of whose functions are sometimes invalid."""
    options = [
        "--ensure-termination", "--gc-enabled=true", "--exceptions-enabled=true", "--tail-call-enabled=true", "--memory64-enabled=true",
        "--threads-enabled=true", "--relaxed-simd-enabled=true", "--custom-page-sizes-enabled=false", "--wide-arithmetic-enabled=false",
        "--export-everything=true", "--canonicalize-nans=true", "--max-memories=3", "--max-tables=3",
        f"--shared-everything-threads-enabled={str('shared-everything-threads' in FEATURES['core']).lower()}",
        f"--allow-invalid-funcs={str(pick.random() < .3).lower()}", f"--max-instructions={pick.choice([30, 200])}"]
    process = subprocess.run([tools, "smith", *options], input=pick.randbytes(pick.choice([200, 1000, 4000])), capture_output=True)
    return process.stdout if process.returncode == 0 else None


def smith_package(tools, pick):
    """The text of random WIT packages, and a component for one of their worlds. Either can be None."""
    def tool(*arguments, data=None):
        process = subprocess.run([tools, *arguments], input=data, capture_output=True)
        return process.stdout if process.returncode == 0 else None
    with tempfile.TemporaryDirectory() as directory:
        package, module = os.path.join(directory, "package.wasm"), os.path.join(directory, "module.wasm")
        tool("wit-smith", "-o", package, data=pick.randbytes(3000))
        text = tool("component", "wit", package)
        world = re.search(rb"^world ([\w-]+)", text or b"", re.M)
        if not world:
            return text, None
        tool("component", "embed", "--dummy", "-w", world[1].decode(), package, "-o", module)
        # What is in annotations does not matter to awsm, but does to wasm-tools.
        return text, tool("strip", "-", data=tool("component", "new", module))


def gather(tools, runner, directories, count, seed, pool):
    """Files to start from, by kind."""
    seeds = collections.defaultdict(list)
    for directory in directories:
        for root, folders, names in os.walk(directory):
            folders.sort()
            for name in sorted(names):
                path = os.path.join(root, name)
                if name.endswith((".wasm", ".wat", ".wit")) and 8 < os.path.getsize(path) < 20_000:
                    with open(path, "rb") as file:
                        data = file.read()
                    seeds[kind_of(name, data)].append(data)
    picks = [random.Random(f"{seed} seed {number}") for number in range(count)]
    for number, data in enumerate(pool.map(lambda pick: smith(tools, pick), picks)):
        if data:
            seeds["core"].append(data)
    for text, component in pool.map(lambda pick: smith_package(tools, pick), picks):
        seeds["wit"] += [text] if text else []
        seeds["component"] += [component] if component else []
    for number in range(count // 4):
        seeds["wat"].append(dense.module(seed + number).encode())
        seeds["wat"].append(bounds.module(seed + number).encode())
        seeds["wat"].append(unwinding.module(seed + number).encode())
        if "shared-everything-threads" in FEATURES["core"]:
            seeds["wat"].append(sharing.module(random.Random(f"{seed} sharing {number}"), "awsm").encode())
            # wasm-tools could not encode it.
            with tempfile.NamedTemporaryFile(suffix=".wat") as file:
                file.write(seeds["wat"][-1])
                file.flush()
                seeds["core"].append(subprocess.run([runner, "--encode", file.name], check=True, stdout=subprocess.PIPE).stdout)
    text = lambda data: subprocess.run([tools, "print", "-"], input=for_tools(data), capture_output=True).stdout
    for kind, target in (("core", "wat"), ("component", "component.wat")):
        some = seeds[kind][::max(1, len(seeds[kind]) // 1000)]
        seeds[target] += [printed for printed in pool.map(text, some) if printed]
    return seeds


def keep_valid(runner, seeds, seed, directory, pool):
    """Drops most of the invalid files, from which few steps lead anywhere new. Returns the others, and what fails already."""
    pick, paths = random.Random(seed), {}
    for kind, files in seeds.items():
        for number, data in enumerate(pick.sample(files, min(len(files), MAX_SEEDS))):
            path = os.path.join(directory, f"seed{number}-{kind.split('.')[0]}.{'wasm' if kind in ('core', 'component') else kind}")
            with open(path, "wb") as file:
                file.write(data)
            paths[path] = kind, data
    names, kept, failures = list(paths), collections.defaultdict(list), []
    for results in pool.map(lambda batch: run(runner, batch), [names[i:i + 50] for i in range(0, len(names), 50)]):
        for path, (verdict, message) in results.items():
            kind, data = paths[path]
            if verdict == "BUG":
                failures.append((path, message))
            if verdict != "rejected" or len(data) % 10 == 0:
                kept[kind].append(data)
    return kept, failures


def generate(seeds, kind, number, seed, directory):
    pick = random.Random(f"{seed} {kind} {number}")
    data, other = pick.choice(seeds[kind]), pick.choice(seeds[kind])
    if kind in ("core", "component"):
        for _ in range(pick.choice([1, 1, 2, 3])):
            data = mutate.mutate_binary(pick, data, other)
        extension = "wasm"
    else:
        data = mutate.mutate_text(pick, data.decode("utf8", "replace"), other.decode("utf8", "replace"), kind != "wit").encode("utf8", "replace")
        extension = kind
    path = os.path.join(directory, f"{number}-{kind.split('.')[0]}.{extension}")
    with open(path, "wb") as file:
        file.write(data)
    return path


def run(runner, paths):
    """Runs awsm on *paths*, again without the ones that stop it. Returns {path: (verdict, message)}."""
    results, base = {}, 0
    while paths:
        process = subprocess.Popen([*runner, *paths], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        try:
            output, errors = process.communicate(timeout=SECONDS + 2 * len(paths))
            end = f"exit status {process.returncode}: {errors.decode('utf8', 'replace')[-400:]}"
        except subprocess.TimeoutExpired:
            process.kill()
            output, _ = process.communicate()
            end = "takes too long"
        current, peak = None, 0
        for line in output.decode("utf8", "replace").split("\n"):
            fields = line.split("\t")
            if fields[0] == "START" and len(fields) == 2:
                current = fields[1]
            elif fields[0] == "DONE" and len(fields) == 6:
                verdict, message, elapsed, memory = fields[2], fields[3], int(fields[4]), int(fields[5]) // 1024
                if elapsed > SECONDS * 1000:
                    verdict, message = "BUG", f"took {elapsed} ms"
                if memory - peak > MEGABYTES:
                    verdict, message = "BUG", f"took {memory - peak} MB"
                peak = max(peak, memory)
                results[fields[1]] = verdict, message
                current = None
        remaining = [path for path in paths if path not in results]
        if current:
            results[current] = "BUG", end
            remaining.remove(current)
        if len(remaining) == len(paths):
            sys.exit(f"The runner does not work: {end}")
        paths = remaining
    return results


def judge(tools, path):
    """What wasm-tools thinks: nil if *path* is valid, or why it is not."""
    if path.endswith(".wit"):
        command = [tools, "component", "wit", "--all-features", path]
    else:
        command = [tools, "validate", "--features", FEATURES["component" if "component" in os.path.basename(path) else "core"], "-"]
    try:
        with open(path, "rb") as file:
            data = for_tools(file.read())
        process = subprocess.run(command, input=data, capture_output=True, timeout=60)
    except subprocess.TimeoutExpired:
        return "timeout"
    return None if process.returncode == 0 else re.sub(r"\s+", " ", process.stderr.decode("utf8", "replace"))[:300]


def unknown(path, problem):
    """Whether *problem*, which wasm-tools has with *path*, is that it does not know something."""
    if path.endswith(".wasm") and not re.search(UNREADABLE, problem):
        return False
    with open(path, "rb") as file:
        data = file.read()
    return "shared-everything-threads" in FEATURES["core"] and any(path.endswith(extension) and re.search(pattern, data, re.S) for extension, pattern in UNKNOWN)


def explained(path):
    """Whether a disagreement about *path* is one of DIFFERENCES."""
    with open(path, "rb") as file:
        data = file.read()
    return any(path.endswith(extension) and re.search(pattern, data, re.S) for extension, pattern, _ in DIFFERENCES)


def outdated(tools, path, problem):
    """Whether *problem*, which wasm-tools has with *path*, is one of OLDER."""
    found = re.search(r"\(at offset 0x([0-9a-f]+)\)", problem)
    rules = [instruction for message, instruction, _ in OLDER if re.search(message, problem)]
    if not found or not rules or "shared-everything-threads" not in FEATURES["core"]:
        return False
    with open(path, "rb") as file:
        data = for_tools(file.read())
    data = subprocess.run([tools, "parse", "-"], input=data, capture_output=True).stdout
    return any(re.match(instruction, data[int(found[1], 16):], re.S) for instruction in rules)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("runner", help="binary built from conformance/fuzz.cr")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--count", type=int, default=5000, help="files to try")
    parser.add_argument("--kinds", default="", help=f"what to try, of {','.join(KINDS)}")
    parser.add_argument("--shared-everything", action="store_true", help="allow the shared-everything-threads proposal")
    parser.add_argument("--seeds", action="append", default=[], help="directory with files to start from")
    parser.add_argument("--generate", type=int, default=200, help="modules to generate to start from")
    parser.add_argument("--keep", default="", help="directory for the files that fail")
    parser.add_argument("-j", type=int, default=os.cpu_count())
    parser.add_argument("--show", type=int, default=40, help="failures to print")
    options = parser.parse_args()
    tools = os.environ.get("WASM_TOOLS") or shutil.which("wasm-tools") or sys.exit("wasm-tools not found")
    runner, counts = [os.path.abspath(options.runner)], collections.Counter()
    if options.shared_everything:
        runner.append("--shared-everything")
        FEATURES["core"] += ",shared-everything-threads"
        DIFFERENCES.append((".wasm", MODIFY + rb"(?!\0|\x11)", "one ordering where the proposal has two"))
    with tempfile.TemporaryDirectory() as directory, futures.ThreadPoolExecutor(options.j) as pool:
        seeds = gather(tools, runner[0], options.seeds, options.generate, options.seed, pool)
        seeds, failures = keep_valid(runner, seeds, options.seed, directory, pool)
        kinds = (options.kinds or ("core,wat" if options.shared_everything else ",".join(KINDS))).split(",")
        missing = [kind for kind in kinds if not seeds[kind]]
        if missing:
            sys.exit(f"nothing to start from for {', '.join(missing)}")
        print("starting from", ", ".join(f"{len(seeds[kind])} {kind}" for kind in kinds), flush=True)
        paths = [generate(seeds, kinds[number % len(kinds)], number, options.seed, directory) for number in range(options.count)]
        batches = [paths[i:i + 50] for i in range(0, len(paths), 50)]
        results = {}
        for some in pool.map(lambda batch: run(runner, batch), batches):
            results.update(some)
        for path, problem in zip(paths, pool.map(lambda path: judge(tools, path), paths)):
            verdict, message = results[path]
            counts[os.path.basename(path).split("-")[1], verdict] += 1
            if verdict == "BUG":
                failures.append((path, message))
            elif (verdict == "accepted") == (problem is None):
                continue
            elif explained(path) or (outdated(tools, path, problem) or unknown(path, problem) if problem else re.search(UNCHECKED, message)):
                counts["explained", "difference"] += 1
            elif verdict == "accepted":
                failures.append((path, f"accepted, but wasm-tools says: {problem}"))
            else:
                failures.append((path, f"rejected, but wasm-tools accepts it: {message}"))
        if options.keep and failures:
            os.makedirs(options.keep, exist_ok=True)
            for path, _ in failures:
                shutil.copy(path, options.keep)
    for path, message in failures[:options.show]:
        print("FAILED", os.path.basename(path), message)
    for (name, verdict), count in sorted(counts.items()):
        print(f"{name:26}{verdict:10}{count:8}")
    print(f"{len(paths)} files, {len(failures)} failures, seed {options.seed}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
