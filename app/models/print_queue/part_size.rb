# Reads a model file's outer size: [ width, depth, height ] in millimeters,
# or nil when it can't be read.
#
#   PrintQueue::PartSize.read(path, "bracket.stl")   # => [ 142.0, 88.0, 30.0 ]
#
# An STL carries no units, so its numbers are taken as millimeters; whoever
# shows the size converts it for a part marked Inches (PrintFile#outer_size).
# A STEP file isn't read.
#
# Every file is treated as hostile. It's read a piece at a time, within the
# limits below, whatever sizes and counts it claims. Over any of them the
# size is nil, the same as for a file that's damaged.
module PrintQueue
  module PartSize
    EXTENSIONS = %w[.stl .3mf].freeze
    # The largest side the columns hold.
    MAX_SIDE = 999_999.99

    LIMITS = {
      seconds: 60,
      # Unpacked, over every read of a 3MF's parts.
      bytes: 1.gigabyte,
      # XML elements, and a corner again for each way its object is turned.
      elements: 20_000_000,
      # Objects inside objects, and how many times they're placed in all. The
      # file can't list more objects, components and items than that either.
      depth: 16,
      placements: 50_000
    }.freeze

    # The file is damaged, or over a limit.
    class Unreadable < StandardError; end

    def self.read(path, filename, **limits)
      extension = File.extname(filename.to_s).downcase
      return unless EXTENSIONS.include?(extension) && PrintQueue::FileCheck.call(path.to_s, filename) == :model

      limits = LIMITS.merge(limits)
      budget = Budget.new(**limits.slice(:seconds, :bytes, :elements))
      size = if extension == ".stl"
        Stl.new(path, budget).size
      else
        ThreeMf.new(path, budget, **limits.slice(:depth, :placements)).size
      end
      tidy(size)
    rescue Unreadable, Zip::Error, Zlib::Error, Nokogiri::SyntaxError, SystemCallError, IOError, ArgumentError, RangeError
      nil
    end

    def self.tidy(size)
      return unless size&.all? { |side| side.finite? && side.between?(0, MAX_SIDE) }

      size.map { |side| side.round(2) } if size.any?(&:positive?)
    end
    private_class_method :tidy
  end
end
