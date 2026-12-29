# One thing to print on a request: its files, how many, and how to print it.
# Blank settings leave the choice to whoever prints it.
class PrintPart < ApplicationRecord
  has_neat_id :prp
  has_paper_trail versions: { class_name: "AuditLog" }

  MAX_FILES = 5
  MAX_QUANTITY = 999
  # What the requester can change (PrintQueue::Actions.edit_part).
  EDITABLE_FIELDS = %w[
    name quantity url print_material_id print_color_id print_strength_id units orientation supports
    layer_height walls infill_percent must_fit finishing note
  ].freeze
  # Blank means millimeters.
  UNITS = { "mm" => "Millimeters", "inches" => "Inches" }.freeze
  # Blank means whatever prints best.
  SUPPORTS = { "yes" => "Yes", "no" => "No" }.freeze

  belongs_to :print_request, inverse_of: :print_parts
  belongs_to :print_material, optional: true
  belongs_to :print_color, optional: true
  belongs_to :print_strength, optional: true
  # Prints before files, which they point at.
  has_many :print_jobs, -> { order(:taken_at, :created_at) }, inverse_of: :print_part, dependent: :destroy
  has_many :print_files, -> { order(:kind, :version, :created_at) }, inverse_of: :print_part, dependent: :destroy

  normalizes :url, with: ->(url) { PrintPart.tidy_url(url) }
  normalizes :units, :supports, with: ->(value) { value.strip.presence }

  validates :name, presence: true, length: { maximum: 200 }
  validates :quantity, numericality: { only_integer: true, in: 1..MAX_QUANTITY }
  validates :units, inclusion: { in: UNITS.keys }, allow_nil: true
  validates :supports, inclusion: { in: SUPPORTS.keys }, allow_nil: true
  validates :layer_height, numericality: { greater_than: 0, less_than_or_equal_to: 5 }, allow_nil: true
  validates :walls, numericality: { only_integer: true, in: 1..100 }, allow_nil: true
  validates :infill_percent, numericality: { only_integer: true, in: 0..100 }, allow_nil: true
  validates :url, length: { maximum: 2000 }
  validates :orientation, length: { maximum: 200 }
  validates :must_fit, :finishing, :note, length: { maximum: 2000 }
  validates :print_material, presence: true, if: :print_material_id?
  validates :print_color, presence: true, if: :print_color_id?
  validates :print_strength, presence: true, if: :print_strength_id?
  validate :url_is_web_link

  # Parts with something left to take: not held back for a new file, and
  # asked for more times than there are prints that still count.
  scope :to_take, -> {
    live = PrintJob.live.where("print_jobs.print_part_id = print_parts.id").select("COALESCE(SUM(print_jobs.quantity), 0)")
    where(waiting_for_file: false).where("print_parts.quantity > (#{live.to_sql})")
  }

  # "shop.example/part" → "https://shop.example/part". Anything with a
  # scheme is left for the validation to accept or refuse.
  def self.tidy_url(url)
    url = url.strip
    return url.presence if url.blank? || url.match?(/\A[a-z][a-z0-9+.-]*:/i)

    url.split("/", 2).first.include?(".") ? "https://#{url}" : url
  end

  def self.ransackable_attributes(auth_object = nil)
    %w[name print_material_id print_color_id print_strength_id]
  end

  def self.ransackable_associations(auth_object = nil)
    []
  end

  def identifier_name
    name
  end

  def identifier_icon
    "cube"
  end

  # Prints that count toward the quantity: not given back or rejected.
  def live_prints
    print_jobs.select(&:live?)
  end

  def taken_quantity
    live_prints.sum(&:quantity)
  end

  # Computed from the prints, never stored.
  def still_to_print
    [ quantity.to_i - taken_quantity, 0 ].max
  end

  # What someone can take now: nothing while the design is being fixed.
  def to_take
    waiting_for_file? ? 0 : still_to_print
  end

  def current_file
    print_files.select(&:kind_model?).max_by(&:version)
  end

  def extra_files
    print_files.select(&:kind_extra?)
  end

  # A stored file or a link, so there's something to print from.
  def design?
    current_file&.stored? || PrintQueue.web_link?(url)
  end

  # The numbers to print with: the part's own where given, else its
  # strength's.
  def settings
    %i[layer_height walls infill_percent].index_with { |field| public_send(field) || print_strength&.public_send(field) }
  end

  private

  def url_is_web_link
    errors.add(:url, "must be a web link (https://...)") if url.present? && !PrintQueue.web_link?(url)
  end
end
