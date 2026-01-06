# Manual streaming parser for WABT `wast2json` output.
#
# This file intentionally avoids `JSON::Serializable` for the top-level script because
# the previous approach could hang or be too opaque to debug. We instead parse using
# `JSON::PullParser` and decode only the parts we need.
#
# Format (example, simplified):
# {
#   "source_filename": "i32.wast",
#   "commands": [
#     {"type":"module","line":3,"filename":"i32.0.wasm"},
#     {"type":"assert_return","line":37,"action":{"type":"invoke","field":"add","args":[...]}, "expected":[...]}
#   ]
# }
#
# Debug env:
# - AWSM_WASM_SPEC_JSON_PARSE_PROGRESS=1
# - AWSM_WASM_SPEC_JSON_PARSE_PROGRESS_EVERY=50   (default 50)
#
# Notes:
# - This parser supports the command and action set needed by the runner.
# - It is designed for robustness and debuggability, not for re-serialization.
#
# If you need a new command/action type, add it in:
# - `parse_command`
# - `parse_action`
#
# along with any required helper parsing.

require "json"

module Awsm::Conformance::WasmCore
  # Root script representation (minimal).
  #
  # `commands` is materialized as an array today because the current runner expects it.
  # If we later want fully streaming execution, this can be refactored to yield commands.
  class Script
    getter source_filename : String?
    getter commands : Array(Command)

    def initialize(@source_filename : String?, @commands : Array(Command))
    end

    def self.from_file(path : String) : self
      File.open(path) do |io|
        parse(io)
      end
    end

    def self.parse(io : IO) : self
      pull = JSON::PullParser.new(io)

      source_filename = nil.as(String?)
      commands = [] of Command

      progress_enabled = ENV["AWSM_WASM_SPEC_JSON_PARSE_PROGRESS"]? == "1"
      progress_every = (ENV["AWSM_WASM_SPEC_JSON_PARSE_PROGRESS_EVERY"]?.try(&.to_i?) || 50)
      decoded = 0

      pull.read_begin_object
      until pull.kind.end_object?
        key = pull.read_object_key
        case key
        when "source_filename"
          source_filename = pull.read_string
        when "commands"
          pull.read_begin_array
          until pull.kind.end_array?
            cmd = parse_command(pull)
            commands << cmd
            decoded += 1
            if progress_enabled && progress_every > 0 && (decoded % progress_every) == 0
              STDERR.puts "AWSM conformance: JSON decode progress (commands decoded=#{decoded})"
            end
          end
          pull.read_end_array
        else
          skip_value(pull)
        end
      end
      pull.read_end_object

      if progress_enabled
        STDERR.puts "AWSM conformance: JSON decode complete (commands decoded=#{decoded})"
      end

      new(source_filename, commands)
    end
  end

  # =========================
  # Commands + related models
  # =========================

  abstract class Command
    getter line : Int32?

    def initialize(@line : Int32? = nil)
    end

    def location(source_filename : String? = nil) : String
      if source_filename && line
        "#{source_filename}:#{line}"
      elsif line
        "line #{line}"
      else
        "unknown location"
      end
    end
  end

  # WABT sometimes emits embedded "module" objects, but AWSM runner currently uses filenames.
  class ModuleRecord
    getter bytes : String?

    def initialize(@bytes : String? = nil)
    end
  end

  class ModuleCommand < Command
    getter filename : String?
    getter module_type : String?
    getter name : String?
    getter module_record : ModuleRecord?

    def initialize(
      line : Int32? = nil,
      @filename : String? = nil,
      @module_type : String? = nil,
      @name : String? = nil,
      @module_record : ModuleRecord? = nil,
    )
      super(line)
    end
  end

  class RegisterCommand < Command
    getter name : String?
    getter as_name : String?

    def initialize(line : Int32? = nil, @name : String? = nil, @as_name : String? = nil)
      super(line)
    end
  end

  class ActionCommand < Command
    getter action : Action

    def initialize(@action : Action, line : Int32? = nil)
      super(line)
    end
  end

  class AssertReturnCommand < Command
    getter action : Action
    getter expected : Array(ValuePattern)

    def initialize(@action : Action, @expected : Array(ValuePattern), line : Int32? = nil)
      super(line)
    end
  end

  class AssertTrapCommand < Command
    getter action : Action
    getter text : String?
    getter expected : Array(ValuePattern)

    def initialize(@action : Action, line : Int32? = nil, @text : String? = nil, @expected : Array(ValuePattern) = [] of ValuePattern)
      super(line)
    end
  end

  class AssertInvalidCommand < Command
    getter filename : String?
    getter module_type : String?
    getter text : String?

    def initialize(line : Int32? = nil, @filename : String? = nil, @module_type : String? = nil, @text : String? = nil)
      super(line)
    end
  end

  class AssertMalformedCommand < Command
    getter filename : String?
    getter module_type : String?
    getter text : String?

    def initialize(line : Int32? = nil, @filename : String? = nil, @module_type : String? = nil, @text : String? = nil)
      super(line)
    end
  end

  class AssertUninstantiableCommand < Command
    getter filename : String?
    getter module_type : String?
    getter text : String?

    def initialize(line : Int32? = nil, @filename : String? = nil, @module_type : String? = nil, @text : String? = nil)
      super(line)
    end
  end

  class AssertUnlinkableCommand < Command
    getter filename : String?
    getter module_type : String?
    getter text : String?

    def initialize(line : Int32? = nil, @filename : String? = nil, @module_type : String? = nil, @text : String? = nil)
      super(line)
    end
  end

  class AssertExhaustionCommand < Command
    getter action : Action
    getter text : String?

    def initialize(@action : Action, line : Int32? = nil, @text : String? = nil)
      super(line)
    end
  end

  # =======
  # Actions
  # =======

  abstract class Action
    getter type : String

    def initialize(@type : String)
    end
  end

  class InvokeAction < Action
    getter field : String
    getter args : Array(ValueLiteral)
    getter module : String?

    def initialize(@field : String, @args : Array(ValueLiteral) = [] of ValueLiteral, @module : String? = nil)
      super("invoke")
    end
  end

  class GetAction < Action
    getter field : String
    getter module : String?

    def initialize(@field : String, @module : String? = nil)
      super("get")
    end
  end

  # ============
  # Value models
  # ============

  class ValueLiteral
    getter type : String
    getter value : String?

    def initialize(@type : String, @value : String? = nil)
    end
  end

  class ValuePattern
    getter type : String
    getter value : String?

    def initialize(@type : String, @value : String? = nil)
    end
  end

  # =========================
  # Parsing helper functions
  # =========================

  private def self.parse_command(pull : JSON::PullParser) : Command
    type = nil.as(String?)
    line = nil.as(Int32?)

    # Store parsed fragments as we discover them.
    filename = nil.as(String?)
    module_type = nil.as(String?)
    name = nil.as(String?)
    as_name = nil.as(String?)
    action = nil.as(Action?)
    expected = [] of ValuePattern
    text = nil.as(String?)
    module_record = nil.as(ModuleRecord?)

    pull.read_begin_object
    until pull.kind.end_object?
      key = pull.read_object_key
      case key
      when "type"
        type = pull.read_string
      when "line"
        # WABT emits integers here
        line = pull.read_int.to_i
      when "filename"
        filename = pull.read_string
      when "module_type"
        module_type = pull.read_string
      when "name"
        name = pull.read_string
      when "as"
        as_name = pull.read_string
      when "text"
        text = pull.read_string
      when "action"
        action = parse_action(pull)
      when "expected"
        expected = parse_value_pattern_array(pull)
      when "module"
        module_record = parse_module_record(pull)
      else
        skip_value(pull)
      end
    end
    pull.read_end_object

    t = type || raise "Spec JSON command missing 'type'"
    case t
    when "module"
      ModuleCommand.new(line: line, filename: filename, module_type: module_type, name: name, module_record: module_record)
    when "register"
      RegisterCommand.new(line: line, name: name, as_name: as_name)
    when "action"
      ActionCommand.new(action: (action || raise "action command missing 'action'"), line: line)
    when "assert_return"
      AssertReturnCommand.new(action: (action || raise "assert_return missing 'action'"), expected: expected, line: line)
    when "assert_trap"
      AssertTrapCommand.new(action: (action || raise "assert_trap missing 'action'"), line: line, text: text, expected: expected)
    when "assert_invalid"
      AssertInvalidCommand.new(line: line, filename: filename, module_type: module_type, text: text)
    when "assert_malformed"
      AssertMalformedCommand.new(line: line, filename: filename, module_type: module_type, text: text)
    when "assert_uninstantiable"
      AssertUninstantiableCommand.new(line: line, filename: filename, module_type: module_type, text: text)
    when "assert_unlinkable"
      AssertUnlinkableCommand.new(line: line, filename: filename, module_type: module_type, text: text)
    when "assert_exhaustion"
      AssertExhaustionCommand.new(action: (action || raise "assert_exhaustion missing 'action'"), line: line, text: text)
    else
      raise "Unsupported spec command type '#{t}'"
    end
  end

  private def self.parse_action(pull : JSON::PullParser) : Action
    type = nil.as(String?)
    field = nil.as(String?)
    mod_name = nil.as(String?)
    args = [] of ValueLiteral

    pull.read_begin_object
    until pull.kind.end_object?
      key = pull.read_object_key
      case key
      when "type"
        type = pull.read_string
      when "field"
        field = pull.read_string
      when "module"
        mod_name = pull.read_string
      when "args"
        args = parse_value_literal_array(pull)
      else
        skip_value(pull)
      end
    end
    pull.read_end_object

    t = type || raise "Spec JSON action missing 'type'"
    case t
    when "invoke"
      InvokeAction.new(field: (field || raise "invoke action missing 'field'"), args: args, module: mod_name)
    when "get"
      GetAction.new(field: (field || raise "get action missing 'field'"), module: mod_name)
    else
      raise "Unsupported action type '#{t}'"
    end
  end

  private def self.parse_value_literal_array(pull : JSON::PullParser) : Array(ValueLiteral)
    arr = [] of ValueLiteral
    pull.read_begin_array
    until pull.kind.end_array?
      arr << parse_value_literal(pull)
    end
    pull.read_end_array
    arr
  end

  private def self.parse_value_literal(pull : JSON::PullParser) : ValueLiteral
    type = nil.as(String?)
    value = nil.as(String?)

    pull.read_begin_object
    until pull.kind.end_object?
      key = pull.read_object_key
      case key
      when "type"
        type = pull.read_string
      when "value"
        # WABT emits values as strings for integer ranges and special float spellings
        value = pull.read_string
      else
        skip_value(pull)
      end
    end
    pull.read_end_object

    ValueLiteral.new(type: (type || raise "value literal missing 'type'"), value: value)
  end

  private def self.parse_value_pattern_array(pull : JSON::PullParser) : Array(ValuePattern)
    arr = [] of ValuePattern
    pull.read_begin_array
    until pull.kind.end_array?
      arr << parse_value_pattern(pull)
    end
    pull.read_end_array
    arr
  end

  private def self.parse_value_pattern(pull : JSON::PullParser) : ValuePattern
    type = nil.as(String?)
    value = nil.as(String?)

    pull.read_begin_object
    until pull.kind.end_object?
      key = pull.read_object_key
      case key
      when "type"
        type = pull.read_string
      when "value"
        value = pull.read_string
      else
        skip_value(pull)
      end
    end
    pull.read_end_object

    ValuePattern.new(type: (type || raise "value pattern missing 'type'"), value: value)
  end

  private def self.parse_module_record(pull : JSON::PullParser) : ModuleRecord
    bytes = nil.as(String?)

    pull.read_begin_object
    until pull.kind.end_object?
      key = pull.read_object_key
      case key
      when "bytes"
        bytes = pull.read_string
      else
        skip_value(pull)
      end
    end
    pull.read_end_object

    ModuleRecord.new(bytes: bytes)
  end

  # Generic skipper for unknown fields.
  private def self.skip_value(pull : JSON::PullParser) : Nil
    case pull.kind
    when .begin_object?
      pull.read_begin_object
      until pull.kind.end_object?
        pull.read_object_key
        skip_value(pull)
      end
      pull.read_end_object
    when .begin_array?
      pull.read_begin_array
      until pull.kind.end_array?
        skip_value(pull)
      end
      pull.read_end_array
    when .string?
      pull.read_string
    when .int?
      pull.read_int
    when .float?
      pull.read_float
    when .bool?
      pull.read_bool
    when .null?
      pull.read_null
    else
      # If Crystal adds new kinds, fail loudly rather than loop.
      raise "Unsupported JSON token kind while skipping: #{pull.kind}"
    end
  end
end
