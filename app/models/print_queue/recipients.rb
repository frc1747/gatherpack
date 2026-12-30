# Who hears about a change. Leaving out the person who made it, and how each
# one wants to hear, is up to whatever sends the notice.
module PrintQueue
  module Recipients
    module_function

    # Members of the print team and the teams below it.
    def print_team
      team = PrintQueue::Config.print_team
      team ? team.descendant_people.includes(:user).to_a : []
    end

    # Managers of the print team, or of the teams above it when it has none
    # of its own; admins when nobody manages either.
    def managers
      team = PrintQueue::Config.print_team
      return [] if team.nil?

      team.managers.includes(:user).to_a.presence || managers_above(team).presence ||
        Person.joins(:user).where(users: { admin: true }).includes(:user).to_a
    end

    # The requester, and the followers who can still see the request.
    def requester_and_followers(print_request)
      followers = print_request.followers.includes(:user).select { |person| PrintQueue::Access.for(person).sees?(print_request) }
      [ print_request.requested_by, *followers ].uniq
    end

    # People with a print of the part, or of any part of the request, still
    # in hand. After a change that takes prints off people (a cancel, a new
    # version printed again), ask the timeline entry instead:
    # PrintRequestEvent#print_people.
    def holders(part_or_request)
      parts = part_or_request.is_a?(PrintPart) ? part_or_request.id : part_or_request.print_parts.select(:id)
      Person.where(id: PrintJob.in_hand.where(print_part_id: parts).select(:person_id)).includes(:user).to_a
    end

    def managers_above(team)
      Person.where(id: Membership.where(team_id: team.all_ancestor_ids, manager: true).select(:person_id)).includes(:user).to_a
    end
    private_class_method :managers_above
  end
end
