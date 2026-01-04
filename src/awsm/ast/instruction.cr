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

  # Extended opcodes with 0xFC prefix (bulk memory and table operations)
  enum FcOpcode : UInt8
    # Saturating truncate operations
    I32TruncSatF32S = 0x00
    I32TruncSatF32U = 0x01
    I32TruncSatF64S = 0x02
    I32TruncSatF64U = 0x03
    I64TruncSatF32S = 0x04
    I64TruncSatF32U = 0x05
    I64TruncSatF64S = 0x06
    I64TruncSatF64U = 0x07

    # Bulk memory operations
    MemoryInit = 0x08
    DataDrop   = 0x09
    MemoryCopy = 0x0A
    MemoryFill = 0x0B

    # Table operations
    TableInit = 0x0C
    ElemDrop  = 0x0D
    TableCopy = 0x0E
    TableGrow = 0x0F
    TableSize = 0x10
    TableFill = 0x11

    # Convert FC opcode to WAT text format name
    def to_name : String
      case self
      when .i32_trunc_sat_f32_s? then "i32.trunc_sat_f32_s"
      when .i32_trunc_sat_f32_u? then "i32.trunc_sat_f32_u"
      when .i32_trunc_sat_f64_s? then "i32.trunc_sat_f64_s"
      when .i32_trunc_sat_f64_u? then "i32.trunc_sat_f64_u"
      when .i64_trunc_sat_f32_s? then "i64.trunc_sat_f32_s"
      when .i64_trunc_sat_f32_u? then "i64.trunc_sat_f32_u"
      when .i64_trunc_sat_f64_s? then "i64.trunc_sat_f64_s"
      when .i64_trunc_sat_f64_u? then "i64.trunc_sat_f64_u"
      when .memory_init?         then "memory.init"
      when .data_drop?           then "data.drop"
      when .memory_copy?         then "memory.copy"
      when .memory_fill?         then "memory.fill"
      when .table_init?          then "table.init"
      when .elem_drop?           then "elem.drop"
      when .table_copy?          then "table.copy"
      when .table_grow?          then "table.grow"
      when .table_size?          then "table.size"
      when .table_fill?          then "table.fill"
      else
        raise "Unknown FC opcode: #{self}"
      end
    end

    # Parse WAT text format name to FC opcode
    def self.from_name(name : String) : FcOpcode?
      case name
      when "i32.trunc_sat_f32_s" then I32TruncSatF32S
      when "i32.trunc_sat_f32_u" then I32TruncSatF32U
      when "i32.trunc_sat_f64_s" then I32TruncSatF64S
      when "i32.trunc_sat_f64_u" then I32TruncSatF64U
      when "i64.trunc_sat_f32_s" then I64TruncSatF32S
      when "i64.trunc_sat_f32_u" then I64TruncSatF32U
      when "i64.trunc_sat_f64_s" then I64TruncSatF64S
      when "i64.trunc_sat_f64_u" then I64TruncSatF64U
      when "memory.init"         then MemoryInit
      when "data.drop"           then DataDrop
      when "memory.copy"         then MemoryCopy
      when "memory.fill"         then MemoryFill
      when "table.init"          then TableInit
      when "elem.drop"           then ElemDrop
      when "table.copy"          then TableCopy
      when "table.grow"          then TableGrow
      when "table.size"          then TableSize
      when "table.fill"          then TableFill
      else
        nil
      end
    end
  end

  enum Opcode
    # This reopens the Opcode enum to add the to_name method
    def to_name : String
      case self
      # Control instructions
      when Unreachable  then "unreachable"
      when Nop          then "nop"
      when Block        then "block"
      when Loop         then "loop"
      when If           then "if"
      when Else         then "else"
      when End          then "end"
      when Br           then "br"
      when BrIf         then "br_if"
      when BrTable      then "br_table"
      when Return       then "return"
      when Call         then "call"
      when CallIndirect then "call_indirect"
        # Parametric instructions
      when Drop        then "drop"
      when Select      then "select"
      when SelectTyped then "select"
        # Variable instructions
      when LocalGet  then "local.get"
      when LocalSet  then "local.set"
      when LocalTee  then "local.tee"
      when GlobalGet then "global.get"
      when GlobalSet then "global.set"
        # Table instructions
      when TableGet then "table.get"
      when TableSet then "table.set"
        # Memory instructions
      when I32Load    then "i32.load"
      when I64Load    then "i64.load"
      when F32Load    then "f32.load"
      when F64Load    then "f64.load"
      when I32Load8S  then "i32.load8_s"
      when I32Load8U  then "i32.load8_u"
      when I32Load16S then "i32.load16_s"
      when I32Load16U then "i32.load16_u"
      when I64Load8S  then "i64.load8_s"
      when I64Load8U  then "i64.load8_u"
      when I64Load16S then "i64.load16_s"
      when I64Load16U then "i64.load16_u"
      when I64Load32S then "i64.load32_s"
      when I64Load32U then "i64.load32_u"
      when I32Store   then "i32.store"
      when I64Store   then "i64.store"
      when F32Store   then "f32.store"
      when F64Store   then "f64.store"
      when I32Store8  then "i32.store8"
      when I32Store16 then "i32.store16"
      when I64Store8  then "i64.store8"
      when I64Store16 then "i64.store16"
      when I64Store32 then "i64.store32"
      when MemorySize then "memory.size"
      when MemoryGrow then "memory.grow"
        # Numeric constants
      when I32Const then "i32.const"
      when I64Const then "i64.const"
      when F32Const then "f32.const"
      when F64Const then "f64.const"
        # i32 comparisons
      when I32Eqz then "i32.eqz"
      when I32Eq  then "i32.eq"
      when I32Ne  then "i32.ne"
      when I32LtS then "i32.lt_s"
      when I32LtU then "i32.lt_u"
      when I32GtS then "i32.gt_s"
      when I32GtU then "i32.gt_u"
      when I32LeS then "i32.le_s"
      when I32LeU then "i32.le_u"
      when I32GeS then "i32.ge_s"
      when I32GeU then "i32.ge_u"
        # i64 comparisons
      when I64Eqz then "i64.eqz"
      when I64Eq  then "i64.eq"
      when I64Ne  then "i64.ne"
      when I64LtS then "i64.lt_s"
      when I64LtU then "i64.lt_u"
      when I64GtS then "i64.gt_s"
      when I64GtU then "i64.gt_u"
      when I64LeS then "i64.le_s"
      when I64LeU then "i64.le_u"
      when I64GeS then "i64.ge_s"
      when I64GeU then "i64.ge_u"
        # f32 comparisons
      when F32Eq then "f32.eq"
      when F32Ne then "f32.ne"
      when F32Lt then "f32.lt"
      when F32Gt then "f32.gt"
      when F32Le then "f32.le"
      when F32Ge then "f32.ge"
        # f64 comparisons
      when F64Eq then "f64.eq"
      when F64Ne then "f64.ne"
      when F64Lt then "f64.lt"
      when F64Gt then "f64.gt"
      when F64Le then "f64.le"
      when F64Ge then "f64.ge"
        # i32 arithmetic
      when I32Clz    then "i32.clz"
      when I32Ctz    then "i32.ctz"
      when I32Popcnt then "i32.popcnt"
      when I32Add    then "i32.add"
      when I32Sub    then "i32.sub"
      when I32Mul    then "i32.mul"
      when I32DivS   then "i32.div_s"
      when I32DivU   then "i32.div_u"
      when I32RemS   then "i32.rem_s"
      when I32RemU   then "i32.rem_u"
      when I32And    then "i32.and"
      when I32Or     then "i32.or"
      when I32Xor    then "i32.xor"
      when I32Shl    then "i32.shl"
      when I32ShrS   then "i32.shr_s"
      when I32ShrU   then "i32.shr_u"
      when I32Rotl   then "i32.rotl"
      when I32Rotr   then "i32.rotr"
        # i64 arithmetic
      when I64Clz    then "i64.clz"
      when I64Ctz    then "i64.ctz"
      when I64Popcnt then "i64.popcnt"
      when I64Add    then "i64.add"
      when I64Sub    then "i64.sub"
      when I64Mul    then "i64.mul"
      when I64DivS   then "i64.div_s"
      when I64DivU   then "i64.div_u"
      when I64RemS   then "i64.rem_s"
      when I64RemU   then "i64.rem_u"
      when I64And    then "i64.and"
      when I64Or     then "i64.or"
      when I64Xor    then "i64.xor"
      when I64Shl    then "i64.shl"
      when I64ShrS   then "i64.shr_s"
      when I64ShrU   then "i64.shr_u"
      when I64Rotl   then "i64.rotl"
      when I64Rotr   then "i64.rotr"
        # f32 arithmetic
      when F32Abs      then "f32.abs"
      when F32Neg      then "f32.neg"
      when F32Ceil     then "f32.ceil"
      when F32Floor    then "f32.floor"
      when F32Trunc    then "f32.trunc"
      when F32Nearest  then "f32.nearest"
      when F32Sqrt     then "f32.sqrt"
      when F32Add      then "f32.add"
      when F32Sub      then "f32.sub"
      when F32Mul      then "f32.mul"
      when F32Div      then "f32.div"
      when F32Min      then "f32.min"
      when F32Max      then "f32.max"
      when F32Copysign then "f32.copysign"
        # f64 arithmetic
      when F64Abs      then "f64.abs"
      when F64Neg      then "f64.neg"
      when F64Ceil     then "f64.ceil"
      when F64Floor    then "f64.floor"
      when F64Trunc    then "f64.trunc"
      when F64Nearest  then "f64.nearest"
      when F64Sqrt     then "f64.sqrt"
      when F64Add      then "f64.add"
      when F64Sub      then "f64.sub"
      when F64Mul      then "f64.mul"
      when F64Div      then "f64.div"
      when F64Min      then "f64.min"
      when F64Max      then "f64.max"
      when F64Copysign then "f64.copysign"
        # Conversions
      when I32WrapI64        then "i32.wrap_i64"
      when I32TruncF32S      then "i32.trunc_f32_s"
      when I32TruncF32U      then "i32.trunc_f32_u"
      when I32TruncF64S      then "i32.trunc_f64_s"
      when I32TruncF64U      then "i32.trunc_f64_u"
      when I64ExtendI32S     then "i64.extend_i32_s"
      when I64ExtendI32U     then "i64.extend_i32_u"
      when I64TruncF32S      then "i64.trunc_f32_s"
      when I64TruncF32U      then "i64.trunc_f32_u"
      when I64TruncF64S      then "i64.trunc_f64_s"
      when I64TruncF64U      then "i64.trunc_f64_u"
      when F32ConvertI32S    then "f32.convert_i32_s"
      when F32ConvertI32U    then "f32.convert_i32_u"
      when F32ConvertI64S    then "f32.convert_i64_s"
      when F32ConvertI64U    then "f32.convert_i64_u"
      when F32DemoteF64      then "f32.demote_f64"
      when F64ConvertI32S    then "f64.convert_i32_s"
      when F64ConvertI32U    then "f64.convert_i32_u"
      when F64ConvertI64S    then "f64.convert_i64_s"
      when F64ConvertI64U    then "f64.convert_i64_u"
      when F64PromoteF32     then "f64.promote_f32"
      when I32ReinterpretF32 then "i32.reinterpret_f32"
      when I64ReinterpretF64 then "i64.reinterpret_f64"
      when F32ReinterpretI32 then "f32.reinterpret_i32"
      when F64ReinterpretI64 then "f64.reinterpret_i64"
        # Sign extension
      when I32Extend8S  then "i32.extend8_s"
      when I32Extend16S then "i32.extend16_s"
      when I64Extend8S  then "i64.extend8_s"
      when I64Extend16S then "i64.extend16_s"
      when I64Extend32S then "i64.extend32_s"
        # Reference types
      when RefNull   then "ref.null"
      when RefIsNull then "ref.is_null"
      when RefFunc   then "ref.func"
      else
        raise "Unknown opcode: #{self}"
      end
    end

    # Parse WAT text format name to opcode
    def self.from_name(name : String) : Opcode?
      case name
      # Control instructions
      when "unreachable"   then Unreachable
      when "nop"           then Nop
      when "block"         then Block
      when "loop"          then Loop
      when "if"            then If
      when "else"          then Else
      when "end"           then End
      when "br"            then Br
      when "br_if"         then BrIf
      when "br_table"      then BrTable
      when "return"        then Return
      when "call"          then Call
      when "call_indirect" then CallIndirect
        # Parametric instructions
      when "drop"   then Drop
      when "select" then Select
        # Variable instructions
      when "local.get"  then LocalGet
      when "local.set"  then LocalSet
      when "local.tee"  then LocalTee
      when "global.get" then GlobalGet
      when "global.set" then GlobalSet
        # Table instructions
      when "table.get" then TableGet
      when "table.set" then TableSet
        # Memory instructions
      when "i32.load"     then I32Load
      when "i64.load"     then I64Load
      when "f32.load"     then F32Load
      when "f64.load"     then F64Load
      when "i32.load8_s"  then I32Load8S
      when "i32.load8_u"  then I32Load8U
      when "i32.load16_s" then I32Load16S
      when "i32.load16_u" then I32Load16U
      when "i64.load8_s"  then I64Load8S
      when "i64.load8_u"  then I64Load8U
      when "i64.load16_s" then I64Load16S
      when "i64.load16_u" then I64Load16U
      when "i64.load32_s" then I64Load32S
      when "i64.load32_u" then I64Load32U
      when "i32.store"    then I32Store
      when "i64.store"    then I64Store
      when "f32.store"    then F32Store
      when "f64.store"    then F64Store
      when "i32.store8"   then I32Store8
      when "i32.store16"  then I32Store16
      when "i64.store8"   then I64Store8
      when "i64.store16"  then I64Store16
      when "i64.store32"  then I64Store32
      when "memory.size"  then MemorySize
      when "memory.grow"  then MemoryGrow
        # Numeric constants
      when "i32.const" then I32Const
      when "i64.const" then I64Const
      when "f32.const" then F32Const
      when "f64.const" then F64Const
        # i32 comparisons
      when "i32.eqz"  then I32Eqz
      when "i32.eq"   then I32Eq
      when "i32.ne"   then I32Ne
      when "i32.lt_s" then I32LtS
      when "i32.lt_u" then I32LtU
      when "i32.gt_s" then I32GtS
      when "i32.gt_u" then I32GtU
      when "i32.le_s" then I32LeS
      when "i32.le_u" then I32LeU
      when "i32.ge_s" then I32GeS
      when "i32.ge_u" then I32GeU
        # i64 comparisons
      when "i64.eqz"  then I64Eqz
      when "i64.eq"   then I64Eq
      when "i64.ne"   then I64Ne
      when "i64.lt_s" then I64LtS
      when "i64.lt_u" then I64LtU
      when "i64.gt_s" then I64GtS
      when "i64.gt_u" then I64GtU
      when "i64.le_s" then I64LeS
      when "i64.le_u" then I64LeU
      when "i64.ge_s" then I64GeS
      when "i64.ge_u" then I64GeU
        # f32 comparisons
      when "f32.eq" then F32Eq
      when "f32.ne" then F32Ne
      when "f32.lt" then F32Lt
      when "f32.gt" then F32Gt
      when "f32.le" then F32Le
      when "f32.ge" then F32Ge
        # f64 comparisons
      when "f64.eq" then F64Eq
      when "f64.ne" then F64Ne
      when "f64.lt" then F64Lt
      when "f64.gt" then F64Gt
      when "f64.le" then F64Le
      when "f64.ge" then F64Ge
        # i32 arithmetic
      when "i32.clz"    then I32Clz
      when "i32.ctz"    then I32Ctz
      when "i32.popcnt" then I32Popcnt
      when "i32.add"    then I32Add
      when "i32.sub"    then I32Sub
      when "i32.mul"    then I32Mul
      when "i32.div_s"  then I32DivS
      when "i32.div_u"  then I32DivU
      when "i32.rem_s"  then I32RemS
      when "i32.rem_u"  then I32RemU
      when "i32.and"    then I32And
      when "i32.or"     then I32Or
      when "i32.xor"    then I32Xor
      when "i32.shl"    then I32Shl
      when "i32.shr_s"  then I32ShrS
      when "i32.shr_u"  then I32ShrU
      when "i32.rotl"   then I32Rotl
      when "i32.rotr"   then I32Rotr
        # i64 arithmetic
      when "i64.clz"    then I64Clz
      when "i64.ctz"    then I64Ctz
      when "i64.popcnt" then I64Popcnt
      when "i64.add"    then I64Add
      when "i64.sub"    then I64Sub
      when "i64.mul"    then I64Mul
      when "i64.div_s"  then I64DivS
      when "i64.div_u"  then I64DivU
      when "i64.rem_s"  then I64RemS
      when "i64.rem_u"  then I64RemU
      when "i64.and"    then I64And
      when "i64.or"     then I64Or
      when "i64.xor"    then I64Xor
      when "i64.shl"    then I64Shl
      when "i64.shr_s"  then I64ShrS
      when "i64.shr_u"  then I64ShrU
      when "i64.rotl"   then I64Rotl
      when "i64.rotr"   then I64Rotr
        # f32 arithmetic
      when "f32.abs"      then F32Abs
      when "f32.neg"      then F32Neg
      when "f32.ceil"     then F32Ceil
      when "f32.floor"    then F32Floor
      when "f32.trunc"    then F32Trunc
      when "f32.nearest"  then F32Nearest
      when "f32.sqrt"     then F32Sqrt
      when "f32.add"      then F32Add
      when "f32.sub"      then F32Sub
      when "f32.mul"      then F32Mul
      when "f32.div"      then F32Div
      when "f32.min"      then F32Min
      when "f32.max"      then F32Max
      when "f32.copysign" then F32Copysign
        # f64 arithmetic
      when "f64.abs"      then F64Abs
      when "f64.neg"      then F64Neg
      when "f64.ceil"     then F64Ceil
      when "f64.floor"    then F64Floor
      when "f64.trunc"    then F64Trunc
      when "f64.nearest"  then F64Nearest
      when "f64.sqrt"     then F64Sqrt
      when "f64.add"      then F64Add
      when "f64.sub"      then F64Sub
      when "f64.mul"      then F64Mul
      when "f64.div"      then F64Div
      when "f64.min"      then F64Min
      when "f64.max"      then F64Max
      when "f64.copysign" then F64Copysign
        # Conversions
      when "i32.wrap_i64"        then I32WrapI64
      when "i32.trunc_f32_s"     then I32TruncF32S
      when "i32.trunc_f32_u"     then I32TruncF32U
      when "i32.trunc_f64_s"     then I32TruncF64S
      when "i32.trunc_f64_u"     then I32TruncF64U
      when "i64.extend_i32_s"    then I64ExtendI32S
      when "i64.extend_i32_u"    then I64ExtendI32U
      when "i64.trunc_f32_s"     then I64TruncF32S
      when "i64.trunc_f32_u"     then I64TruncF32U
      when "i64.trunc_f64_s"     then I64TruncF64S
      when "i64.trunc_f64_u"     then I64TruncF64U
      when "f32.convert_i32_s"   then F32ConvertI32S
      when "f32.convert_i32_u"   then F32ConvertI32U
      when "f32.convert_i64_s"   then F32ConvertI64S
      when "f32.convert_i64_u"   then F32ConvertI64U
      when "f32.demote_f64"      then F32DemoteF64
      when "f64.convert_i32_s"   then F64ConvertI32S
      when "f64.convert_i32_u"   then F64ConvertI32U
      when "f64.convert_i64_s"   then F64ConvertI64S
      when "f64.convert_i64_u"   then F64ConvertI64U
      when "f64.promote_f32"     then F64PromoteF32
      when "i32.reinterpret_f32" then I32ReinterpretF32
      when "i64.reinterpret_f64" then I64ReinterpretF64
      when "f32.reinterpret_i32" then F32ReinterpretI32
      when "f64.reinterpret_i64" then F64ReinterpretI64
        # Sign extension
      when "i32.extend8_s"  then I32Extend8S
      when "i32.extend16_s" then I32Extend16S
      when "i64.extend8_s"  then I64Extend8S
      when "i64.extend16_s" then I64Extend16S
      when "i64.extend32_s" then I64Extend32S
        # Reference types
      when "ref.null"    then RefNull
      when "ref.is_null" then RefIsNull
      when "ref.func"    then RefFunc
      else
        nil
      end
    end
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

  # FC-prefixed instructions (bulk memory and table operations)
  class FcInstruction < Instruction
    getter fc_opcode : FcOpcode

    def initialize(@fc_opcode)
      # Use a placeholder base opcode - FC instructions don't have single-byte opcodes
      super(Opcode::Nop)
    end
  end

  # memory.init instruction
  class MemoryInitInstruction < Instruction
    getter data_idx : UInt32
    getter mem_idx : UInt32

    def initialize(@data_idx, @mem_idx = 0_u32)
      super(Opcode::Nop)
    end
  end

  # data.drop instruction
  class DataDropInstruction < Instruction
    getter data_idx : UInt32

    def initialize(@data_idx)
      super(Opcode::Nop)
    end
  end

  # memory.copy instruction
  class MemoryCopyInstruction < Instruction
    getter dest_mem : UInt32
    getter src_mem : UInt32

    def initialize(@dest_mem = 0_u32, @src_mem = 0_u32)
      super(Opcode::Nop)
    end
  end

  # memory.fill instruction
  class MemoryFillInstruction < Instruction
    getter mem_idx : UInt32

    def initialize(@mem_idx = 0_u32)
      super(Opcode::Nop)
    end
  end

  # table.init instruction
  class TableInitInstruction < Instruction
    getter elem_idx : UInt32
    getter table_idx : UInt32

    def initialize(@elem_idx, @table_idx = 0_u32)
      super(Opcode::Nop)
    end
  end

  # elem.drop instruction
  class ElemDropInstruction < Instruction
    getter elem_idx : UInt32

    def initialize(@elem_idx)
      super(Opcode::Nop)
    end
  end

  # table.copy instruction
  class TableCopyInstruction < Instruction
    getter dest_table : UInt32
    getter src_table : UInt32

    def initialize(@dest_table = 0_u32, @src_table = 0_u32)
      super(Opcode::Nop)
    end
  end

  # table.grow instruction
  class TableGrowInstruction < Instruction
    getter table_idx : UInt32

    def initialize(@table_idx = 0_u32)
      super(Opcode::Nop)
    end
  end

  # table.size instruction
  class TableSizeInstruction < Instruction
    getter table_idx : UInt32

    def initialize(@table_idx = 0_u32)
      super(Opcode::Nop)
    end
  end

  # table.fill instruction
  class TableFillInstruction < Instruction
    getter table_idx : UInt32

    def initialize(@table_idx = 0_u32)
      super(Opcode::Nop)
    end
  end

  # Expression (sequence of instructions)
  alias Expression = Array(Instruction)
end
