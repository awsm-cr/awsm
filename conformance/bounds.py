#!/usr/bin/env python3
"""Generates modules that access memories, tables and arrays around their ends, use the
same address again and again, grow in between, and call and cast what may have the
wrong type. A check that is left out by mistake shows as a crash or as a difference
between the tiers. Prints the module for a seed.
"""
import random, sys

LOADS = {"i32": ["load", "load8_u", "load16_s"], "i64": ["load", "load32_u", "load8_s", "load16_u"], "f64": ["load"],
         "v128": ["load", "load8_splat", "load32x2_s", "load64_zero"]}
STORES = {"i32": ["store", "store8", "store16"], "i64": ["store", "store32", "store8"], "f64": ["store"], "v128": ["store"]}
VALUES = {"i32": "(local.get $x)", "i64": "(i64.extend_i32_u (local.get $x))", "f64": "(f64.convert_i32_u (local.get $x))",
          "v128": "(i32x4.splat (local.get $x))"}
TO_I32 = {"i32": "", "i64": "i32.wrap_i64", "f64": "i32.trunc_sat_f64_u", "v128": "i32x4.extract_lane 0"}
PAGE = 65536
ELEMENTS = 8


def address(pick, wide):
    """An address close to where accesses begin to fail, but not known to the compiler."""
    edge = pick.choice([PAGE] * 12 + [2 * PAGE, 0, 1 << 31, 1 << 32] + ([1 << 63, (1 << 64) - 1] if wide else []))
    bits = 64 if wide else 32
    zero = "(global.get $zero)" if bits == 32 else "(i64.extend_i32_u (global.get $zero))"
    return f"(i{bits}.add {zero} (i{bits}.const {(edge - pick.choice([1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 15, 16, 17, 20, 32, 33, 64])) % (1 << bits)}))"


def access(pick, memories):
    """Uses the address in a local, or one next to it, in a way that may trap."""
    memory = pick.randrange(len(memories))
    wide = memories[memory]
    local = f"${'w' if wide else 'a'}{pick.randrange(2)}"
    offset = pick.choice([0, 1, 2, 3, 4, 5, 6, 7, 8] * 4 + [15, 16, PAGE - 4, (1 << 32) - 1] + ([1 << 32, (1 << 64) - 8] if wide else []))
    kind = pick.choice(list(LOADS))
    if pick.random() < .35:
        name = pick.choice(STORES[kind])
        return f"({kind}.{name} {memory} offset={offset} (local.get {local}) {VALUES[kind]})"
    name = pick.choice(LOADS[kind])
    value = f"({kind}.{name} {memory} offset={offset} (local.get {local}))"
    if TO_I32[kind]:
        value = f"({TO_I32[kind]} {value})"
    return f"(local.set $x (i32.add (i32.mul (local.get $x) (i32.const 31)) {value}))"


def statement(pick, memories, depth=2):
    chance = pick.random()
    index = f"(i32.and (i32.add (local.get $x) (i32.const {pick.randrange(ELEMENTS)})) (i32.const {pick.choice([7, 7, 7, 8, 15])}))"
    if chance < .5:
        return access(pick, memories)
    if chance < .62:
        wide = pick.random() < .5
        return f"(local.set ${'w' if wide else 'a'}{pick.randrange(2)} {address(pick, wide)})"
    if chance < .66:
        memory = pick.randrange(len(memories))
        kind = "i64" if memories[memory] else "i32"
        return f"(drop (memory.grow {memory} ({kind}.const {pick.choice([0, 1, 1, 3, -1])})))"
    if chance < .70:
        return f"(local.set $x (array.get $ints (local.get $ints) {index}))"
    if chance < .74:
        return f"(array.set $ints (local.get $ints) {index} (local.get $x))"
    if chance < .78:
        return f"(local.set $x (call_indirect $functions (type ${pick.choice(['to_int', 'sub_int'])}) (local.get $x) {index}))"
    if chance < .82:
        type = pick.choice(["point", "pixel"])
        return f"(local.set $x (struct.get ${type} 0 (ref.cast (ref ${type}) (table.get $things {index}))))"
    if chance < .85:
        return f"(table.set $things {index} {pick.choice(['(ref.null any)', '(ref.i31 (local.get $x))', '(struct.new $point (local.get $x))', '(struct.new $pixel (local.get $x) (i64.const 5))'])})"
    if chance < .86:
        return f"(struct.set $pixel 1 (ref.cast (ref $pixel) (table.get $things {index})) (i64.extend_i32_u (local.get $x)))"
    if chance < .88:
        return f"(drop (table.grow $things (ref.null any) (i32.const {pick.choice([0, 1, 7, -1])})))"
    if not depth:
        return "(nop)"
    inside = " ".join(statement(pick, memories, depth - 1) for _ in range(pick.randint(1, 5)))
    if chance < .95:
        return f"(if (i32.and (local.get $x) (i32.const {pick.choice([1, 2, 4])})) (then {inside}))"
    return f"(local.set $n (i32.const 0)) (loop $l{depth} {inside} (br_if $l{depth} (i32.lt_u (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 3))))"


def module(seed):
    pick = random.Random(f"bounds {seed}")
    # Whether each memory has 64-bit addresses.
    memories = [pick.random() < .4 for _ in range(pick.choice([1, 1, 2, 3]))]
    lines = [f"(memory {'i64 ' if wide else ''}1 {pick.choice([1, 2, 3])})" for wide in memories]
    for number in range(20):
        body = "\n  ".join(statement(pick, memories) for _ in range(pick.randint(3, 10)))
        lines.append(f"""(func (export "f{number}") (param $x i32) (result i32)
  (local $a0 i32) (local $a1 i32) (local $w0 i64) (local $w1 i64) (local $n i32) (local $ints (ref $ints))
  (local.set $a0 {address(pick, False)}) (local.set $a1 {address(pick, False)})
  (local.set $w0 {address(pick, True)}) (local.set $w1 {address(pick, True)})
  (local.set $ints (array.new $ints (i32.const 9) (i32.const {pick.choice([1, 7, 8])})))
  {body}
  (local.get $x))""")
    return f"""(module
(type $to_int (sub (func (param i32) (result i32)))) (type $sub_int (sub $to_int (func (param i32) (result i32)))) (type $nothing (func))
(type $ints (array (mut i32)))
(type $point (sub (struct (field i32)))) (type $pixel (sub $point (struct (field i32) (field (mut i64)))))
(table $functions funcref (elem $double $negate $nop $double $negate $double $double))
(table $things {ELEMENTS} 20 anyref)
(global $zero (mut i32) (i32.const 0))
(func $double (type $to_int) (i32.shl (local.get 0) (i32.const 1)))
(func $negate (type $sub_int) (i32.sub (i32.const 0) (local.get 0)))
(func $nop (type $nothing))
{chr(10).join(lines)}
)
"""


if __name__ == "__main__":
    print(module(int(sys.argv[1]) if len(sys.argv) > 1 else 0))
