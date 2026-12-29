# A nozzle a printer has. One of a printer's nozzles is its default: the
# first added, until another is picked (#make_default!), and the first left
# when the default is removed.
class PrinterNozzle < ApplicationRecord
  has_paper_trail versions: { class_name: "AuditLog" }

  belongs_to :printer
  belongs_to :print_nozzle_type, optional: true

  validates :size, numericality: { greater_than: 0, less_than: 100 }
  validates :print_nozzle_type, presence: true, if: :print_nozzle_type_id?
  validates :size, uniqueness: { scope: %i[printer_id print_nozzle_type_id], message: "and type are already on this printer" }

  before_create { self.default = others.where(default: true).none? }
  after_destroy :pass_default_on, if: :default?, unless: :destroyed_by_association

  def make_default!
    transaction do
      Printer.lock.find(printer_id)
      others.where(default: true).each { |nozzle| nozzle.update!(default: false) }
      reload.update!(default: true)
    end
  end

  private

  def others
    PrinterNozzle.where(printer_id: printer_id).where.not(id: id)
  end

  def pass_default_on
    others.order(:created_at, :id).first&.update!(default: true)
  end
end
