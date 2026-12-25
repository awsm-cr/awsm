#!/usr/bin/env python3
"""Runs an official WebAssembly testsuite against awsm and enforces the result.

`--suite core` is the one of the specification. `--suite threads` is that of the
threads proposal, which includes the core testsuite as it was some years ago. What
3.0 has changed since is in SUPERSEDED. `--suite shared-everything` has the tests of
the shared-everything-threads proposal and those that wasm-tools has for it, except
for scripts of components, which conformance/component of awsm-component-runtime runs.
For the parts that wasm-tools does not know it adds the tests of the proposal for
acquire-release atomics, those of Binaryen, and our own in shared-everything. The
runner converts those with the parser of awsm.

Every command in every .wast file is accounted for. Each file runs in its own
process, so a crash or hang fails that file's remaining commands instead of
hiding them. The run fails unless every command passes. There is deliberately no
list of known failures. It also fails if no function that the scripts of the suite call
contains some instruction, except for those in NEVER_CALLED.

Needs `wasm-tools` on PATH (or WASM_TOOLS). The suites are pinned in SUITES.
"""
import argparse, collections, concurrent.futures as cf, contextlib, fcntl, json, os, re, shutil, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
# Repository, commit, and what to run of it: a prefix of the names of scripts, and
# their directory or a single one.
SUITES = {
    "core": [("WebAssembly/spec", "7296ef2a49f97948933a429d754ef3beb4a132ac", {"": "test/core"})],
    "threads": [("WebAssembly/threads", "cc535ada1aa21cfaa3cabf3ac73b89acef78a0a0", {"": "test/core"})],
    "shared-everything": [
        ("WebAssembly/shared-everything-threads", "de560922268ca89fd3303776c5c1b8f123da2aec",
         {"proposal/": "test/core/shared-everything-threads/shared-everything-threads"}),
        ("bytecodealliance/wasm-tools", "c42b6f1e79b4aa64cc5fa570d4bcaba3139a5f2c",
         {"tools/": "tests/cli/shared-everything-threads",
          # These run without the proposal, and are to be rejected.
          **{f"off/{n}": f"tests/cli/missing-features/shared-everything-threads-{n}.wast" for n in ["arrays", "globals", "structs", "tables", "types"]}}),
        ("WebAssembly/acquire-release-atomics", "c232051c97a5fd463698fcfe82fb63ba6eed0eb0",
         {"orderings/": "test/core/acquire-release-atomics"}),
        # Version 134
        ("WebAssembly/binaryen", "33cc6e97e5e5af2e60536f7191d0cea41411917c",
         {f"binaryen/{n}": f"test/spec/{n}.wast" for n in ["waitqueue", "shared-array", "shared-i31", "shared-polymorphism", "shared-ref_eq", "shared-structs"]}),
        (None, None, {"awsm/": "shared-everything"}),
    ],
}
# Prefixes of scripts that wasm-tools cannot read.
CONVERTED = ("orderings/", "binaryen/", "awsm/")
# Scripts that are left out, and why.
LEFT_OUT = {
    "proposal/shared-builtins": "uses `thread.spawn`, which the proposal no longer has",
    "tools/builtins": "consists of components",
    "tools/descriptors": "needs the custom-descriptors proposal as well",
}
# Older spellings of the proposal that wasm-tools does not read.
SPELLINGS = {"shared-everything": [("acq_rel", "acqrel")]}
# The same for scripts that awsm converts: Binaryen lets read-modify-write instructions
# on objects have two orderings or none, and calls every null reference just that.
OUR_SPELLINGS = {
    "binaryen/waitqueue": [(r'("struct\.wait".*) "null ref"', r'\1 "null structure reference"'), (r'"null ref"', '"null reference"')],
    "binaryen/shared-structs": [(r"acqrel acqrel", "acqrel"), (r"(struct\.atomic\.rmw\.\w+) \$", r"\1 seqcst $")],
}
# Assertions of the threads suite that modules are rejected which WebAssembly 3.0
# allows, or rejects later. The rest of each file runs. Fails if one passes.
SUPERSEDED = {"core": {}, "shared-everything": {
    # The overview lets segments say themselves that they are shared. This test is
    # older, and takes that from the type of the elements. wasm-tools removed it.
    "only a segment declared as shared has to be initialized from shared globals": "proposal/shared-tables:50",
}, "threads": {
    "a module can have several memories, and instructions name one where a zero byte was":
        "binary:146 binary:166 binary:185 binary:204 binary:243 binary:262 binary:280 binary:298 "
        "imports:483 imports:487 imports:491 memory:14 memory:15",
    "constant expressions can read every global before them":
        "data:85 data:89 elem:171 elem:175 global:352 global:356",
    "sizes and offsets have 64 bits, which validation limits rather than the parser":
        "address:214 binary-leb128:218 binary-leb128:226 memory:84 memory:88 memory:92 "
        "simd/simd_address:144 simd/simd_address:152 table:28 table:32 table:36",
}}

# Instructions that no script of a suite calls, and why that is fine.
NEVER_CALLED = {"core": {
    f"i32x4.relaxed_trunc_{x}": "its script has no assertions, so awsm-runtime has a spec"
    for x in ["f32x4_s", "f32x4_u", "f64x2_s_zero", "f64x2_u_zero"]
}, "threads": {}, "shared-everything": {}}

def sh(*a, **k): return subprocess.run(a, check=True, **k)

@contextlib.contextmanager
def locked(work):
    with open(os.path.join(work, ".lock"), "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX); yield

def fetch(work, repository, ref, places):
    d = os.path.join(work, repository.split("/")[1])
    if not os.path.isdir(os.path.join(d, ".git")):
        os.makedirs(d, exist_ok=True); sh("git", "init", "-q", d)
        sh("git", "-C", d, "remote", "add", "origin", f"https://github.com/{repository}.git")
        if repository == "WebAssembly/binaryen":
            # Little of it is needed.
            sh("git", "-C", d, "config", "remote.origin.promisor", "true")
            sh("git", "-C", d, "config", "remote.origin.partialclonefilter", "blob:none")
            sh("git", "-C", d, "sparse-checkout", "set", "--no-cone", *(f"/{p}" for p in places.values()))
    if subprocess.run(["git", "-C", d, "cat-file", "-e", ref], stderr=subprocess.DEVNULL).returncode:
        sh("git", "-C", d, "fetch", "-q", "--depth", "1", "origin", ref)
    head = subprocess.run(["git", "-C", d, "rev-parse", "HEAD"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout.decode().strip()
    if head != ref or len(os.listdir(d)) < 2:
        sh("git", "-C", d, "checkout", "-q", "--force", ref)
    return d

def scripts(work, suite):
    """All scripts of a suite, by name."""
    files = {}
    for repository, ref, places in SUITES[suite]:
        d = fetch(work, repository, ref, places) if repository else HERE
        for prefix, place in places.items():
            base = os.path.join(d, place)
            if os.path.isfile(base): files[prefix] = base
            for root, _, names in os.walk(base):
                for n in sorted(names):
                    if n.endswith(".wast"):
                        p = os.path.join(root, n); files[prefix + os.path.relpath(p, base)[:-5].replace(os.sep, "/")] = p
    if suite == "shared-everything":
        for n in LEFT_OUT: del files[n]
    return files

def update_encoding(d):
    """wasm-tools 1.264 writes the ordering of a read-modify-write instruction on
    objects once, while the proposal, and newer versions, have it twice. It also has
    an older number for `ref.i31_shared`."""
    rmw = [*range(0x51, 0x58), 0x5A, 0x5B, *range(0x60, 0x67), *range(0x6B, 0x72)]
    for n in os.listdir(d):
        if not n.endswith(".wasm"): continue
        old = open(os.path.join(d, n), "rb").read(); new = old
        new = new.replace(b"\xFE\x72", b"\xFB\x1F")
        for op in rmw: new = new.replace(bytes([0xFE, op, 0x01]), bytes([0xFE, op, 0x11]))
        if new != old:
            with open(os.path.join(d, n), "wb") as f: f.write(new)

def convert(files, out, tools, spellings):
    def one(kv):
        key, p = kv; d = os.path.join(out, key.replace("/", "_")); j = os.path.join(d, "t.json")
        if not os.path.exists(j):
            os.makedirs(d, exist_ok=True)
            if spellings:
                text = open(p).read(); p = os.path.join(d, os.path.basename(p))
                for old, new in spellings: text = text.replace(old, new)
                with open(p, "w") as f: f.write(text)
            sh(tools, "json-from-wast", p, "-o", j + ".tmp", "--wasm-dir", d)
            if spellings:
                # Before it cannot read them any more.
                print_wat({key: j + ".tmp"}, tools)
                update_encoding(d)
            os.rename(j + ".tmp", j)
        return key, j
    with cf.ThreadPoolExecutor() as ex: return dict(ex.map(one, files.items()))

def convert_ourselves(files, out, runner):
    """Every time, because the result depends on awsm. Not in the directory of the
    others, so that several runs can do this at once."""
    def one(kv):
        d = os.path.join(out, kv[0].replace("/", "_")); os.makedirs(d, exist_ok=True)
        text = open(kv[1]).read(); p = os.path.join(d, "script.wast")
        for old, new in OUR_SPELLINGS.get(kv[0], []): text = re.sub(old, new, text)
        with open(p, "w") as f: f.write(text)
        sh(runner, "convert", p, d)
        return kv[0], os.path.join(d, "t.json")
    with cf.ThreadPoolExecutor() as ex: return dict(ex.map(one, files.items()))

def commands(path):
    """Yields every command of a converted script, including those of its threads."""
    todo = json.load(open(path))["commands"]
    while todo:
        c = todo.pop(0); yield c
        todo = c.get("commands", []) + todo

def print_wat(files, tools):
    todo = []
    for j in files.values():
        d = os.path.dirname(j)
        for c in commands(j):
            f = c.get("filename", "")
            if c["type"].startswith("module") and f.endswith(".wasm"):
                w = os.path.join(d, f); t = w[:-5] + ".wat"
                if not os.path.exists(t): todo.append((w, t))
    def one(x): sh(tools, "print", x[0], "-o", x[1])
    with cf.ThreadPoolExecutor() as ex: list(ex.map(one, todo))

def run_one(runner, key, path, mode, timeout, called, proposals=()):
    cmds = [(c["type"], c["line"]) for c in commands(path)]
    want = collections.Counter(cmds); fails = []; note = ""
    try:
        r = subprocess.run([runner, path, mode, *proposals], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
        out, code = r.stdout.decode("utf8", "replace"), r.returncode
    except subprocess.TimeoutExpired as e:
        out, code = (e.stdout or b"").decode("utf8", "replace"), "timeout"
    seen = collections.Counter()
    for l in out.split("\n"):
        p = l.split("\t")
        if p[0] == "CALLED": called.update(p[1:])
        if len(p) < 4 or p[0] != "CMD": continue
        k = (p[2], int(p[3])); seen[k] += 1
        if p[1] != "ok": fails.append((k, p[1], p[4] if len(p) > 4 else ""))
    for k, n in want.items():
        for _ in range(n - seen[k]): fails.append((k, "NOTRUN", f"process ended early ({code})"))
    if code != 0 and not fails: fails.append((("process", 0), "EXIT", str(code)))
    return key, len(cmds), fails

def main():
    a = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    a.add_argument("runner", help="binary built from conformance/wast_runner.cr")
    a.add_argument("--suite", choices=SUITES, default="core")
    a.add_argument("--work", default=os.path.join(HERE, ".work"))
    a.add_argument("--mode", choices=["default", "metered", "baseline", "optimized", "encode", "text"], default="default", help="default: as users run it; metered: count instructions; baseline, optimized: compile everything with that tier; encode: re-encode every module with awsm and run the result; text: compile modules from `wasm-tools print` output, or for converted scripts that of awsm, with awsm's WAT parser")
    a.add_argument("--filter", default="", help="only files whose name contains this")
    a.add_argument("--only", default="", help="comma-separated command types")
    a.add_argument("--timeout", type=float, default=30); a.add_argument("-j", type=int, default=os.cpu_count())
    a.add_argument("-v", action="store_true", help="print each failure")
    a.add_argument("--removed", default="", help="comma-separated instructions that this runner removes from modules, such as nop for an optimizer: that they are not called is no failure")
    o = a.parse_args()
    tools = os.environ.get("WASM_TOOLS") or shutil.which("wasm-tools") or sys.exit("wasm-tools not found")
    os.makedirs(o.work, exist_ok=True); 
    with locked(o.work):
        files = scripts(o.work, o.suite)
        ours = {k: p for k, p in files.items() if o.suite == "shared-everything" and k.startswith(CONVERTED)}
        files = convert({k: p for k, p in files.items() if k not in ours}, os.path.join(o.work, "json" if o.suite == "core" else o.suite + "-json"), tools, SPELLINGS.get(o.suite))
        if o.mode == "text": print_wat(files, tools)
    own = tempfile.TemporaryDirectory()
    files.update(convert_ourselves(ours, own.name, os.path.abspath(o.runner)))
    if o.filter: files = {k: v for k, v in files.items() if o.filter in k}
    only = set(filter(None, o.only.split(",")))
    superseded = {x for places in SUPERSEDED[o.suite].values() for x in places.split() if x.rsplit(":", 1)[0] in files}
    proposals = lambda key: ["shared-everything"] if o.suite == "shared-everything" and not key.startswith("off/") else []
    left_out = 0; tot = collections.Counter(); bad = collections.Counter(); got = set(); clean = 0; n = 0; reasons = collections.Counter()
    called = set()
    with cf.ThreadPoolExecutor(o.j) as ex:
        for key, cnt, fails in ex.map(lambda kv: run_one(os.path.abspath(o.runner), *kv, o.mode, o.timeout, called, proposals(kv[0])), sorted(files.items())):
            old = [f for f in fails if f[1] == "ACCEPTED" and f"{key}:{f[0][1]}" in superseded]
            fails = [f for f in fails if f not in old]; superseded -= {f"{key}:{f[0][1]}" for f in old}
            left_out += len(old); n += cnt - len(old); clean += not fails
            for (t, _), _, _ in old: tot[t] -= 1
            for (t, line), res, msg in fails:
                if only and t not in only: continue
                bad[t] += 1; got.add(f"{key}:{line}:{t}"); reasons[res] += 1
                if o.v: print(f"{key}:{line}\t{t}\t{res}\t{msg}")
            for c in commands(files[key]): tot[c["type"]] += 1
    for t in sorted(tot): print(f"{t:22}{tot[t]-bad[t]:7}/{tot[t]:<7}{100*(tot[t]-bad[t])/tot[t]:6.1f}%")
    b = sum(bad.values()); print(f"{'TOTAL':22}{n-b:7}/{n:<7}{100*(n-b)/max(n,1):6.1f}%   files clean {clean}/{len(files)}  {dict(reasons)}")
    if n == 0: sys.exit("no commands were run")
    if o.suite == "shared-everything":
        for name, reason in LEFT_OUT.items(): print(f"left out: {name}, which {reason}")
    if SUPERSEDED[o.suite]: print(f"{left_out} superseded assertions left out")
    for x in superseded: got.add(f"{x} is listed in SUPERSEDED but passes")
    if not o.filter:
        wanted = set(subprocess.run([os.path.abspath(o.runner), "instructions", o.suite], check=True, stdout=subprocess.PIPE).stdout.decode().split("\n")) - {""} - set(o.removed.split(","))
        never = NEVER_CALLED[o.suite].keys()
        gaps = [f"no script calls {x}" for x in sorted(wanted - called - never)] + [f"{x} is listed in NEVER_CALLED but called" for x in never & called]
        got.update(gaps)
        if o.v: print("\n".join(gaps))
        print(f"{len(wanted & called)}/{len(wanted)} instructions called")
    if not o.v:
        for x in sorted(got)[:40]: print("FAILED", x)
    print("OK" if not got else f"{len(got)} failures"); return 1 if got else 0
sys.exit(main())
