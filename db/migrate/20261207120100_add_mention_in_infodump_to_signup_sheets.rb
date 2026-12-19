# mention_in_infodump: the organizer asks for the sheet to be listed in the
# Weekly Infodump's "To do" while it still needs people. Off for every sheet
# until an organizer ticks it.
class AddMentionInInfodumpToSignupSheets < ActiveRecord::Migration[8.1]
  def change
    add_column :signup_sheets, :mention_in_infodump, :boolean, default: false, null: false
  end
end
