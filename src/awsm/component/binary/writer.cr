require "../../binary/writer"

module Awsm::Component::Binary
  # Binary writer for WebAssembly Component Model binary format.
  #
  # Extends the core WebAssembly binary writer with component-specific
  # writing methods. Handles encoding of component preamble, sections,
  # types, and other component-specific structures.
  #
  # ## Usage
  #
  # ```
  # io = IO::Memory.new
  # writer = ComponentWriter.new(io)
  # writer.write_component_preamble
  # writer.write_component_section_id(ComponentSectionId::Type)
  # writer.write_u32(section_size)
  # # ... write section contents
  # ```
  class ComponentWriter < Awsm::Binary::Writer
    # Component magic and version constants
    MAGIC_NUMBER      = 0x6D736100_u32 # Same as core WASM: 0x00 0x61 0x73 0x6D
    COMPONENT_VERSION =       0x0d_u32 # Pre-standard version
    COMPONENT_LAYER   =       0x01_u32 # Layer 1 = component (vs layer 0 = module)

    def initialize(io : IO)
      super(io)
    end

    # Write component preamble (magic + version + layer)
    def write_component_preamble : Nil
      # Magic bytes (same as core WASM) - raw little-endian u32
      write_u32_le(MAGIC_NUMBER)

      # Version (0x0d for pre-standard components) - raw little-endian u32
      write_u32_le(COMPONENT_VERSION)

      # Layer (0x01 for components) - raw little-endian u32
      write_u32_le(COMPONENT_LAYER)
    end

    # Write component section ID
    def write_component_section_id(id : ComponentSectionId) : Nil
      write_byte(id.value)
    end

    # Write a vector (length-prefixed array)
    def write_vector(items : Array(T), &block : T -> Nil) : Nil forall T
      write_u32(items.size.to_u32)
      items.each do |item|
        yield item
      end
    end

    # Write component value type opcode
    def write_component_valtype_opcode(opcode : ComponentValType) : Nil
      write_byte(opcode.value)
    end

    # Write alias kind
    def write_alias_kind(kind : ComponentAST::AliasKind) : Nil
      kind_byte = case kind
                  when .core_module?
                    0x00_u8
                  when .core_type?
                    0x01_u8
                  when .type?
                    0x03_u8
                  when .func?
                    0x04_u8
                  when .value?
                    0x05_u8
                  when .component?
                    0x06_u8
                  when .instance?
                    0x07_u8
                  else
                    raise "Unknown alias kind: #{kind}"
                  end
      write_byte(kind_byte)
    end

    # Write canonical option
    def write_canonical_option(option : ComponentAST::CanonicalOption, index : UInt32? = nil) : Nil
      opcode = case option
               when .utf8?
                 0x00_u8
               when .utf16?
                 0x01_u8
               when .compact_utf16?
                 0x02_u8
               when .memory?
                 0x03_u8
               when .realloc?
                 0x04_u8
               when .post_return?
                 0x05_u8
               else
                 raise "Unknown canonical option: #{option}"
               end
      write_byte(opcode)

      # Some options require an index
      if option.memory? || option.realloc? || option.post_return?
        if idx = index
          write_u32(idx)
        else
          # Use 0 as default if no index provided
          write_u32(0_u32)
        end
      end
    end
  end
end
