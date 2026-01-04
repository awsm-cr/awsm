# WASI Preview 2: wasi:cli/exit@0.2.0
# Provides program exit functionality

module Awsm::WASI::Preview2
  module Interfaces
    module CLI
      # Exit interface for terminating the program
      module Exit
        # Exit status - either success or failure
        enum ExitStatus
          Success
          Failure
        end

        # Exit the program with a status
        # This raises an exception to unwind the stack
        def self.exit(status : ExitStatus) : NoReturn
          code = status.success? ? 0 : 1
          raise Preview1::CLI::ExitException.new(code)
        end
      end
    end
  end
end
