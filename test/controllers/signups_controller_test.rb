require "test_helper"
require_relative "../support/signups_world"

class SignupsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include SignupsWorld

  setup do
    host! "localhost"
    travel_to Time.zone.parse("2026-10-01 12:00")
    build_signups_world
    @sheet = create_world_sheet
    @cashier = @sheet.signup_positions.create!(name: "Cashier", capacity: 3)
    @slot = slot_for(@cashier)
  end

  test "the list shows only sheets the person can see, their own first" do
    alpha = create_world_sheet("Alpha Sale")
    create_world_sheet("Draft Sheet", status: :draft)
    create_world_sheet("Other Org Sheet", team: @other_org)
    Signup.place!(slot: @slot, person: person(:student), signed_up_by: person(:student))
    sign_in person(:student).user

    get signup_sheets_path
    assert_response :success
    assert_select "tbody tr", count: 2
    assert_select "tbody tr:first-child##{ActionView::RecordIdentifier.dom_id(@sheet)}", text: /You're signed up for 1/
    assert_select "tbody tr:last-child##{ActionView::RecordIdentifier.dom_id(alpha)}"
    assert_select "a", text: "Draft Sheet", count: 0
    assert_select "a", text: "Other Org Sheet", count: 0
    assert_select "a", text: "Edit", count: 0
  end

  test "organizers also see their draft sheets, marked, with Edit" do
    draft = create_world_sheet("Draft Sheet", status: :draft)
    sign_in person(:concessions_manager).user
    get signup_sheets_path
    assert_select "a", text: "Draft Sheet", count: 0

    sign_in person(:admin).user
    get signup_sheets_path
    assert_select "tr##{ActionView::RecordIdentifier.dom_id(draft)}" do
      assert_select "td", text: "Not taking sign-ups yet"
      assert_select "a[href=?]", edit_signup_sheet_path(draft, tab: "details"), text: "Edit"
    end
  end

  test "a member signs up for themselves" do
    sign_in person(:student).user

    get signup_sheet_path(@sheet)
    assert_select "a[href=?]", new_signup_sheet_signup_path(@sheet, slot_id: @slot.id), text: "Sign up"
    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_response :success
    assert_select "legend", text: "Who is this for?", count: 0
    assert_select "input[name^='signup[doer_ids]']", count: 0
    assert_select "input[name='signup[on_behalf_of_id]']", count: 0

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, note: "Late" } }
    end
    assert_redirected_to signup_sheet_path(@sheet)
    signup = Signup.find_by!(signup_slot: @slot, person: person(:student))
    assert_equal [ person(:student) ] * 3, [ signup.person, signup.signed_up_by, signup.on_behalf_of ]
    assert_equal "Late", signup.note

    get signup_sheet_path(@sheet)
    assert_select "#my_signups", text: /Cashier/
    assert_select "##{ActionView::RecordIdentifier.dom_id(@slot)}", text: /1 of 3 filled.*Student World/m
  end

  test "a parent signs up their child when the sheet allows it, and not otherwise" do
    sign_in person(:parent).user

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:student).id } }
    end
    get signup_sheet_path(@sheet)
    assert_redirected_to root_path

    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_select "input[name='signup[on_behalf_of_id]'][value=?][checked]", person(:student).id
    assert_select "input[name='signup[on_behalf_of_id]'][value=?]", person(:parent).id, { count: 0 }, "the parent can't take a place on a sheet not open to them"

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:student2).id } }
    end
    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:student).id } }
    end
    signup = Signup.find_by!(signup_slot: @slot, signed_up_by: person(:parent))
    assert_equal [ person(:student), person(:student), person(:parent) ], [ signup.person, signup.on_behalf_of, signup.signed_up_by ]

    get signup_sheet_path(@sheet)
    assert_select "#places_for_others strong", text: "Student World"
  end

  test "on behalf of follows the sheet's mode" do
    sign_in person(:student).user
    params = { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:student2).id } }

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: params
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /You can't sign up on behalf of StudentTwo World/

    @sheet.on_behalf_of_anyone!
    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: params
    end
    signup = Signup.find_by!(signup_slot: @slot, person: person(:student))
    assert_equal [ person(:student), person(:student2) ], [ signup.person, signup.on_behalf_of ]

    sign_in person(:student2).user
    get signup_sheet_path(@sheet)
    assert_select "#my_signups", text: /Taken for you by Student World/
    assert_select "#my_signups a", text: "Change", count: 0
    assert_select "#my_signups button", text: "Cancel sign-up", count: 0
    patch signup_sheet_signup_path(@sheet, signup), params: { signup: { note: "Mine" } }
    delete signup_sheet_signup_path(@sheet, signup)
    assert signup.reload.active?
    assert_nil signup.note
  end

  test "someone who fails a rule is refused with the reason" do
    @cashier.signup_position_rules.create!(kind: :badge, badge_ids: [ @license_badge.id ])
    sign_in person(:student).user

    get signup_sheet_path(@sheet)
    assert_select "##{ActionView::RecordIdentifier.dom_id(@slot)}", text: /Needs the Alcohol License badge/
    assert_select "a", text: "Sign up", count: 0

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id } }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /Needs the Alcohol License badge/
  end

  test "a full slot is refused" do
    @cashier.update!(capacity: 1)
    Signup.place!(slot: @slot, person: person(:student2), signed_up_by: person(:student2))
    sign_in person(:student).user

    get signup_sheet_path(@sheet)
    assert_select "##{ActionView::RecordIdentifier.dom_id(@slot)}", text: /1 of 1 filled.*Full/m

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id } }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /This slot is full/
  end

  test "items are capped at what's still needed" do
    pizza = @sheet.signup_positions.create!(name: "Pizza", kind: :items, unit: "pizzas", capacity: 6, question: "What kind?")
    slot = slot_for(pizza)
    Signup.place!(slot: slot, person: person(:student2), signed_up_by: person(:student2), quantity: 4, answer: "Cheese")
    sign_in person(:student).user

    get signup_sheet_path(@sheet)
    assert_select "##{ActionView::RecordIdentifier.dom_id(slot)}", text: /4 of 6 pizzas.*StudentTwo World \(Cheese, 4\)/m
    get new_signup_sheet_signup_path(@sheet, slot_id: slot.id)
    assert_select "input[name='signup[quantity]'][max='2']"

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: slot.id, quantity: 3 } }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /Only 2 pizzas still needed/

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: slot.id, quantity: 2, answer: "Veggie" } }
    end
    assert_equal [ 2, "Veggie" ], Signup.find_by!(signup_slot: slot, person: person(:student)).slice(:quantity, :answer).values
  end

  test "a required answer is needed" do
    @cashier.update!(question: "Shirt size?", question_required: true)
    sign_in person(:student).user

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, answer: "" } }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /Answer "Shirt size\?"/

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, answer: "M" } }
    end
  end

  TURBO_ACCEPT = { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }.freeze

  test "a failed sign-up re-renders the form when Turbo asks for a turbo stream" do
    pizza = @sheet.signup_positions.create!(name: "Pizza", kind: :items, unit: "pizzas", capacity: 6, question: "What kind?")
    slot = slot_for(pizza)
    sign_in person(:student).user

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: slot.id, quantity: 7 } }, headers: TURBO_ACCEPT
    end
    assert_response :unprocessable_entity
    assert_equal "text/html", response.media_type
    assert_select ".alert", text: /Only 6 pizzas still needed/
    assert_select "form[action='#{signup_sheet_signups_path(@sheet)}']"
  end

  test "a failed change re-renders the form when Turbo asks for a turbo stream" do
    signup = Signup.place!(slot: @slot, person: person(:student), signed_up_by: person(:student))
    sign_in person(:student).user

    @slot.signup_position.update!(question: "Shirt size?", question_required: true)
    patch signup_sheet_signup_path(@sheet, signup), params: { signup: { answer: "" } }, headers: TURBO_ACCEPT
    assert_response :unprocessable_entity
    assert_equal "text/html", response.media_type
    assert_select ".alert", text: /Shirt size/
  end

  test "a member changes their sign-up" do
    signup = Signup.place!(slot: @slot, person: person(:student), signed_up_by: person(:student))
    sign_in person(:student).user

    get edit_signup_sheet_signup_path(@sheet, signup)
    assert_response :success
    patch signup_sheet_signup_path(@sheet, signup), params: { signup: { note: "Running late" } }
    assert_redirected_to signup_sheet_path(@sheet)
    assert_equal "Running late", signup.reload.note
  end

  test "a member cancels before the cutoff, and not after" do
    signup = Signup.place!(slot: @slot, person: person(:student), signed_up_by: person(:student))
    sign_in person(:student).user

    get signup_sheet_path(@sheet)
    assert_select "#my_signups button[data-turbo-confirm=?]", "Cancel your sign-up for Sat Oct 24?", text: "Cancel sign-up"
    assert_no_difference "Signup.count" do
      delete signup_sheet_signup_path(@sheet, signup)
    end
    assert_redirected_to signup_sheet_path(@sheet)
    assert signup.reload.cancelled?

    late = Signup.place!(slot: @slot, person: person(:student), signed_up_by: person(:student))
    travel_to @event.start_time + 1.minute
    sign_out :user
    sign_in person(:student).user
    get signup_sheet_path(@sheet)
    assert_select "#my_signups button", text: "Cancel sign-up", count: 0
    assert_select "#my_signups", text: /Ask an organizer to cancel/
    delete signup_sheet_signup_path(@sheet, late)
    assert late.reload.active?
  end

  test "someone outside the audience can't see the sheet or sign up" do
    sign_in person(:outsider).user

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_redirected_to root_path
    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id } }
    end
  end

  test "a closed sheet shows sign-ups read-only and refuses new ones" do
    signup = Signup.place!(slot: @slot, person: person(:student), signed_up_by: person(:student))
    @sheet.closed!
    sign_in person(:student).user

    get signup_sheet_path(@sheet)
    assert_response :success
    assert_select "#my_signups", text: /Cashier/
    assert_select "a", text: "Sign up", count: 0
    assert_select "#my_signups a", text: "Change", count: 0

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_redirected_to root_path
    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id } }
    end
    delete signup_sheet_signup_path(@sheet, signup)
    assert signup.reload.active?
  end

  test "a parent with two children is asked who it's for, themselves first and once" do
    Membership.create!(person: person(:parent), team: @students)
    Relationship.create!(parent: person(:parent), child: person(:student2), relationship_type: @parent_of, created_by: person(:admin))
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    sign_in person(:parent).user

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_select "fieldset legend", text: "Who is this for?"
    assert_select "input[name='signup[on_behalf_of_id]']", count: 3
    assert_select "input[name='signup[on_behalf_of_id]'][value=?][checked]", person(:parent).id
    assert_select "label[for=?]", "signup_for_#{person(:parent).id}", text: "Me (Parent)"
    assert_select "label[for=?]", "signup_for_#{person(:student).id}", text: "Student World"
    assert_select "label[for=?]", "signup_for_#{person(:student2).id}", text: "StudentTwo World"
    assert_select "main form" do |form|
      assert_no_match "Parent World", form.text
      assert_no_match "Whoever takes the place", form.text
    end
    assert_select "input[value=?]", "someone_else", count: 0
    assert_select "#on_behalf_of_picker", count: 0

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:parent).id } }
    end
    signup = Signup.order(:created_at).last
    assert_equal [ person(:parent), person(:parent) ], [ signup.person, signup.on_behalf_of ]
  end

  test "an item for a child is brought by the parent" do
    pizza = @sheet.signup_positions.create!(name: "Pizza", kind: :items, unit: "pizzas", capacity: 6)
    slot = slot_for(pizza)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    sign_in person(:parent).user

    get new_signup_sheet_signup_path(@sheet, slot_id: slot.id)
    assert_select "input[name='signup[on_behalf_of_id]'][value=?][checked]", person(:parent).id
    assert_select "input[name='signup[on_behalf_of_id]'][value=?]", person(:student).id
    assert_select "legend", text: /Who's doing it/, count: 0

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: slot.id, on_behalf_of_id: person(:student).id, quantity: 2 } }
    end
    signup = Signup.order(:created_at).last
    assert_equal [ person(:parent), person(:student), person(:parent) ], [ signup.person, signup.on_behalf_of, signup.signed_up_by ]

    get signup_sheet_path(@sheet)
    assert_select "#your_places", text: /Pizza/
  end

  test "the sheet page checks the signer's own rules for items, and their family's for places" do
    pizza = @sheet.signup_positions.create!(name: "Pizza", kind: :items, unit: "pizzas", capacity: 6)
    pizza_slot = slot_for(pizza)
    [ pizza, @cashier ].each { |position| position.signup_position_rules.create!(kind: :age, min_age: 18) }
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    sign_in person(:parent).user

    get signup_sheet_path(@sheet)
    assert_select "##{ActionView::RecordIdentifier.dom_id(pizza_slot)} a", text: "Sign up", count: 0
    assert_select "##{ActionView::RecordIdentifier.dom_id(@slot)} a", text: "Sign up", count: 0

    person(:parent).update!(birthday: Date.new(1980, 5, 1))
    get signup_sheet_path(@sheet)
    assert_select "##{ActionView::RecordIdentifier.dom_id(pizza_slot)} a[href=?]", new_signup_sheet_signup_path(@sheet, slot_id: pizza_slot.id), text: "Sign up"
    assert_select "##{ActionView::RecordIdentifier.dom_id(@slot)} a", { text: "Sign up", count: 0 }, "the student is too young for the place"
  end

  test "a place for a child who could take it asks who's doing it, the child first" do
    Membership.create!(person: person(:parent), team: @students)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    sign_in person(:parent).user
    student = person(:student)

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_select "fieldset#doer_for_#{student.id}:not([hidden])" do
      assert_select "legend", text: "Who's doing it for Student World?"
      assert_select "input[name=?][value=?][checked]", "signup[doer_ids][#{student.id}]", student.id
      assert_select "input[name=?][value=?]:not([checked])", "signup[doer_ids][#{student.id}]", person(:parent).id
      assert_select "label", text: "Student World"
      assert_select "label", text: "Me"
    end
    assert_select "fieldset#doer_for_#{person(:parent).id}", count: 0

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:student2).id } }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /You can't sign up on behalf of StudentTwo World/

    post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: student.id, doer_ids: { student.id => student.id } } }
    assert Signup.exists?(signup_slot: @slot, person: student, on_behalf_of: student)

    post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: student.id, doer_ids: { student.id => person(:parent).id } } }
    assert Signup.exists?(signup_slot: @slot, person: person(:parent), on_behalf_of: student)
    assert_equal 2, Signup.count
  end

  test "a place for a child too young for it is taken by the parent, without asking" do
    @cashier.signup_position_rules.create!(kind: :age, min_age: 18)
    person(:parent).update!(birthday: Date.new(1980, 5, 1))
    Membership.create!(person: person(:parent), team: @students)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    sign_in person(:parent).user

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_select "input[name='signup[on_behalf_of_id]'][value=?]", person(:student).id
    assert_select "legend", text: /Who's doing it/, count: 0

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:student).id } }
    end
    signup = Signup.order(:created_at).last
    assert_equal [ person(:parent), person(:student) ], [ signup.person, signup.on_behalf_of ]
  end

  test "covering for another family offers Someone else and the picker" do
    Membership.create!(person: person(:parent), team: @students)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ], on_behalf_of_mode: :anyone)
    sign_in person(:parent).user

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_select "input[name='signup[on_behalf_of_id]']", count: 3
    assert_select "input[name='signup[on_behalf_of_id]'][value=someone_else]"
    assert_select "label[for=signup_for_someone_else]", text: "Someone else…"
    assert_select "[data-signup-who-for-target=picker] #on_behalf_of_picker input[name='signup[someone_else_id]']"

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: "someone_else", someone_else_id: "" } }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /Pick who it's for/

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: "someone_else", someone_else_id: person(:student2).id } }
    end
    signup = Signup.order(:created_at).last
    assert_equal [ person(:parent), person(:student2) ], [ signup.person, signup.on_behalf_of ], "the signer covers for them"
  end

  test "changing a sign-up keeps an on behalf of the editor couldn't have picked" do
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id, @sibling_of.id ], on_behalf_of_mode: :related_people)
    Relationship.create!(parent: person(:student), child: person(:student2), relationship_type: @sibling_of, created_by: person(:admin))
    signup = Signup.place!(slot: @slot, person: person(:student), signed_up_by: person(:student), on_behalf_of: person(:student2))
    sign_in person(:parent).user

    get edit_signup_sheet_signup_path(@sheet, signup)
    assert_select "input[type=radio][name='signup[on_behalf_of_id]'][value=?][checked]", person(:student2).id

    patch signup_sheet_signup_path(@sheet, signup), params: { signup: { on_behalf_of_id: person(:student2).id, note: "Running late" } }
    assert_redirected_to signup_sheet_path(@sheet)
    signup.reload
    assert_equal [ person(:student2), "Running late" ], [ signup.on_behalf_of, signup.note ]
  end

  test "a parent who fails the position's rule isn't offered to do it; if no one can, the child's reason shows" do
    @cashier.signup_position_rules.create!(kind: :badge, badge_ids: [ @license_badge.id ])
    Membership.create!(person: person(:parent), team: @students)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    sign_in person(:parent).user

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:student).id } }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /Needs the Alcohol License badge/
    assert_select ".alert", text: /You can't sign up/, count: 0

    BadgeAssignment.create!(badge: @license_badge, person: person(:student))
    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_select "input[name='signup[on_behalf_of_id]'][value=?]", person(:student).id
    assert_select "fieldset#doer_for_#{person(:student).id}", count: 0
    assert_select "legend", text: /Who's doing it/, count: 0

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:student).id } }
    end
    assert Signup.exists?(signup_slot: @slot, person: person(:student), on_behalf_of: person(:student))

    # A parents-only sheet: the child isn't in the audience, so the parent's own reason shows.
    parents_only = create_world_sheet("Parents Only", team: @students, others_relationship_type_ids: [ @parent_of.id ])
    parents_only.signup_audience_rules.create!(effect: :include, target_type: :person, person: person(:parent), created_by: person(:admin))
    greeter = parents_only.signup_positions.create!(name: "Greeter", capacity: 2)
    greeter.signup_position_rules.create!(kind: :badge, badge_ids: [ @license_badge.id ])

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(parents_only), params: { signup: { signup_slot_id: slot_for(greeter).id, on_behalf_of_id: person(:student).id } }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /Needs the Alcohol License badge/
  end

  test "a parent the sheet isn't open to can't sign up for family it isn't open to" do
    pizza = @sheet.signup_positions.create!(name: "Pizza", kind: :items, unit: "pizzas", capacity: 6)
    Relationship.create!(parent: person(:parent), child: person(:outsider), relationship_type: @parent_of, created_by: person(:admin))
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    sign_in person(:parent).user

    get new_signup_sheet_signup_path(@sheet, slot_id: slot_for(pizza).id)
    assert_select "input[name='signup[on_behalf_of_id]'][value=?]", person(:outsider).id, count: 0

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: slot_for(pizza).id, on_behalf_of_id: person(:outsider).id, quantity: 1 } }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /You can't sign up on behalf of Outsider World/

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:outsider).id,
        doer_ids: { person(:outsider).id => person(:student).id } } }
    end
    assert_select ".alert", text: /You can't sign up on behalf of Outsider World/
  end

  test "Someone else is offered only when the signer can cover" do
    pizza = @sheet.signup_positions.create!(name: "Pizza", kind: :items, unit: "pizzas", capacity: 6)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ], on_behalf_of_mode: :anyone)
    sign_in person(:parent).user

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_select "input[value=someone_else]", count: 0
    assert_select "#on_behalf_of_picker", count: 0

    get new_signup_sheet_signup_path(@sheet, slot_id: slot_for(pizza).id)
    assert_select "input[name='signup[on_behalf_of_id]'][value=someone_else]"
    assert_select "#on_behalf_of_picker"
  end

  test "after an error, someone picked by name stays picked, and saving again keeps them" do
    @cashier.update!(question: "Shirt size?", question_required: true)
    @sheet.on_behalf_of_anyone!
    sign_in person(:student).user
    picked = { signup_slot_id: @slot.id, on_behalf_of_id: "someone_else", someone_else_id: person(:student2).id }

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: picked.merge(answer: "") }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /Shirt size/
    assert_select "input[name='signup[on_behalf_of_id]'][value=someone_else][checked]"
    assert_select "input[name='signup[on_behalf_of_id]'][value=?][checked]", person(:student).id, count: 0
    assert_select "#on_behalf_of_picker input[name='signup[someone_else_id]'][value=?]", person(:student2).id

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: picked.merge(answer: "M") }
    end
    assert Signup.exists?(signup_slot: @slot, person: person(:student), on_behalf_of: person(:student2))
  end

  test "Pick who it's for keeps Someone else picked with the picker open, and a name then saves" do
    @sheet.on_behalf_of_anyone!
    sign_in person(:student).user

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: "someone_else", someone_else_id: "" } }
    end
    assert_response :unprocessable_entity
    assert_select ".alert", text: /Pick who it's for/
    assert_select "input[name='signup[on_behalf_of_id]'][value=someone_else][checked]"
    assert_select "input[name='signup[on_behalf_of_id]'][checked]", count: 1
    assert_select "[data-signup-who-for-target=picker] #on_behalf_of_picker"

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: "someone_else", someone_else_id: person(:student2).id } }
    end
    assert Signup.exists?(signup_slot: @slot, person: person(:student), on_behalf_of: person(:student2))
  end

  test "editing a sign-up for someone picked by name shows Someone else with them filled in" do
    @sheet.on_behalf_of_anyone!
    signup = Signup.place!(slot: @slot, person: person(:student), signed_up_by: person(:student), on_behalf_of: person(:student2))
    sign_in person(:student).user

    get edit_signup_sheet_signup_path(@sheet, signup)
    assert_select "input[name='signup[on_behalf_of_id]'][value=someone_else][checked]"
    assert_select "#on_behalf_of_picker input[name='signup[someone_else_id]'][value=?]", person(:student2).id

    patch signup_sheet_signup_path(@sheet, signup), params: { signup: { on_behalf_of_id: "someone_else", someone_else_id: person(:student2).id, note: "Still covering" } }
    signup.reload
    assert_equal [ person(:student), person(:student2), "Still covering" ], [ signup.person, signup.on_behalf_of, signup.note ]
  end

  test "Someone else leaves out the other answers, and covering for family picked there is done by the signer" do
    Membership.create!(person: person(:parent), team: @students)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ], on_behalf_of_mode: :anyone)
    @cashier.update!(question: "Shirt size?", question_required: true)
    sign_in person(:parent).user
    student = person(:student)

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_select "fieldset[data-signup-who-for-target=doer]", count: 1
    assert_select "fieldset[data-signup-who-for-target=doer][disabled]", { count: 0 }, "without JavaScript every answer can be sent"

    # Without JavaScript the child's "Who's doing it?" is sent too; only the chosen person's counts.
    covering = { signup_slot_id: @slot.id, on_behalf_of_id: "someone_else", someone_else_id: student.id, doer_ids: { student.id => student.id } }
    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: covering.merge(answer: "") }
    end
    assert_select "input[name='signup[on_behalf_of_id]'][value=someone_else][checked]"
    assert_select "#on_behalf_of_picker input[name='signup[someone_else_id]'][value=?]", student.id

    assert_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { signup: covering.merge(answer: "M") }
    end
    assert Signup.exists?(signup_slot: @slot, person: person(:parent), on_behalf_of: student)

    post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:student2).id,
      doer_ids: { student.id => student.id }, answer: "S" } }
    assert Signup.exists?(signup_slot: @slot, person: person(:parent), on_behalf_of: person(:student2)), "another person's answer is ignored"

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id, q: "Student"), as: :turbo_stream
    assert_match "StudentTwo World", response.body
    assert_no_match(/Student World/, response.body)
  end

  test "clearing the name after Someone else on a change asks again with the picker empty" do
    @sheet.on_behalf_of_anyone!
    signup = Signup.place!(slot: @slot, person: person(:student), signed_up_by: person(:student), on_behalf_of: person(:student2))
    sign_in person(:student).user

    patch signup_sheet_signup_path(@sheet, signup), params: { signup: { on_behalf_of_id: "someone_else", someone_else_id: "" } }
    assert_response :unprocessable_entity
    assert_select ".alert", text: /Pick who it's for/
    assert_select "input[name='signup[on_behalf_of_id]'][value=someone_else][checked]"
    assert_select "#on_behalf_of_picker input[name='signup[someone_else_id]'][value=?]", person(:student2).id, count: 0
    assert_equal person(:student2), signup.reload.on_behalf_of
  end

  test "a parent can take over a place their child no longer qualifies for" do
    Membership.create!(person: person(:parent), team: @students)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    signup = Signup.place!(slot: @slot, person: person(:student), signed_up_by: person(:parent))
    @cashier.signup_position_rules.create!(kind: :badge, badge_ids: [ @license_badge.id ])
    BadgeAssignment.create!(badge: @license_badge, person: person(:parent))
    sign_in person(:parent).user

    get edit_signup_sheet_signup_path(@sheet, signup)
    assert_select "fieldset#doer_for_#{person(:student).id}" do
      assert_select "input[value=?][checked]", person(:student).id
      assert_select "input[value=?]:not([checked])", person(:parent).id
    end

    patch signup_sheet_signup_path(@sheet, signup), params: { signup: { on_behalf_of_id: person(:student).id, doer_ids: { person(:student).id => person(:parent).id } } }
    assert_redirected_to signup_sheet_path(@sheet)
    assert_equal [ person(:parent), person(:student) ], [ signup.reload.person, signup.on_behalf_of ]
  end

  test "changing who it's for moves the place to them, or keeps it with the signer" do
    Membership.create!(person: person(:parent), team: @students)
    @sheet.update!(others_relationship_type_ids: [ @parent_of.id ])
    signup = Signup.place!(slot: @slot, person: person(:parent), signed_up_by: person(:parent))
    sign_in person(:parent).user

    get edit_signup_sheet_signup_path(@sheet, signup)
    assert_select "input[name='signup[on_behalf_of_id]'][value=?][checked]", person(:parent).id

    patch signup_sheet_signup_path(@sheet, signup), params: { signup: { on_behalf_of_id: person(:student).id, note: "Sending my kid" } }
    assert_redirected_to signup_sheet_path(@sheet)
    signup.reload
    assert_equal [ person(:student), person(:student), "Sending my kid" ], [ signup.person, signup.on_behalf_of, signup.note ]

    get edit_signup_sheet_signup_path(@sheet, signup)
    assert_select "fieldset#doer_for_#{person(:student).id}:not([hidden]) input[value=?][checked]", person(:student).id
    patch signup_sheet_signup_path(@sheet, signup), params: { signup: { on_behalf_of_id: person(:student).id, doer_ids: { person(:student).id => person(:parent).id } } }
    assert_equal [ person(:parent), person(:student) ], [ signup.reload.person, signup.on_behalf_of ]
  end

  test "organizers can't use the member pages to sign up people they couldn't sign up as members" do
    with_organizer_grants("Sheet Organizer > Club") do
      @sheet.signup_sheet_organizers.create!(person: person(:worker))
      assert @sheet.organizer?(person(:worker))
      sign_in person(:worker).user

      assert_no_difference "Signup.count" do
        post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:outsider).id } }
      end
      assert_response :unprocessable_entity
      assert_select ".alert", text: /You can't sign up on behalf of Outsider World/

      signup = Signup.place!(slot: @slot, person: person(:worker), signed_up_by: person(:worker))
      patch signup_sheet_signup_path(@sheet, signup), params: { signup: { on_behalf_of_id: person(:worker).id, doer_ids: { person(:worker).id => person(:outsider).id } } }
      assert_response :unprocessable_entity
      assert_select ".alert", text: /You can't sign up Outsider World on this sheet/

      patch signup_sheet_signup_path(@sheet, signup), params: { signup: { on_behalf_of_id: person(:outsider).id } }
      assert_response :unprocessable_entity
      assert_select ".alert", text: /You can't sign up on behalf of Outsider World/

      signup.reload
      assert_equal [ person(:worker), person(:worker) ], [ signup.person, signup.on_behalf_of ]
    end
  end

  test "on sheets open to anyone, on behalf of is a type-to-search picker" do
    @sheet.on_behalf_of_anyone!
    sign_in person(:student).user

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_select "#on_behalf_of_picker"
    assert_select "input[type=radio][value=?]", person(:student2).id, count: 0
    assert_no_match "StudentTwo World", response.body

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id, q: "Student"), as: :turbo_stream
    assert_response :success
    assert_match "StudentTwo World", response.body
    assert_no_match "Parent World", response.body

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id, q: "S"), as: :turbo_stream
    assert_no_match "World", response.body
    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id, q: "Outsider"), as: :turbo_stream
    assert_no_match "Outsider World", response.body
  end

  # Picking a name searches again while the form is often already being
  # submitted. An answer that set the session cookie could land after the
  # sign-up's and put back the session from before it, without the flash.
  test "the picker's search doesn't send the session back" do
    @sheet.on_behalf_of_anyone!
    sign_in person(:student).user
    get signup_sheet_path(@sheet)

    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id, q: "StudentTwo World"), as: :turbo_stream

    assert_response :success
    assert_match "StudentTwo World", response.body
    assert_nil response.headers["Set-Cookie"]
  end

  test "without JavaScript, Find shows matching people to pick from" do
    @sheet.on_behalf_of_anyone!
    sign_in person(:student).user

    assert_no_difference "Signup.count" do
      post signup_sheet_signups_path(@sheet), params: { find: "1", on_behalf_of_search: "Two", signup: { signup_slot_id: @slot.id, note: "Covering" } }
    end
    assert_response :success
    assert_select "input[type=radio][name='signup[on_behalf_of_id]'][value=?]", person(:student2).id
    assert_select "input[type=radio][value=?]", person(:outsider).id, count: 0
    assert_select "textarea[name='signup[note]']", text: /Covering/

    post signup_sheet_signups_path(@sheet), params: { find: "1", on_behalf_of_search: "Outsider", signup: { signup_slot_id: @slot.id } }
    assert_select "#on_behalf_of_picker", text: /No one found/

    post signup_sheet_signups_path(@sheet), params: { signup: { signup_slot_id: @slot.id, on_behalf_of_id: person(:student2).id } }
    signup = Signup.find_by!(signup_slot: @slot, person: person(:student))
    assert_equal person(:student2), signup.on_behalf_of

    patch signup_sheet_signup_path(@sheet, signup), params: { find: "1", on_behalf_of_search: "Student", signup: { note: "Unsaved" } }
    assert_response :success
    assert_select "input[type=radio][name='signup[on_behalf_of_id]'][checked]", count: 1
    assert_select "input[type=radio][name='signup[on_behalf_of_id]'][value=someone_else][checked]"
    assert_select "#on_behalf_of_picker input[name='signup[someone_else_id]'][value=?]", person(:student2).id
    assert_select "#on_behalf_of_picker input[type=radio][value=?]:not([checked])", person(:student2).id
    assert_select "#on_behalf_of_picker input[type=radio][value=?]", person(:student).id, { count: 0 }, "the signer is already an answer"
    assert_nil signup.reload.note
  end

  test "disabled slots don't show and can't be taken" do
    @slot.update!(disabled: true)
    sign_in person(:student).user

    get signup_sheet_path(@sheet)
    assert_select "##{ActionView::RecordIdentifier.dom_id(@slot)}", count: 0
    get new_signup_sheet_signup_path(@sheet, slot_id: @slot.id)
    assert_response :not_found
  end
end
