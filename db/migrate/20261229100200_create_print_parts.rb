# The parts of a request, and each part's files. A model file has versions;
# waiting_for_file holds a part back until its design is fixed.
class CreatePrintParts < ActiveRecord::Migration[8.1]
  def change
    create_table :print_parts, id: :uuid do |t|
      t.references :print_request, null: false, foreign_key: true, type: :uuid
      t.integer :position, null: false, default: 0
      t.string :name, null: false
      t.integer :quantity, null: false, default: 1
      t.string :url
      t.references :print_material, foreign_key: true, type: :uuid
      t.references :print_color, foreign_key: true, type: :uuid
      t.references :print_strength, foreign_key: true, type: :uuid
      t.string :units
      t.string :orientation
      t.string :supports
      t.decimal :layer_height, precision: 4, scale: 2
      t.integer :walls
      t.integer :infill_percent
      t.text :must_fit
      t.text :finishing
      t.text :note
      t.boolean :waiting_for_file, null: false, default: false

      t.timestamps
    end

    create_table :print_files, id: :uuid do |t|
      t.references :print_part, null: false, foreign_key: true, type: :uuid
      t.integer :kind, null: false, default: 0
      t.integer :version, null: false, default: 1
      t.string :filename, null: false
      t.bigint :byte_size, null: false
      t.references :uploaded_by, foreign_key: { to_table: :people }, type: :uuid
      t.decimal :size_x, precision: 8, scale: 2
      t.decimal :size_y, precision: 8, scale: 2
      t.decimal :size_z, precision: 8, scale: 2

      t.timestamps
    end
    # One file for each version of a part's model (kind 0).
    add_index :print_files, %i[print_part_id version], unique: true, where: "kind = 0", name: "index_print_files_on_model_version"
  end
end
