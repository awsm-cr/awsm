module Awsm::AST
  # WebAssembly instruction opcodes
  enum Opcode : UInt16
    # Control instructions
    Unreachable  = 0x00
    Nop          = 0x01
    Block        = 0x02
    Loop         = 0x03
    If           = 0x04
    Else         = 0x05
    End          = 0x0B
    Br           = 0x0C
    BrIf         = 0x0D
    BrTable      = 0x0E
    Return       = 0x0F
    Call         = 0x10
    CallIndirect = 0x11

    # Parametric instructions
    Drop        = 0x1A
    Select      = 0x1B
    SelectTyped = 0x1C

    # Variable instructions
    LocalGet  = 0x20
    LocalSet  = 0x21
    LocalTee  = 0x22
    GlobalGet = 0x23
    GlobalSet = 0x24

    # Table instructions
    TableGet = 0x25
    TableSet = 0x26

    # Memory instructions
    I32Load    = 0x28
    I64Load    = 0x29
    F32Load    = 0x2A
    F64Load    = 0x2B
    I32Load8S  = 0x2C
    I32Load8U  = 0x2D
    I32Load16S = 0x2E
    I32Load16U = 0x2F
    I64Load8S  = 0x30
    I64Load8U  = 0x31
    I64Load16S = 0x32
    I64Load16U = 0x33
    I64Load32S = 0x34
    I64Load32U = 0x35
    I32Store   = 0x36
    I64Store   = 0x37
    F32Store   = 0x38
    F64Store   = 0x39
    I32Store8  = 0x3A
    I32Store16 = 0x3B
    I64Store8  = 0x3C
    I64Store16 = 0x3D
    I64Store32 = 0x3E
    MemorySize = 0x3F
    MemoryGrow = 0x40

    # Numeric constants
    I32Const = 0x41
    I64Const = 0x42
    F32Const = 0x43
    F64Const = 0x44

    # i32 comparisons
    I32Eqz = 0x45
    I32Eq  = 0x46
    I32Ne  = 0x47
    I32LtS = 0x48
    I32LtU = 0x49
    I32GtS = 0x4A
    I32GtU = 0x4B
    I32LeS = 0x4C
    I32LeU = 0x4D
    I32GeS = 0x4E
    I32GeU = 0x4F

    # i64 comparisons
    I64Eqz = 0x50
    I64Eq  = 0x51
    I64Ne  = 0x52
    I64LtS = 0x53
    I64LtU = 0x54
    I64GtS = 0x55
    I64GtU = 0x56
    I64LeS = 0x57
    I64LeU = 0x58
    I64GeS = 0x59
    I64GeU = 0x5A

    # f32 comparisons
    F32Eq = 0x5B
    F32Ne = 0x5C
    F32Lt = 0x5D
    F32Gt = 0x5E
    F32Le = 0x5F
    F32Ge = 0x60

    # f64 comparisons
    F64Eq = 0x61
    F64Ne = 0x62
    F64Lt = 0x63
    F64Gt = 0x64
    F64Le = 0x65
    F64Ge = 0x66

    # i32 arithmetic
    I32Clz    = 0x67
    I32Ctz    = 0x68
    I32Popcnt = 0x69
    I32Add    = 0x6A
    I32Sub    = 0x6B
    I32Mul    = 0x6C
    I32DivS   = 0x6D
    I32DivU   = 0x6E
    I32RemS   = 0x6F
    I32RemU   = 0x70
    I32And    = 0x71
    I32Or     = 0x72
    I32Xor    = 0x73
    I32Shl    = 0x74
    I32ShrS   = 0x75
    I32ShrU   = 0x76
    I32Rotl   = 0x77
    I32Rotr   = 0x78

    # i64 arithmetic
    I64Clz    = 0x79
    I64Ctz    = 0x7A
    I64Popcnt = 0x7B
    I64Add    = 0x7C
    I64Sub    = 0x7D
    I64Mul    = 0x7E
    I64DivS   = 0x7F
    I64DivU   = 0x80
    I64RemS   = 0x81
    I64RemU   = 0x82
    I64And    = 0x83
    I64Or     = 0x84
    I64Xor    = 0x85
    I64Shl    = 0x86
    I64ShrS   = 0x87
    I64ShrU   = 0x88
    I64Rotl   = 0x89
    I64Rotr   = 0x8A

    # f32 arithmetic
    F32Abs      = 0x8B
    F32Neg      = 0x8C
    F32Ceil     = 0x8D
    F32Floor    = 0x8E
    F32Trunc    = 0x8F
    F32Nearest  = 0x90
    F32Sqrt     = 0x91
    F32Add      = 0x92
    F32Sub      = 0x93
    F32Mul      = 0x94
    F32Div      = 0x95
    F32Min      = 0x96
    F32Max      = 0x97
    F32Copysign = 0x98

    # f64 arithmetic
    F64Abs      = 0x99
    F64Neg      = 0x9A
    F64Ceil     = 0x9B
    F64Floor    = 0x9C
    F64Trunc    = 0x9D
    F64Nearest  = 0x9E
    F64Sqrt     = 0x9F
    F64Add      = 0xA0
    F64Sub      = 0xA1
    F64Mul      = 0xA2
    F64Div      = 0xA3
    F64Min      = 0xA4
    F64Max      = 0xA5
    F64Copysign = 0xA6

    # Conversions
    I32WrapI64        = 0xA7
    I32TruncF32S      = 0xA8
    I32TruncF32U      = 0xA9
    I32TruncF64S      = 0xAA
    I32TruncF64U      = 0xAB
    I64ExtendI32S     = 0xAC
    I64ExtendI32U     = 0xAD
    I64TruncF32S      = 0xAE
    I64TruncF32U      = 0xAF
    I64TruncF64S      = 0xB0
    I64TruncF64U      = 0xB1
    F32ConvertI32S    = 0xB2
    F32ConvertI32U    = 0xB3
    F32ConvertI64S    = 0xB4
    F32ConvertI64U    = 0xB5
    F32DemoteF64      = 0xB6
    F64ConvertI32S    = 0xB7
    F64ConvertI32U    = 0xB8
    F64ConvertI64S    = 0xB9
    F64ConvertI64U    = 0xBA
    F64PromoteF32     = 0xBB
    I32ReinterpretF32 = 0xBC
    I64ReinterpretF64 = 0xBD
    F32ReinterpretI32 = 0xBE
    F64ReinterpretI64 = 0xBF

    # Sign extension (post-MVP)
    I32Extend8S  = 0xC0
    I32Extend16S = 0xC1
    I64Extend8S  = 0xC2
    I64Extend16S = 0xC3
    I64Extend32S = 0xC4

    # Reference types
    RefNull   = 0xD0
    RefIsNull = 0xD1
    RefFunc   = 0xD2

    # Multi-byte opcodes (prefix 0xFC)
    # These will be handled specially in the parser
  end

  # Block type for structured control flow
  enum BlockTypeKind
    Empty
    ValueType
    TypeIndex
  end

  struct BlockType
    getter kind : BlockTypeKind
    getter value_type : ValueType?
    getter type_index : UInt32?

    def self.empty : BlockType
      new(BlockTypeKind::Empty, nil, nil)
    end

    def self.value(vt : ValueType) : BlockType
      new(BlockTypeKind::ValueType, vt, nil)
    end

    def self.type_idx(idx : UInt32) : BlockType
      new(BlockTypeKind::TypeIndex, nil, idx)
    end

    private def initialize(@kind, @value_type, @type_index)
    end
  end

  # Memory argument for load/store instructions
  struct MemArg
    getter align : UInt32
    getter offset : UInt32

    def initialize(@align, @offset)
    end
  end

  # Base class for all instructions
  abstract class Instruction
    getter opcode : Opcode

    def initialize(@opcode)
    end
  end

  # Simple instructions with no immediate arguments
  class SimpleInstruction < Instruction
    def initialize(opcode : Opcode)
      super(opcode)
    end
  end

  # Block/loop instructions
  class BlockInstruction < Instruction
    getter block_type : BlockType
    getter body : Array(Instruction)

    def initialize(opcode : Opcode, @block_type, @body)
      super(opcode)
    end
  end

  # If instruction with optional else
  class IfInstruction < Instruction
    getter block_type : BlockType
    getter then_body : Array(Instruction)
    getter else_body : Array(Instruction)

    def initialize(@block_type, @then_body, @else_body)
      super(Opcode::If)
    end
  end

  # Branch instruction
  class BrInstruction < Instruction
    getter label_idx : UInt32

    def initialize(opcode : Opcode, @label_idx)
      super(opcode)
    end
  end

  # Branch table instruction
  class BrTableInstruction < Instruction
    getter labels : Array(UInt32)
    getter default_label : UInt32

    def initialize(@labels, @default_label)
      super(Opcode::BrTable)
    end
  end

  # Call instruction
  class CallInstruction < Instruction
    getter func_idx : UInt32

    def initialize(@func_idx)
      super(Opcode::Call)
    end
  end

  # Call indirect instruction
  class CallIndirectInstruction < Instruction
    getter type_idx : UInt32
    getter table_idx : UInt32

    def initialize(@type_idx, @table_idx = 0_u32)
      super(Opcode::CallIndirect)
    end
  end

  # Select with types
  class SelectTypedInstruction < Instruction
    getter types : Array(ValueType)

    def initialize(@types)
      super(Opcode::SelectTyped)
    end
  end

  # Variable instructions (local.get, local.set, global.get, etc.)
  class VarInstruction < Instruction
    getter index : UInt32

    def initialize(opcode : Opcode, @index)
      super(opcode)
    end
  end

  # Table instructions
  class TableInstruction < Instruction
    getter table_idx : UInt32

    def initialize(opcode : Opcode, @table_idx)
      super(opcode)
    end
  end

  # Memory instructions (load/store)
  class MemoryInstruction < Instruction
    getter memarg : MemArg

    def initialize(opcode : Opcode, @memarg)
      super(opcode)
    end
  end

  # Memory size/grow
  class MemorySizeGrowInstruction < Instruction
    getter mem_idx : UInt32

    def initialize(opcode : Opcode, @mem_idx = 0_u32)
      super(opcode)
    end
  end

  # Constant instructions
  class I32ConstInstruction < Instruction
    getter value : Int32

    def initialize(@value)
      super(Opcode::I32Const)
    end
  end

  class I64ConstInstruction < Instruction
    getter value : Int64

    def initialize(@value)
      super(Opcode::I64Const)
    end
  end

  class F32ConstInstruction < Instruction
    getter value : Float32

    def initialize(@value)
      super(Opcode::F32Const)
    end
  end

  class F64ConstInstruction < Instruction
    getter value : Float64

    def initialize(@value)
      super(Opcode::F64Const)
    end
  end

  # Reference instructions
  class RefNullInstruction < Instruction
    getter ref_type : ValueType

    def initialize(@ref_type)
      super(Opcode::RefNull)
    end
  end

  class RefFuncInstruction < Instruction
    getter func_idx : UInt32

    def initialize(@func_idx)
      super(Opcode::RefFunc)
    end
  end

  # Expression (sequence of instructions)
  alias Expression = Array(Instruction)
end
