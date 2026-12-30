# What a printer's nozzle is made of (Stainless, Hardened). A managed list
# (GatherPack::ManagedLists).
class PrintNozzleType < ApplicationRecord
  include ManagedList
  has_neat_id :prnt
  managed_list uses: { printer_nozzles: :print_nozzle_type_id }

  def identifier_icon
    "fill-drip"
  end

  # A printer that already has the same size in the other type keeps one
  # nozzle for it, which is its default if either was.
  def merge_into!(other)
    transaction do
      PrinterNozzle.where(print_nozzle_type_id: id).find_each do |nozzle|
        twin = PrinterNozzle.find_by(printer_id: nozzle.printer_id, size: nozzle.size, print_nozzle_type_id: other.id)
        next if twin.nil?

        twin.make_default! if nozzle.default?
        nozzle.reload.destroy!
      end
      super
    end
  end
end
