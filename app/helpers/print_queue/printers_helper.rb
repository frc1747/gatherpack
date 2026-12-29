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

  # "0.4 mm hardened (default), 0.2 mm stainless"; nil when it has none.
  def printer_nozzles_text(printer)
    nozzles = printer.printer_nozzles.sort_by { |nozzle| [ nozzle.default? ? 0 : 1, nozzle.size, nozzle.print_nozzle_type&.position || -1 ] }
    nozzles.map do |nozzle|
      # Only a first capital goes: "Hardened" but not "CHT".
      type = nozzle.print_nozzle_type&.name&.sub(/\A[[:upper:]](?=[[:lower:]])/, &:downcase)
      [ "#{printer_number(nozzle.size)} mm", type, ("(default)" if nozzle.default?) ].compact.join(" ")
    end.join(", ").presence
  end

  # The types to pick from, with a nozzle's own even when it's been retired.
  def printer_nozzle_type_options(current_id)
    @printer_nozzle_types ||= PrintNozzleType.ordered.to_a
    @printer_nozzle_types.select { |type| type.active? || type.id == current_id }.map { |type| [ type.name, type.id ] }
  end

  def printer_taking_words(printer)
    return "Retired" unless printer.active?

    printer.taking_prints? ? "Yes" : "Not now"
  end
end
