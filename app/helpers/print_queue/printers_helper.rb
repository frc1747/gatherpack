module PrintQueue::PrintersHelper
  def printer_owner_name(printer)
    printer.group_owned? ? "The group's" : printer.owner.identifier_name
  end

  # Who a printer can belong to: the print team, and whoever has it now.
  def printer_owner_choices(printer)
    [ printer.owner, *PrintQueue::Recipients.print_team ].compact.uniq.sort_by { |person| person.identifier_name.downcase }
  end

  # "250 × 210 × 220 mm"; nil until any is given.
  def printer_bed(printer)
    sizes = [ printer.bed_x, printer.bed_y, printer.bed_z ]
    return if sizes.none?

    "#{sizes.map { |size| size ? printer_number(size) : "?" }.join(" × ")} mm"
  end

  def printer_number(number)
    number_with_precision(number, precision: 2, strip_insignificant_zeros: true)
  end

  def printer_taking_words(printer)
    return "Retired" unless printer.active?

    printer.taking_prints? ? "Yes" : "Not now"
  end
end
