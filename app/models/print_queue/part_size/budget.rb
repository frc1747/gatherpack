module PrintQueue
  module PartSize
    # What reading one file may use. Raises Unreadable once any of it is
    # spent.
    class Budget
      # Asking the clock for each element would take longer than reading it.
      ELEMENTS_PER_LOOK = 1024

      def initialize(seconds:, bytes:, elements:)
        @deadline = now + seconds
        @bytes = bytes
        @elements = elements
      end

      def spend_bytes(count)
        @bytes -= count
        raise Unreadable, "too much to unpack" if @bytes.negative?

        check_time
      end

      def spend_elements(count = 1)
        before = @elements
        @elements -= count
        raise Unreadable, "too many elements" if @elements.negative?

        check_time if before / ELEMENTS_PER_LOOK != @elements / ELEMENTS_PER_LOOK
      end

      def check_time
        raise Unreadable, "took too long" if now > @deadline
      end

      private

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
