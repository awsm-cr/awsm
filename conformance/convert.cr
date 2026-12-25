# Converts a testsuite script to what `wasm-tools json-from-wast` makes of one, for
# scripts with instructions that wasm-tools does not know. Usage:
#
#     wast_runner convert SCRIPT DIRECTORY
#
# writes DIRECTORY/t.json and the modules, each also as awsm prints it. So awsm's own
# parser and encoder decide what runs. Other engines read the result in engines/compare.cr.
require "json"

class Conversion
  include Awsm

  def initialize(@directory : String)
    @count = 0
  end

  def run(path : String) : Nil
    commands = Script::Parser.parse_file(path).commands
    File.write(File.join(@directory, "t.json"), {source_filename: path, commands: commands(commands)}.to_json)
  end

  private alias Fields = Hash(String, JSON::Any)

  private def commands(commands) : Array(JSON::Any)
    commands.map do |command|
      fields = Fields{"type" => JSON::Any.new(command.type), "line" => JSON::Any.new(command.location.line.to_i64)}
      describe(command, fields)
      JSON::Any.new(fields)
    end
  end

  private def describe(command : Script::Command, fields : Fields) : Nil
    case command
    when Script::ActionCommand
      fields["action"] = action(command.action)
      case command
      when Script::AssertReturnCommand  then fields["expected"] = list(command.expected)
      when Script::AssertFailureCommand then fields["text"] = JSON::Any.new(command.message)
      end
    when Script::AssertModuleCommand
      fields["text"] = JSON::Any.new(command.message)
      target = command.target
      raise "Cannot convert an assertion about a module definition" unless target.is_a?(Script::ModuleCommand)
      write(target, fields)
    when Script::ModuleCommand
      command.name.try { |name| fields["name"] = JSON::Any.new(name) }
      write(command, fields)
    when Script::RegisterCommand
      fields["as"] = JSON::Any.new(command.namespace)
      command.instance.try { |name| fields["name"] = JSON::Any.new(name) }
    when Script::ThreadCommand
      fields["name"] = JSON::Any.new(command.name)
      command.shared.try { |name| fields["shared_module"] = JSON::Any.new(name) }
      fields["commands"] = JSON::Any.new(commands(command.commands))
    when Script::WaitCommand
      fields["thread"] = JSON::Any.new(command.thread)
    else
      raise "Cannot convert #{command.type}"
    end
  end

  private def write(command : Script::ModuleCommand, fields : Fields) : Nil
    name = "t.#{@count += 1}"
    text = nil
    case source = command.source
    in Script::QuotedModule
      return add(fields, name + ".wat", "text", source.text)
    in Script::BinaryModule
      add(fields, name + ".wasm", "binary", source.bytes)
      # A malformed one cannot be printed.
      text = Text::Printer.print(command.decode) if command.type == fields["type"].as_s
    in AST::Module
      add(fields, name + ".wasm", "binary", Binary::Encoder.encode(source))
      text = Text::Printer.print(source)
    end
    File.write(File.join(@directory, name + ".wat"), text) if text
  end

  private def add(fields : Fields, file : String, type : String, content : String | Bytes) : Nil
    File.write(File.join(@directory, file), content)
    fields["filename"] = JSON::Any.new(file)
    fields["module_type"] = JSON::Any.new(type)
  end

  private def action(action : Script::Action) : JSON::Any
    fields = Fields{"field" => JSON::Any.new(action.name)}
    action.instance.try { |name| fields["module"] = JSON::Any.new(name) }
    case action
    in Script::Invoke
      fields["type"] = JSON::Any.new("invoke")
      fields["args"] = list(action.arguments)
    in Script::Get
      fields["type"] = JSON::Any.new("get")
    end
    JSON::Any.new(fields)
  end

  private def list(values) : JSON::Any
    JSON::Any.new(values.map { |value| JSON::Any.new(value(value)) })
  end

  private def value(value : Script::Expectation) : Fields
    case value
    in Script::Numeric
      number(value.value)
    in Script::NullReference
      type = value.heap_type.try(&.abstract_type)
      return Fields{"type" => JSON::Any.new("refnull")} if type.nil? || type.bottom?
      typed(type.shorthand, "null")
    in Script::HostReference
      typed(value.external ? "externref" : "anyref", value.number.to_s)
    in Script::ReferencePattern
      Fields{"type" => JSON::Any.new(value.type.shorthand)}
    in Script::Either
      Fields{"type" => JSON::Any.new("either"), "values" => list(value.alternatives)}
    in Script::FloatPattern
      raise "Cannot convert patterns of floats"
    end
  end

  private def number(value : Awsm::Value) : Fields
    bits = Script::Numeric.bits(value)
    return typed(value.kind.to_s.downcase, bits.to_s) unless bits.is_a?(Runtime::V128)
    lanes = [JSON::Any.new(bits.lo.to_s), JSON::Any.new(bits.hi.to_s)]
    Fields{"type" => JSON::Any.new("v128"), "lane_type" => JSON::Any.new("i64"), "value" => JSON::Any.new(lanes)}
  end

  private def typed(type : String, value : String) : Fields
    Fields{"type" => JSON::Any.new(type), "value" => JSON::Any.new(value)}
  end
end
