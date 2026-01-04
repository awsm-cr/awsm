# WASI Preview 2: wasi:clocks/monotonic-clock@0.2.0
# Provides access to a monotonic clock for measuring elapsed time

module Awsm::WASI::Preview2
  module Interfaces
    module Clocks
      # Monotonic clock interface
      # Time values are in nanoseconds
      module MonotonicClock
        alias Instant = UInt64
        alias Duration = UInt64

        # Read the current value of the clock
        # Returns nanoseconds since an arbitrary epoch
        def self.now : Instant
          # Crystal's Time.monotonic returns a Time::Span
          # Convert to nanoseconds
          Time.monotonic.total_nanoseconds.to_u64
        end

        # Query the resolution of the clock
        # Returns the minimum time interval that can be measured
        def self.resolution : Duration
          # Most systems have nanosecond resolution, but practical resolution
          # is typically in the microsecond range (1000 ns)
          1000_u64
        end

        # Subscribe to an instant in time
        # This would be used with wasi:io/poll for async operations
        # For now, this is a stub that would need poll integration
        def self.subscribe_instant(when_instant : Instant) : UInt32
          # TODO: Implement subscription mechanism for poll
          # This would return a pollable handle
          raise "Monotonic clock subscriptions not yet implemented"
        end

        # Subscribe to a duration from now
        # This would be used with wasi:io/poll for async operations
        def self.subscribe_duration(duration : Duration) : UInt32
          # TODO: Implement subscription mechanism for poll
          raise "Monotonic clock subscriptions not yet implemented"
        end
      end
    end
  end
end
