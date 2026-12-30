# A part's size, the printers it fits, and whether it can be shown in 3D.
module PrintQueue::SizesHelper
  # Bigger than this, a phone asks before loading a preview.
  PREVIEW_ASKS_ABOVE = 20.megabytes

  # "142 × 88 × 30.5 mm"
  def print_size_text(size)
    "#{size.map { |side| number_with_precision(side, precision: 1, strip_insignificant_zeros: true) }.join(" × ")} mm"
  end

  # "Fits: Big printer, My printer", of the printers this person could put it
  # on: the group's and their own. Nobody else's is ever named. Nil when no
  # bed's size is known.
  def print_fits_text(size)
    known = print_printer_choices.select(&:bed_size)
    return if known.empty?

    fitting = known.select { |printer| printer.fits?(size) }
    return "Fits: #{fitting.map(&:name).join(", ")}" if fitting.any?

    "Too big for #{known.map(&:name).to_sentence(two_words_connector: " or ", last_word_connector: " or ")}"
  end

  def print_previewable?(file)
    file.present? && file.size_readable? && file.stored?
  end
end
