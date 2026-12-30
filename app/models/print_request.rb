# One person's ask for 3D prints: one or more parts, each taken and printed
# by whoever on the print team has time. What's happening to an open request
# comes from its parts and their prints, never from the request itself.
#
# Every change goes through PrintQueue::Actions, which takes the request's
# row lock and writes its timeline entry (PrintRequestEvent) in the same
# transaction. Don't set a status anywhere else.
class PrintRequest < ApplicationRecord
  has_neat_id :prq
  include CanBeHooked
  has_paper_trail versions: { class_name: "AuditLog" }

  MAX_PARTS = 30
  EDITABLE_FIELDS = %w[title purpose needed_by asap].freeze
  FINISHED_STATUSES = %w[done declined cancelled].freeze

  belongs_to :requested_by, class_name: "Person"
  has_many :print_parts, -> { order(:position, :created_at) }, inverse_of: :print_request, dependent: :destroy
  has_many :print_jobs, through: :print_parts
  has_many :print_request_followers, dependent: :destroy
  has_many :followers, through: :print_request_followers, source: :person
  has_many :print_notice_marks, dependent: :delete_all
  # The timeline can't be deleted, so neither can a request that has one
  # (anything past a draft).
  has_many :events, -> { order(:created_at) }, class_name: "PrintRequestEvent", inverse_of: :print_request, dependent: :restrict_with_error

  enum :status, { draft: 0, open: 1, changes_requested: 2, done: 3, declined: 4, cancelled: 5 }

  validates :title, length: { maximum: 200 }
  validates :purpose, length: { maximum: 1000 }
  validates :purpose, presence: true, unless: :draft?

  scope :unfinished, -> { where.not(status: FINISHED_STATUSES) }
  # Do first at the top, then ASAP, then the date it's due by (blank last),
  # then oldest.
  scope :in_queue_order, -> {
    order(do_first: :desc, asap: :desc).order(Arel.sql("print_requests.needed_by ASC NULLS LAST")).order(:submitted_at, :number)
  }

  # Requests with something someone can take now, in queue order.
  def self.to_take
    open.where(id: PrintPart.to_take.select(:print_request_id)).in_queue_order
  end

  # Searches by who asked, by the name everyone sees. Never open
  # requested_by itself to searches: through it anyone who can ask could
  # guess at a person's address, email or tokens a letter at a time.
  ransacker(:requested_by_name, type: :string) do |parent|
    PrintQueue::NameMatch.new(Person, :display_name) { |people| people[:id].eq(parent.table[:requested_by_id]) }
  end

  # Searches by the name of any part.
  ransacker(:part_name, type: :string) do |parent|
    PrintQueue::NameMatch.new(PrintPart, :name) { |parts| parts[:print_request_id].eq(parent.table[:id]) }
  end

  # Sorting by requested_by_name, which Ransack leaves to these scopes. The
  # name is selected as well, because a distinct list can only be sorted by
  # something it selects.
  scope :sort_by_requested_by_name_asc, -> { with_requested_by_name.order(Arel.sql("requested_by_name ASC")) }
  scope :sort_by_requested_by_name_desc, -> { with_requested_by_name.order(Arel.sql("requested_by_name DESC")) }
  scope :with_requested_by_name, -> {
    select("print_requests.*", "(SELECT people.display_name FROM people WHERE people.id = print_requests.requested_by_id) AS requested_by_name")
  }

  # Sorting by the date, which Ransack leaves to these scopes too: no date
  # last, whichever way.
  scope :sort_by_needed_by_asc, -> { order(Arel.sql("print_requests.needed_by ASC NULLS LAST")) }
  scope :sort_by_needed_by_desc, -> { order(Arel.sql("print_requests.needed_by DESC NULLS LAST")) }

  # Sorting by #display_title, as it's shown, and by how many parts it has.
  DISPLAY_TITLE = <<~SQL.squish.freeze
    LOWER(COALESCE(NULLIF(BTRIM(print_requests.title), ''),
      (SELECT print_parts.name FROM print_parts WHERE print_parts.print_request_id = print_requests.id
        ORDER BY print_parts.position, print_parts.created_at LIMIT 1), '3D print request'))
  SQL
  PART_COUNT = "(SELECT COUNT(*) FROM print_parts WHERE print_parts.print_request_id = print_requests.id)".freeze
  private_constant :DISPLAY_TITLE, :PART_COUNT
  scope :sort_by_display_title_asc, -> { order(Arel.sql("#{DISPLAY_TITLE} ASC")) }
  scope :sort_by_display_title_desc, -> { order(Arel.sql("#{DISPLAY_TITLE} DESC")) }
  scope :sort_by_part_count_asc, -> { order(Arel.sql("#{PART_COUNT} ASC")) }
  scope :sort_by_part_count_desc, -> { order(Arel.sql("#{PART_COUNT} DESC")) }

  def self.ransackable_attributes(auth_object = nil)
    %w[number title purpose status needed_by asap do_first keep_files requested_by_id requested_by_name part_name submitted_at finished_at created_at updated_at]
  end

  def self.ransortable_attributes(auth_object = nil)
    ransackable_attributes(auth_object) - %w[requested_by_name part_name needed_by]
  end

  # None: a join would list a request once for each matching part.
  def self.ransackable_associations(auth_object = nil)
    []
  end

  def identifier_name
    display_title
  end

  def identifier_icon
    "cube"
  end

  def display_title
    title.presence || print_parts.first&.name || "3D print request"
  end

  # "#142", to write on the bag.
  def number_text
    "##{number}"
  end

  def finished?
    status.in?(FINISHED_STATUSES)
  end

  def followed_by?(person)
    person.present? && print_request_followers.any? { |follower| follower.person_id == person.id }
  end

  # The counts below use loaded parts and prints, so a list that preloads
  # print_parts: :print_jobs asks no more queries.

  def quantity
    print_parts.sum(&:quantity)
  end

  def taken_quantity
    print_parts.sum(&:taken_quantity)
  end

  def still_to_print
    print_parts.sum(&:still_to_print)
  end

  def ready_quantity
    print_parts.flat_map(&:live_prints).select(&:ready?).sum(&:quantity)
  end

  # Everything asked for has been printed and is waiting to be picked up, or
  # already was.
  def everything_ready?
    still_to_print.zero? && print_parts.flat_map(&:live_prints).all? { |print| print.ready? || print.collected? }
  end

  # The state as people see it.
  def state_words
    case status
    when "draft" then "Draft"
    when "changes_requested" then "Needs changes"
    when "open" then open_words
    else status.humanize
    end
  end

  private

  def open_words
    if only_new_files_left?
      "Waiting for a new file"
    elsif taken_quantity.zero?
      "Waiting for someone to print it"
    elsif ready_quantity.positive?
      with_count("Ready to pick up", ready_quantity)
    else
      with_count("Being printed", taken_quantity, "taken")
    end
  end

  # Nothing to take, print or pick up until the requester adds a file.
  def only_new_files_left?
    still_to_print.positive? && print_parts.sum(&:to_take).zero? && print_parts.flat_map(&:live_prints).all?(&:collected?)
  end

  def with_count(words, count, suffix = nil)
    return words if count >= quantity

    "#{words} (#{[ "#{count} of #{quantity}", suffix ].compact.join(" ")})"
  end
end
