class CreatePhoneSignIns < ActiveRecord::Migration[8.1]
  def change
    # One row per phone that stays signed in. The phone's cookie holds the
    # secret; only its digest is kept here.
    create_table :phone_sign_ins, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :digest, null: false
      t.datetime :last_used_at, null: false
      t.datetime :created_at, null: false
    end

    add_index :phone_sign_ins, :digest, unique: true
  end
end
