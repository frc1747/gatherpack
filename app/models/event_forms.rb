# The forms attached to one event, read for one viewer: who said they're
# coming (intent) and how that compares with who checked in. Intent is a
# planning count only. A person counts as attending only when checked in,
# and nothing here creates, changes, or reads anything but check-ins for
# attendance.
#
# Every count and list covers only people whose intent answer the viewer
# can read on the form (FormReport), so a leader sees their own people.
class EventForms
  attr_reader :event, :viewer

  def initialize(event, viewer:)
    @event = event
    @viewer = viewer
  end

  # Forms for this event, and forms with a question about it, past draft,
  # which members could have seen.
  def forms
    @forms ||= Form.where(event: event).or(Form.where(id: FormQuestion.event_choice.where(event: event).select(:form_id))).where.not(status: %i[ draft archived ]).includes(:form_questions).order(:title).to_a
  end

  # The form that asks who is coming, if one does.
  def intent_form
    intent_question&.form
  end

  # An event form's "Are you coming?", or else a question about this event
  # on any form.
  def intent_question
    return @intent_question if defined?(@intent_question)

    @intent_question = forms.select { |form| form.event_id == event.id }.filter_map(&:intent_question).first ||
      forms.filter_map { |form| question_about_event(form) }.first
  end

  # The form's own question about this event, or nil.
  def question_about_event(form)
    form.form_questions.detect { |question| question.event_choice? && question.event_id == event.id }
  end

  def intent_report
    @intent_report ||= intent_form && FormReport.new(intent_form, viewer: viewer)
  end

  # Rows (people asked, or with a response) whose intent the viewer can read.
  def intent_rows
    @intent_rows ||= intent_report ? intent_report.rows.select { |row| intent_report.readable?(row, intent_question) } : []
  end

  def intent_of(row)
    intent_report.answer(row, intent_question)
  end

  # { "Yes" => n, "Maybe" => n, "No" => n, nil => no answer }, with only the
  # answers the question offers.
  def intent_counts
    counts = (intent_question&.choice_list || FormQuestion::INTENT_CHOICES).index_with { 0 }
    counts[nil] = 0
    intent_rows.each { |row| counts[intent_of(row)] = counts.fetch(intent_of(row), 0) + 1 }
    counts
  end

  # The people behind one of #intent_counts. An answer counts only once the
  # response is complete, so someone whose response still waits for a
  # signature has no answer yet.
  def people_answering(answer)
    intent_rows.select { |row| intent_of(row) == answer }.map(&:person)
  end

  # Those with no answer yet because their response isn't signed.
  def unsigned_people
    intent_rows.select { |row| intent_of(row).nil? && unsigned?(row) }.map(&:person)
  end

  # People who said yes, by their active (submitted) answer.
  def expected_people
    people_answering("Yes")
  end

  def unsigned?(row)
    submission = row.response&.open_submission
    submission.present? && submission.pending? && submission.missing_signatures.any?
  end
  private :unsigned?

  def checked_in_ids
    @checked_in_ids ||= event.checkins.pluck(:person_id).to_set
  end

  def checked_in_count
    checked_in_ids.size
  end

  def checked_in_people
    Person.where(id: checked_in_ids.to_a).order(:last_name, :first_name).to_a
  end

  # Said yes but haven't checked in.
  def yes_not_checked_in
    expected_people.reject { |person| checked_in_ids.include?(person.id) }
  end

  # Checked in without saying yes, among people whose intent the viewer can read.
  def checked_in_without_yes
    intent_rows.select { |row| checked_in_ids.include?(row.person.id) && intent_of(row) != "Yes" }.map(&:person)
  end
end
