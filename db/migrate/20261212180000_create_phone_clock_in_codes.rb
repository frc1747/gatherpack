class CreatePhoneClockInCodes < ActiveRecord::Migration[8.1]
  def change
    # Short-lived codes a person's phone shows the time kiosk. Only a digest is
    # kept, and a row goes away once its code is scanned or replaced.
    create_table :phone_clock_in_codes, id: :uuid do |t|
      t.references :person, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :created_at, null: false
    end

    add_index :phone_clock_in_codes, :digest, unique: true
  end
end
