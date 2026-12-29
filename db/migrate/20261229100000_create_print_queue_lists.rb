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

    PrintQueue::Lists.models.each(&:reset_column_information)
    PrintQueue::Lists.seed!
  end

  def down
    LISTS.reverse_each { |table| drop_table table }
  end
end
