"""Generates modules for what a store can share with the shared-everything-threads proposal:
atomic instructions on objects and memories, wait queues, and thread-local globals.
Only fuzz.py uses it. generators/sharing.cr is the same in Crystal."""

TYPES = """
  (type $s (shared (struct (field $i (mut i32)) (field $l (mut i64)) (field $r (mut (ref null (shared eq)))) (field $b (mut i8)) (field $h (mut i16)) (field $c i32))))
  (type $ai (shared (array (mut i32)))) (type $al (shared (array (mut i64))))
  (type $ar (shared (array (mut (ref null (shared eq)))))) (type $ab (shared (array (mut i8))))
"""
SETUP = """
  (global $s (mut (ref null $s)) (struct.new $s (i32.const 1) (i64.const 2) (ref.null (shared none)) (i32.const 3) (i32.const -1) (i32.const 2)))
  (global $s0 (mut (ref null $s)) (ref.null $s))
  (global $ai (mut (ref null $ai)) (array.new $ai (i32.const 1) (i32.const 3)))
  (global $al (mut (ref null $al)) (array.new $al (i64.const 1) (i32.const 3)))
  (global $ar (mut (ref null $ar)) (array.new_default $ar (i32.const 3)))
  (global $ab (mut (ref null $ab)) (array.new $ab (i32.const 200) (i32.const 3)))
  (global $q (mut (ref null (shared waitqueue))) (waitqueue.new))
  (global $q0 (mut (ref null (shared waitqueue))) (ref.null (shared nowaitqueue)))
  (memory $m 1 1 shared)
  ;; A number that tells references apart as far as they can be compared.
  (func $number (param $r (ref null (shared eq))) (result i64)
    (if (ref.is_null (local.get $r)) (then (return (i64.const 1))))
    (if (ref.test (ref (shared i31)) (local.get $r))
      (then (return (i64.extend_i32_s (i32.add (i32.const 100) (i31.get_s (ref.cast (ref (shared i31)) (local.get $r))))))))
    (i64.add (i64.const 2) (i64.extend_i32_u (ref.eq (local.get $r) (global.get $s)))))
"""

ONLY_AWSM = """
  (global $li (export "li") (thread_local mut i32) (i32.const 0)) (global $ll (thread_local mut i64) (i64.const 0))
  (global $lr (thread_local mut (ref null (shared eq))) (ref.null (shared none)))
  (global $lv (export "lv") (thread_local mut v128) (v128.const i64x2 0 0))
  (global $gi (shared mut i32) (i32.const 1)) (global $gl (shared mut i64) (i64.const 1)) (global $own (mut i32) (i32.const 1))
  (global $gr (shared mut (ref null (shared eq))) (ref.null (shared none)))
  (table $t shared 3 (ref null (shared eq))) (table $u 3 (ref null (shared eq)))
  (memory $n i64 1 1 shared)
"""

class Generator:
    """Functions without parameters, which each return a hash of what they saw."""
    def __init__(self, rng, engine):
        self.r = rng; self.binaryen = engine == "binaryen"; self.everything = engine == "awsm"

    def ordering(self): return self.r.choice(["seqcst", "acqrel"])
    def i32(self): return f"(i32.const {self.r.choice([0, 1, 1, 2, 3, -1, 255, 65535, 0x7fffffff, self.r.getrandbits(32)])})"
    def i64(self): return f"(i64.const {self.r.choice([0, 1, 1, 2, 3, -1, 1 << 32, self.r.getrandbits(64)])})"
    def ref(self): return self.r.choice(["(ref.null (shared none))", "(ref.i31_shared (i32.const 1))", "(ref.i31_shared (i32.const -1))", "(global.get $s)"])
    def value(self, kind): return {"i32": self.i32, "i64": self.i64, "ref": self.ref}[kind]()
    def queue(self): return "(global.get $q0)" if self.r.random() < 0.05 else "(global.get $q)"
    def timeout(self): return "(i64.const 0)" if self.binaryen else f"(i64.const {self.r.choice([0, 0, 1, 1000])})"
    def index(self): return f"(i32.const {self.r.choice([0, 1, 2] * 7 + [3, -1])})"

    def place(self):
        """Prefix of instructions, immediates, operands, kind of value, and whether it is packed."""
        if self.r.random() < 0.5:
            field, kind, packed = self.r.choice([("$i", "i32", 0), ("$l", "i64", 0), ("$r", "ref", 0), ("$b", "i32", 1), ("$h", "i32", 1)])
            return "struct", f"$s {field}", "(global.get $s0)" if self.r.random() < 0.04 else "(global.get $s)", kind, packed
        type, kind, packed = self.r.choice([("$ai", "i32", 0), ("$al", "i64", 0), ("$ar", "ref", 0), ("$ab", "i32", 1)])
        return "array", type, f"(global.get {type}) {self.index()}", kind, packed

    def hash(self, kind, code):
        number = {"i32": f"(i64.extend_i32_s {code})", "i64": code, "ref": f"(call $number {code})"}[kind]
        return f"(local.set $h (i64.xor (i64.rotl (local.get $h) (i64.const 7)) {number}))"

    def wait(self):
        while True:
            prefix, immediates, operands, kind, packed = self.place()
            if not packed and not (self.binaryen and prefix == "array"): break
        # The queue comes before the index.
        parts = operands.split(") ", 1)
        if len(parts) == 2 and prefix == "array": operands = f"{parts[0]}) {self.queue()} {parts[1]}"
        else: operands = f"{operands} {self.queue()}"
        # Mostly what it finds there
        found = f"({prefix}.get {immediates} {self.plain(prefix, immediates, parts, operands)})"
        expected = found if self.r.random() < 0.4 else self.value(kind)
        return self.hash("i32", f"({prefix}.wait {immediates} {operands} {expected} {self.timeout()})")

    def plain(self, prefix, immediates, parts, operands):
        return f"{parts[0]}) {parts[1]}" if len(parts) == 2 and prefix == "array" else operands.rsplit(" (global.get $q", 1)[0]

    def access(self):
        prefix, immediates, operands, kind, packed = self.place()
        sign = self.r.choice(["_s", "_u"]) if packed else ""
        ways = ["get", "set", "atomic.get", "atomic.set"] + ([] if packed else ["xchg", "cmpxchg"]) + (["rmw"] * 3 if kind != "ref" and not packed else [])
        way = self.r.choice(ways); o = self.ordering()
        if way == "get": return self.hash(kind, f"({prefix}.get{sign} {immediates} {operands})")
        if way == "set": return f"({prefix}.set {immediates} {operands} {self.value(kind)})"
        if way == "atomic.get": return self.hash(kind, f"({prefix}.atomic.get{sign} {o} {immediates} {operands})")
        if way == "atomic.set": return f"({prefix}.atomic.set {o} {immediates} {operands} {self.value(kind)})"
        if way == "rmw": way = self.r.choice(["add", "sub", "and", "or", "xor"])
        values = " ".join(self.value(kind) for _ in range(2 if way == "cmpxchg" else 1))
        return self.hash(kind, f"({prefix}.atomic.rmw.{way} {o} {immediates} {operands} {values})")

    def memory(self):
        kind, width = self.r.choice([("i32", 4), ("i64", 8), ("i32", 1), ("i32", 2), ("i64", 4)])
        full = width == {"i32": 4, "i64": 8}[kind]; bits = "" if full else str(width * 8); u = "" if full else "_u"
        address = self.r.choice([0, 8, 16, 65536 - width] * 5 + [1, 65536, -8]); o = self.ordering() if self.r.random() < 0.8 else ""
        way = self.r.choice(["load", "store", "add", "sub", "and", "or", "xor", "xchg", "cmpxchg"])
        if way == "load": return self.hash(kind, f"({kind}.atomic.load{bits}{u} {o} offset=8 (i32.const {address}))")
        if way == "store": return f"({kind}.atomic.store{bits} {o} (i32.const {address}) {self.value(kind)})"
        values = " ".join(self.value(kind) for _ in range(2 if way == "cmpxchg" else 1))
        return self.hash(kind, f"({kind}.atomic.rmw{bits}.{way}{u} {o} (i32.const {address}) {values})")

    def other(self):
        choices = [self.hash("i32", f"(waitqueue.notify {self.queue()} {self.i32()})"),
                   f"(atomic.fence {self.ordering()})",
                   self.hash("i32", "(ref.test (ref (shared waitqueue)) (global.get $q))"),
                   self.hash("i32", f"(ref.is_null {self.queue()})"),
                   f"(global.set $s (struct.new $s {self.i32()} {self.i64()} {self.ref()} {self.i32()} {self.i32()} {self.i32()}))",
                   self.hash("i32", "(struct.get $s $c (global.get $s))"), "(global.set $q (waitqueue.new))"]
        choices += [f"(global.set $s (publish (struct.new $s {self.i32()} {self.i64()} {self.ref()} {self.i32()} {self.i32()} {self.i32()})))"]
        return self.r.choice(choices)

    def elsewhere(self):
        """What only awsm knows: waiting for other places, and thread-local globals."""
        o = self.ordering(); index = self.index(); q = self.queue(); t = self.timeout()
        local, kind = self.r.choice([("$li", "i32"), ("$ll", "i64"), ("$lr", "ref")])
        shared, of = self.r.choice([("$gi", "i32"), ("$gl", "i64"), ("$gr", "ref"), ("$li", "i32"), ("$own", "i32")])
        return self.r.choice([
            self.hash("i32", f"(global.wait {shared} {q} {self.value(of)} {t})"),
            self.hash("i32", f"(table.wait {self.r.choice(['$t', '$t', '$u'])} {q} {index} {self.ref()} {t})"),
            self.hash("i32", f"(memory.wait32 $m {q} (i32.const {self.r.choice([0, 8, 4, 2, 65536])}) {self.i32()} {t})"),
            self.hash("i32", f"(memory.wait64 $n {q} (i64.const {self.r.choice([0, 8, 4, 65536])}) {self.i64()} {t})"),
            self.hash(kind, f"(global.get {local})"), f"(global.set {local} {self.value(kind)})",
            self.hash(kind, f"(global.atomic.rmw.xchg {o} {local} {self.value(kind)})"),
            self.hash(kind, f"(global.atomic.rmw.cmpxchg {o} {local} {self.value(kind)} {self.value(kind)})"),
            f"(global.set {shared} {self.value(of)})", f"(table.atomic.set {o} $t {index} {self.ref()})",
            f"(global.set $lv (i64x2.splat {self.i64()}))", self.hash("i64", "(i64x2.extract_lane 1 (global.get $lv))"),
        ])

    def statement(self):
        kinds = [self.access, self.wait, self.memory, self.other] + [self.elsewhere] * self.everything
        return self.r.choices(kinds, [5, 3, 2, 2, 8][:len(kinds)])[0]()

    def module(self):
        functions = "\n".join(
            f'  (func (export "f{i}") (result i64) (local $h i64)\n    ' + "\n    ".join(self.statement() for _ in range(self.r.randrange(1, 7))) + "\n    (local.get $h))"
            for i in range(20))
        return f"(module {TYPES} {SETUP} {ONLY_AWSM if self.everything else ''}\n{functions}\n)\n"

def module(rng, engine):
    """The text of a module for *engine*: "binaryen", "v8", or "awsm" for everything."""
    return Generator(rng, engine).module()
