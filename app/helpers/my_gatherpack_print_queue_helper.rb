# The home page's 3D print to-dos. Each row comes from PrintQueue::WaitingOn,
# the query To print reads. They link to an existing page, except prints
# ready to pick up, which have a Got it button.
module MyGatherpackPrintQueueHelper
  def my_gatherpack_print_queue_items
    my_gatherpack_print_queue_todos.reject { |todo| todo.kind == :collect }.map { |todo| my_gatherpack_print_queue_item(todo) }
  end

  # The path is where Got it posts; the title links to the request.
  def my_gatherpack_print_queue_ready_items
    my_gatherpack_print_queue_todos.select { |todo| todo.kind == :collect }.map do |todo|
      print_request = todo.print_request
      ready = [ "Ready", todo.places.to_sentence.presence ].compact.join(": ")
      print_queue_item(todo, link_to(print_request.display_title, print_queue_request_path(print_request)),
        "#{ready} · #{print_request.number_text}", collect_print_queue_prints_path(ids: todo.prints.map(&:id)), "Got it", "box-open")
    end
  end

  private

  def my_gatherpack_print_queue_todos
    person = current_user.person
    person ? PrintQueue::WaitingOn.for(person).todos : []
  end

  def my_gatherpack_print_queue_item(todo)
    print_request = todo.print_request
    case todo.kind
    when :update
      print_queue_item(todo, print_request.display_title, todo.comment.to_s.truncate(80), print_queue_request_path(print_request), "Update", "cube")
    when :fix
      print_queue_item(todo, print_request.display_title, "#{pluralize(todo.count, "part")} waiting for a new file", print_queue_request_path(print_request), "Update", "cube")
    when :overdue
      print_queue_item(todo, "#{pluralize(todo.count, "3D print")} past the date you gave", nil, print_queue_prints_path, "Open To print", "layer-group")
    end
  end

  def print_queue_item(todo, title, detail, path, action, icon)
    detail = [ ("ASAP" if todo.asap), detail.presence ].compact.join(" · ").presence
    MyGatherpack::Item.new(title: title, detail: detail, at: todo.needed_by, path: path, action: action, icon: icon)
  end
end
