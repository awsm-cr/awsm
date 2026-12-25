require "awsm-ast/conformance/driver"

# Repeats calls of functions in wasmtime. awsm-opt uses this as well.
class Wasmtime
  FEATURES = "gc=y,function-references=y,exceptions=y,tail-call=y,memory64=y,multi-memory=y,simd=y,extended-const=y,threads=y,shared-memory=y"
  # What wasmtime calls the traps whose names differ.
  REASONS = {
    "out of bounds table access" => "table", "indirect call type mismatch" => "type mismatch", "uninitialized element" => "uninitialized",
    "expected shared memory" => "non-shared memory",
  }

  # A call that awsm made. Values are written like `i32:7`, with the bits of floats.
  record Call, file : String, function : String, arguments : String, outcome : String do
    def trap? : Bool
      outcome.starts_with?("trap ")
    end
  end

  def initialize(@program : String)
  end

  # Repeats a call in wasmtime. Returns "same", why it cannot be compared, or "different", and the problem.
  def compare(call : Call) : {String, String?}
    if call.arguments.includes?("v128") || call.outcome.includes?("ref") || !call.function.each_char.all?(&.printable?) ||
       call.function.starts_with?('-') || call.function.includes?('\u{fffd}')
      return {"not expressible on wasmtime's command line", nil}
    end
    return {"exceeds the runner's array limit", nil} if call.outcome == "trap allocation size too large"
    command = ["run", "-W", FEATURES, "-W", "max-memory-size=6553600,max-table-elements=100000", "--invoke", call.function, call.file]
    outcome = Driver.run(@program, command + call.arguments.split.map { |argument| shown(argument) }, timeout: 1.minute)
    return {"exceeds wasmtime's heap limit", nil} if outcome.error.includes?("GC heap out of memory")
    agrees = if call.trap? || call.outcome == "exception"
               reason = call.outcome.lchop("trap ")
               reason = reason.includes?("null") ? "null" : REASONS.fetch(reason, reason)
               outcome.status && !outcome.success? && outcome.error.includes?(reason)
             elsif outcome.success?
               actual, expected = outcome.output.split, call.outcome.split
               actual.size == expected.size && expected.zip(actual).all? { |a, b| same?(a, b) }
             end
    return {"same", nil} if agrees
    {"different", "#{call.file} #{call.function.inspect} (#{call.arguments}): awsm #{call.outcome.inspect}, wasmtime " \
                  "#{(outcome.output + (outcome.error[-300..]? || outcome.error)).strip.inspect}"}
  end

  # An argument or result as wasmtime writes it.
  private def shown(text : String) : String
    kind, _, bits = text.partition(':')
    case kind
    when "i32" then bits.to_u32.to_i32!.to_s
    when "i64" then bits.to_u64.to_i64!.to_s
    when "f32" then bits.to_u32.unsafe_as(Float32).to_s
    when "f64" then bits.to_u64.unsafe_as(Float64).to_s
    else            bits
    end
  end

  private def same?(expected : String, actual : String) : Bool
    kind, _, bits = expected.partition(':')
    return actual.downcase == "nan" if bits == "nan"
    case kind
    when "f32" then actual.to_f32?.try(&.unsafe_as(UInt32)) == bits.to_u32
    when "f64" then actual.to_f64?.try(&.unsafe_as(UInt64)) == bits.to_u64
    else            actual == shown(expected)
    end
  end
end
