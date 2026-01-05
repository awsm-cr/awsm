module Awsm::Component::Binary
  # Binary reader for WebAssembly Component Model binary format.
  #
  # Extends the core WebAssembly binary reader with component-specific functionality.
  # The component binary format uses the same basic encoding as core WebAssembly
  # (LEB128 integers, UTF-8 strings) but with a different preamble and section structure.
  #
  # ## Component Binary Format
  #
  # A component binary starts with:
  # - **Magic number**: `0x00 0x61 0x73 0x6D` (same as core WASM: "\0asm")
  # - **Version**: `0x0d 0x00 0x00 0x00` (13 in little-endian, pre-standard)
  # - **Layer**: `0x01 0x00 0x00 0x00` (1 for component, 0 for core module)
  #
  # After the preamble comes a series of sections, each with:
  # - Section ID (1 byte)
  # - Section size (u32 LEB128)
  # - Section payload (size bytes)
  #
  # ## Usage
  #
  # ```
  # bytes = File.read("component.wasm")
  # reader = ComponentReader.new(bytes)
  # reader.validate_component_preamble # Raises if invalid
  # section_id = reader.read_component_section_id
  # ```
  class ComponentReader < Awsm::Binary::Reader
    # Component magic and version constants
    MAGIC_NUMBER      = 0x6D736100_u32 # Same as core WASM: 0x00 0x61 0x73 0x6D
    COMPONENT_VERSION =       0x0d_u32 # Pre-standard version
    COMPONENT_LAYER   =       0x01_u32 # Layer 1 = component (vs layer 0 = module)

    def initialize(bytes : Bytes)
      super(IO::Memory.new(bytes))
    end

    # Validate component preamble (magic + version + layer)
    def validate_component_preamble : Nil
      # Magic bytes (same as core WASM) - raw little-endian u32
      magic = read_u32_le
      if magic != MAGIC_NUMBER
        raise Awsm::Error::InvalidMagic.new
      end

      # Version (0x0d for pre-standard components) - raw little-endian u32
      version = read_u32_le
      if version != COMPONENT_VERSION
        raise ComponentError.new("Unsupported component version: 0x#{version.to_s(16)}, expected 0x#{COMPONENT_VERSION.to_s(16)}")
      end

      # Layer (0x01 for components) - raw little-endian u32
      layer = read_u32_le
      if layer != COMPONENT_LAYER
        raise ComponentError.new("Expected component layer 0x#{COMPONENT_LAYER.to_s(16)}, got 0x#{layer.to_s(16)}")
      end
    end

    # Read component section ID
    def read_component_section_id : ComponentSectionId
      id = read_byte
      ComponentSectionId.from_value(id)
    end

    # Read a vector (length-prefixed array)
    def read_vec(& : -> T) : Array(T) forall T
      count = read_u32
      Array(T).new(count.to_i32) do
        yield
      end
    end
  end

  # Component section identifiers.
  #
  # Each section type has a unique ID byte that appears before the section size.
  # Sections can appear in any order, and the same section type can appear
  # multiple times (except for custom and start sections).
  #
  # ## Section Order
  #
  # While sections can appear in any order, there are dependencies:
  # - Type definitions must come before items that reference them
  # - Imports must be resolved before instantiation
  # - Canonicals reference both types and core functions
  enum ComponentSectionId : UInt8
    Custom       =  0 # Custom metadata
    CoreModule   =  1 # Core WASM modules
    CoreInstance =  2 # Core module instances
    CoreType     =  3 # Core module types
    Component    =  4 # Nested components
    Instance     =  5 # Component instances
    Alias        =  6 # Outer scope references
    Type         =  7 # Component types
    Canonical    =  8 # Canonical ABI adapters
    Start        =  9 # Start function
    Import       = 10 # Imports
    Export       = 11 # Exports
    Value        = 12 # Data values (gated feature)
  end

  # Component value type opcodes for the binary type encoding.
  #
  # These opcodes identify different component value types in the binary format.
  # Each type is encoded as a single byte followed by any type-specific data.
  #
  # ## Type Categories
  #
  # - **Primitives** (0x74-0x7f): Basic scalar types
  # - **Containers** (0x6a-0x72): Compound types (record, variant, list, etc.)
  # - **Resources** (0x68-0x69): Owned and borrowed resource handles
  # - **Concurrency** (0x65-0x66): Stream and future types (gated feature)
  #
  # The opcodes are designed to not conflict with core WebAssembly type codes.
  enum ComponentValType : UInt8
    # Primitive types
    Bool         = 0x7f
    S8           = 0x7e
    U8           = 0x7d
    S16          = 0x7c
    U16          = 0x7b
    S32          = 0x7a
    U32          = 0x79
    S64          = 0x78
    U64          = 0x77
    F32          = 0x76
    F64          = 0x75
    Char         = 0x74
    String       = 0x73
    ErrorContext = 0x64 # Gated feature

    # Constructed types
    Record    = 0x72
    Variant   = 0x71
    List      = 0x70
    ListFixed = 0x67 # Gated feature
    Tuple     = 0x6f
    Flags     = 0x6e
    Enum      = 0x6d
    Option    = 0x6b
    Result    = 0x6a
    Own       = 0x69 # Resource ownership
    Borrow    = 0x68 # Resource borrow
    Stream    = 0x66 # Gated concurrency feature
    Future    = 0x65 # Gated concurrency feature
  end

  # Raised when component binary parsing encounters an error.
  #
  # This includes invalid magic numbers, unsupported versions,
  # malformed sections, or other binary format violations.
  class ComponentError < Exception
  end
end
