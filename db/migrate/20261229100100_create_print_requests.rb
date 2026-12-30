# A request for 3D prints and the people following it. number is the short
# number written on the bag ("#142"): a serial column, so its sequence is in
# schema.rb and comes back with db:schema:load.
class CreatePrintRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :print_requests, id: :uuid do |t|
      t.serial :number, null: false
      t.references :requested_by, null: false, foreign_key: { to_table: :people }, type: :uuid
      t.string :title
      t.text :purpose
      t.date :needed_by
      t.integer :status, null: false, default: 0
      t.boolean :do_first, null: false, default: false
      t.boolean :keep_files, null: false, default: false
      t.datetime :submitted_at
      t.datetime :finished_at
      t.datetime :files_cleared_at

      t.timestamps
    end
    add_index :print_requests, :number, unique: true
    add_index :print_requests, :status

    create_table :print_request_followers, id: :uuid do |t|
      t.references :print_request, null: false, foreign_key: true, type: :uuid, index: false
      t.references :person, null: false, foreign_key: true, type: :uuid

      t.timestamps
    end
    add_index :print_request_followers, %i[print_request_id person_id], unique: true
  end
end
