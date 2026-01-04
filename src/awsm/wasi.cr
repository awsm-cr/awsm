# WASI (WebAssembly System Interface) support
# Supports both Preview 1 (snapshot1) and Preview 2 (component model)

# Common utilities shared between versions
require "./wasi/common/types"
require "./wasi/common/resource_table"
require "./wasi/common/io"

# WASI Preview 1 (snapshot1) - Current implementation
require "./wasi/preview1/types"
require "./wasi/preview1/filesystem"
require "./wasi/preview1/cli"
require "./wasi/preview1/context"

# WASI Preview 2 (0.2.0) - Component model interfaces
require "./wasi/preview2/interfaces/io/streams"
require "./wasi/preview2/interfaces/cli/stdin"
require "./wasi/preview2/interfaces/cli/stdout"
require "./wasi/preview2/interfaces/cli/stderr"
require "./wasi/preview2/interfaces/cli/environment"
require "./wasi/preview2/interfaces/cli/exit"
require "./wasi/preview2/interfaces/clocks/monotonic_clock"
require "./wasi/preview2/interfaces/clocks/wall_clock"
require "./wasi/preview2/interfaces/random/random"
require "./wasi/preview2/interfaces/filesystem/types"
require "./wasi/preview2/context"

module Awsm::WASI
  # WASI version
  enum Version
    Preview1  # wasi_snapshot_preview1 - function-level imports
    Preview2  # WASI 0.2.0 - component model interfaces
  end

  # Re-export Preview1 types as WASI types for backward compatibility
  alias Context = Preview1::Context
  alias CLI = Preview1::CLI
  alias Filesystem = Preview1::Filesystem
  alias Errno = Preview1::Errno
end
