# A file on a part: its model (STL, 3MF or STEP), which has versions, or an
# extra (a drawing or photo). The file itself may have been cleared to save
# space (#stored?); its name and size stay.
#
# Files come in through PrintQueue::Actions, which checks them
# (PrintQueue::FileCheck), and go out through PrintQueue::FilesController,
# which checks who's asking. Never link to one through Active Storage: those
# links open for anyone who has them.
class PrintFile < ApplicationRecord
  has_neat_id :prf
  # version is a column here, so PaperTrail's own accessor gets another name.
  has_paper_trail version: :audit_version, versions: { class_name: "AuditLog" }

  CONTENT_TYPE = "application/octet-stream".freeze
  MAX_NAME_LENGTH = 150
  MAX_EXTENSION_LENGTH = 16
  MM_PER_INCH = BigDecimal("25.4")
  # How long a new file's size may still be on its way. After that a blank
  # one counts as not read.
  READING_TIME = 2.minutes
  # An STL smaller than this on its longest side (mm) was probably drawn in
  # inches.
  SMALL_SIDE = 5

  belongs_to :print_part, inverse_of: :print_files
  belongs_to :uploaded_by, class_name: "Person", optional: true
  # A duplicated request shares the file with the original, so remove one
  # with purge_later: Active Storage keeps a file something else still uses.
  has_one_attached :file

  enum :kind, { model: 0, extra: 1 }, prefix: true

  validates :filename, presence: true
  validates :version, numericality: { only_integer: true, greater_than: 0 }

  # After file's own callback, which stores it. A duplicate brings its size
  # along, if it was read by then.
  after_create_commit -> { PrintQueue::ReadPartSizeJob.perform_later(self) }, if: -> { size_readable? && size_x.nil? }

  # The name to store for an uploaded file: no folders or invisible
  # characters (some reverse the text after them, hiding the real type).
  def self.clean_name(name)
    base = name.to_s.dup.force_encoding(Encoding::UTF_8).scrub("").tr("\\", "/").split("/").last.to_s
    base = base.gsub(/[[:cntrl:]\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]/, "").strip
    extension = File.extname(base)
    "#{base.delete_suffix(extension).first(MAX_NAME_LENGTH)}#{extension.first(MAX_EXTENSION_LENGTH)}"
  end

  def identifier_name
    filename
  end

  def identifier_icon
    "file"
  end

  def extension
    File.extname(filename).downcase
  end

  # Whether the file is still here (old ones are cleared).
  def stored?
    file.attached?
  end

  # An earlier version of its part's model.
  def old?
    kind_model? && print_part.current_file != self
  end

  # Whether its size can be read at all: not from a STEP file.
  def size_readable?
    kind_model? && PrintQueue::PartSize::EXTENSIONS.include?(extension)
  end

  # [ width, depth, height ] in millimeters, or nil until read. The columns
  # hold an STL's own numbers, so changing the part's units needs no new
  # read.
  def outer_size
    size = [ size_x, size_y, size_z ]
    return if size.any?(&:nil?)

    extension == ".stl" && print_part.units == "inches" ? size.map { |side| side * MM_PER_INCH } : size
  end

  # Its size may still be on its way.
  def reading_size?
    size_x.nil? && size_readable? && created_at > READING_TIME.ago && stored?
  end

  # So small in millimeters that whoever drew it may have meant inches.
  def maybe_inches?
    extension == ".stl" && print_part.units.nil? && outer_size.present? && outer_size.max < SMALL_SIDE
  end

  # What it is, for whoever prints it: "camera-bracket-v2-x4-PETG.stl". An
  # extra keeps its own name after the part's.
  def download_name
    part = slug(print_part.name) || "part-#{print_part.position + 1}"
    return "#{[ part, slug(File.basename(filename, ".*")) || "extra" ].join("-")}#{extension}" if kind_extra?

    "#{[ part, "v#{version}", "x#{print_part.quantity}", slug(print_part.print_material&.name) ].compact.join("-")}#{extension}"
  end

  private

  def slug(text)
    text.to_s.parameterize(preserve_case: true).first(80).presence
  end
end
