module Awsm::Error
  # Base exception for all Awsm errors
  class Base < Exception
  end

  # ====================
  # Parsing Errors
  # ====================

  # Base class for parsing errors
  class ParseError < Base
  end

  # Invalid magic number at start of WASM module
  class InvalidMagic < ParseError
    def initialize
      super("Invalid WASM magic number (expected 0x00 0x61 0x73 0x6D)")
    end
  end

  # Invalid WASM version
  class InvalidVersion < ParseError
    def initialize(version : UInt32)
      super("Invalid WASM version: #{version} (expected 1)")
    end
  end

  # Unexpected end of input
  class UnexpectedEnd < ParseError
    def initialize(context : String = "input")
      super("Unexpected end of #{context}")
    end
  end

  # Malformed section
  class MalformedSection < ParseError
    def initialize(section_name : String, reason : String)
      super("Malformed #{section_name} section: #{reason}")
    end
  end

  # Unknown section ID
  class UnknownSection < ParseError
    def initialize(section_id : UInt8)
      super("Unknown section ID: #{section_id}")
    end
  end

  # Malformed instruction
  class MalformedInstruction < ParseError
    def initialize(reason : String)
      super("Malformed instruction: #{reason}")
    end
  end

  # Unknown opcode
  class UnknownOpcode < ParseError
    def initialize(opcode : UInt8 | UInt16)
      super("Unknown instruction opcode: 0x#{opcode.to_s(16)}")
    end
  end

  # ====================
  # Validation Errors
  # ====================

  # Base class for validation errors
  class ValidationError < Base
  end

  # Type mismatch
  class TypeMismatch < ValidationError
    def initialize(expected : String, got : String)
      super("Type mismatch: expected #{expected}, got #{got}")
    end
  end

  # Unknown type
  class UnknownType < ValidationError
    def initialize(type_idx : UInt32)
      super("Unknown type at index #{type_idx}")
    end
  end

  # Invalid index
  class InvalidIndex < ValidationError
    def initialize(kind : String, index : UInt32)
      super("Invalid #{kind} index: #{index}")
    end
  end

  # Invalid type index
  class InvalidTypeIndex < ValidationError
    def initialize(index : UInt32)
      super("Invalid type index: #{index}")
    end
  end

  # Invalid function index
  class InvalidFunctionIndex < ValidationError
    def initialize(index : UInt32)
      super("Invalid function index: #{index}")
    end
  end

  # Invalid table index
  class InvalidTableIndex < ValidationError
    def initialize(index : UInt32)
      super("Invalid table index: #{index}")
    end
  end

  # Invalid memory index
  class InvalidMemoryIndex < ValidationError
    def initialize(index : UInt32)
      super("Invalid memory index: #{index}")
    end
  end

  # Invalid global index
  class InvalidGlobalIndex < ValidationError
    def initialize(index : UInt32)
      super("Invalid global index: #{index}")
    end
  end

  # Invalid local index
  class InvalidLocalIndex < ValidationError
    def initialize(index : UInt32)
      super("Invalid local index: #{index}")
    end
  end

  # Invalid label depth
  class InvalidLabelDepth < ValidationError
    def initialize(depth : UInt32)
      super("Invalid label depth: #{depth}")
    end
  end

  # Control flow validation error
  class ControlFlowError < ValidationError
  end

  # Multiple memories (WASM 1.0 only allows one)
  class MultipleMemories < ValidationError
    def initialize
      super("Multiple memories not allowed in WASM 1.0")
    end
  end

  # Multiple tables (WASM 1.0 only allows one)
  class MultipleTables < ValidationError
    def initialize
      super("Multiple tables not allowed in WASM 1.0")
    end
  end

  # Duplicate export
  class DuplicateExport < ValidationError
    def initialize(name : String)
      super("Duplicate export name: #{name}")
    end
  end

  # ====================
  # Runtime Errors (Traps)
  # ====================

  # Base class for runtime errors (traps)
  class RuntimeError < Base
  end

  # Trap - unrecoverable runtime error
  class Trap < RuntimeError
  end

  # Stack overflow
  class StackOverflow < Trap
    def initialize
      super("Stack overflow")
    end
  end

  # Stack underflow
  class StackUnderflow < Trap
    def initialize
      super("Stack underflow")
    end
  end

  # Control stack underflow
  class ControlStackUnderflow < Trap
    def initialize
      super("Control stack underflow")
    end
  end

  # Memory access out of bounds
  class MemoryAccessOutOfBounds < Trap
    def initialize(offset : UInt32, size : UInt32, memory_size : UInt32)
      super("Memory access out of bounds: offset=#{offset}, size=#{size}, memory_size=#{memory_size}")
    end
  end

  # Division by zero
  class DivisionByZero < Trap
    def initialize
      super("Division by zero")
    end
  end

  # Integer overflow
  class IntegerOverflow < Trap
    def initialize(operation : String)
      super("Integer overflow in #{operation}")
    end
  end

  # Invalid conversion
  class InvalidConversion < Trap
    def initialize(from : String, to : String)
      super("Invalid conversion from #{from} to #{to}")
    end
  end

  # Indirect call type mismatch
  class IndirectCallTypeMismatch < Trap
    def initialize
      super("Indirect call type mismatch")
    end
  end

  # Undefined element
  class UndefinedElement < Trap
    def initialize(index : UInt32)
      super("Undefined element at index #{index}")
    end
  end

  # Uninitialized element
  class UninitializedElement < Trap
    def initialize(index : UInt32)
      super("Uninitialized element at index #{index}")
    end
  end

  # Unreachable instruction executed
  class Unreachable < Trap
    def initialize
      super("Unreachable instruction executed")
    end
  end

  # Gas exhausted (execution limit reached)
  class GasExhausted < Trap
    def initialize(limit : UInt64)
      super("Gas exhausted: execution limit of #{limit} instructions reached")
    end
  end

  # Call stack limit exceeded
  class CallStackLimitExceeded < Trap
    def initialize(limit : UInt32)
      super("Call stack depth limit exceeded: #{limit}")
    end
  end

  # Memory limit exceeded
  class MemoryLimitExceeded < Trap
    def initialize(requested : UInt32, limit : UInt32)
      super("Memory limit exceeded: requested #{requested} pages, limit is #{limit} pages")
    end
  end

  # Table size limit exceeded
  class TableLimitExceeded < Trap
    def initialize(requested : UInt32, limit : UInt32)
      super("Table size limit exceeded: requested #{requested} elements, limit is #{limit} elements")
    end
  end

  # Table access out of bounds
  class TableAccessOutOfBounds < Trap
    def initialize(index : UInt32, size : UInt32)
      super("Out of bounds table access: index #{index}, table size #{size}")
    end
  end

  # ====================
  # Host/Import Errors
  # ====================

  # Import resolution error
  class ImportError < Base
    def initialize(module_name : String, import_name : String, reason : String)
      super("Failed to resolve import #{module_name}.#{import_name}: #{reason}")
    end
  end

  # Export not found
  class ExportNotFound < Base
    def initialize(name : String)
      super("Export not found: #{name}")
    end
  end

  # Not a function export
  class NotAFunction < Base
    def initialize(name : String)
      super("Export '#{name}' is not a function")
    end
  end

  # Wrong number of arguments
  class WrongNumberOfArguments < Base
    def initialize(expected : Int32, got : Int32)
      super("Wrong number of arguments: expected #{expected}, got #{got}")
    end
  end
end
