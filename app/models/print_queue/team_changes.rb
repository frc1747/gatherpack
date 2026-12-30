# When someone leaves the print team, the prints they haven't started go
# back in the queue and their printers are retired. Prints they've started
# stay theirs to hand over.
#
# Included into Membership and Person (config/initializers/print_queue.rb).
# Teams chosen on a person's form are removed without Membership callbacks,
# so saving the person checks too. It waits for the commit, so moving
# someone between the print team and a team below it in one change, or
# merging two people, isn't taken for leaving.
module PrintQueue
  module TeamChanges
    module OnMembership
      extend ActiveSupport::Concern

      included do
        after_commit(on: %i[update destroy]) do
          PrintQueue::TeamChanges.check([ person_id, person_id_previously_was ])
        end
      end
    end

    module OnPerson
      extend ActiveSupport::Concern

      included do
        after_commit(on: :update) { PrintQueue::TeamChanges.check([ id ]) }
      end
    end

    # The change to the team is already saved, so a failure here is
    # reported rather than shown to whoever made it.
    def self.check(person_ids)
      return unless PrintQueue.enabled?

      Rails.error.handle(context: { person_ids: person_ids }) do
        Person.where(id: person_ids.compact.uniq).each { |person| release(person) }
      end
    end

    def self.release(person)
      prints = PrintJob.taken.where(person_id: person.id).includes(print_part: :print_request)
      printers = Printer.active.where(owner_id: person.id)
      return if prints.none? && printers.none?
      return if PrintQueue::Access.new(person).prints?

      prints.group_by { |print| print.print_part.print_request }.each_value do |own|
        PrintQueue::Actions.give_back(own, by: nil, comment: "No longer on the print team")
      rescue PrintQueue::Refused
        next # all started or given back in the meantime
      end
      printers.each { |printer| printer.update!(active: false) }
    end
    private_class_method :release
  end
end
