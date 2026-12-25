"""Generates modules like those compilers for real languages produce: functions
that compute with a few locals over and over, in straight lines, branches and
loops. `wasm-tools smith` rarely uses a local as both operand and result, or has
more values alive than there are registers.

The bits of a NaN may differ between machines and tiers. So wherever they could be
seen, NaNs are replaced by zero.
"""
import random

INT = ["add", "sub", "mul", "and", "or", "xor", "shl", "shr_s", "shr_u", "rotl", "rotr"]
DIVISION = ["div_s", "div_u", "rem_s", "rem_u"]
COMPARE = ["eq", "ne", "lt_s", "lt_u", "gt_s", "gt_u", "le_s", "le_u", "ge_s", "ge_u"]
FLOAT = ["add", "sub", "mul", "div", "min", "max"]
FLOAT_COMPARE = ["eq", "ne", "lt", "gt", "le", "ge"]
ROUND = ["abs", "neg", "ceil", "floor", "trunc", "nearest", "sqrt"]
TYPES = ["i32", "i64", "f32", "f64", "v128"]


def operations():
    """Every operation as (name, result type, operand types)."""
    found = []
    add = lambda result, operands, *names: found.extend((name, result, operands) for name in names)
    for t in ("i32", "i64"):
        add(t, [t, t], *(f"{t}.{op}" for op in INT))
        add("i32", [t, t], *(f"{t}.{op}" for op in COMPARE))
        add(t, [t], *(f"{t}.{op}" for op in ("clz", "ctz", "popcnt", "extend8_s", "extend16_s")))
        add("i32", [t], f"{t}.eqz")
        add(t, ["f32"], f"{t}.trunc_sat_f32_s", f"{t}.trunc_sat_f32_u")
        add(t, ["f64"], f"{t}.trunc_sat_f64_s", f"{t}.trunc_sat_f64_u")
        add("f32", [t], f"f32.convert_{t}_s", f"f32.convert_{t}_u")
        add("f64", [t], f"f64.convert_{t}_s", f"f64.convert_{t}_u")
    add("i32", ["i64"], "i32.wrap_i64")
    add("i64", ["i32"], "i64.extend_i32_s", "i64.extend_i32_u")
    add("i64", ["i64"], "i64.extend32_s")
    for t in ("f32", "f64"):
        add(t, [t, t], *(f"{t}.{op}" for op in FLOAT))
        add("i32", [t, t], *(f"{t}.{op}" for op in FLOAT_COMPARE))
        add(t, [t], *(f"{t}.{op}" for op in ROUND))
    add("f32", ["f64"], "f32.demote_f64")
    add("f64", ["f32"], "f64.promote_f32")
    v, vv = ["v128"], ["v128", "v128"]
    add("v128", vv, "v128.and", "v128.andnot", "v128.or", "v128.xor", "i8x16.swizzle", "i32x4.dot_i16x8_s", "i16x8.q15mulr_sat_s",
        "i8x16.narrow_i16x8_s", "i8x16.narrow_i16x8_u", "i16x8.narrow_i32x4_s", "i16x8.narrow_i32x4_u", "i8x16.avgr_u", "i16x8.avgr_u",
        "i8x16.shuffle 3 17 1 30 9 0 31 16 5 5 22 8 14 2 29 11")
    add("v128", ["v128"] * 3, "v128.bitselect")
    add("v128", v, "v128.not", "i8x16.popcnt", "i32x4.trunc_sat_f32x4_s", "i32x4.trunc_sat_f32x4_u", "f32x4.convert_i32x4_s",
        "f32x4.convert_i32x4_u", "f64x2.convert_low_i32x4_u", "i32x4.trunc_sat_f64x2_s_zero", "f64x2.promote_low_f32x4", "f32x4.demote_f64x2_zero")
    add("i32", v, "v128.any_true", "i8x16.bitmask", "i64x2.all_true", "i32x4.all_true")
    for shape, t in (("i8x16", "i32"), ("i16x8", "i32"), ("i32x4", "i32"), ("i64x2", "i64")):
        add("v128", vv, f"{shape}.add", f"{shape}.sub", f"{shape}.eq", f"{shape}.lt_s", f"{shape}.ge_s")
        add("v128", ["v128", "i32"], f"{shape}.shl", f"{shape}.shr_s", f"{shape}.shr_u")
        add("v128", v, f"{shape}.abs", f"{shape}.neg")
        add("v128", [t], f"{shape}.splat")
        add("v128", ["v128", t], f"{shape}.replace_lane 1")
        if shape != "i8x16":
            add("v128", vv, f"{shape}.mul")
        if shape != "i64x2":
            add("v128", vv, f"{shape}.min_u", f"{shape}.max_s", f"{shape}.gt_u")
        add(t, v, f"{shape}.extract_lane{'_s' if shape in ('i8x16', 'i16x8') else ''} 1")
    for shape, t in (("f32x4", "f32"), ("f64x2", "f64")):
        add("v128", vv, *(f"{shape}.{op}" for op in ("add", "sub", "mul", "div", "min", "max", "pmin", "pmax", "lt", "ne")))
        add("v128", v, *(f"{shape}.{op}" for op in ROUND))
        add("v128", [t], f"{shape}.splat")
        add("v128", ["v128", t], f"{shape}.replace_lane 1")
        add(t, v, f"{shape}.extract_lane 1")
    return found


BY_RESULT = {t: [op for op in operations() if op[1] == t] for t in TYPES}


ARITHMETIC = {f"{shape}.{op}" for shape in ("f32x4", "f64x2") for op in ("add", "sub", "mul", "div", "min", "max", "ceil", "floor", "trunc", "nearest", "sqrt")}


def without_nan(t, value):
    if t in ("f32", "f64"):
        return f"(select (local.tee $nan_{t} {value}) ({t}.const 0) ({t}.eq (local.get $nan_{t}) (local.get $nan_{t})))"
    return value


class Function:
    """A function that calls only the given ones, so that everything terminates."""

    def __init__(self, pick, callees):
        self.pick, self.callees = pick, callees
        self.types = pick.choice([["i32"], ["i32", "i64"], ["i32", "f64", "f32"], ["i32", "v128"], TYPES])
        self.locals = [t for t in self.types for _ in range(pick.choice([2, 3, 5, 12]))]
        pick.shuffle(self.locals)
        # The other locals start as zero.
        self.params = self.locals[:pick.randint(1, min(8, len(self.locals)))]
        self.result = pick.choice(self.types)
        self.counters = 0

    def local(self, t):
        return self.pick.choice([i for i, other in enumerate(self.locals) if other == t])

    def get(self, t):
        return f"(local.get {self.local(t)})"

    def constant(self, t):
        number = self.pick.choice([0, 1, 2, -1, 31, 255, 4096, 65535, -2147483648, 2147483647, self.pick.getrandbits(31)])
        return f"(v128.const i32x4 {number} 1 -1 7)" if t == "v128" else f"({t}.const {number})"

    def value(self, t, depth):
        pick, chance = self.pick, self.pick.random()
        if t not in self.types or chance < .06:
            return self.constant(t)
        if depth <= 0 or chance < .3:
            return self.get(t)
        if chance < .5:
            return f"(select {self.value(t, depth - 1)} {self.value(t, depth - 1)} {self.value('i32', depth - 1)})"
        if chance < .56:
            return f"(local.tee {self.local(t)} {self.value(t, depth - 1)})"
        if chance < .62:
            return f"({t}.load offset={pick.choice([0, 8, 1000])} {self.address(depth - 1)})"
        if chance < .64 and t in ("i32", "i64"):
            return f"({t}.{pick.choice(DIVISION)} {self.value(t, depth - 1)} ({t}.or {self.value(t, depth - 1)} ({t}.const 2)))"
        callees = [i for i, callee in enumerate(self.callees) if callee.result == t]
        if chance < .67 and callees:
            callee = pick.choice(callees)
            return f"(call {callee} {' '.join(self.value(param, 0) for param in self.callees[callee].params)})"
        name, _, operands = pick.choice(BY_RESULT[t])
        values = [self.value(operand, depth - 1) for operand in operands]
        if t == "v128":
            values = [without_nan(operand, value) for operand, value in zip(operands, values)]
        text = f"({name} {' '.join(values)})"
        shape = name.split(".")[0]
        if name in ARITHMETIC or "promote_low" in name or "demote_f64x2" in name:
            return f"(v128.and (local.tee $nan_v128 {text}) ({shape}.eq (local.get $nan_v128) (local.get $nan_v128)))"
        return text

    def address(self, depth):
        return f"(i32.and {self.value('i32', depth)} (i32.const 65520))"

    def statements(self, nesting):
        return "\n".join(self.statement(nesting) for _ in range(self.pick.randint(1, 6)))

    def statement(self, nesting):
        pick, chance = self.pick, self.pick.random()
        if chance < .12 and nesting:
            return f"(if {self.value('i32', 2)} (then {self.statements(nesting - 1)}) (else {self.statements(nesting - 1)}))"
        if chance < .2 and nesting:
            number, self.counters = self.counters, self.counters + 1
            return (f"(local.set $n{number} (i32.const {pick.randint(1, 5)})) (loop $l{number} {self.statements(nesting - 1)} "
                    f"(br_if $l{number} (local.tee $n{number} (i32.sub (local.get $n{number}) (i32.const 1)))))")
        if chance < .25 and nesting:
            return f"(block $b{nesting} {self.statements(nesting - 1)} (br_if $b{nesting} {self.value('i32', 2)}) {self.statements(nesting - 1)})"
        t = pick.choice(self.types)
        if chance < .32:
            return f"({t}.store {self.address(2)} {without_nan(t, self.value(t, 2))})"
        if chance < .4:
            a, b = self.local(t), self.local(t)
            return f"(local.get {a}) (local.get {b}) (local.set {a}) (local.set {b})"
        return f"(local.set {self.local(t)} {self.value(t, pick.randint(1, 3))})"

    def text(self, name):
        body = self.statements(3) + "\n" + self.statements(3)
        # What it computed is visible in memory.
        stores = "\n".join(f"({t}.store offset={i * 16} (i32.const 0) {without_nan(t, f'(local.get {i})')})" for i, t in enumerate(self.locals))
        params = "".join(f"(param {t})" for t in self.params)
        extra = "".join(f"(local {t})" for t in self.locals[len(self.params):]) + "".join(f"(local $n{i} i32)" for i in range(self.counters))
        extra += "(local $nan_f32 f32)(local $nan_f64 f64)(local $nan_v128 v128)"
        return f'(func (export "{name}") {params} (result {self.result}) {extra}\n{body}\n{stores}\n{self.get(self.result)})'


def module(seed):
    """The text of a module that depends only on *seed*."""
    pick, functions, texts = random.Random(seed), [], []
    for index in range(pick.randint(1, 4)):
        function = Function(pick, functions[:])
        texts.append(function.text(f"f{index}"))
        functions.append(function)
    return '(module (memory (export "memory") 2)\n' + "\n".join(texts) + ")"


if __name__ == "__main__":
    import sys
    print(module(int(sys.argv[1])))
