# Included into Event (config/initializers/forms.rb). Event questions show
# the event's name, time and place, so changing one of those changes what
# people read and sign on the forms that ask about it.
module FormEventChanges
  extend ActiveSupport::Concern

  included do
    has_many :form_questions
    # Forms whose people should review and sign again after this save. Other
    # forms' responses stay complete.
    attr_accessor :reconfirm_form_ids
    after_update_commit :update_form_event_details
  end

  # Forms people have answered that ask about this event.
  def answered_question_forms
    Form.visible.where(id: form_questions.select(:form_id)).order(:title).select(&:answered?)
  end

  private

  def update_form_event_details
    return if (saved_changes.keys & FormEventDetails::EVENT_ATTRIBUTES).empty?

    answered_question_forms.each do |form|
      form.content_changed!
      form.publish_changes!(reconfirm: Array(reconfirm_form_ids).include?(form.id))
    end
  end
end
