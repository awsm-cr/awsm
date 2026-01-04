module Awsm::Text
  # Location in source file for error reporting
  struct Location
    getter line : Int32
    getter column : Int32
    getter offset : Int32

    def initialize(@line, @column, @offset)
    end

    def to_s(io : IO)
      io << "line " << @line << ", column " << @column
    end
  end

  # Token types for WAT format
  enum TokenType
    LParen     # (
    RParen     # )
    Keyword    # module, func, i32, etc.
    Identifier # $name
    Integer    # 42, 0xFF, -10
    Float      # 3.14, 0x1.5p+5, nan, inf
    String     # "hello"
    EOF
  end

  # A single token
  struct Token
    getter type : TokenType
    getter value : String
    getter location : Location

    def initialize(@type, @value, @location)
    end

    def to_s(io : IO)
      io << @type << "(\"" << @value << "\")"
    end
  end

  # WAT lexer/tokenizer
  class Lexer
    @source : String
    @pos : Int32
    @line : Int32
    @column : Int32
    @current_char : Char?

    def initialize(@source : String)
      @pos = 0
      @line = 1
      @column = 1
      @current_char = @source.size > 0 ? @source[0] : nil
    end

    # Get current location
    private def current_location : Location
      Location.new(@line, @column, @pos)
    end

    # Advance to next character
    private def advance : Nil
      if @current_char == '\n'
        @line += 1
        @column = 1
      else
        @column += 1
      end

      @pos += 1
      @current_char = @pos < @source.size ? @source[@pos] : nil
    end

    # Peek at next character without advancing
    private def peek(offset : Int32 = 1) : Char?
      peek_pos = @pos + offset
      peek_pos < @source.size ? @source[peek_pos] : nil
    end

    # Skip whitespace
    private def skip_whitespace : Nil
      while c = @current_char
        if c.whitespace?
          advance
        else
          break
        end
      end
    end

    # Skip line comment (;; ...)
    private def skip_line_comment : Nil
      # Skip ;;
      advance
      advance

      # Skip until newline or EOF
      while c = @current_char
        break if c == '\n'
        advance
      end
    end

    # Skip block comment (;; ... ;)
    private def skip_block_comment : Nil
      # Skip (;
      advance
      advance

      # Track nesting level for nested block comments
      depth = 1

      while depth > 0
        c = @current_char
        raise "Unexpected EOF in block comment" unless c

        if c == '(' && peek == ';'
          depth += 1
          advance
          advance
        elsif c == ';' && peek == ')'
          depth -= 1
          advance
          advance
        else
          advance
        end
      end
    end

    # Skip whitespace and comments
    private def skip_whitespace_and_comments : Nil
      loop do
        skip_whitespace

        c = @current_char
        return unless c

        # Line comment: ;;
        if c == ';' && peek == ';'
          skip_line_comment
          # Block comment: (;
        elsif c == '(' && peek == ';'
          skip_block_comment
        else
          return
        end
      end
    end

    # Read identifier ($name or keyword)
    private def read_identifier : String
      start_pos = @pos
      loc = current_location

      # Identifiers can start with $ or alphanumeric/special chars
      while c = @current_char
        break unless c.alphanumeric? || c == '_' || c == '.' || c == '$' || c == '-' || c == ':'
        advance
      end

      @source[start_pos...@pos]
    end

    # Read integer (decimal, hex, or negative)
    private def read_integer : String
      start_pos = @pos
      loc = current_location

      # Handle sign
      if @current_char == '-' || @current_char == '+'
        advance
      end

      # Handle hex (0x...)
      if @current_char == '0' && (peek == 'x' || peek == 'X')
        advance # 0
        advance # x
        while c = @current_char
          break unless c.hex? || c == '_'
          advance
        end
      else
        # Decimal
        while c = @current_char
          break unless c.ascii_number? || c == '_'
          advance
        end
      end

      @source[start_pos...@pos]
    end

    # Read float
    private def read_float : String
      start_pos = @pos
      loc = current_location

      # Handle sign
      if @current_char == '-' || @current_char == '+'
        advance
      end

      # Check for special values
      if @current_char == 'n' && peek == 'a' && peek(2) == 'n'
        advance
        advance
        advance
        return @source[start_pos...@pos]
      end

      if @current_char == 'i' && peek == 'n' && peek(2) == 'f'
        advance
        advance
        advance
        return @source[start_pos...@pos]
      end

      # Handle hex float (0x1.5p+5)
      if @current_char == '0' && (peek == 'x' || peek == 'X')
        advance # 0
        advance # x
        # Hex significand
        while c = @current_char
          break unless c.hex? || c == '_' || c == '.'
          advance
        end
        # Exponent (p or P)
        if @current_char == 'p' || @current_char == 'P'
          advance
          advance if @current_char == '+' || @current_char == '-'
          while c = @current_char
            break unless c.ascii_number? || c == '_'
            advance
          end
        end
      else
        # Decimal float
        while c = @current_char
          break unless c.ascii_number? || c == '_' || c == '.'
          advance
        end
        # Exponent (e or E)
        if @current_char == 'e' || @current_char == 'E'
          advance
          advance if @current_char == '+' || @current_char == '-'
          while c = @current_char
            break unless c.ascii_number? || c == '_'
            advance
          end
        end
      end

      @source[start_pos...@pos]
    end

    # Read string
    private def read_string : String
      loc = current_location
      result = String::Builder.new

      # Skip opening quote
      advance

      while c = @current_char
        raise "Unexpected EOF in string at #{loc}" unless c

        if c == '"'
          advance
          return result.to_s
        elsif c == '\\'
          advance
          escape = @current_char
          raise "Unexpected EOF in string escape at #{loc}" unless escape

          case escape
          when 't'  then result << '\t'
          when 'n'  then result << '\n'
          when 'r'  then result << '\r'
          when '"'  then result << '"'
          when '\'' then result << '\''
          when '\\' then result << '\\'
          when 'u'
            # Unicode escape: \u{...}
            advance
            raise "Expected '{' after \\u at #{loc}" unless @current_char == '{'
            advance
            hex_digits = String::Builder.new
            while @current_char && @current_char != '}'
              hex_digits << @current_char.not_nil!
              advance
            end
            raise "Expected '}' after unicode escape at #{loc}" unless @current_char == '}'
            codepoint = hex_digits.to_s.to_i(16)
            result << codepoint.chr
          else
            # Hex escape: \XX
            if escape.hex?
              hex_digit1 = escape
              advance
              hex_digit2 = @current_char
              raise "Expected second hex digit in escape at #{loc}" unless hex_digit2 && hex_digit2.hex?
              byte_value = "#{hex_digit1}#{hex_digit2}".to_i(16)
              result << byte_value.chr
            else
              raise "Unknown escape sequence \\#{escape} at #{loc}"
            end
          end
          advance
        else
          result << c
          advance
        end
      end

      raise "Unexpected EOF in string at #{loc}"
    end

    # Get next token
    def next_token : Token
      skip_whitespace_and_comments

      c = @current_char
      loc = current_location

      # EOF
      return Token.new(TokenType::EOF, "", loc) unless c

      # Left paren
      if c == '('
        advance
        return Token.new(TokenType::LParen, "(", loc)
      end

      # Right paren
      if c == ')'
        advance
        return Token.new(TokenType::RParen, ")", loc)
      end

      # String
      if c == '"'
        value = read_string
        return Token.new(TokenType::String, value, loc)
      end

      # Special float values (nan, inf, -inf, +inf)
      if c == 'n' && peek == 'a' && peek(2) == 'n'
        value = read_float
        return Token.new(TokenType::Float, value, loc)
      end

      if c == 'i' && peek == 'n' && peek(2) == 'f'
        value = read_float
        return Token.new(TokenType::Float, value, loc)
      end

      # Check for signed special floats (-inf, +inf)
      if (c == '-' || c == '+') && peek == 'i' && peek(2) == 'n' && peek(3) == 'f'
        value = read_float
        return Token.new(TokenType::Float, value, loc)
      end

      # Number (integer or float)
      # Float if it contains '.', 'e', 'E', 'p', 'P'
      if c.ascii_number? || c == '-' || c == '+'
        # Peek ahead to determine if it's a float
        is_float = false
        temp_pos = @pos

        # Skip sign if present
        if @source[temp_pos]? == '-' || @source[temp_pos]? == '+'
          temp_pos += 1
        end

        # Look ahead for float indicators
        while temp_pos < @source.size
          temp_c = @source[temp_pos]
          if temp_c == '.' || temp_c == 'e' || temp_c == 'E' || temp_c == 'p' || temp_c == 'P'
            is_float = true
            break
          end
          break unless temp_c.ascii_number? || temp_c == '_' || temp_c == 'x' || temp_c == 'X' || temp_c.hex?
          temp_pos += 1
        end

        if is_float
          value = read_float
          return Token.new(TokenType::Float, value, loc)
        else
          value = read_integer
          return Token.new(TokenType::Integer, value, loc)
        end
      end

      # Identifier or keyword
      if c.alphanumeric? || c == '$' || c == '_'
        value = read_identifier
        # Identifiers starting with $ are identifiers, others are keywords
        token_type = value.starts_with?('$') ? TokenType::Identifier : TokenType::Keyword
        return Token.new(token_type, value, loc)
      end

      raise "Unexpected character '#{c}' at #{loc}"
    end

    # Peek at next token without consuming it
    def peek_token : Token
      # Save state
      saved_pos = @pos
      saved_line = @line
      saved_column = @column
      saved_char = @current_char

      # Get next token
      token = next_token

      # Restore state
      @pos = saved_pos
      @line = saved_line
      @column = saved_column
      @current_char = saved_char

      token
    end

    # Tokenize entire source
    def tokenize : Array(Token)
      tokens = [] of Token
      loop do
        token = next_token
        tokens << token
        break if token.type.eof?
      end
      tokens
    end
  end

  # Lexer error
  class LexerError < Exception
  end
end
