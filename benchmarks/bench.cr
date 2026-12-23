require "../src/awsm"

ENV["AWSM_LOG_SILENT"] = "1"

def bench(name : String, iterations : Int32 = 1, &block)
  # Warmup
  yield
  t0 = Time.instant
  iterations.times { yield }
  elapsed = Time.instant - t0
  ms = elapsed.total_milliseconds / iterations
  puts "#{name.ljust(28)} #{ms.round(3).to_s.rjust(10)} ms"
end

puts "=== AWSM Performance Benchmark Suite ==="

# 1. Tight integer loop (1_000_000 iterations)
fib_iter_wat = <<-WAT
(module
  (func (export "loop_sum") (param $n i32) (result i32)
    (local $i i32)
    (local $acc i32)
    (block $done
      (loop $loop
        (br_if $done (i32.ge_u (local.get $i) (local.get $n)))
        (local.set $acc (i32.add (local.get $acc) (local.get $i)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $loop)
      )
    )
    (local.get $acc)
  )
)
WAT
mod_loop = Awsm::Script::Parser.parse(fib_iter_wat).commands.first.as(Awsm::Script::ModuleCommand).ast_module.not_nil!
inst_loop = Awsm::Runtime::ModuleInstance.new(Awsm::Runtime::Store.new, mod_loop, Awsm::Runtime::Linker.new, Awsm::Runtime::ExecutionLimits.unlimited)

# 2. Recursive Fibonacci: fib(25)
fib_rec_wat = <<-WAT
(module
  (func $fib (export "fib") (param $n i32) (result i32)
    (if (result i32) (i32.lt_s (local.get $n) (i32.const 2))
      (then (local.get $n))
      (else
        (i32.add
          (call $fib (i32.sub (local.get $n) (i32.const 1)))
          (call $fib (i32.sub (local.get $n) (i32.const 2)))
        )
      )
    )
  )
)
WAT
mod_fib = Awsm::Script::Parser.parse(fib_rec_wat).commands.first.as(Awsm::Script::ModuleCommand).ast_module.not_nil!
inst_fib = Awsm::Runtime::ModuleInstance.new(Awsm::Runtime::Store.new, mod_fib, Awsm::Runtime::Linker.new, Awsm::Runtime::ExecutionLimits.unlimited)

# 3. Linear memory sequential write + read sum (16384 i32s = 64KB, 10 passes)
mem_wat = <<-WAT
(module
  (memory 1)
  (func (export "mem_bench") (param $passes i32) (result i32)
    (local $p i32)
    (local $i i32)
    (local $sum i32)
    (block $done_p
      (loop $loop_p
        (br_if $done_p (i32.ge_u (local.get $p) (local.get $passes)))
        (local.set $i (i32.const 0))
        (block $done_i
          (loop $loop_i
            (br_if $done_i (i32.ge_u (local.get $i) (i32.const 65536)))
            (i32.store (local.get $i) (local.get $i))
            (local.set $sum (i32.add (local.get $sum) (i32.load (local.get $i))))
            (local.set $i (i32.add (local.get $i) (i32.const 4)))
            (br $loop_i)
          )
        )
        (local.set $p (i32.add (local.get $p) (i32.const 1)))
        (br $loop_p)
      )
    )
    (local.get $sum)
  )
)
WAT
mod_mem = Awsm::Script::Parser.parse(mem_wat).commands.first.as(Awsm::Script::ModuleCommand).ast_module.not_nil!
inst_mem = Awsm::Runtime::ModuleInstance.new(Awsm::Runtime::Store.new, mod_mem, Awsm::Runtime::Linker.new, Awsm::Runtime::ExecutionLimits.unlimited)

# 4. Tail calls: 200_000 iterations
mod_tc = Awsm::AST::Module.new
ft_tc = Awsm::Types::FuncType.new([Awsm::Types::ValueType::I32, Awsm::Types::ValueType::I32], [Awsm::Types::ValueType::I32])
mod_tc.types << ft_tc
mod_tc.function_types << 0_u32
mod_tc.functions << Awsm::AST::Function.new(0_u32, [] of Awsm::Types::ValueType, [
  Awsm::AST::VarInstruction.new(Awsm::AST::Opcode::LocalGet, 0_u32),
  Awsm::AST::SimpleInstruction.new(Awsm::AST::Opcode::I32Eqz),
  Awsm::AST::IfInstruction.new(
    Awsm::AST::BlockType.value(Awsm::Types::ValueType::I32),
    [Awsm::AST::VarInstruction.new(Awsm::AST::Opcode::LocalGet, 1_u32)] of Awsm::AST::Instruction,
    [
      Awsm::AST::VarInstruction.new(Awsm::AST::Opcode::LocalGet, 0_u32),
      Awsm::AST::I32ConstInstruction.new(1),
      Awsm::AST::SimpleInstruction.new(Awsm::AST::Opcode::I32Sub),
      Awsm::AST::VarInstruction.new(Awsm::AST::Opcode::LocalGet, 1_u32),
      Awsm::AST::I32ConstInstruction.new(1),
      Awsm::AST::SimpleInstruction.new(Awsm::AST::Opcode::I32Add),
      Awsm::AST::ReturnCallInstruction.new(0_u32),
    ] of Awsm::AST::Instruction
  ),
] of Awsm::AST::Instruction)
mod_tc.exports << Awsm::AST::Export.new("tc", Awsm::Types::ExternalKind::Function, 0_u32)
inst_tc = Awsm::Runtime::ModuleInstance.new(Awsm::Runtime::Store.new, mod_tc, Awsm::Runtime::Linker.new, Awsm::Runtime::ExecutionLimits.unlimited)

bench("loop_sum (1M iters)", 3) do
  r = inst_loop.call("loop_sum", [Awsm::Runtime::Value.i32(1_000_000)])[0].as_i32
  raise "wrong" unless r == 1783293664
end

bench("fib_rec (fib 25)", 3) do
  r = inst_fib.call("fib", [Awsm::Runtime::Value.i32(25)])[0].as_i32
  raise "wrong" unless r == 75025
end

bench("mem_bench (64KB x 10)", 3) do
  inst_mem.call("mem_bench", [Awsm::Runtime::Value.i32(10)])
end

bench("tail_call (200K calls)", 3) do
  r = inst_tc.call("tc", [Awsm::Runtime::Value.i32(200_000), Awsm::Runtime::Value.i32(0)])[0].as_i32
  raise "wrong" unless r == 200_000
end
