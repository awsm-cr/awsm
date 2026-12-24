#!/usr/bin/env python3
"""Runs the official WebAssembly core testsuite against awsm and enforces the result.

Every command in every .wast file is accounted for. Each file runs in its own
process, so a crash or hang fails that file's remaining commands instead of
hiding them. The run fails unless the set of non-passing commands is exactly
what `known_failures.txt` lists: new failures fail the build, and so do stale
entries, so the list can only shrink. An empty list means 100% coverage.

Needs `wasm-tools` on PATH (or WASM_TOOLS). The suite is pinned in SPEC_REF.
"""
import argparse, collections, concurrent.futures as cf, contextlib, fcntl, json, os, shutil, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
SPEC_REF = "7296ef2a49f97948933a429d754ef3beb4a132ac"

def sh(*a, **k): return subprocess.run(a, check=True, **k)

@contextlib.contextmanager
def locked(work):
    with open(os.path.join(work, ".lock"), "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX); yield

def fetch(work):
    d = os.path.join(work, "spec")
    if not os.path.isdir(os.path.join(d, ".git")):
        os.makedirs(d, exist_ok=True); sh("git", "init", "-q", d)
        sh("git", "-C", d, "remote", "add", "origin", "https://github.com/WebAssembly/spec.git")
    if subprocess.run(["git", "-C", d, "cat-file", "-e", SPEC_REF], stderr=subprocess.DEVNULL).returncode:
        sh("git", "-C", d, "fetch", "-q", "--depth", "1", "origin", SPEC_REF)
    head = subprocess.run(["git", "-C", d, "rev-parse", "HEAD"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout.decode().strip()
    if head != SPEC_REF or not os.path.isdir(os.path.join(d, "test", "core")):
        sh("git", "-C", d, "checkout", "-q", "--force", SPEC_REF)
    return os.path.join(d, "test", "core")

def convert(core, work, tools):
    out = os.path.join(work, "json"); files = {}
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

def print_wat(files, tools):
    todo = []
    for j in files.values():
        d = os.path.dirname(j)
        for c in json.load(open(j))["commands"]:
            f = c.get("filename", "")
            if c["type"].startswith("module") and f.endswith(".wasm"):
                w = os.path.join(d, f); t = w[:-5] + ".wat"
                if not os.path.exists(t): todo.append((w, t))
    def one(x): sh(tools, "print", x[0], "-o", x[1])
    with cf.ThreadPoolExecutor() as ex: list(ex.map(one, todo))

def run_one(runner, key, path, mode, timeout):
    cmds = [(c["type"], c["line"]) for c in json.load(open(path))["commands"]]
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
    a.add_argument("--work", default=os.path.join(HERE, ".work"))
    a.add_argument("--mode", choices=["unlimited", "default", "encode", "text"], default="unlimited", help="unlimited: no gas metering; default: ExecutionLimits.default (metered); encode: re-encode every module with awsm and run the result; text: compile modules from `wasm-tools print` output with awsm's WAT parser")
    a.add_argument("--filter", default="", help="only files whose name contains this")
    a.add_argument("--only", default="", help="comma-separated command types")
    a.add_argument("--known", default=None)
    a.add_argument("--update", action="store_true", help="rewrite the known-failures list")
    a.add_argument("--timeout", type=float, default=30); a.add_argument("-j", type=int, default=os.cpu_count())
    a.add_argument("-v", action="store_true", help="print each failure")
    o = a.parse_args(); known_path = o.known or os.path.join(HERE, f"known_failures_{o.mode}.txt")
    tools = os.environ.get("WASM_TOOLS") or shutil.which("wasm-tools") or sys.exit("wasm-tools not found")
    os.makedirs(o.work, exist_ok=True); 
    with locked(o.work):
        files = convert(fetch(o.work), o.work, tools)
        if o.mode == "text": print_wat(files, tools)
    if o.filter: files = {k: v for k, v in files.items() if o.filter in k}
    only = set(filter(None, o.only.split(",")))
    tot = collections.Counter(); bad = collections.Counter(); got = set(); clean = 0; n = 0; reasons = collections.Counter()
    with cf.ThreadPoolExecutor(o.j) as ex:
        for key, cnt, fails in ex.map(lambda kv: run_one(os.path.abspath(o.runner), *kv, o.mode, o.timeout), sorted(files.items())):
            n += cnt; clean += not fails
            for (t, line), res, msg in fails:
                if only and t not in only: continue
                bad[t] += 1; got.add(f"{key}:{line}:{t}"); reasons[res] += 1
                if o.v: print(f"{key}:{line}\t{t}\t{res}\t{msg}")
            for c in json.load(open(files[key]))["commands"]: tot[c["type"]] += 1
    for t in sorted(tot): print(f"{t:22}{tot[t]-bad[t]:7}/{tot[t]:<7}{100*(tot[t]-bad[t])/tot[t]:6.1f}%")
    b = sum(bad.values()); print(f"{'TOTAL':22}{n-b:7}/{n:<7}{100*(n-b)/max(n,1):6.1f}%   files clean {clean}/{len(files)}  {dict(reasons)}")
    if o.update:
        open(known_path, "w").write("".join(x + "\n" for x in sorted(got))); print("wrote", known_path); return 0
    known = {l.strip() for l in open(known_path)} - {""} if os.path.exists(known_path) else set()
    known = {k for k in known if k.rsplit(":", 2)[0] in files and (not only or k.rsplit(":", 1)[1] in only)}
    new, stale = sorted(got - known), sorted(known - got)
    for x in new[:40]: print("NEW FAILURE", x)
    for x in stale[:40]: print("NOW PASSES (remove from known failures)", x)
    if new or stale: print(f"{len(new)} new failures, {len(stale)} stale entries"); return 1
    print("OK" if not known else f"OK with {len(known)} known failures"); return 0
sys.exit(main())
