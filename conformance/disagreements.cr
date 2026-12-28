# Where wasm-tools 1.264 is known to differ from the specification, from proposals or from
# what awsm promises, so that awsm is right to accept or reject something else.
class Disagreements
  # What a file has to contain, by its extension, and why the difference is fine.
  record Difference, extension : String, pattern : Regex, reason : String

  DIFFERENCES = [
    Difference.new(".wat", /\A([^(]|(\(;(?:[^;(]|;(?!\))|\((?!;)|(?2))*+;\)))*+\z/, "a file without fields, which is a module because the parentheses around fields may be left out"),
    Difference.new(".wat", /\((data|elem)(\s|\(;.*?;\)|\$\S+)*\d/m, "a bare index in an active segment, from before there was `(memory 0)`"),
    Difference.new(".wat", /\\u\{[0-9a-fA-F_]*(__|_\})|\\u\{_/, "misplaced underscores in an escaped character"),
    Difference.new(".wat", /\(@[^\s"();]+"/, "a string right after the name of an annotation, which the specification allows"),
    Difference.new(".component.wat", /\A(\s|;;[^\n]*|\(;.*?;\))*(\((?!component)|\z)/m, "what is not in `(component)` is a core module to wasm-tools"),
    Difference.new(".component.wat", /\(type\s+\w+\)\s+\((param|result)/, "a function type written twice, differently, in the type of a module"),
    Difference.new(".component.wat", /\(canon\s+lower\s+[$\d]/, "an index that is not in `(func)`, as the grammar of components has it"),
    Difference.new(".wit", /package\s+[^;{]*:[^;{]*:/, "nested namespaces, which wasm-tools does not know"),
    Difference.new(".wit", /@\d+\.\d+\.\d+[-+][;\s{\/]/, "an empty pre-release or build, which semantic versions cannot have"),
    Difference.new(".wit", /[@=]\s*\d+\.\d+\.\d+[-+][\w.+-]*\.[a-z]\w*/, "a word after a dot in the pre-release of a version, which wasm-tools takes for something else"),
    Difference.new(".wit", /@external-id\([^)]*\)\s*use\b/, "an external id on `use`, which wasm-tools ignores"),
  ]

  # The same for the shared-everything-threads proposal. Read-modify-write instructions on
  # objects have their ordering twice there, and once for wasm-tools.
  ORDERINGS = Difference.new(".wasm", /\xFE[\x51-\x57\x5A\x5B\x60-\x66\x6B-\x71](?![\x00\x11])/, "one ordering where the proposal has two")

  # What wasm-tools rejects, but the overview of the proposal and newer versions allow: its
  # message, and the instruction it is about.
  OLDER = [
    # References to shared and to unshared objects are allowed anywhere.
    {/only allows (`i32`, `i64` and )?subtypes of `(any|eq)ref`/, /\A\xFE[\x4F\x50\x56-\x5C\x5F\x65-\x67\x6A\x70\x71]/},
    # Exchanges compare with any `eqref`.
    {/type mismatch: expected \(ref null \$type\), found (\((ref|shared)|eqref|i31ref|structref|arrayref|nullref)/, /\A\xFE[\x57\x5B\x66\x71]/},
    # Indirect calls can go through a table of shared functions.
    {/indirect calls must go through a table with type <= funcref/, /\A[\x11\x13]/},
    # Blocks in shared functions can have unshared types.
    {/shared functions cannot access unshared functions/, /\A[\x02-\x04\x06\x1F]/},
  ]

  # The other way around, what awsm says about locals and operands, which have to be shared in
  # shared functions, and about what shared globals start with. wasm-tools does not even
  # reject `(func (shared) (local anyref))`. The overview does not mention the
  # latter. awsm treats it like shared segments in the tests of the proposal.
  # wasm-tools also has another opcode for `ref.i31_shared`, see `#for_tools`.
  UNCHECKED = /\Afunction \d+: something shared or thread-local must have a shared type|\Afunction \d+: shared functions cannot use values of the unshared type|\Ashared functions cannot use the unshared global|\Aillegal opcode 0xfe 0x72/

  # A function type alone in `(rec)` is the same as one without, so functions that spell out
  # their type use it. wasm-tools defines another type for them, which leads to more indices.
  LONE_TYPE = /\(rec(?:\s|\(;.*?;\))+\(type\b(?:[^()]|(\((?:[^()]|(?1))*\)))*\)(?:\s|\(;.*?;\))*\)/m

  # An import with one name in a core module comes from the compact imports proposal, which
  # awsm does not have. Components have such imports too, so it only counts where awsm stops.
  COMPACT_IMPORT = /\(import\s+"[^"]*"\s+\z/

  # What wasm-tools does not know at all, in the text format and as bytes: wait queues,
  # `publish`, thread-local globals, and orderings of accesses to memories. The bytes can
  # also mean something else, so they count only with one of these problems.
  UNREADABLE    = /invalid value type|unknown 0xfe|illegal opcode|unknown opcode|heap type|leading byte|mutability|memop|memory order|unexpected/
  UNKNOWN_TEXT  = /waitqueue|thread_local|\bpublish\b|\b(struct|array|global|table)\.wait\b|\bmemory\.wait(32|64)\b|\b(i32|i64)\.atomic\.[\w.]+(\s|\(;.*?;\)|\$\S+)+(acqrel|seqcst)|\batomic\.fence(\s|\(;.*?;\))+(acqrel|seqcst)/m
  UNKNOWN_BYTES = /[\x5B\x5C]|\xFE[\x05-\x0C\x0F]|\xFE\x03\x01|\xFE[\x10-\x4E][\x10-\x1F\x50-\x5F]|[\x64-\x7F][\x08\x09]/

  # What tells on its own that wasm-tools lacks something: it has a feature of its own for
  # `pause`, and no shared segments.
  UNSUPPORTED = /acquire-release atomics support is not enabled|invalid flags byte in (data|element) segment/

  def initialize(@tools : String, @shared_everything : Bool)
  end

  # Whether awsm may disagree with wasm-tools about the file at *path*, which has *data*:
  # *problem* is what wasm-tools has with it, and nil if awsm alone rejects it, with
  # *message*.
  def explained?(path : String, data : Bytes, problem : String?, message : String) : Bool
    characters = characters(data)
    differences = @shared_everything ? DIFFERENCES + [ORDERINGS] : DIFFERENCES
    return true if differences.any? { |difference| path.ends_with?(difference.extension) && difference.pattern.matches?(characters) }
    return true if problem.nil? && path.ends_with?(".wat") && message.starts_with?("Invalid type index") && LONE_TYPE.matches?(characters)
    return true if problem.nil? && path.ends_with?(".wat") && compact_import?(characters, message)
    return UNCHECKED.matches?(message) unless problem
    @shared_everything && (unknown?(path, characters, problem) || outdated?(data, problem))
  end

  # *data*, a module as awsm reads it, with the older encodings that wasm-tools has for the
  # shared-everything-threads proposal.
  def for_tools(data : Bytes) : Bytes
    return data unless @shared_everything && data.size > 8 && data[4, 4] == Bytes[1, 0, 0, 0]
    data = data.dup
    (0...data.size - 1).each do |i|
      case {data[i], data[i + 1]}
      when {0xfb, 0x1f} then data[i], data[i + 1] = 0xfe_u8, 0x72_u8
      when {0xfe, 0x51..0x57}, {0xfe, 0x5a..0x5b}, {0xfe, 0x60..0x66}, {0xfe, 0x6b..0x71}
        data[i + 2] = 1_u8 if data[i + 2]? == 0x11
      end
    end
    data
  end

  private def compact_import?(characters : String, message : String) : Bool
    return false unless position = message.match(/\A(\d+):(\d+): unexpected token \(/)
    line = characters.lines[position[1].to_i - 1]? || return false
    COMPACT_IMPORT.matches?(line[0, position[2].to_i - 1])
  end

  private def unknown?(path : String, characters : String, problem : String) : Bool
    return UNKNOWN_TEXT.matches?(characters) unless path.ends_with?(".wasm")
    return true if UNSUPPORTED.matches?(problem)
    UNREADABLE.matches?(problem) && UNKNOWN_BYTES.matches?(characters)
  end

  private def outdated?(data : Bytes, problem : String) : Bool
    return false unless offset = problem.match(/\(at offset 0x([0-9a-f]+)\)/)
    patterns = OLDER.select { |message, _| message.matches?(problem) }.map(&.[1])
    return false if patterns.empty?
    # The offset is that in the binary format.
    binary = Driver.run(@tools, ["parse", "-"], input: for_tools(data)).bytes
    instruction = characters(binary[offset[1].to_i(16), 2]? || Bytes.empty)
    patterns.any?(&.matches?(instruction))
  end

  # A character for each byte, for patterns that look at bytes.
  private def characters(data : Bytes) : String
    String.build(data.size) { |io| data.each { |byte| io << byte.unsafe_chr } }
  end
end
