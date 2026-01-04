# WASI Preview 2: wasi:cli/environment@0.2.0
# Provides access to environment variables and command-line arguments

module Awsm::WASI::Preview2
  module Interfaces
    module CLI
      # Environment interface for accessing process environment
      module Environment
        # Get all environment variables as a list of (key, value) tuples
        def self.get_environment(context : Context) : Array(Tuple(String, String))
          context.env.to_a
        end

        # Get command-line arguments
        def self.get_arguments(context : Context) : Array(String)
          context.args
        end

        # Get initial working directory (optional)
        def self.initial_cwd(context : Context) : String?
          context.initial_cwd
        end
      end
    end
  end
end
