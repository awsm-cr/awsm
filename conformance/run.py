#!/usr/bin/env python3
"""Runs an official WebAssembly testsuite against awsm and enforces the result.

`--suite core` is the one of the specification. `--suite threads` is that of the
threads proposal, which includes the core testsuite as it was some years ago. What
3.0 has changed since is in SUPERSEDED.

Every command in every .wast file is accounted for. Each file runs in its own
process, so a crash or hang fails that file's remaining commands instead of
hiding them. The run fails unless every command passes. There is deliberately no
list of known failures.

Needs `wasm-tools` on PATH (or WASM_TOOLS). The suites are pinned in SUITES.
"""
import argparse, collections, concurrent.futures as cf, contextlib, fcntl, json, os, shutil, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
SUITES = {"core": ("spec", "7296ef2a49f97948933a429d754ef3beb4a132ac"), "threads": ("threads", "cc535ada1aa21cfaa3cabf3ac73b89acef78a0a0")}
# Assertions of the threads suite that modules are rejected which WebAssembly 3.0
# allows, or rejects later. The rest of each file runs. Fails if one passes.
SUPERSEDED = {"core": {}, "threads": {
    "a module can have several memories, and instructions name one where a zero byte was":
        "binary:146 binary:166 binary:185 binary:204 binary:243 binary:262 binary:280 binary:298 "
        "imports:483 imports:487 imports:491 memory:14 memory:15",
    "constant expressions can read every global before them":
        "data:85 data:89 elem:171 elem:175 global:352 global:356",
    "sizes and offsets have 64 bits, which validation limits rather than the parser":
        "address:214 binary-leb128:218 binary-leb128:226 memory:84 memory:88 memory:92 "
        "simd/simd_address:144 simd/simd_address:152 table:28 table:32 table:36",
}}

def sh(*a, **k): return subprocess.run(a, check=True, **k)

@contextlib.contextmanager
def locked(work):
    with open(os.path.join(work, ".lock"), "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX); yield

def fetch(work, repository, ref):
    d = os.path.join(work, repository)
    if not os.path.isdir(os.path.join(d, ".git")):
        os.makedirs(d, exist_ok=True); sh("git", "init", "-q", d)
        sh("git", "-C", d, "remote", "add", "origin", f"https://github.com/WebAssembly/{repository}.git")
    if subprocess.run(["git", "-C", d, "cat-file", "-e", ref], stderr=subprocess.DEVNULL).returncode:
        sh("git", "-C", d, "fetch", "-q", "--depth", "1", "origin", ref)
    head = subprocess.run(["git", "-C", d, "rev-parse", "HEAD"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout.decode().strip()
    if head != ref or not os.path.isdir(os.path.join(d, "test", "core")):
        sh("git", "-C", d, "checkout", "-q", "--force", ref)
    return os.path.join(d, "test", "core")

def convert(core, out, tools):
    files = {}
    for root, _, names in os.walk(core):
        for n in sorted(names):
            if n.endswith(".wast"):
                p = os.path.join(root, n); key = os.path.relpath(p, core)[:-5].replace(os.sep, "/")
                files[key] = p
    def one(kv):
        key, p = kv; d = os.path.join(out, key.replace("/", "_")); j = os.path.join(d, "t.json")
        if not os.path.exists(j):
            os.makedirs(d, exist_ok=True)
            sh(tools, "json-from-wast", p, "-o", j + ".tmp", "--wasm-dir", d); os.rename(j + ".tmp", j)
        return key, j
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

def run_one(runner, key, path, mode, timeout):
    cmds = [(c["type"], c["line"]) for c in commands(path)]
    want = collections.Counter(cmds); fails = []; note = ""
    try:
        r = subprocess.run([runner, path, mode], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
        out, code = r.stdout.decode("utf8", "replace"), r.returncode
    except subprocess.TimeoutExpired as e:
        out, code = (e.stdout or b"").decode("utf8", "replace"), "timeout"
    seen = collections.Counter()
    for l in out.split("\n"):
        p = l.split("\t")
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
    a.add_argument("--mode", choices=["default", "metered", "baseline", "optimized", "encode", "text"], default="default", help="default: as users run it; metered: count instructions; baseline, optimized: compile everything with that tier; encode: re-encode every module with awsm and run the result; text: compile modules from `wasm-tools print` output with awsm's WAT parser")
    a.add_argument("--filter", default="", help="only files whose name contains this")
    a.add_argument("--only", default="", help="comma-separated command types")
    a.add_argument("--timeout", type=float, default=30); a.add_argument("-j", type=int, default=os.cpu_count())
    a.add_argument("-v", action="store_true", help="print each failure")
    o = a.parse_args()
    tools = os.environ.get("WASM_TOOLS") or shutil.which("wasm-tools") or sys.exit("wasm-tools not found")
    os.makedirs(o.work, exist_ok=True); 
    with locked(o.work):
        files = convert(fetch(o.work, *SUITES[o.suite]), os.path.join(o.work, "json" if o.suite == "core" else o.suite + "-json"), tools)
        if o.mode == "text": print_wat(files, tools)
    if o.filter: files = {k: v for k, v in files.items() if o.filter in k}
    only = set(filter(None, o.only.split(",")))
    superseded = {x for places in SUPERSEDED[o.suite].values() for x in places.split() if x.rsplit(":", 1)[0] in files}
    left_out = 0; tot = collections.Counter(); bad = collections.Counter(); got = set(); clean = 0; n = 0; reasons = collections.Counter()
    with cf.ThreadPoolExecutor(o.j) as ex:
        for key, cnt, fails in ex.map(lambda kv: run_one(os.path.abspath(o.runner), *kv, o.mode, o.timeout), sorted(files.items())):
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
    if o.suite == "threads": print(f"{left_out} superseded assertions left out")
    for x in superseded: got.add(f"{x} is listed in SUPERSEDED but passes")
    if not o.v:
        for x in sorted(got)[:40]: print("FAILED", x)
    print("OK" if not got else f"{len(got)} failures"); return 1 if got else 0
sys.exit(main())
