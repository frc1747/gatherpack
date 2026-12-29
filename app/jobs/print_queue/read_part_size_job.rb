module PrintQueue
  # Reads a new STL or 3MF file's size, for "142 × 88 × 30 mm" and which
  # printers it fits. One that can't be read stays blank ("Size not read");
  # it's never tried again.
  class ReadPartSizeJob < ApplicationJob
    queue_as :default
    # One at a time, so a request with many large files doesn't hold up
    # everything else that's queued.
    limits_concurrency key: "read_part_size", duration: 5.minutes

    # The file was removed, replaced or cleared first.
    discard_on ActiveJob::DeserializationError, ActiveStorage::FileNotFoundError

    def perform(print_file)
      return unless print_file.size_readable? && print_file.stored?

      size = print_file.file.blob.open { |file| PrintQueue::PartSize.read(file.path, print_file.filename) }
      print_file.update_columns(size_x: size[0], size_y: size[1], size_z: size[2]) if size
    end
  end
end
