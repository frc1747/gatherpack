# The table of requests on 3D print requests and To print: its cells, and the
# details that open below a row.
module PrintQueue::ListsHelper
  # What each list's table is inside, so a change in it brings back only that.
  LIST_FRAMES = { "requests" => "results", "to_print" => "waiting_list" }.freeze

  def print_list_frame(list, &block)
    turbo_frame_tag LIST_FRAMES.fetch(list), target: "_top", data: { controller: "print-queue-list",
      action: "click->print-queue-list#closed turbo:submit-start->print-queue-list#pressed " \
              "turbo:before-frame-render->print-queue-list#remember turbo:frame-render->print-queue-list#restore" }, &block
  end

  def print_part_count(print_request, to_print:)
    to_print ? print_request.print_parts.sum(&:to_take) : print_request.print_parts.size
  end

  # The materials of what's left to take.
  def print_materials_to_take(print_request)
    print_request.print_parts.select { |part| part.to_take.positive? }.map { |part| part.print_material&.name || "Any material" }.uniq.join(", ")
  end

  # A Yes or No column's cell. Yes sorts first.
  def print_flag_cell(value, &block)
    tag.td(data: { sort_value: value ? 1 : 2, filter_value: value ? "Yes" : "No" }) { block ? capture(&block) : ("Yes" if value) }
  end

  def print_do_first_cell(print_request, list:, state:)
    print_flag_cell(print_request.do_first?) do
      print_flag(print_request, :do_first, "Do first", policy(print_request).do_first?, list: list, state: state)
    end
  end

  def print_keep_files_cell(print_request, list:, state:)
    print_flag_cell(print_request.keep_files?) do
      print_flag(print_request, :keep_files, "Keep files", print_request_keeps_files?(print_request), list: list, state: state)
    end
  end

  # Whether this person can choose to keep the files, or stop keeping them.
  def print_request_keeps_files?(print_request)
    policy(print_request).keep_files? && !print_request.draft? && print_request.files_cleared_at.nil?
  end

  # "Printera Example has 2, expected Dec 30", for each person with some of
  # these prints in hand.
  def print_holders(prints)
    prints.select(&:in_hand?).group_by(&:person).map do |person, own|
      date = own.filter_map(&:expected_on).max
      [ "#{person.identifier_name} has #{own.sum(&:quantity)}", ("expected #{l date, format: :short}" if date) ].compact.join(", ")
    end
  end

  # What happens to the request's files, or nil when there's nothing to say.
  # A draft's go with the draft.
  def print_files_text(print_request)
    return if print_request.draft? || print_request.print_parts.all? { |part| part.print_files.empty? }
    return "Files were deleted on #{l print_request.files_cleared_at.to_date, format: :long}." if print_request.files_cleared_at
    return "Files are kept." if print_request.keep_files?

    months = PrintQueue::Config.keep_files_months
    return if months.nil?
    return "Files are deleted #{pluralize(months, "month")} after it's finished." unless print_request.finished?

    date = PrintQueue.local(print_request.finished_at).to_date + months.months
    "Files are deleted on #{l [ date, PrintQueue.today ].max, format: :long}."
  end

  private

  # The value in words, or for whoever may change it, on the button that does.
  def print_flag(print_request, flag, label, may_change, list:, state:)
    on = print_request.public_send(flag)
    return ("Yes" if on) unless may_change

    now, other = on ? %w[yes no] : %w[no yes]
    button_to now.capitalize, public_send(:"#{flag}_print_queue_request_path", print_request),
      params: { on: on ? "0" : "1", back: list, list: state }, id: dom_id(print_request, flag),
      class: "btn btn-sm #{on ? "btn-primary" : "btn-outline-secondary"}", form: { data: { turbo_frame: LIST_FRAMES.fetch(list) } },
      aria: { label: "#{label}, #{print_request.number_text}: #{now}. Change to #{other}" }
  end
end
