# One person's promise to print some number of one part. On screen it's "a
# print", never a job. It moves through its steps in PrintQueue::Actions:
#
#   taken → printing → printed → ready → collected
#
# Start can be skipped, and one handed straight over goes from printed to
# collected. Until it's printed it can be given back, and a manager can put
# back a printed one that never turned up; once it's ready it can be rejected
# (a problem, or a new version of the file). Those two stop counting toward
# the part's quantity.
class PrintJob < ApplicationRecord
  has_neat_id :prj
  include CanBeHooked
  has_paper_trail versions: { class_name: "AuditLog" }

  FILAMENT_OWNERS = { "group" => "The group's", "own" => "My own" }.freeze
  IN_HAND_STATUSES = %w[taken printing printed].freeze
  VOID_STATUSES = %w[given_back rejected].freeze

  belongs_to :print_part, inverse_of: :print_jobs
  belongs_to :person
  belongs_to :printer, optional: true
  # The version it was started from.
  belongs_to :print_file, optional: true
  belongs_to :pickup_place, class_name: "PrintPickupPlace", optional: true
  # What it's really printed with, when whoever started it said.
  belongs_to :print_material, optional: true
  belongs_to :print_color, optional: true
  has_one :print_request, through: :print_part

  enum :status, { taken: 0, printing: 1, printed: 2, ready: 3, collected: 4, given_back: 5, rejected: 6 }

  validates :quantity, numericality: { only_integer: true, greater_than: 0 }
  validates :grams, :planned_grams, numericality: { greater_than_or_equal_to: 0, less_than: 1_000_000 }, allow_nil: true
  validates :filament_owner, inclusion: { in: FILAMENT_OWNERS.keys }, allow_nil: true

  # Counts toward its part's quantity.
  scope :live, -> { where.not(status: VOID_STATUSES) }
  # Still with the person printing it.
  scope :in_hand, -> { where(status: IN_HAND_STATUSES) }
  scope :overdue, -> { in_hand.where(expected_on: ...PrintQueue.today) }

  def self.ransackable_attributes(auth_object = nil)
    %w[status person_id printer_id expected_on filament_owner taken_at collected_at]
  end

  def identifier_name
    "#{quantity} × #{print_part&.name}"
  end

  def identifier_icon
    "cube"
  end

  # What was said at Start, else what the request asks for.
  def material_used
    print_material || print_part.print_material
  end

  def color_used
    print_color || print_part.print_color
  end

  def live?
    !status.in?(VOID_STATUSES)
  end

  def in_hand?
    status.in?(IN_HAND_STATUSES)
  end

  # Past the date its taker gave, and not handed over.
  def overdue?
    in_hand? && expected_on.present? && expected_on < PrintQueue.today
  end

  # Made from a version of the file that has been replaced since.
  def from_old_version?
    print_file.present? && print_part.current_file != print_file
  end
end
