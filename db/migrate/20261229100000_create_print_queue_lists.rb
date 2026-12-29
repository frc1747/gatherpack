# The things a group names for its 3D printing (managed lists): materials,
# colors, strengths with their suggested settings, and pickup places. A
# place marked handed_over means the part went straight to its owner.
class CreatePrintQueueLists < ActiveRecord::Migration[8.1]
  LISTS = %i[print_materials print_colors print_strengths print_pickup_places].freeze

  def up
    LISTS.each do |table|
      create_table table, id: :uuid do |t|
        t.string :name, null: false
        t.string :plural
        t.string :key
        t.integer :position, null: false, default: 0
        t.boolean :active, null: false, default: true
        if table == :print_strengths
          t.string :description
          t.decimal :layer_height, precision: 4, scale: 2
          t.integer :walls
          t.integer :infill_percent
        end
        t.boolean :handed_over, null: false, default: false if table == :print_pickup_places
        t.timestamps
      end
      add_index table, "lower(name)", unique: true
      add_index table, :key, unique: true
    end

    seed_lists
  end

  def down
    LISTS.reverse_each { |table| drop_table table }
  end

  # Through bare models, not the app's: those write audit logs, whose
  # database may not have its tables yet.
  def seed_lists
    PrintQueue::Lists.starting_rows.each do |table, rows|
      list = Class.new(ActiveRecord::Base) { self.table_name = table.to_s }
      list.reset_column_information
      rows.each_with_index { |row, index| list.create!({ position: index }.merge(row.is_a?(Hash) ? row : { name: row })) }
    end
    PrintQueue::Lists.models.each(&:reset_column_information)
  end
end
