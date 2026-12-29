# ASAP is a flag beside the date a request is due by, never instead of it.
class AddAsapToPrintRequests < ActiveRecord::Migration[8.1]
  def change
    add_column :print_requests, :asap, :boolean, null: false, default: false
  end
end
