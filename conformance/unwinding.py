#!/usr/bin/env python3
"""Generates modules that throw and catch a lot while references are in locals.

What a handler sees of the locals is decided by the register allocator, and a wrong
reference is a way out of the sandbox. Functions only call those before them and
loops count down, so everything ends. Prints the module for a seed.
"""
import random, sys

INTS, REFS = 4, 4


class Function:
    def __init__(self, pick, index):
        self.pick, self.index, self.labels = pick, index, 0

    def label(self):
        self.labels += 1
        return f"$l{self.labels}"

    def int(self, depth=2):
        pick = self.pick
        simple = [f"(local.get $i{pick.randrange(INTS)})", f"(i32.const {pick.choice([0, 1, -1, 7, 1 << 30])})"]
        if depth == 0:
            return pick.choice(simple)
        a, b = self.int(depth - 1), self.int(depth - 1)
        return pick.choice(simple + [
            f"(i32.{pick.choice(['add', 'sub', 'mul', 'xor', 'lt_s', 'eq'])} {a} {b})",
            f"(call $value {self.ref(depth - 1)})", f"(ref.eq {self.ref(depth - 1)} {self.ref(depth - 1)})",
            f"(i32.trunc_sat_f64_s (f64.add (local.get $f) (f64.convert_i32_s {a})))"])

    def ref(self, depth=1):
        pick = self.pick
        simple = [f"(local.get $r{pick.randrange(REFS)})"] * 3 + ["(ref.null $s)"]
        if depth == 0:
            return pick.choice(simple)
        return pick.choice(simple + [f"(struct.new $s {self.int(depth - 1)} {self.ref(depth - 1)})", f"(call $next {self.ref(depth - 1)})"])

    def body(self, depth, size=None):
        return " ".join(self.statement(depth) for _ in range(size or self.pick.randint(1, 4)))

    def statement(self, depth):
        pick, i, r = self.pick, self.pick.randrange(INTS), self.pick.randrange(REFS)
        kinds = ["int", "int", "ref", "ref", "float", "throw", "throw_ref", "call", "call"]
        if depth:
            kinds += ["if", "loop", "catch", "catch", "catch_reference", "catch_all", "rethrow"]
        kind = pick.choice(kinds)
        if kind == "int":
            return f"(local.set $i{i} {self.int()})"
        if kind == "ref":
            return f"(local.set $r{r} {self.ref(2)})"
        if kind == "float":
            return f"(local.set $f (f64.convert_i32_s {self.int()}))"
        if kind == "throw":
            return f"(if {self.int()} (then (throw $number {self.int()})))"
        if kind == "throw_ref":
            return f"(if {self.int()} (then (throw $reference {self.ref()} {self.int()})))"
        if kind == "call":
            if not self.index:
                return "(call $collect)"
            return f"(local.set $i{i} (call $f{pick.randrange(self.index)} {self.int()} {self.ref()}))"
        if kind == "if":
            return f"(if {self.int()} (then {self.body(depth - 1)}) (else {self.body(depth - 1)}))"
        label = self.label()
        if kind == "loop":
            again = "(i32.and (i32.gt_s (global.get $fuel) (i32.const 0)) " + self.int() + ")"
            return f"(loop {label} (global.set $fuel (i32.sub (global.get $fuel) (i32.const 1))) {self.body(depth - 1)} (br_if {label} {again}))"
        inside = self.body(depth - 1)
        if kind == "catch":
            return f"(local.set $i{i} (block {label} (result i32) (try_table (catch $number {label}) {inside}) {self.int()}))"
        if kind == "catch_reference":
            return (f"(block {label} (result (ref null $s) i32) (try_table (catch $reference {label}) {inside}) {self.ref()} {self.int()}) "
                    f"(local.set $i{i}) (local.set $r{r})")
        if kind == "catch_all":
            return f"(block {label} (try_table (catch_all {label}) {inside}))"
        return (f"(local.set $x (block {label} (result exnref) (try_table (catch_all_ref {label}) {inside}) (ref.null exn))) "
                f"(if (i32.and (i32.eqz (ref.is_null (local.get $x))) {self.int()}) (then (throw_ref (local.get $x))))")

    def text(self):
        ints = " ".join(f"(local $i{n} i32)" for n in range(1, INTS))
        refs = " ".join(f"(local $r{n} (ref null $s))" for n in range(1, REFS))
        result = "(local.get $i0)"
        for n in range(1, INTS):
            result = f"(i32.add (i32.mul {result} (i32.const 31)) (local.get $i{n}))"
        for n in range(REFS):
            result = f"(i32.add (i32.mul {result} (i32.const 31)) (call $value (local.get $r{n})))"
        body = self.body(3, 6)
        if self.pick.random() < .6:
            # Handlers that are reached before anything is assigned.
            body = f"(block $end (try_table (catch_all $end) {body}))"
        return (f"(func $f{self.index} (export \"f{self.index}\") (param $i0 i32) (param $r0 (ref null $s)) (result i32) "
                f"{ints} {refs} (local $f f64) (local $x exnref)\n  {body}\n  {result})")


def module(seed):
    pick = random.Random(f"unwinding {seed}")
    functions = "\n".join(Function(pick, index).text() for index in range(pick.randint(2, 5)))
    return f"""(module
(type $s (struct (field $value i32) (field $next (ref null $s))))
(tag $number (param i32)) (tag $reference (param (ref null $s) i32))
(global $fuel (mut i32) (i32.const 300))
(func $value (param (ref null $s)) (result i32)
  (if (result i32) (ref.is_null (local.get 0)) (then (i32.const 3)) (else (struct.get $s $value (local.get 0)))))
(func $next (param (ref null $s)) (result (ref null $s))
  (if (result (ref null $s)) (ref.is_null (local.get 0)) (then (ref.null $s)) (else (struct.get $s $next (local.get 0)))))
(func $collect (drop (struct.new $s (i32.const 1) (struct.new $s (i32.const 2) (ref.null $s)))))
{functions}
)
"""


if __name__ == "__main__":
    print(module(int(sys.argv[1]) if len(sys.argv) > 1 else 0))
