class AddEventToFormQuestions < ActiveRecord::Migration[8.1]
  def change
    add_reference :form_questions, :event, type: :uuid, foreign_key: { on_delete: :nullify }
  end
end
