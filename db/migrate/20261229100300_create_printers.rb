# The group's 3D printers (no owner) and people's own.
class CreatePrinters < ActiveRecord::Migration[8.1]
  def change
    create_table :printers, id: :uuid do |t|
      t.string :name, null: false
      t.references :owner, foreign_key: { to_table: :people }, type: :uuid
      t.string :model
      t.decimal :bed_x, precision: 7, scale: 1
      t.decimal :bed_y, precision: 7, scale: 1
      t.decimal :bed_z, precision: 7, scale: 1
      t.decimal :nozzle, precision: 4, scale: 2
      t.boolean :taking_prints, null: false, default: true
      t.boolean :active, null: false, default: true
      t.text :note

      t.timestamps
    end

    create_table :printer_materials, id: :uuid do |t|
      t.references :printer, null: false, foreign_key: true, type: :uuid, index: false
      t.references :print_material, null: false, foreign_key: true, type: :uuid

      t.timestamps
    end
    add_index :printer_materials, %i[printer_id print_material_id], unique: true
  end
end
