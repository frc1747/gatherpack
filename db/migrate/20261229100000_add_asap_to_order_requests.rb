# ASAP is a flag beside the due date (needed_by), never instead of it.
# Requests already there are not ASAP, whatever date they have.
class AddAsapToOrderRequests < ActiveRecord::Migration[8.1]
  def change
    add_column :order_requests, :asap, :boolean, null: false, default: false
  end
end
