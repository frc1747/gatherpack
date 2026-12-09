require "test_helper"
require_relative "../support/forms_world"
require_relative "../support/settings_test_helper"

# Forms in the Weekly Infodump's "To do", through the source the initializer
# registers. A1 is ParentA1's ward and has their own login.
class DigestsFormsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include FormsWorld
  include SettingsTestHelper

  setup do
    build_person_fields_world
    Announcement.delete_all
  end

  test "Forms is a registered to-do kind, sorted first" do
    source = GatherPack::Digests.to_do_sources.find { |candidate| candidate.key == :forms }
    assert_equal [ "Forms", 10 ], [ source.label, source.order ]
  end

  test "a guardian's infodump lists their own signature under You and the ward's form under the ward" do
    relate_world(:parent_a1, :a2, @parent_of)
    signed = create_world_form("Field Trip", closes_at: Time.utc(2030, 12, 10, 18))
    add_choice(signed, "Seat", [ "Front", "Back" ])
    add_signature(signed, signer: "guardian")
    respond(signed, :a2, as: :a2, answers: {})
    open = create_world_form("Club Rules")

    with_forms do
      _gateway, _address, subject, body = infodump(:parent_a1)
      assert_equal "Your Example Club Weekly Infodump", subject
      assert_includes body, "<h2>To do</h2>"
      you, a1, a2 = body.index("<h3>You</h3>"), body.index("<h3>A1</h3>"), body.index("<h3>A2</h3>")
      assert you && a1 && a2 && you < a1 && a1 < a2, "You, then the wards in name order"
      assert_includes body, %(<a href="#{show_link(signed, :a2)}">Sign <strong>Field Trip</strong> for A2</a>, due Tue Dec 10)
      assert_includes body, %(<a href="#{edit_link(open, :a1)}">Fill in <strong>Club Rules</strong></a>, no deadline)
      assert_includes body, %(<a href="#{edit_link(open, :a2)}">Fill in <strong>Club Rules</strong></a>, no deadline)
      assert_includes body, %(<a href="#{edit_link(signed, :a1)}">Fill in <strong>Field Trip</strong></a>, due Tue Dec 10)
    end
  end

  test "a student's own infodump lists their forms under You, and the guardian's under the student" do
    form = create_world_form

    with_forms do
      body = infodump(:a1).last
      assert_match %r{<h3>You</h3><h4>Forms</h4><ul><li><a href="#{Regexp.escape(edit_link(form, :a1))}">Fill in <strong>Meal Choices</strong></a>, no deadline</li></ul>}, body

      body = infodump(:parent_a1).last
      assert_match %r{<h3>A1</h3><h4>Forms</h4><ul><li><a href="#{Regexp.escape(edit_link(form, :a1))}">Fill in}, body
      assert_no_match %r{<h3>You</h3>}, body
    end
  end

  test "a form no longer owed leaves the infodump, which then isn't sent" do
    form = create_world_form

    with_forms do
      assert infodump(:a1)
      respond(form, :a1, as: :a1, answers: {})
      clear_enqueued_jobs
      assert_nil infodump(:a1)
    end
  end

  test "nothing about forms while Forms is off" do
    create_world_form

    with_forms(forms: "false") do
      assert_nil infodump(:a1)
    end
  end

  test "To do turned off on Email notices leaves forms out" do
    create_world_form

    with_forms do
      NoticePreference.create!(person: person(:a1), key: "to_do", delivery: "off")
      assert_nil infodump(:a1)
    end
  end

  private

  def with_forms(forms: "true", &block)
    with_settings(feature_digests: "true", feature_forms: forms, title: "Example Club", time_zone: "UTC", &block)
  end

  # The infodump email sent to the person: [gateway, address, subject, body],
  # or nil when none went out.
  def infodump(name)
    infodump = Infodump.new(person(name))
    infodump.generate
    infodump.send
    enqueued_jobs.select { |job| job[:job] == SendEmailJob }.map { |job| ActiveJob::Arguments.deserialize(job[:args]) }.last
  end

  def edit_link(form, subject)
    Rails.application.routes.url_helpers.edit_form_response_url(form, person(subject).id)
  end

  def show_link(form, subject)
    Rails.application.routes.url_helpers.form_response_url(form, person(subject).id)
  end
end
