# A material a printer can print.
class PrinterMaterial < ApplicationRecord
  has_paper_trail versions: { class_name: "AuditLog" }

  belongs_to :printer
  belongs_to :print_material

  validates :print_material_id, uniqueness: { scope: :printer_id }
end
