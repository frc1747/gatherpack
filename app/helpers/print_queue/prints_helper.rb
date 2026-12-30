# The print team's screens: a print's words, the pickers on Take, and how to
# print a part.
module PrintQueue::PrintsHelper
  PRINT_STATUS_WORDS = {
    "taken" => "Not started", "printing" => "Printing", "printed" => "Printed", "ready" => "Ready to pick up",
    "collected" => "Picked up", "given_back" => "Given back", "rejected" => "Problem"
  }.freeze
  PRINT_STATUS_COLORS = { "printing" => "primary", "printed" => "info", "ready" => "success", "rejected" => "danger" }.freeze
  # The one button each print shows, by its status.
  PRINT_NEXT_STEPS = { "taken" => "Start", "printing" => "Printed", "printed" => "Dropped off" }.freeze

  def print_button_class(style)
    "btn d-inline-flex align-items-center #{style}"
  end

  # Big enough to press one-handed on a phone.
  def print_button_style
    "min-height: 44px"
  end

  # The end of a step's form: Cancel, which brings its button back, and the
  # button that does it, named as that one is.
  def print_step_buttons(label, cancel: "print-queue-step#close")
    tag.div(class: "d-flex flex-wrap gap-2") do
      button_tag("Cancel", type: "button", class: print_button_class("btn-secondary print-queue-scripted"), style: print_button_style, data: { action: cancel }) +
        button_tag(label, type: "submit", name: nil, class: print_button_class("btn-primary"), style: print_button_style)
    end
  end

  def print_status_badge(print)
    tag.span PRINT_STATUS_WORDS.fetch(print.status), class: "badge text-bg-#{PRINT_STATUS_COLORS.fetch(print.status, "secondary")}"
  end

  def print_next_step(print)
    PRINT_NEXT_STEPS[print.status]
  end

  # "today", "tomorrow" or "Jan 05".
  def print_day(date)
    case date
    when Date.current then "today"
    when Date.tomorrow then "tomorrow"
    else l(date, format: :short)
    end
  end

  # "Due by tomorrow", with ASAP beside it, on the print team's lists.
  def print_due_text(print_request)
    date = print_request.needed_by
    safe_join([ date ? "Due by #{print_day(date)}" : "No due date", print_asap_badge(print_request) ].compact, " ")
  end

  def print_asap_badge(print_request)
    tag.span("ASAP", class: "badge text-bg-danger") if print_request.asap?
  end

  # The printers to choose from on Take: the person's own first, then the
  # group's.
  def print_printer_choices
    @print_printer_choices ||= Printer.usable_by(current_user.person)
      .sort_by { |printer| [ printer.group_owned? ? 1 : 0, printer.name.downcase ] }
  end

  # "Big printer: Pat Example's print is on it, due tomorrow." for each of
  # them with a print going.
  def print_busy_printers
    @print_busy_printers ||= PrintJob.printing.where(printer_id: print_printer_choices.map(&:id))
      .includes(:person, :printer).order(:expected_on).map do |print|
        whose = print.person_id == current_user.person.id ? "your" : "#{print.person.identifier_name}'s"
        due = ", due #{print_day(print.expected_on)}" if print.expected_on
        "#{print.printer.name}: #{whose} print is on it#{due}."
      end
  end

  # "PETG · Black · Strong", leaving nothing for the reader to guess.
  def print_part_choices(part)
    [ part.print_material&.name || "Any material", part.print_color&.name || "Any color", part.print_strength&.name ].compact.join(" · ")
  end

  # "PETG · Black", what it's really printed with as far as anyone said.
  def print_filament_text(print)
    [ print.material_used&.name, print.color_used&.name ].compact.join(" · ").presence
  end

  # A list's active rows, and the one asked for if it has been retired.
  def print_filament_options(list, asked_id = nil)
    @print_filament_rows ||= {}
    (@print_filament_rows[list] ||= list.ordered.to_a).select { |row| row.active? || row.id == asked_id }.map { |row| [ row.name, row.id ] }
  end

  # Whose filament this person said they used last, from the timeline since
  # a print to be printed again forgets it. Printed repeats what the same try
  # said at Start, so it counts only for a try that was never started.
  def print_last_filament_owner
    return @print_last_filament_owner if defined?(@print_last_filament_owner)

    steps = PrintRequestEvent.where(actor: current_user.person, action: %w[started printed]).where.not(print_job_id: nil)
      .order(created_at: :desc).limit(50).to_a
    said = steps.each_with_index.find do |step, index|
      before = steps.drop(index + 1).find { |other| other.print_job_id == step.print_job_id }
      step.field_changes["filament_owner"].present? && (step.action == "started" || before&.action != "started")
    end
    @print_last_filament_owner = said&.first&.field_changes&.fetch("filament_owner")
  end

  # [label, value] for everything else the person printing needs to know.
  def print_part_instructions(part)
    settings = part.settings
    numbers = [
      ("#{number_with_precision(settings[:layer_height], precision: 2, strip_insignificant_zeros: true)} mm layers" if settings[:layer_height]),
      (pluralize(settings[:walls], "wall") if settings[:walls]),
      ("#{settings[:infill_percent]}% infill" if settings[:infill_percent])
    ].compact.join(", ")
    [
      [ "Settings", numbers.presence || "Whatever prints best" ],
      [ "Which way up", part.orientation.presence || "Whatever prints best" ],
      [ "Supports", PrintPart::SUPPORTS.fetch(part.supports, "Whatever prints best") ],
      [ "Must fit exactly", part.must_fit ],
      [ "Finishing", part.finishing ],
      [ "File units", PrintPart::UNITS.fetch(part.units, "Millimeters") ],
      [ "Note", part.note ]
    ].reject { |_, value| value.blank? }
  end

  # The part's file or link, and its extra files.
  def print_part_downloads(part)
    file = part.current_file
    links = []
    links << link_to("Download version #{file.version}", print_queue_file_path(file), data: { turbo: false }) if file&.stored?
    links << link_to("Open link", part.url, target: "_blank", rel: "noopener noreferrer") if PrintQueue.web_link?(part.url)
    links.concat(part.extra_files.select(&:stored?).map { |extra| link_to(extra.filename, print_queue_file_path(extra), data: { turbo: false }) })
    links.empty? ? "Its file isn't kept here any more." : safe_join(links, " · ")
  end
end
