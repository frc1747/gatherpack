# Where finished prints are left. A managed list
# (GatherPack::ManagedLists). One marked handed_over isn't a place to pick up
# from: the print went straight to whoever asked for it.
class PrintPickupPlace < ApplicationRecord
  include ManagedList
  has_neat_id :prpl
  managed_list uses: { print_jobs: :pickup_place_id }

  def identifier_icon
    "location-dot"
  end
end
