# The nozzles each printer has, one of them its default, and their types (a
# managed list). A printer's single nozzle size becomes its default nozzle,
# with no type.
class CreatePrinterNozzles < ActiveRecord::Migration[8.1]
  def up
    create_table :print_nozzle_types, id: :uuid do |t|
      t.string :name, null: false
      t.string :plural
      t.string :key
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :print_nozzle_types, "lower(name)", unique: true
    add_index :print_nozzle_types, :key, unique: true
    seed_list

    create_table :printer_nozzles, id: :uuid do |t|
      t.references :printer, null: false, foreign_key: true, type: :uuid, index: false
      t.decimal :size, precision: 4, scale: 2, null: false
      t.references :print_nozzle_type, foreign_key: true, type: :uuid
      t.boolean :default, null: false, default: false

      t.timestamps
    end
    add_index :printer_nozzles, %i[printer_id size print_nozzle_type_id], unique: true, name: "index_printer_nozzles_on_size_and_type"
    # A blank type is never equal to another in the index above.
    add_index :printer_nozzles, %i[printer_id size], unique: true, where: "print_nozzle_type_id IS NULL", name: "index_printer_nozzles_on_size_without_type"
    add_index :printer_nozzles, :printer_id, unique: true, where: '"default"', name: "index_printer_nozzles_on_default"

    execute <<~SQL
      INSERT INTO printer_nozzles (printer_id, size, "default", created_at, updated_at)
      SELECT id, nozzle, TRUE, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP FROM printers WHERE nozzle IS NOT NULL
    SQL
    remove_column :printers, :nozzle
  end

  def down
    add_column :printers, :nozzle, :decimal, precision: 4, scale: 2
    execute <<~SQL
      UPDATE printers SET nozzle = printer_nozzles.size FROM printer_nozzles
      WHERE printer_nozzles.printer_id = printers.id AND printer_nozzles."default"
    SQL
    drop_table :printer_nozzles
    drop_table :print_nozzle_types
  end

  # Through a bare model, as CreatePrintQueueLists#seed_lists.
  def seed_list
    list = Class.new(ActiveRecord::Base) { self.table_name = "print_nozzle_types" }
    list.reset_column_information
    PrintQueue::Lists::NOZZLE_TYPES.each_with_index { |name, index| list.create!(name: name, position: index) }
    PrintNozzleType.reset_column_information
  end
end
