require "./monotonic_clock"
require "../io/poll"

module Awsm::WASI::Preview2::Interfaces::Clocks
  # Clock subscription for polling
  #
  # Allows waiting for a specific time or duration using wasi:io/poll
  class ClockSubscription
    alias Instant = MonotonicClock::Instant
    alias Duration = MonotonicClock::Duration

    @trigger_time : Instant
    @pollable : IO::Pollable

    # Create a subscription for a specific instant in time
    def self.subscribe_instant(when_instant : Instant, handle : UInt32) : ClockSubscription
      new(when_instant, handle)
    end

    # Create a subscription for a duration from now
    def self.subscribe_duration(duration : Duration, handle : UInt32) : ClockSubscription
      trigger_time = MonotonicClock.now + duration
      new(trigger_time, handle)
    end

    private def initialize(@trigger_time : Instant, handle : UInt32)
      @pollable = IO::Pollable.new(IO::Pollable::Type::Clock, handle)

      # Start a fiber to mark the pollable as ready when the time arrives
      spawn do
        wait_until_trigger
      end
    end

    getter pollable : IO::Pollable

    # Check if the subscription has been triggered
    def triggered? : Bool
      MonotonicClock.now >= @trigger_time
    end

    private def wait_until_trigger
      loop do
        if triggered?
          @pollable.mark_ready
          break
        end

        # Calculate remaining time
        current = MonotonicClock.now
        if current >= @trigger_time
          @pollable.mark_ready
          break
        end

        # Sleep for a small interval to avoid busy-waiting
        # TODO: Use proper timer-based scheduling
        remaining_ns = @trigger_time - current
        sleep_ms = Math.min(remaining_ns / 1_000_000, 10).to_i32
        sleep(sleep_ms.milliseconds) if sleep_ms > 0

        Fiber.yield
      end
    end
  end
end
