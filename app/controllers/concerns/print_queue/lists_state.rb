module PrintQueue
  # The two lists a request can be changed from. Each of their buttons sends
  # back=<name>, and what the list was showing as list[...], so the change
  # returns to the same place in it.
  module ListsState
    LISTS = {
      "requests" => { path: :print_queue_requests_path, keep: [ :search, :show, :page, { q: [ :s ] } ] },
      "to_print" => { path: :print_queue_prints_path, keep: %i[material_id fits] }
    }.freeze

    private

    # What the list is showing now, for its buttons to send.
    def list_state(name)
      params.permit(*LISTS.fetch(name)[:keep]).to_h
    end

    # The list the change was made from, or nil when it names neither.
    def list_to_return_to
      list = LISTS[params[:back]]
      public_send(list[:path], params.permit(list: list[:keep])[:list].to_h) if list
    end
  end
end
