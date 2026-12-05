require "test_helper"
require_relative "../support/forms_world"
require_relative "../support/settings_test_helper"

# A form's own link, /forms/:id, is the one to share: it shows each person
# who opens it what's theirs. Results for those who can see them, the
# response for someone who answers for one person, a choice for someone who
# answers for several, and "This form isn't for you." for anyone else.
class FormLinkTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include FormsWorld
  include SettingsTestHelper

  setup do
    host! "localhost"
    build_person_fields_world
    @form = create_world_form
    add_choice(@form, "Sandwich", [ "Slim 1", "Slim 4", "Big John" ])
    add_choice(@form, "Note", [ "No onions", "Extra pickles" ])
  end

  test "someone who sees results gets them, with Fill in yours when they're asked too" do
    with_feature do
      as(:pack_leader) do
        get form_path(@form)
        assert_response :success
        assert_select "h1", text: "Meal Choices"
        assert_select "tr#person_#{person(:a1).id}"
        assert_select "#actions a[href=?]", edit_form_response_path(@form, person(:pack_leader)), text: "Fill in yours"
        assert_select "#actions button[data-copy-link-url-value=?]", form_url(@form), text: /Copy link/
        assert_select "#actions", text: /Anyone the form asks can open this link\./
      end

      respond(@form, :pack_leader, as: :pack_leader, answers: { "sandwich" => "Slim 1" })
      as(:pack_leader) do
        get form_path(@form)
        assert_select "a", text: "Fill in yours", count: 0, message: "nothing left to fill in"
      end

      as(:admin) do
        get form_path(@form)
        assert_response :success
        assert_select "a", text: /\AFill in/, count: 0, message: "the admin isn't asked"
      end
    end
  end

  test "a guardian who sees results gets Fill in for each ward the form asks" do
    with_feature do
      as(:den_a_leader) do
        relate_world(:den_a_leader, :a2, @parent_of)
        get form_path(@form)
        assert_select "#actions a[href=?]", edit_form_response_path(@form, person(:den_a_leader)), text: "Fill in yours"
        assert_select "#actions a[href=?]", edit_form_response_path(@form, person(:a2)), text: "Fill in for #{person(:a2).identifier_name}"
        assert_select "#actions a", text: "Fill in for #{person(:a1).identifier_name}", count: 0, message: "a1 is led, not a ward"
      end
    end
  end

  test "someone asked who answers for one person goes to their response" do
    @form.update!(allow_updates: false)
    with_feature do
      as(:a2) do
        get form_path(@form)
        assert_redirected_to edit_form_response_path(@form, person(:a2))
      end

      respond(@form, :a2, as: :a2, answers: { "sandwich" => "Slim 4" })
      as(:a2) do
        get form_path(@form)
        assert_redirected_to form_response_path(@form, person(:a2)), "submitted, and updates are off"
      end

      @form.update!(allow_updates: true)
      as(:a2) do
        get form_path(@form)
        assert_redirected_to edit_form_response_path(@form, person(:a2)), "updates are on"
      end

      @form.update!(status: :closed)
      as(:a2) do
        get form_path(@form)
        assert_redirected_to form_response_path(@form, person(:a2)), "the form isn't taking answers"
      end
    end
  end

  test "a guardian of two people it asks chooses whom they answer for" do
    relate_world(:parent_a1, :a2, @parent_of)
    respond(@form, :a1, as: :parent_a1, answers: { "sandwich" => "Slim 4" })
    respond(@form, :a2, as: :parent_a1, answers: { "sandwich" => "Big John" }, submit: false)
    with_feature do
      as(:parent_a1) do
        get form_path(@form)
        assert_response :success
        assert_select "h1", text: "Meal Choices"
        assert_select "h2", text: "Who are you answering for?"
        assert_select ".list-group-item#person_#{person(:a1).id}" do
          assert_select "strong", text: person(:a1).identifier_name
          assert_select ".badge", text: "Complete"
          assert_select "a[href=?]", edit_form_response_path(@form, person(:a1)), text: "Update answers"
        end
        assert_select ".list-group-item#person_#{person(:a2).id}" do
          assert_select "strong", text: person(:a2).identifier_name
          assert_select ".badge", text: "In progress"
          assert_select "a[href=?]", edit_form_response_path(@form, person(:a2)), text: "Continue"
        end
        assert_select ".list-group-item", count: 2
        assert_no_match "Slim 4", response.body

        get edit_form_response_path(@form, person(:a2))
        assert_response :success
      end
    end
  end

  test "a response waiting for someone else's signature opens to be read, not changed" do
    slip = create_world_form("Trip Slip", respond: "family", read: "family")
    add_choice(slip, "Bus", [ "Yes", "No" ])
    add_signature(slip, "Parent", signer: "guardian")
    respond(slip, :a1, as: :a1, answers: { "bus" => "Yes" })
    with_feature do
      as(:a1) do
        get form_path(slip)
        assert_redirected_to form_response_path(slip, person(:a1)), "waiting for a guardian, as My Forms links it"
      end
    end
  end

  test "the chooser offers View for a response waiting on someone else, Sign for one waiting on them" do
    slip = create_world_form("Trip Slip", respond: "family", read: "family")
    add_choice(slip, "Bus", [ "Yes", "No" ])
    student = add_signature(slip, "Student", signer: "subject")
    guardian = add_signature(slip, "Parent", signer: "guardian")
    relate_world(:parent_a1, :a2, @parent_of)
    relate_world(:parent_a1, :b1, @parent_of)
    # A1's: filled in and signed by the guardian, waiting for A1 to sign.
    respond(slip, :a1, as: :parent_a1, answers: { "bus" => "Yes" })
    sign(slip, :a1, as: :parent_a1, question: guardian)
    # A2's: filled in and signed by A2, waiting for the guardian to sign.
    respond(slip, :a2, as: :a2, answers: { "bus" => "No" })
    sign(slip, :a2, as: :a2, question: student)
    with_feature do
      as(:parent_a1) do
        get form_path(slip)
        assert_select ".list-group-item", count: 3
        assert_select ".list-group-item#person_#{person(:a1).id}" do
          assert_select ".badge", text: "Waiting"
          assert_select "a.btn-outline-secondary[href=?]", form_response_path(slip, person(:a1)), text: "View"
        end
        assert_select ".list-group-item#person_#{person(:a2).id}" do
          assert_select ".badge", text: "Waiting"
          assert_select "a.btn-primary[href=?]", form_response_path(slip, person(:a2)), text: "Sign"
        end
        assert_select ".list-group-item#person_#{person(:b1).id} a.btn-primary[href=?]", edit_form_response_path(slip, person(:b1)), text: "Fill in"
      end
    end
  end

  test "a signed-in login with no person is told the form isn't for them" do
    user = User.create!(email: "no-person@example.com", password: "Password1!")
    assert_nil user.person
    templates = []
    record = ->(_name, _start, _finish, _id, payload) { templates << payload[:identifier].to_s }
    with_feature do
      sign_in user
      # The page itself can't draw without a person: the sidebar
      # (layouts/_sidebar) shows the signed-in person. The form's part
      # chooses "This form isn't for you." without running into it.
      ActiveSupport::Notifications.subscribed(record, "render_template.action_view") do
        error = assert_raises(ActionView::Template::Error) { get form_path(@form) }
        assert_match "avatar", error.message
      end
      assert templates.any? { |path| path.end_with?("forms/not_for_you.html.erb") }, templates.inspect

      get form_path(@form, format: :csv)
      assert_response :redirect
      get form_path(@form, frame: "who_to_include")
      assert_response :redirect
      sign_out :user
    end
  end

  test "a student who only signs goes to sign what a guardian filled in" do
    slip = create_world_form("Trip Slip", respond: "guardians", read: "family")
    add_choice(slip, "Bus", [ "Yes", "No" ])
    add_signature(slip, "Student", signer: "subject")
    with_feature do
      as(:a1) do
        get form_path(slip)
        assert_redirected_to form_response_path(slip, person(:a1)), "theirs to sign, once a guardian fills it in"
      end

      respond(slip, :a1, as: :parent_a1, answers: { "bus" => "Yes" })
      as(:a1) do
        get form_path(slip)
        assert_redirected_to form_response_path(slip, person(:a1))
      end
      as(:parent_a1) do
        get form_path(slip)
        assert_redirected_to form_response_path(slip, person(:a1)), "the guardian reads it while it waits"
      end
    end
  end

  test "someone who sees results gets Sign for a ward waiting on them, and nothing for their own waiting response" do
    slip = create_world_form("Trip Slip", respond: "self", read: "family")
    add_choice(slip, "Bus", [ "Yes", "No" ])
    add_signature(slip, "Parent", signer: "guardian")
    relate_world(:den_a_leader, :a2, @parent_of)
    respond(slip, :a2, as: :a2, answers: { "bus" => "No" })
    respond(slip, :den_a_leader, as: :den_a_leader, answers: { "bus" => "Yes" })
    with_feature do
      as(:den_a_leader) do
        get form_path(slip)
        assert_select "tr#person_#{person(:a2).id}", msg: "the results page"
        assert_select "#actions a[href=?]", form_response_path(slip, person(:a2)), text: "Sign for #{person(:a2).identifier_name}"
        assert_select "#actions a", text: /yours\z/, count: 0, message: "their own waits for a guardian"
      end
    end
  end

  test "a guardian who only signs is sent to the response before, while and after it waits for them" do
    slip = create_world_form("Trip Slip", respond: "self", read: "family")
    add_choice(slip, "Bus", [ "Yes", "No" ])
    add_signature(slip, "Parent", signer: "guardian")
    with_feature do
      as(:parent_a1) do
        get form_path(slip)
        assert_redirected_to form_response_path(slip, person(:a1)), "nothing to sign yet: they read it"
      end

      respond(slip, :a1, as: :a1, answers: { "bus" => "Yes" })
      as(:parent_a1) do
        get form_path(slip)
        assert_redirected_to form_response_path(slip, person(:a1)), "to sign"
      end

      sign(slip, :a1, as: :parent_a1)
      as(:parent_a1) do
        get form_path(slip)
        assert_redirected_to form_response_path(slip, person(:a1)), "signed: they can check it went through"
        follow_redirect!
        assert_response :success
      end
    end
  end

  test "an archived or draft form offers no Sign or Fill in, even to someone who sees results" do
    slip = create_world_form("Trip Slip", respond: "self", read: "family")
    add_choice(slip, "Bus", [ "Yes", "No" ])
    add_signature(slip, "Parent", signer: "guardian")
    relate_world(:den_a_leader, :a2, @parent_of)
    respond(slip, :a2, as: :a2, answers: { "bus" => "No" })
    with_feature do
      as(:den_a_leader) do
        get form_path(slip)
        assert_select "#actions a", text: "Sign for #{person(:a2).identifier_name}"
      end
      %i[ archived draft ].each do |status|
        slip.update_columns(status: Form.statuses[status])
        as(:den_a_leader) do
          get form_path(slip)
          assert_select "tr#person_#{person(:a2).id}", msg: "the results page"
          assert_select "#actions a", text: /\A(Sign|Fill in)/, count: 0, message: status.to_s
        end
      end
    end
  end

  # The page itself needs a person for the sidebar (layouts/_sidebar), so
  # the CSV and the Who to include frame, which have no layout, show that
  # the form's own part gets by without one.
  test "an admin login with no person gets the results, with nothing to fill in" do
    user = User.create!(email: "lone-admin@example.com", password: "Password1!", admin: true)
    assert_nil user.person
    with_feature do
      sign_in user
      get form_path(@form, format: :csv)
      assert_response :success
      assert_equal "text/csv", response.media_type
      get form_path(@form, frame: "who_to_include")
      assert_response :success
      sign_out :user
    end
  end

  test "someone the form doesn't ask is told so, and sees nothing of it" do
    respond(@form, :a1, as: :a1, answers: { "sandwich" => "Slim 4", "note" => "No onions" })
    with_feature do
      as(:outsider) do
        get form_path(@form)
        assert_response :success
        assert_select "h1", text: "Form"
        assert_select "p", text: "This form isn't for you."
        assert_select "a.btn[href=?]", root_path, text: "Home"
        assert_no_match "Meal Choices", response.body
        assert_no_match "Sandwich", response.body
        assert_no_match "Slim 4", response.body
        assert_no_match "No onions", response.body
      end
    end
  end

  test "a draft or archived form isn't for those it asks, until they can see results" do
    draft = create_world_form("Trip Sizes", status: :draft)
    archived = create_world_form("Old Poll", status: :archived)
    with_feature do
      as(:a2) do
        [ draft, archived ].each do |form|
          get form_path(form)
          assert_select "p", text: "This form isn't for you."
          assert_no_match form.title, response.body
        end
      end
      as(:pack_leader) do
        get form_path(draft)
        assert_select "h1", text: "Trip Sizes"
      end
    end
  end

  test "a form creator opening their own form sees its results" do
    badge = create_world_badge("Student Leader")
    BadgeAssignment.create!(badge: badge, person: person(:a1))
    with_settings(feature_forms: "true", forms_creator_badge: "student leader") do
      own = create_world_form("Shirt Sizes", team: @den_a, include: [ @den_a ], created_by: person(:a1))
      add_choice(own, "Size", %w[ S M L ])
      respond(own, :a2, as: :a2, answers: { "size" => "M" })
      as(:a1) do
        get form_path(own)
        assert_response :success
        assert_select "tr#person_#{person(:a2).id} td", text: "M"
      end
    end
  end

  test "the Who to include frame stays with people who see results" do
    with_feature do
      as(:a2) do
        get form_path(@form, frame: "who_to_include")
        assert_redirected_to root_path
      end
      as(:a2) do
        get form_path(@form, format: :csv)
        assert_redirected_to root_path
      end
    end
  end

  test "signed out, the link signs in and comes back" do
    with_feature do
      get form_path(@form)
      assert_redirected_to new_user_session_path

      post user_session_path, params: { user: { email: person(:a2).user.email, password: "Password1!" } }
      assert_redirected_to form_path(@form)
      follow_redirect!
      assert_redirected_to edit_form_response_path(@form, person(:a2))
    end
  end

  private

  def with_feature(&block)
    with_settings(feature_forms: "true", &block)
  end

  def as(name)
    sign_in person(name).user
    yield
  ensure
    sign_out :user
  end
end
