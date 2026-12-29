require "test_helper"
require "support/orders_world"

# Due by and ASAP on the request form and everywhere a request is shown.
class Orders::DueDateScreensTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include OrdersWorld

  setup do
    @world = build_orders_world
    sign_in @world.requester.user
  end

  def past
    (Date.current - 1).iso8601
  end

  def item
    { "0" => { description: "Gear", quantity: "1", vendor_choice: "not_sure" } }
  end

  def due_box(value)
    assert_select "input[name='order_request[needed_by]'][value=?]", value.to_s
  end

  test "autosave keeps the date and ASAP, even with nothing else filled in" do
    with_orders(@world) do
      post orders_requests_url, params: { order_request: { needed_by: Date.current + 4, asap: "1" } }, as: :json

      draft = OrderRequest.where(requested_by: @world.requester).sole
      assert_equal Date.current + 4, draft.needed_by
      assert_predicate draft, :asap?

      patch orders_request_url(draft), params: { order_request: { needed_by: "", asap: "0" } }, as: :json
      assert_nil draft.reload.needed_by
      assert_not_predicate draft, :asap?
    end
  end

  test "autosave with a refused date saves the rest, keeps the saved date and says why" do
    with_orders(@world) do
      post orders_requests_url, params: { order_request: { needed_by: past, asap: "1", purpose: "Spares", lines: item } }, as: :json
      assert_response :success
      assert_equal "Choose today or later.", response.parsed_body["due_error"]
      draft = OrderRequest.where(requested_by: @world.requester).sole
      assert_equal [ "Spares", true, nil ], [ draft.purpose, draft.asap, draft.needed_by ]
      assert_equal "Gear", draft.order_lines.sole.description

      draft.update!(needed_by: Date.current + 3)
      patch orders_request_url(draft), params: { order_request: { needed_by: past, purpose: "More spares" } }, as: :json
      assert_response :success
      assert_equal [ "More spares", Date.current + 3 ], draft.reload.values_at(:purpose, :needed_by)
    end
  end

  test "autosave of only a refused date makes no draft but says why" do
    with_orders(@world) do
      assert_no_difference -> { OrderRequest.count } do
        post orders_requests_url, params: { order_request: { needed_by: past } }, as: :json
      end
      assert_equal "Choose today or later.", response.parsed_body["due_error"]
    end
  end

  test "Submit without a date keeps the draft and asks for one" do
    with_orders(@world) do
      post orders_requests_url, params: { submit_request: "1", order_request: { needed_by: "", asap: "1", lines: item } }

      assert_response :unprocessable_entity
      assert_select "#order_request_due_error", "Choose a due date."
      assert_select "input[name='order_request[needed_by]'].is-invalid"
      assert_select "input[type=checkbox][name='order_request[asap]'][checked]"
      assert_predicate OrderRequest.where(requested_by: @world.requester).sole, :draft?
    end
  end

  test "Submit with a typed past date isn't sent with the date saved before, and shows what was typed" do
    with_orders(@world) do
      draft = draft_request(@world)
      patch orders_request_url(draft), params: { submit_request: "1", order_request: { needed_by: past, purpose: "Spares" } }

      assert_response :unprocessable_entity
      assert_select "#order_request_due_error", "Choose today or later."
      due_box past
      assert_predicate draft.reload, :draft?
      assert_equal [ "Spares", Date.current + 30 ], draft.values_at(:purpose, :needed_by)
    end
  end

  test "Save draft with a past date saves the rest and shows what was typed" do
    with_orders(@world) do
      post orders_requests_url, params: { order_request: { needed_by: past, lines: item } }

      assert_response :unprocessable_entity
      assert_match "Saved, except the due date. Choose today or later.", response.body
      due_box past
      assert_equal "Gear", OrderRequest.where(requested_by: @world.requester).sole.order_lines.sole.description
    end
  end

  test "a bad item keeps the typed date and ASAP on the form" do
    with_orders(@world) do
      post orders_requests_url, params: { order_request: { needed_by: Date.current + 2, asap: "1", purpose: "Spares", lines: { "0" => { manufacturer: "Acme" } } } }

      assert_response :unprocessable_entity
      due_box Date.current + 2
      assert_select "input[type=checkbox][name='order_request[asap]'][checked]"
      assert_select "textarea[name='order_request[purpose]']", "Spares"
    end
  end

  test "a sent request's date can't be cleared or put in the past, and nothing else is saved with it" do
    with_orders(@world) do
      order_request = submitted_request(@world)
      { "" => "Choose a due date.", past => "Choose today or later." }.each do |typed, message|
        patch orders_request_url(order_request), params: { order_request: { needed_by: typed, purpose: "Spares" } }

        assert_response :unprocessable_entity
        assert_select "#order_request_due_error", message
        assert_equal [ nil, Date.current + 30 ], order_request.reload.values_at(:purpose, :needed_by)
      end
    end
  end

  test "a request sent without a date, or whose date has passed, still edits; sending it again needs a date" do
    with_orders(@world) do
      order_request = submitted_request(@world, needed_by: nil)
      patch orders_request_url(order_request), params: { order_request: { needed_by: "", purpose: "Spares" } }
      assert_redirected_to orders_request_url(order_request)

      order_request.reload.decide!(:changes_requested, by: @world.mentor, comment: "Which size?")
      patch orders_request_url(order_request), params: { submit_request: "1", order_request: { needed_by: "", purpose: "Size 8" } }
      assert_response :unprocessable_entity
      assert_select "#order_request_due_error", "Choose a due date."
      assert_equal "Size 8", order_request.reload.purpose

      patch orders_request_url(order_request), params: { submit_request: "1", order_request: { needed_by: Date.current } }
      assert_predicate order_request.reload, :submitted?

      order_request.update_columns(needed_by: Date.current - 2)
      get edit_orders_request_url(order_request)
      assert_select "input[name='order_request[needed_by]'][min=?]", (Date.current - 2).iso8601
      patch orders_request_url(order_request), params: { order_request: { needed_by: Date.current - 2, purpose: "Still editable" } }
      assert_redirected_to orders_request_url(order_request)
    end
  end

  test "the request page, its timeline and the list show the date and the ASAP badge" do
    with_orders(@world) do
      due = Date.current + 30
      order_request = submitted_request(@world)
      order_request.edit!({ asap: true, needed_by: due + 1 }, by: @world.requester)

      get orders_request_url(order_request)
      assert_select ".card-header .text-muted", /Due by #{I18n.l(due + 1, format: :long)}/
      assert_select ".card-header .badge.text-bg-danger", "ASAP"
      assert_select "#timeline li", "Marked ASAP"
      assert_select "#timeline li", "Due by: #{I18n.l(due, format: :long)} → #{I18n.l(due + 1, format: :long)}"
      order_request.edit!({ asap: false }, by: @world.requester)
      get orders_request_url(order_request)
      assert_select "#timeline li", "No longer ASAP"
      assert_select ".badge.text-bg-danger", count: 0

      submitted_request(@world, needed_by: nil, asap: true)
      draft_request(@world, needed_by: nil, title: "Unfinished")
      get orders_requests_url(mine: 1)
      assert_select ".list-group-item", text: /No due date\s+ASAP/, count: 1
      assert_select ".list-group-item", text: /Due by #{I18n.l(due + 1, format: :short)}/, count: 1
    end
  end

  test "My Orders, To approve and To buy show the date and the ASAP badge" do
    with_orders(@world) do
      submitted_request(@world, title: "Belts", asap: true, needed_by: Date.current + 9)
      approved_request(@world, title: "Old", needed_by: nil)
      approved_request(@world, title: "Motors", asap: true, needed_by: Date.current + 8)
      due = ->(days) { I18n.l(Date.current + days, format: :short) }

      get root_url
      assert_select ".list-group-item", text: /Belts\s+ASAP\s+Due by #{due.call(9)}/
      assert_select ".list-group-item", text: /Old\s+No due date/

      sign_in @world.mentor.user
      get root_url
      assert_select ".list-group-item", text: /Due by #{due.call(9)}\s+ASAP/
      get orders_approvals_url
      assert_select ".list-group-item small", text: /Due by #{due.call(9)}\s+ASAP/
      assert_select ".badge", text: "ASAP", count: 1

      sign_in @world.buyer.user
      get root_url
      assert_select ".list-group-item", text: /2 items to buy\s+ASAP\s+Earliest due by #{due.call(8)}/
      get to_buy_orders_purchases_url
      assert_select "th", "Due by"
      assert_select "tr.orders-to-buy-request a.fw-semibold" do |links|
        assert_equal %w[Motors Old], links.map(&:text)
      end
      assert_select "tr.orders-to-buy-request small", /Due by #{due.call(8)}\s+ASAP/
      assert_select "tr.orders-to-buy-request small", /No due date/
      assert_select "tr.orders-to-buy-line td", /\A\s*#{due.call(8)}\s+ASAP\s*\z/
      assert_select "tr.orders-to-buy-line td", /\A\s*No due date\s*\z/
    end
  end

  test "To approve puts an ASAP re-approval before an ordinary approval, as My Orders does" do
    with_orders(@world) do
      ordinary = submitted_request(@world, title: "Ordinary", needed_by: nil)
      again = approved_request(@world, title: "Again", asap: true, needed_by: Date.current + 1, lines: [ { description: "Kit", price: 100 } ])
      again.order_lines.first.change_quantity!(3, by: @world.buyer)
      sooner = submitted_request(@world, title: "Sooner", asap: true, needed_by: Date.current)
      sign_in @world.mentor.user

      get orders_approvals_url
      assert_equal %w[Sooner Again Ordinary], css_select(".list-group-item strong").map(&:text)
      Orders::Current.reset
      assert_equal [ sooner, again, ordinary ], Orders::WaitingOn.new(@world.mentor).todos.map(&:order_request)
    end
  end

  test "a refused date on a sent request gives back the team and funding source chosen with it" do
    with_orders(@world, orders_requesters_pick_funding: "true") do
      Membership.create!(person: @world.requester, team: @world.build)
      budget = FundingSource.create!(name: "Build budget", team: @world.build)
      order_request = submitted_request(@world)

      patch orders_request_url(order_request), params: { order_request: { needed_by: past, purpose: "Spares", team_id: @world.build.id, funding_source_id: budget.id } }
      assert_response :unprocessable_entity
      assert_select "select[name='order_request[team_id]'] option[selected][value=?]", @world.build.id
      assert_select "select[name='order_request[funding_source_id]'] option[selected][value=?]", budget.id
      assert_equal [ @world.robotics.id, nil ], order_request.reload.values_at(:team_id, :funding_source_id)

      order_request.update!(funding_source: FundingSource.create!(name: "Parts budget", team: @world.robotics))
      patch orders_request_url(order_request), params: { order_request: { needed_by: past, funding_source_id: "" } }
      assert_select "select[name='order_request[funding_source_id]'] option[selected]", count: 0
    end
  end

  test "a refused date doesn't show a posted team or funding source the form wouldn't offer" do
    with_orders(@world, orders_requesters_pick_funding: "true") do
      Membership.create!(person: @world.requester, team: @world.build)
      secret = FundingSource.create!(name: "Art grant", team: @world.art)
      order_request = submitted_request(@world)

      [ { team_id: @world.art.id }, { funding_source_id: secret.id }, { team_id: @world.art.id, funding_source_id: secret.id } ].each do |posted|
        patch orders_request_url(order_request), params: { order_request: { needed_by: past }.merge(posted) }
        assert_response :unprocessable_entity
        assert_no_match "Art grant", response.body
        assert_select "select[name='order_request[team_id]'] option[selected][value=?]", @world.robotics.id
      end
    end
  end

  test "in the reports a due date sorts as a date, and none as blank" do
    with_orders(@world) do
      submitted_request(@world, needed_by: Date.current + 3)
      submitted_request(@world, needed_by: nil)
      sign_in @world.admin.user

      get orders_report_url("open")
      assert_select "td[data-sort-value='#{(Date.current + 3).iso8601}']", I18n.l(Date.current + 3, format: :short)
      assert_select "td[data-sort-value='']", "No due date"
    end
  end

  test "Duplicate opens a draft with no date and no ASAP" do
    with_orders(@world) do
      order_request = submitted_request(@world, asap: true)
      post order_again_orders_request_url(order_request)
      follow_redirect!

      assert_select "input[name='order_request[needed_by]']:not([value])"
      assert_select "input[type=checkbox][name='order_request[asap]']:not([checked])"
    end
  end
end
