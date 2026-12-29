# Someone following a 3D print request besides its requester. They can say
# they got a print, or report a problem with it.
class PrintRequestFollower < ApplicationRecord
  has_neat_id :prfo
  has_paper_trail versions: { class_name: "AuditLog" }

  belongs_to :print_request
  belongs_to :person

  validates :person_id, uniqueness: { scope: :print_request_id, message: "is already following" }

  def identifier_name
    "#{print_request&.display_title}: #{person&.display_name}"
  end
end
