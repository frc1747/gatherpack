# How strong a part should be, in plain words for the person asking, with
# the settings it suggests to the person printing. A managed list
# (GatherPack::ManagedLists).
class PrintStrength < ApplicationRecord
  include ManagedList
  has_neat_id :prs
  managed_list uses: { print_parts: :print_strength_id }

  validates :layer_height, numericality: { greater_than: 0, less_than_or_equal_to: 5 }, allow_nil: true
  validates :walls, numericality: { only_integer: true, in: 1..100 }, allow_nil: true
  validates :infill_percent, numericality: { only_integer: true, in: 0..100 }, allow_nil: true

  def identifier_icon
    "dumbbell"
  end
end
