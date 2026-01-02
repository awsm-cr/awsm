require "../../../spec_helper"

describe Awsm::Component::WIT::Lexer do
  describe "keywords" do
    it "lexes interface keyword" do
      lexer = Awsm::Component::WIT::Lexer.new("interface")
      tokens = lexer.tokenize

      tokens.size.should eq(2) # interface + EOF
      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Interface)
      tokens[0].value.should eq("interface")
    end

    it "lexes all keywords" do
      input = "interface world type record variant enum flags resource func use import export package"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Interface)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::World)
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::Type)
      tokens[3].type.should eq(Awsm::Component::WIT::TokenType::Record)
      tokens[4].type.should eq(Awsm::Component::WIT::TokenType::Variant)
      tokens[5].type.should eq(Awsm::Component::WIT::TokenType::Enum)
      tokens[6].type.should eq(Awsm::Component::WIT::TokenType::Flags)
      tokens[7].type.should eq(Awsm::Component::WIT::TokenType::Resource)
      tokens[8].type.should eq(Awsm::Component::WIT::TokenType::Func)
      tokens[9].type.should eq(Awsm::Component::WIT::TokenType::Use)
      tokens[10].type.should eq(Awsm::Component::WIT::TokenType::Import)
      tokens[11].type.should eq(Awsm::Component::WIT::TokenType::Export)
      tokens[12].type.should eq(Awsm::Component::WIT::TokenType::Package)
    end
  end

  describe "built-in types" do
    it "lexes numeric types" do
      input = "u8 u16 u32 u64 s8 s16 s32 s64 f32 f64"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::U8)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::U16)
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::U32)
      tokens[3].type.should eq(Awsm::Component::WIT::TokenType::U64)
      tokens[4].type.should eq(Awsm::Component::WIT::TokenType::S8)
      tokens[5].type.should eq(Awsm::Component::WIT::TokenType::S16)
      tokens[6].type.should eq(Awsm::Component::WIT::TokenType::S32)
      tokens[7].type.should eq(Awsm::Component::WIT::TokenType::S64)
      tokens[8].type.should eq(Awsm::Component::WIT::TokenType::F32)
      tokens[9].type.should eq(Awsm::Component::WIT::TokenType::F64)
    end

    it "lexes other built-in types" do
      input = "bool char string list option result tuple"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Bool)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Char)
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::String)
      tokens[3].type.should eq(Awsm::Component::WIT::TokenType::List)
      tokens[4].type.should eq(Awsm::Component::WIT::TokenType::Option)
      tokens[5].type.should eq(Awsm::Component::WIT::TokenType::Result)
      tokens[6].type.should eq(Awsm::Component::WIT::TokenType::Tuple)
    end
  end

  describe "identifiers" do
    it "lexes simple identifier" do
      lexer = Awsm::Component::WIT::Lexer.new("my-identifier")
      tokens = lexer.tokenize

      tokens.size.should eq(2)
      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[0].value.should eq("my-identifier")
    end

    it "lexes kebab-case identifiers" do
      input = "my-func my-type-name some-long-identifier"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[0].value.should eq("my-func")
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[1].value.should eq("my-type-name")
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[2].value.should eq("some-long-identifier")
    end

    it "lexes identifiers with mixed case words" do
      input = "WIT-demo HTTP-request"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[0].value.should eq("WIT-demo")
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[1].value.should eq("HTTP-request")
    end

    it "lexes escaped identifiers" do
      lexer = Awsm::Component::WIT::Lexer.new("%interface")
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[0].value.should eq("%interface")
    end
  end

  describe "symbols" do
    it "lexes colon" do
      lexer = Awsm::Component::WIT::Lexer.new(":")
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Colon)
    end

    it "lexes semicolon" do
      lexer = Awsm::Component::WIT::Lexer.new(";")
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Semicolon)
    end

    it "lexes comma" do
      lexer = Awsm::Component::WIT::Lexer.new(",")
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Comma)
    end

    it "lexes equals" do
      lexer = Awsm::Component::WIT::Lexer.new("=")
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Equals)
    end

    it "lexes arrow" do
      lexer = Awsm::Component::WIT::Lexer.new("->")
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Arrow)
      tokens[0].value.should eq("->")
    end

    it "lexes braces and parens" do
      lexer = Awsm::Component::WIT::Lexer.new("{ } ( ) < >")
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::LBrace)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::RBrace)
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::LParen)
      tokens[3].type.should eq(Awsm::Component::WIT::TokenType::RParen)
      tokens[4].type.should eq(Awsm::Component::WIT::TokenType::LAngle)
      tokens[5].type.should eq(Awsm::Component::WIT::TokenType::RAngle)
    end
  end

  describe "comments" do
    it "skips regular comments" do
      input = "interface // this is a comment\nworld"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens.size.should eq(4) # interface, newline, world, EOF
      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Interface)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Newline)
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::World)
    end

    it "lexes doc comments" do
      input = "/// This is a doc comment\ninterface"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::DocComment)
      tokens[0].value.should eq("This is a doc comment")
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Newline)
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::Interface)
    end

    it "skips block comments" do
      input = "interface /* this is\na block comment */ world"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens.size.should eq(3) # interface, world, EOF
      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Interface)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::World)
    end
  end

  describe "whitespace and newlines" do
    it "skips spaces and tabs" do
      input = "interface   \t  world"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens.size.should eq(3) # interface, world, EOF
      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Interface)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::World)
    end

    it "preserves newlines" do
      input = "interface\nworld"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens.size.should eq(4) # interface, newline, world, EOF
      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Interface)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Newline)
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::World)
    end
  end

  describe "complete WIT examples" do
    it "lexes a simple function declaration" do
      input = "greet: func(name: string) -> string"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[0].value.should eq("greet")
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Colon)
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::Func)
      tokens[3].type.should eq(Awsm::Component::WIT::TokenType::LParen)
      tokens[4].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[4].value.should eq("name")
      tokens[5].type.should eq(Awsm::Component::WIT::TokenType::Colon)
      tokens[6].type.should eq(Awsm::Component::WIT::TokenType::String)
      tokens[7].type.should eq(Awsm::Component::WIT::TokenType::RParen)
      tokens[8].type.should eq(Awsm::Component::WIT::TokenType::Arrow)
      tokens[9].type.should eq(Awsm::Component::WIT::TokenType::String)
    end

    it "lexes a type alias" do
      input = "type buffer = list<u8>"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Type)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[1].value.should eq("buffer")
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::Equals)
      tokens[3].type.should eq(Awsm::Component::WIT::TokenType::List)
      tokens[4].type.should eq(Awsm::Component::WIT::TokenType::LAngle)
      tokens[5].type.should eq(Awsm::Component::WIT::TokenType::U8)
      tokens[6].type.should eq(Awsm::Component::WIT::TokenType::RAngle)
    end

    it "lexes a record definition" do
      input = <<-WIT
      record point {
        x: u32,
        y: u32,
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Record)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[1].value.should eq("point")
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::LBrace)
      tokens[3].type.should eq(Awsm::Component::WIT::TokenType::Newline)
      tokens[4].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[4].value.should eq("x")
      tokens[5].type.should eq(Awsm::Component::WIT::TokenType::Colon)
      tokens[6].type.should eq(Awsm::Component::WIT::TokenType::U32)
      tokens[7].type.should eq(Awsm::Component::WIT::TokenType::Comma)
    end

    it "lexes an interface definition" do
      input = <<-WIT
      interface canvas {
        type canvas-id = u64;

        draw-line: func(canvas: canvas-id);
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      # Check key tokens
      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Interface)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[1].value.should eq("canvas")
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::LBrace)

      # Find the type alias
      type_idx = tokens.index { |t| t.type.type? }
      type_idx.should_not be_nil
      tokens[type_idx.not_nil! + 1].value.should eq("canvas-id")

      # Find the function
      func_idx = tokens.index { |t| t.value == "draw-line" }
      func_idx.should_not be_nil
      tokens[func_idx.not_nil! + 1].type.should eq(Awsm::Component::WIT::TokenType::Colon)
      tokens[func_idx.not_nil! + 2].type.should eq(Awsm::Component::WIT::TokenType::Func)
    end

    it "lexes an enum definition" do
      input = <<-WIT
      enum error-code {
        access,
        bad-descriptor,
      }
      WIT

      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].type.should eq(Awsm::Component::WIT::TokenType::Enum)
      tokens[1].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
      tokens[1].value.should eq("error-code")
      tokens[2].type.should eq(Awsm::Component::WIT::TokenType::LBrace)

      # Find "access"
      access_idx = tokens.index { |t| t.value == "access" }
      access_idx.should_not be_nil
      tokens[access_idx.not_nil!].type.should eq(Awsm::Component::WIT::TokenType::Identifier)
    end
  end

  describe "position tracking" do
    it "tracks line and column numbers" do
      input = "interface\nworld"
      lexer = Awsm::Component::WIT::Lexer.new(input)
      tokens = lexer.tokenize

      tokens[0].line.should eq(1)
      tokens[0].column.should eq(1)
      tokens[2].line.should eq(2) # "world" is on line 2
      tokens[2].column.should eq(1)
    end
  end

  describe "error handling" do
    it "raises error on unexpected character" do
      lexer = Awsm::Component::WIT::Lexer.new("$invalid")

      expect_raises(Awsm::Component::WIT::LexerError, /Unexpected character/) do
        lexer.tokenize
      end
    end
  end
end
