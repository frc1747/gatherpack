# The color of a part. A managed list (GatherPack::ManagedLists).
class PrintColor < ApplicationRecord
  include ManagedList
  has_neat_id :prc
  managed_list uses: { print_parts: :print_color_id, print_jobs: :print_color_id }

  def identifier_icon
    "palette"
  end
end
