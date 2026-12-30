# What a print is really printed with, said at Start: the filament, its color
# and the grams the slicer plans for it.
class AddFilamentToPrintJobs < ActiveRecord::Migration[8.1]
  def change
    add_reference :print_jobs, :print_material, foreign_key: true, type: :uuid
    add_reference :print_jobs, :print_color, foreign_key: true, type: :uuid
    add_column :print_jobs, :planned_grams, :decimal, precision: 8, scale: 1
  end
end
