# One person's promise to print some number of one part ("a print" on
# screen), with a time for each step it goes through.
class CreatePrintJobs < ActiveRecord::Migration[8.1]
  def change
    create_table :print_jobs, id: :uuid do |t|
      t.references :print_part, null: false, foreign_key: true, type: :uuid
      t.references :person, null: false, foreign_key: true, type: :uuid
      t.references :printer, foreign_key: true, type: :uuid
      t.references :print_file, foreign_key: true, type: :uuid
      t.references :pickup_place, foreign_key: { to_table: :print_pickup_places }, type: :uuid
      t.integer :quantity, null: false
      t.integer :status, null: false, default: 0
      t.date :expected_on
      t.decimal :grams, precision: 8, scale: 1
      t.string :filament_owner
      t.text :note
      t.datetime :taken_at
      t.datetime :started_at
      t.datetime :printed_at
      t.datetime :ready_at
      t.datetime :collected_at
      t.datetime :given_back_at
      t.datetime :rejected_at

      t.timestamps
    end
    add_index :print_jobs, :status
  end
end
