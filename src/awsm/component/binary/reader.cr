module Awsm::Component::Binary
  # Binary reader for component binary format
  # Extends the core binary reader with component-specific functionality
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
        raise Awsm::InvalidMagic.new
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

  # Component section IDs (0-12)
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

  # Component value type opcodes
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

  # Component errors
  class ComponentError < Exception
  end
end
