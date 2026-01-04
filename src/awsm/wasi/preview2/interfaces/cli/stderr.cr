# WASI Preview 2: wasi:cli/stderr@0.2.0
# Provides access to standard error

module Awsm::WASI::Preview2
  module Interfaces
    module CLI
      # Standard error interface
      module Stderr
        # Get the standard error stream
        # Returns an output-stream handle
        def self.get_stderr(context : Context) : UInt32
          context.stderr_handle
        end
      end
    end
  end
end
