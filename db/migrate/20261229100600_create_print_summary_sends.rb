# When the print queue's own summary email last went to each person, so a
# second run the same day sends nothing (PrintQueue::Reminders.digest).
class CreatePrintSummarySends < ActiveRecord::Migration[8.1]
  def change
    create_table :print_summary_sends, id: :uuid do |t|
      t.references :person, null: false, foreign_key: { on_delete: :cascade }, type: :uuid, index: { unique: true }
      t.date :sent_on, null: false

      t.timestamps
    end
  end
end
