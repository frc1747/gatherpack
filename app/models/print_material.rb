# What a part is printed in (PLA, PETG). A managed list
# (GatherPack::ManagedLists).
class PrintMaterial < ApplicationRecord
  include ManagedList
  has_neat_id :prm
  managed_list uses: { print_parts: :print_material_id, print_jobs: :print_material_id, printer_materials: :print_material_id }

  def identifier_icon
    "layer-group"
  end

  # A printer that can already print the other material keeps one row for it.
  def merge_into!(other)
    transaction do
      both = PrinterMaterial.where(print_material_id: other.id).select(:printer_id)
      PrinterMaterial.where(print_material_id: id, printer_id: both).destroy_all
      super
    end
  end
end
