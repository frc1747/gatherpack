module Orders
  # Which requesters' names a page links to their profiles: those
  # PersonPolicy#show? allows, worked out for the whole page at once so the
  # queries don't grow with the number of people on it.
  module RequesterLinks
    extend ActiveSupport::Concern

    included do
      helper_method :link_requester?
    end

    private

    def link_requesters(person_ids)
      viewer = current_user.person
      ids = person_ids.uniq
      @linkable_requester_ids = if current_user.admin
        ids.to_set
      else
        ids.select { |id| id == viewer.id }.to_set | sharing_a_team(viewer, ids)
      end
    end

    def link_requester?(person)
      @linkable_requester_ids.include?(person.id)
    end

    # A person's teams are their own and those above them, and those below
    # the ones they manage (Person#all_team_ids). So they share one with the
    # viewer when a team of theirs is at or under a viewer's team seen from
    # below, or one they manage is above a viewer's team.
    def sharing_a_team(viewer, ids)
      viewer_team_ids = viewer.all_teams.ids.to_set
      parents = Team.pluck(:id, :parent_id).to_h
      above = ->(id) { (parent = parents[id]) ? [ parent, *above.call(parent) ] : [] }
      member_match = parents.keys.select { |id| [ id, *above.call(id) ].any? { |team_id| viewer_team_ids.include?(team_id) } }.to_set
      manager_match = viewer_team_ids.flat_map { |id| above.call(id) }.to_set

      Membership.where(person_id: ids).pluck(:person_id, :team_id, :manager).filter_map do |person_id, team_id, manager|
        person_id if member_match.include?(team_id) || (manager && manager_match.include?(team_id))
      end.to_set
    end
  end
end
