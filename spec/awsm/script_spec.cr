require "../spec_helper"

# Rarer spellings of elements, null references and `select`.
private SPELLINGS = <<-WAST
  (module
    (type $t (func (result i32)))
    (func $f (type $t) (i32.const 7))
    (func $g (type $t) (i32.const 8))
    (table $a funcref (elem (ref.func $f) (ref.null func) (item ref.func $g) (item (ref.func 0))))
    (table $b funcref (elem $f 1))
    (table $c 6 funcref)
    (table $x 2 externref)
    (elem $passive func $f $g)
    (elem $declared declare func $g)
    (elem $offset (table $c) (offset (i32.const 0)) func $f)
    (elem $inline (table $c) (i32.const 1) funcref (item (ref.func $g)) (item ref.null func) (ref.null func))
    (elem $typed (table $c) (i32.const 4) (ref null func) (ref.func 1) (ref.null 0))
    (elem $nulls (table $x) (i32.const 0) externref (ref.null extern) (ref.null noextern))
    (func (export "a") (param i32) (result i32) (call_indirect $a (type $t) (local.get 0)))
    (func (export "b") (param i32) (result i32) (call_indirect $b (type $t) (local.get 0)))
    (func (export "c") (param i32) (result i32) (call_indirect $c (type $t) (local.get 0)))
    (func (export "c-null") (param i32) (result i32) (ref.is_null (table.get $c (local.get 0))))
    (func (export "x-null") (param i32) (result i32) (ref.is_null (table.get $x (local.get 0))))
    (func (export "by-index") (result funcref) (ref.null 0))
    (func (export "by-name") (result funcref) (ref.null $t))
    (func (export "none") (result anyref) (ref.null none))
    (func (export "noexn") (result exnref) (ref.null noexn))
    (func (export "select") (param i32) (result i32)
      (select (result) (result i32) (i32.const 1) (i32.const 2) (local.get 0))))
  (assert_return (invoke "a" (i32.const 0)) (i32.const 7))
  (assert_trap (invoke "a" (i32.const 1)) "uninitialized element")
  (assert_return (invoke "a" (i32.const 2)) (i32.const 8))
  (assert_return (invoke "a" (i32.const 3)) (i32.const 7))
  (assert_trap (invoke "a" (i32.const 4)) "undefined element")
  (assert_return (invoke "b" (i32.const 1)) (i32.const 8))
  (assert_return (invoke "c" (i32.const 0)) (i32.const 7))
  (assert_return (invoke "c" (i32.const 1)) (i32.const 8))
  (assert_return (invoke "c-null" (i32.const 2)) (i32.const 1))
  (assert_return (invoke "c-null" (i32.const 3)) (i32.const 1))
  (assert_return (invoke "c" (i32.const 4)) (i32.const 8))
  (assert_return (invoke "c-null" (i32.const 5)) (i32.const 1))
  (assert_return (invoke "x-null" (i32.const 1)) (i32.const 1))
  (assert_return (invoke "by-index") (ref.null func))
  (assert_return (invoke "by-name") (ref.null nofunc))
  (assert_return (invoke "none") (ref.null none))
  (assert_return (invoke "noexn") (ref.null exn))
  (assert_return (invoke "select" (i32.const 0)) (i32.const 2))
  (assert_invalid (module (func (result i32) (block (nop)) (i64.const 1))) "type mismatch")
  (assert_return (invoke "select" (i32.const 1)) (i32.const 1))
  WAST

describe Awsm::Script do
  it "runs modules with rarer spellings" do
    engine = Awsm::Engine.new
    instance = nil.as(Awsm::Runtime::ModuleInstance?)
    Awsm::Script::Parser.parse(SPELLINGS).commands.each do |command|
      case command
      when Awsm::Script::ModuleCommand
        instance = engine.instantiate(engine.load_bytes(Awsm::Binary::Encoder.encode(command.decode)))
      when Awsm::Script::AssertReturnCommand
        results = call(instance, command)
        matches = results.size == command.expected.size && command.expected.zip(results).all? { |expected, result| matches?(expected, result) }
        fail "#{command.location}: got #{results}" unless matches
      when Awsm::Script::AssertFailureCommand
        expect_raises(Awsm::Error::Trap) { call(instance, command) }
      when Awsm::Script::AssertModuleCommand
        expect_raises(Awsm::Error::ValidationError) { engine.instantiate(engine.load_bytes(Awsm::Binary::Encoder.encode(command.target.as(Awsm::Script::ModuleCommand).decode))) }
      else
        fail "unexpected #{command.type}"
      end
    end
  end
end

private def call(instance, command)
  action = command.action.as(Awsm::Script::Invoke)
  arguments = action.arguments.map { |argument| argument.as(Awsm::Script::Numeric).value }
  instance.not_nil!.call(action.name, arguments)
end

private def matches?(expected, result) : Bool
  expected.is_a?(Awsm::Script::NullReference) ? result.null? : expected.as(Awsm::Script::Numeric).matches?(result)
end
