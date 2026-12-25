require "random"

module Generators
  # Changes modules, components and text a little, in ways that get past the first check
  # of a parser: sizes that surround a change are corrected most of the time.
  struct Mutation
    EDGES = {0, 1, 2, 3, 4, 7, 8, 15, 16, 63, 64, 100, 127, 128, 255, 256, 1000, 4096, 65535, 65536, 1_000_000, 1 << 27, 1 << 28,
             Int32::MAX, 1_u64 << 31, UInt32::MAX, 1_u64 << 32, (1_u64 << 33) - 1, 1_u64 << 48, Int64::MAX, 1_u64 << 63, UInt64::MAX}.map(&.to_u64)
    BYTES = Bytes[0x00, 0x01, 0x02, 0x0b, 0x1f, 0x40, 0x41, 0x4e, 0x50, 0x5e, 0x5f, 0x60, 0x63, 0x64, 0x69, 0x6e, 0x70, 0x73, 0x7f, 0x80, 0xfb,
      0xfc, 0xfd, 0xfe, 0xff]
    # What nests in the binary formats: sections with code, modules and components.
    CODE        = 10_u8
    CORE_MODULE =  1_u8
    COMPONENT   =  4_u8

    TOKEN     = %r("(?:[^"\\]++|\\.)*+"|\(;.*?;\)|;;[^\n]*|//[^\n]*|/\*.*?\*/|[()]|[{}<>,;:=@.*/]|[^\s(){}<>,;:=@"./*]+|\s+)m
    WAT_TOKEN = /"(?:[^"\\]++|\\.)*+"|\(;.*?;\)|;;[^\n]*|[()]|[^\s()";]+|\s+|./m
    # A type that is repeated inline after its index, which has to agree with it.
    REPEATED = /\(type \$?\w+\) (?=\((param|result))/
    NUMBERS  = EDGES.map(&.to_s).to_a + ["-1", "0x1p-1074", "nan", "nan:0x7fffff", "inf", "-0", "1e999999999", "0x" + "f" * 40, "1_000", "1__0", "0x"]
    WORDS    = ["", "(", ")", "((", "))", "\"", "\"\\ff\"", "\"\\u{110000}\"", "\0", "\u202e", "é", "{", "}", "<", ">", "->", "$", "%", "%type", "(;", ";;",
                "/*", "//"]
    INSTRUCTIONS = {"(unreachable) ", "(drop) ", "(i32.const 0) ", "(ref.null any) ", "(return) "}

    # Words that may be used in the same places.
    TYPES = %w(i32 i64 f32 f64 v128 funcref externref anyref eqref i31ref structref arrayref exnref nullref i8 i16)
    HEAPS = %w(func extern any eq i31 struct array exn none nofunc noextern noexn)
    # What differs between instructions that take almost the same operands.
    VARIANTS = { {"get", "set"}, {"set", "tee"}, {"load", "store"}, {"_s", "_u"}, {"new", "new_default"}, {"8", "16"}, {"i32", "i64"}, {"f32", "f64"},
                {"copy", "init"}, {"br", "br_if"}, {"get_s", "get"}, {"get", "get_u"}, {"table", "elem"}, {"memory", "data"}, {"fill", "copy"} }
    # Those that change what is allowed.
    TOGGLES = {"mut", "null", "final", "sub", "shared", "declare", "i64"}

    def initialize(@random : Random)
    end

    # Changes the module or component *data*. Parts of *other* may get into it.
    def binary(data : Bytes, other : Bytes) : Bytes
      parts = sections(data)
      return bytes(data, other) if parts.nil? || parts.empty? || @random.rand < 0.05
      component = data[4, 4] != Bytes[1, 0, 0, 0]
      index = @random.rand(parts.size)
      kind, contents = parts[index]
      choice = @random.rand
      if choice < 0.04
        parts.delete_at(index)
      elsif choice < 0.08
        parts.insert(@random.rand(parts.size + 1), parts[index])
      elsif choice < 0.12
        parts.swap(index, @random.rand(parts.size))
      elsif choice < 0.16 && (theirs = sections(other)) && !theirs.empty?
        parts.insert(@random.rand(parts.size + 1), theirs.sample(@random))
      elsif component && kind.in?(CORE_MODULE, COMPONENT) && contents.size > 8
        parts[index] = {kind, binary(contents, other)}
      elsif !component && kind == CODE
        parts[index] = {kind, code(contents, other)}
      else
        parts[index] = {kind, bytes(contents, other)}
      end
      io = IO::Memory.new
      io.write(data[0, 8])
      parts.each do |id, part|
        io.write_byte(id)
        write(io, part.size)
        io.write(part)
      end
      io.to_slice
    end

    # Changes text, which is WAT or WIT. Parts of *other* may get into it.
    def text(text : String, other : String, wat : Bool) : String
      text = text.gsub(REPEATED, "") if wat && @random.rand < 0.7
      tokens = split(text, wat)
      theirs = other.empty? ? tokens.dup : split(other, wat)
      if wat && @random.rand < 0.8
        # Something that parses, but may be invalid.
        {1, 1, 1, 2, 3}.sample(@random).times do
          case @random.rand(5)
          when 0..2 then similar(tokens)
          when 3    then toggle(tokens)
          else           expressions(tokens, theirs)
          end
        end
        return tokens.join
      end
      {1, 1, 1, 2, 3}.sample(@random).times do
        change(tokens, theirs)
        tokens.reject!(&.empty?)
        tokens << "(" if tokens.empty?
      end
      tokens.join
    end

    private def split(text : String, wat : Bool) : Array(String)
      text.scan(wat ? WAT_TOKEN : TOKEN).map(&.[0])
    end

    private def write(io : IO, value : Int) : Nil
      value = value.to_u64
      loop do
        low = (value & 127).to_u8
        value >>= 7
        io.write_byte(value == 0 ? low : low | 128)
        break if value == 0
      end
    end

    # The number at *at*, and where it ends. The number is nil if it has no end.
    private def read(data : Bytes | Array(UInt8), at : Int32) : {UInt64?, Int32}
      value, shift = 0_u64, 0
      while at < data.size && shift <= 63
        byte = data[at]
        at += 1
        value |= (byte & 127).to_u64! << shift
        shift += 7
        return {value, at} if byte < 128
      end
      {nil, at}
    end

    # What begins with its size at *at*, and where it ends.
    private def sized(data : Bytes, at : Int32) : {Bytes, Int32}?
      size, start = read(data, at)
      return if size.nil? || size > data.size - start
      {data[start, size.to_i], start + size.to_i}
    end

    # The sections of a module or component, or nil.
    private def sections(data : Bytes) : Array({UInt8, Bytes})?
      return if data.size < 8
      found, at = [] of {UInt8, Bytes}, 8
      while at < data.size
        contents, following = sized(data, at + 1) || return
        found << {data[at], contents}
        at = following
      end
      found
    end

    # One change to a string of bytes, ignoring its structure.
    private def bytes(data : Bytes, other : Bytes) : Bytes
      data = data.to_a
      at = @random.rand(data.size + 1)
      stop = {data.size, at + {1, 1, 2, 4, 8, 32, 200}.sample(@random)}.min
      kind = @random.rand(9)
      kind = 8 if at == data.size && kind.in?(0, 1, 2, 6) || other.empty? && kind == 7
      case kind
      when 0 then data[at] ^= 1_u8 << @random.rand(8)
      when 1 then data[at] = BYTES.sample(@random)
      when 2 then data[at] &+= {-2, -1, 1, 2}.sample(@random)
      when 3 then data[at...stop] = [] of UInt8
      when 4 then data[at...at] = data[at...stop] * {1, 1, 2, 50}.sample(@random)
      when 5 then data[at...at] = Array.new({1, 2, 3}.sample(@random)) { BYTES.sample(@random) }
      when 6
        # Replace a whole number, whatever it means.
        number = IO::Memory.new
        write(number, EDGES.sample(@random))
        data[at...read(data, at)[1]] = number.to_slice.to_a
      when 7
        start = @random.rand(other.size)
        data[at...stop] = other[start, { {1, 2, 4, 16, 64}.sample(@random), other.size - start }.min].to_a
      else
        start = @random.rand(data.size + 1)
        data[at...at] = data[start, {1, 2, 5, 20}.sample(@random)]
      end
      Slice.new(data.to_unsafe, data.size)
    end

    # Changes one function body and corrects its size.
    private def code(contents : Bytes, other : Bytes) : Bytes
      count, at = read(contents, 0)
      return bytes(contents, other) if count.nil? || count == 0
      bodies = [] of Bytes
      count.times do
        body, at = sized(contents, at) || return bytes(contents, other)
        bodies << body
      end
      index = @random.rand(bodies.size)
      {1, 1, 1, 2, 4}.sample(@random).times { bodies[index] = bytes(bodies[index], other) }
      io = IO::Memory.new
      write(io, bodies.size)
      bodies.each do |body|
        write(io, body.size)
        io.write(body)
      end
      io.to_slice
    end

    # One change to text, ignoring its structure.
    private def change(tokens : Array(String), theirs : Array(String)) : Nil
      at = @random.rand(tokens.size + 1)
      stop = {tokens.size, at + {1, 1, 1, 3, 10, 40}.sample(@random)}.min
      case @random.rand(8)
      when 0
        tokens[at...stop] = [] of String
      when 1
        tokens[at...at] = tokens[at...stop] * {1, 1, 2, 100}.sample(@random)
      when 2
        numbers = tokens.each_index.select { |i| tokens[i][0].in?('0'..'9', '+', '-') }.to_a
        tokens[numbers.sample(@random)] = NUMBERS.sample(@random) unless numbers.empty?
      when 3
        tokens.insert(at, WORDS.sample(@random))
      when 4
        return if theirs.empty?
        tokens[at...stop] = theirs[@random.rand(theirs.size), {1, 2, 5, 20}.sample(@random)]
      when 5
        words = theirs.select(&.[0].letter?)
        tokens[at] = words.sample(@random) if at < tokens.size && !words.empty?
      when 6
        return if at == tokens.size
        token = tokens[at]
        cut = @random.rand(token.size + 1)
        rest = token[cut + @random.rand(2)..]? || ""
        tokens[at] = token[0, cut] + {"", "\\", "x", "0", "-", "_", "\n"}.sample(@random) + rest
      else
        other = @random.rand(tokens.size + 1)
        tokens.swap(at, other) if at < tokens.size && other < tokens.size
      end
    end

    # Index of the parenthesis that closes the one at *start*.
    private def closing(tokens : Array(String), start : Int32) : Int32?
      depth = 0
      (start...tokens.size).each do |at|
        case tokens[at]
        when "(" then depth += 1
        when ")" then depth -= 1
        end
        return at if depth == 0
      end
    end

    # The range of a random parenthesized expression.
    private def expression(tokens : Array(String), longest = 60) : Range(Int32, Int32)?
      starts = tokens.each_index.select { |i| tokens[i] == "(" }.to_a
      starts.sample(5, @random).each do |start|
        stop = closing(tokens, start)
        return start..stop if stop && stop - start < longest
      end
    end

    # Replaces a type, name, index or instruction by one like it.
    private def similar(tokens : Array(String)) : Nil
      types, heaps, names, indices, words = Array.new(5) { [] of Int32 }
      tokens.each_with_index do |token, i|
        if TYPES.includes?(token)
          types << i
        elsif i > 1 && HEAPS.includes?(token) && tokens[i - 2].in?("ref", "null")
          heaps << i
        elsif token.starts_with?('$')
          names << i
        elsif token.each_char.all?(&.ascii_number?)
          indices << i
        elsif token[0].letter? && token.matches?(/[._]/)
          words << i
        end
      end
      groups = [types, heaps, names, indices, words].reject(&.empty?)
      return if groups.empty?
      group = groups.sample(@random)
      at = group.sample(@random)
      tokens[at] = case group
                   when .same?(types) then TYPES.sample(@random)
                   when .same?(heaps) then HEAPS.sample(@random)
                   when .same?(names) then tokens[names.sample(@random)]
                   when .same?(indices)
                     step = {-1, 1, 1, 2, nil}.sample(@random)
                     step ? {0, tokens[at][0, 9].to_i + step}.max.to_s : "0"
                   else
                     others = variants(tokens[at])
                     3.times { others << tokens[words.sample(@random)] }
                     others.sample(@random)
                   end
    end

    private def variants(word : String) : Array(String)
      others = VARIANTS.to_a.flat_map { |a, b| [word.sub(a, b), word.sub(b, a)] }.reject(word)
      others << word if others.empty?
      others
    end

    # Adds or removes one of the words that change what is allowed.
    private def toggle(tokens : Array(String)) : Nil
      found = tokens.each_index.select { |i| TOGGLES.includes?(tokens[i]) }.to_a
      if !found.empty? && @random.rand < 0.7
        at = found.sample(@random)
        if at > 0 && tokens[at] == "mut" && tokens[at - 1] == "(" && (stop = closing(tokens, at - 1))
          tokens[at - 1..stop] = tokens[at + 1...stop]
        else
          tokens[at] = " "
        end
        return
      end
      refs = tokens.each_index.select { |i| i > 0 && tokens[i] == "ref" && tokens[i - 1] == "(" }.to_a
      tokens[refs.sample(@random)] = "ref null" unless refs.empty?
    end

    # Changes that keep parentheses balanced, and often the file valid.
    private def expressions(tokens : Array(String), theirs : Array(String)) : Nil
      range = expression(tokens) || return
      start, stop = range.begin, range.end
      case @random.rand(6)
      when 0
        tokens[range] = [] of String
      when 1
        tokens[start...start] = tokens[range] + [" "]
      when 2
        return if stop - start < 3
        # `(mut i32)` to `i32`, or an instruction to its operands.
        first = (start + 1...stop).find { |i| !tokens[i].blank? }
        tokens[range] = first ? tokens[first + 1...stop] : [] of String
      when 3
        source = @random.next_bool ? tokens : theirs
        expression(source).try { |other| tokens[range] = source[other] }
      when 4
        swap_operands(tokens, range)
      else
        tokens[start...start] = [INSTRUCTIONS.sample(@random)]
      end
    end

    private def swap_operands(tokens : Array(String), range : Range(Int32, Int32)) : Nil
      inner = (range.begin + 1...range.end).select { |i| tokens[i] == "(" }
      return if inner.size < 2
      first, second = inner.sample(2, @random).sort!
      first_end = closing(tokens, first) || return
      second_end = closing(tokens, second) || return
      return if first_end > second
      tokens[first..second_end] = tokens[second..second_end] + tokens[first_end + 1...second] + tokens[first..first_end]
    end
  end
end
