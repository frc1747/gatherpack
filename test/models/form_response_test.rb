require "test_helper"
require_relative "../support/forms_world"

class FormResponseTest < ActiveSupport::TestCase
  include FormsWorld

  setup do
    build_person_fields_world
    @form = create_world_form
    @response = @form.form_responses.create!(subject: person(:a1))
  end

  test "losing the race to start a draft returns the open submission" do
    draft = @response.start_submission!(person(:a1))
    hide_open_submission(1)

    FormResponse.transaction do
      assert_equal draft, @response.start_submission!(person(:parent_a1))
      assert_equal 1, @response.form_submissions.count, "the surrounding transaction is still usable"
    end
  end

  test "a unique violation with no open submission to return is raised" do
    @response.start_submission!(person(:a1))
    hide_open_submission(Float::INFINITY)

    assert_raises(ActiveRecord::RecordNotUnique) { @response.start_submission!(person(:a1)) }
  end

  private

  # Makes the first `times` checks for an open submission miss it, so the
  # insert runs into the one-open-submission index.
  def hide_open_submission(times)
    checks = 0
    @response.define_singleton_method(:open_submission) { (checks += 1) <= times ? nil : super() }
  end
end
