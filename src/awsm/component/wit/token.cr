module Awsm::Component::WIT
  # Token types for WIT lexer
  enum TokenType
    # Keywords
    Interface
    World
    Type
    Record
    Variant
    Enum
    Flags
    Resource
    Func
    Use
    Import
    Export
    Package
    Include

    # Built-in types
    Bool
    U8
    U16
    U32
    U64
    S8
    S16
    S32
    S64
    F32
    F64
    Char
    String
    List
    Option
    Result
    Tuple

    # Symbols
    Colon     # :
    Semicolon # ;
    Comma     # ,
    Equals    # =
    Arrow     # ->
    LBrace    # {
    RBrace    # }
    LParen    # (
    RParen    # )
    LAngle    # <
    RAngle    # >
    Percent   # %
    At        # @
    Slash     # /
    Dot       # .

    # Literals and identifiers
    Identifier # kebab-case identifiers
    Number     # numeric literals (for versions, etc.)
    DocComment # /// comments

    # Special
    Newline
    EOF
  end

  # Token with position information
  struct Token
    getter type : TokenType
    getter value : String
    getter line : Int32
    getter column : Int32

    def initialize(@type : TokenType, @value : String, @line : Int32, @column : Int32)
    end

    def to_s(io : IO) : Nil
      io << @type.to_s << "(\"" << @value << "\") at " << @line << ":" << @column
    end
  end
end
