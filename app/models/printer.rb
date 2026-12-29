# A 3D printer: the group's (no owner) or a person's own. Who owns one is
# shown only to the print team, and where it is isn't asked. One that's
# retired (active: false) stays on the prints made with it.
class Printer < ApplicationRecord
  has_neat_id :prtr
  include CanBeHooked
  has_paper_trail versions: { class_name: "AuditLog" }

  belongs_to :owner, class_name: "Person", optional: true
  has_many :printer_materials, dependent: :destroy
  has_many :print_materials, through: :printer_materials
  has_many :printer_nozzles, -> { order(:created_at, :id) }, inverse_of: :printer, dependent: :destroy
  has_many :print_jobs, dependent: :restrict_with_error

  validates :name, presence: true, length: { maximum: 200 }
  validates :model, length: { maximum: 200 }
  validates :note, length: { maximum: 2000 }
  validates :bed_x, :bed_y, :bed_z, numericality: { greater_than: 0, less_than: 100_000 }, allow_nil: true

  scope :active, -> { where(active: true) }
  # The printers a person can put a print on: the group's that are taking
  # prints, and their own.
  scope :usable_by, ->(person) { active.where(owner_id: nil, taking_prints: true).or(active.where(owner_id: person.id)) }

  def self.ransackable_attributes(auth_object = nil)
    %w[name model owner_id taking_prints active]
  end

  def identifier_icon
    "print"
  end

  def group_owned?
    owner_id.nil?
  end

  # As .usable_by. "Not now" (taking_prints: false) keeps others off it, but
  # not its owner, and prints already on it carry on.
  def usable_by?(person)
    active? && (owner_id == person.id || (group_owned? && taking_prints?))
  end

  # [ width, depth, height ] in millimeters, or nil unless all are given.
  def bed_size
    [ bed_x, bed_y, bed_z ].then { |sides| sides unless sides.any?(&:nil?) }
  end

  # Whether a part of this size (PrintFile#outer_size) fits, turned any
  # upright way or laid on another side. Nil, never true, when the bed's or
  # the part's size isn't known.
  def fits?(size)
    return if bed_size.nil? || size.nil?

    # Some way of turning it fits exactly when shortest to longest does.
    size.sort.zip(bed_size.sort).all? { |side, bed| side <= bed }
  end

  # What's on it now.
  def current_prints
    print_jobs.printing.order(:started_at)
  end
end
