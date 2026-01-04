# WASI Preview 2: wasi:cli/stdout@0.2.0
# Provides access to standard output

module Awsm::WASI::Preview2
  module Interfaces
    module CLI
      # Standard output interface
      module Stdout
        # Get the standard output stream
        # Returns an output-stream handle
        def self.get_stdout(context : Context) : UInt32
          context.stdout_handle
        end
      end
    end
  end
end
