module Awsm::Runtime
  # Configuration for execution limits to prevent DoS attacks and resource exhaustion
  struct ExecutionLimits
    # Maximum number of instructions to execute before throwing GasExhausted (nil = unlimited)
    getter max_instructions : UInt64?

    # Maximum call stack depth (nil = unlimited)
    getter max_call_depth : UInt32?

    # Maximum memory size in pages (nil = use module's max, if any)
    getter max_memory_pages : UInt32?

    # Maximum table size in elements (nil = use module's max, if any)
    getter max_table_elements : UInt32?

    # Maximum number of memories (default = 1 for WASM 1.0)
    getter max_memories : UInt32

    # Maximum number of tables (default = 1 for WASM 1.0)
    getter max_tables : UInt32

    def initialize(
      @max_instructions : UInt64? = nil,
      @max_call_depth : UInt32? = nil,
      @max_memory_pages : UInt32? = nil,
      @max_table_elements : UInt32? = nil,
      @max_memories : UInt32 = 1_u32,
      @max_tables : UInt32 = 1_u32,
    )
    end

    # Create unlimited execution (no limits)
    def self.unlimited : ExecutionLimits
      new(
        max_instructions: nil,
        max_call_depth: nil,
        max_memory_pages: nil,
        max_table_elements: nil,
        max_memories: 100_u32,
        max_tables: 100_u32
      )
    end

    # Create default limits (reasonable for production)
    def self.default : ExecutionLimits
      new(
        max_instructions: 100_000_000_u64,  # 100 million instructions
        max_call_depth: 1024_u32,           # 1024 call frames
        max_memory_pages: 65536_u32,        # 4GB (65536 * 64KB)
        max_table_elements: 10_000_000_u32, # 10 million table elements
        max_memories: 1_u32,
        max_tables: 1_u32
      )
    end

    # Create strict limits (for untrusted code)
    def self.strict : ExecutionLimits
      new(
        max_instructions: 1_000_000_u64, # 1 million instructions
        max_call_depth: 256_u32,         # 256 call frames
        max_memory_pages: 1024_u32,      # 64MB (1024 * 64KB)
        max_table_elements: 10_000_u32,  # 10k table elements
        max_memories: 1_u32,
        max_tables: 1_u32
      )
    end
  end
end
