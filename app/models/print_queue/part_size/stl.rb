module PrintQueue
  module PartSize
    # The size of an STL, binary or text.
    class Stl
      HEADER_BYTES = FileCheck::BINARY_STL_HEADER
      TRIANGLE_BYTES = FileCheck::BINARY_STL_TRIANGLE
      TRIANGLES_PER_READ = 1024
      # Three corners, between a normal and two spare bytes.
      TRIANGLE = "x12e9x2".freeze
      # Longer than any line that belongs in a text STL.
      MAX_LINE = 1.kilobyte
      VERTEX = /\A\s*vertex\s+(\S+)\s+(\S+)\s+(\S+)\s*\z/i

      def initialize(path, budget)
        @path = path
        @budget = budget
        @low = [ Float::INFINITY ] * 3
        @high = [ -Float::INFINITY ] * 3
      end

      def size
        File.open(@path, "rb") { |file| binary?(file) ? read_binary(file) : read_text(file) }
        @high.zip(@low).map { |high, low| high - low }
      end

      private

      # By its length, as FileCheck does: many binary files start with
      # "solid" too.
      def binary?(file)
        triangles = file.read(HEADER_BYTES).to_s.byteslice(80, 4).to_s.unpack1("V")
        file.size == HEADER_BYTES + TRIANGLE_BYTES * triangles.to_i
      end

      def read_binary(file)
        file.seek(HEADER_BYTES)
        while (piece = file.read(TRIANGLE_BYTES * TRIANGLES_PER_READ))
          triangles = piece.bytesize / TRIANGLE_BYTES
          @budget.spend_elements(triangles)
          numbers = piece.unpack(TRIANGLE * triangles)
          3.times { |axis| include_numbers(axis, (axis...numbers.size).step(3).map { |at| numbers[at] }) }
        end
      end

      def read_text(file)
        file.rewind
        while (line = file.gets("\n", MAX_LINE))
          raise Unreadable, "a line is too long" if line.bytesize == MAX_LINE

          @budget.spend_elements
          corner = line.match(VERTEX) or next
          3.times { |axis| include_numbers(axis, [ Float(corner[axis + 1]) ]) }
        end
      end

      def include_numbers(axis, numbers)
        raise Unreadable, "not a number" unless numbers.all?(&:finite?)

        low, high = numbers.minmax
        @low[axis] = low if low < @low[axis]
        @high[axis] = high if high > @high[axis]
      end
    end
  end
end
