# Which instructions the functions contain that scripts call, so that run.cr can check
# that none is left out.
module Instructions
  extend self
  include Awsm

  # The names of those that a suite has to call.
  def wanted(suite : String) : Array(String)
    case suite
    when "core"
      names = AST::Opcode.values.reject(&.in?(STRUCTURE)).map(&.to_name) + AST::FcOpcode.values.map(&.to_name) +
              AST::SimdOpcode.values.map(&.to_name) + AST::GcOpcode.values.map(&.to_name)
      names - ["ref.i31_shared"]
    when "threads"
      AST::AtomicOpcode.values.map(&.to_name) - ["pause", "publish"]
    when "shared-everything"
      ["pause", "publish", "ref.i31_shared"] + AST::AtomicObjectOpcode.values.map(&.to_name) + AST::WaitQueueOpcode.values.map(&.to_name)
    when "custom"
      [] of String
    else
      raise "Unknown suite #{suite}"
    end.uniq!
  end

  # Not instructions by themselves.
  private STRUCTURE = {AST::Opcode::Else, AST::Opcode::End, AST::Opcode::FcPrefix, AST::Opcode::GcPrefix, AST::Opcode::SimdPrefix, AST::Opcode::AtomicPrefix}

  # Adds to *names* what the function at *index* contains, and those that it calls
  # directly. *seen* has the functions that were added before.
  def collect(mod : AST::Module, index : Int32, names : Set(String), seen = Set(Int32).new) : Nil
    defined = index - mod.imports.count(&.descriptor.is_a?(AST::Import::FunctionImport))
    return if defined < 0 || !seen.add?(index)
    calls = [] of Int32
    collect(mod.functions[defined].body, names, calls)
    calls.each { |callee| collect(mod, callee, names, seen) }
  end

  private def collect(expression : AST::Expression, names : Set(String), calls : Array(Int32)) : Nil
    expression.each do |instruction|
      names << instruction.name
      case instruction
      when AST::CallInstruction, AST::ReturnCallInstruction
        calls << instruction.func_idx.to_i
      when AST::BlockInstruction, AST::TryTableInstruction
        collect(instruction.body, names, calls)
      when AST::IfInstruction
        collect(instruction.then_body, names, calls)
        instruction.else_body.try { |body| collect(body, names, calls) }
      end
    end
  end
end
