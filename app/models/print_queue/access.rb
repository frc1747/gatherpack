# What one person may do in the 3D print queue, worked out once and kept for
# the web request (PrintQueue::Access.for), so policies, lists and
# PrintQueue::WaitingOn ask about many requests without a query each.
#
# There are two groups, each chosen on Setup: the people who can ask, and
# the print team. Managers of the print team, or of a team above it, manage
# the queue without counting as someone who prints.
module PrintQueue
  class Access
    attr_reader :person

    def self.for(person)
      return new(person) if person.nil?

      PrintQueue::Current.access[person.id] ||= new(person)
    end

    def initialize(person)
      @person = person
    end

    # Can ask for prints: the chosen teams and those below, everyone signed
    # in when none are chosen, and always the print team and its managers.
    # Until a print team is chosen, only admins.
    def may_ask?
      return @may_ask unless @may_ask.nil?

      @may_ask = prints? || manages? || (person.present? && print_team.present? && asking_team_member?)
    end

    # On the print team or a team below it, so may take prints.
    def prints?
      return @prints unless @prints.nil?

      @prints = print_team.present? && member_team_ids.intersect?(subtree_ids(print_team))
    end

    # Manages the queue: admins, and managers of the print team or of a team
    # above it.
    def manages?
      return @manages unless @manages.nil?

      @manages = person.present? && (!!person.admin? || manages_print_team?)
    end

    # The person's own requests always, others' once they're sent.
    def sees?(print_request)
      return false if person.nil?
      return true if requester?(print_request)
      return false if print_request.draft?

      sees_all? || held_request_ids.include?(print_request.id)
    end

    # Sees every request that isn't a draft.
    def sees_all?
      may_ask?
    end

    # The requester, until the request is over.
    def can_edit?(print_request)
      requester?(print_request) && !print_request.finished?
    end

    def requester?(print_request)
      person.present? && print_request.requested_by_id == person.id
    end

    # Says they got a print, or reports a problem with one.
    def receives?(print_request)
      requester?(print_request) || (sees?(print_request) && print_request.followed_by?(person))
    end

    def holds?(print_job)
      person.present? && print_job.person_id == person.id
    end

    # Requests this person still has a print of in hand. Someone who has
    # left the print team keeps these until they've handed them over.
    def held_request_ids
      @held_request_ids ||= if person.nil?
        Set.new
      else
        PrintPart.where(id: PrintJob.in_hand.where(person_id: person.id).select(:print_part_id)).pluck(:print_request_id).to_set
      end
    end

    private

    def print_team
      return @print_team if defined?(@print_team)

      @print_team = person && PrintQueue::Config.print_team
    end

    def memberships
      @memberships ||= person.memberships.pluck(:team_id, :manager)
    end

    def member_team_ids
      memberships.map(&:first).to_set
    end

    def manages_print_team?
      return false if print_team.nil?

      managed = memberships.filter_map { |team_id, manager| team_id if manager }
      managed.any? && managed.intersect?([ print_team.id, *print_team.all_ancestor_ids ])
    end

    def asking_team_member?
      teams = PrintQueue::Config.requester_teams
      teams.nil? || teams.any? { |team| member_team_ids.intersect?(subtree_ids(team)) }
    end

    def subtree_ids(team)
      [ team.id, *team.all_descendant_ids ].to_set
    end
  end
end
