# WASI Preview 2: wasi:cli/stdin@0.2.0
# Provides access to standard input

module Awsm::WASI::Preview2
  module Interfaces
    module CLI
      # Standard input interface
      module Stdin
        # Get the standard input stream
        # Returns an input-stream handle
        def self.get_stdin(context : Context) : UInt32
          context.stdin_handle
        end
      end
    end
  end
end
