# The request timeline, and which once-only reminders went out. Timeline
# rows are only ever inserted: the model refuses updates and deletes, so
# there is no updated_at. An entry outlives a part taken off its request
# (field_changes keeps its name).
class CreatePrintRequestEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :print_request_events, id: :uuid do |t|
      t.references :print_request, null: false, foreign_key: true, type: :uuid, index: false
      t.references :print_part, foreign_key: { on_delete: :nullify }, type: :uuid
      t.references :print_job, foreign_key: { on_delete: :nullify }, type: :uuid
      t.references :actor, foreign_key: { to_table: :people }, type: :uuid
      t.string :action, null: false
      t.jsonb :field_changes, null: false, default: {}
      t.text :comment
      t.datetime :created_at, null: false
    end
    add_index :print_request_events, %i[print_request_id created_at]

    # detail names the occasion (the date a print was expected, say), so a
    # new one can be reminded again. A mark is for a whole request, or for
    # one print of it.
    create_table :print_notice_marks, id: :uuid do |t|
      t.references :print_request, null: false, foreign_key: true, type: :uuid, index: false
      t.references :print_job, foreign_key: { on_delete: :cascade }, type: :uuid, index: false
      t.string :kind, null: false
      t.string :detail
      t.datetime :sent_at, null: false

      t.timestamps
    end
    add_index :print_notice_marks, %i[print_request_id kind], unique: true, where: "print_job_id IS NULL",
      name: "index_print_notice_marks_on_request_and_kind"
    add_index :print_notice_marks, %i[print_job_id kind], unique: true
  end
end
