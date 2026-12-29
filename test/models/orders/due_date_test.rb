require "test_helper"
require "support/orders_world"
require "support/order_notices_helper"
require Rails.root.join("db/migrate/20261229100000_add_asap_to_order_requests")

# Due by and ASAP: a request needs a due date that hasn't passed to be sent;
# ASAP is a flag beside it, never instead of it.
class Orders::DueDateTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include OrdersWorld
  include OrderNoticesHelper

  setup do
    travel_to Time.zone.parse("2026-11-16 09:00")
    @world = build_orders_world
  end

  def refusal(&block)
    assert_raises(Orders::Refused, &block).message
  end

  def invalid(&block)
    assert_raises(ActiveRecord::RecordInvalid, &block).record.errors.full_messages
  end

  def notices_on(&block)
    with_orders(@world, orders_notices: "each", &block)
  end

  test "a draft saves without a due date, but isn't sent until it has one, ASAP or not" do
    with_orders(@world) do
      draft = draft_request(@world, needed_by: nil, asap: true)

      assert_equal "Choose a due date.", refusal { draft.submit!(by: @world.requester) }
      assert_predicate draft.reload, :draft?

      draft.edit!({ needed_by: Date.current }, by: @world.requester)
      draft.submit!(by: @world.requester)
      assert_predicate draft.reload, :submitted?
      assert_predicate draft, :asap?
    end
  end

  test "a new or changed date in the past is refused, on a draft and once sent" do
    with_orders(@world) do
      assert_equal [ "Choose today or later." ], invalid { draft_request(@world, needed_by: Date.current - 1) }

      [ draft_request(@world), submitted_request(@world), approved_request(@world) ].each do |order_request|
        assert_equal [ "Choose today or later." ], invalid { order_request.edit!({ needed_by: Date.current - 1 }, by: @world.requester) }
        assert_equal Date.current + 30, order_request.reload.needed_by
      end
    end
  end

  test "sending, or sending again, with a date that has passed is refused" do
    with_orders(@world) do
      draft = draft_request(@world, needed_by: Date.current + 1)
      sent_back = submitted_request(@world, needed_by: Date.current + 1)
      sent_back.decide!(:changes_requested, by: @world.mentor, comment: "Which size?")
      travel_to 2.days.from_now

      assert_equal "Choose today or later.", refusal { draft.submit!(by: @world.requester) }
      assert_equal "Choose today or later.", refusal { sent_back.resubmit!(by: @world.requester) }
      assert_predicate sent_back.reload, :changes_requested?

      sent_back.edit!({ needed_by: Date.current }, by: @world.requester)
      sent_back.resubmit!(by: @world.requester)
      assert_predicate sent_back.reload, :submitted?
    end
  end

  test "once a request is sent its date can't be cleared; a draft's can" do
    with_orders(@world) do
      draft = draft_request(@world)
      draft.edit!({ needed_by: nil }, by: @world.requester)
      assert_nil draft.reload.needed_by

      order_request = submitted_request(@world)
      assert_equal [ "Choose a due date." ], invalid { order_request.edit!({ needed_by: nil }, by: @world.requester) }
      assert_not_nil order_request.reload.needed_by
    end
  end

  test "a request whose date has passed can still have anything else changed" do
    with_orders(@world) do
      order_request = submitted_request(@world, needed_by: Date.current - 3)

      order_request.edit!({ purpose: "Spares", needed_by: Date.current - 3, asap: true }, by: @world.requester)
      assert_equal "Spares", order_request.reload.purpose
      assert_predicate order_request, :asap?
    end
  end

  test "a request sent without a date goes through every step, and needs one only to be sent again" do
    notices_on do
      order_request = submitted_request(@world, needed_by: nil)
      order_request.edit!({ purpose: "Spares", needed_by: nil }, by: @world.requester)
      order_request.edit_line!(order_request.order_lines.first, { quantity: 2 }, by: @world.requester)
      order_request.decide!(:changes_requested, by: @world.mentor, comment: "Which size?")
      assert_equal "Choose a due date.", refusal { order_request.resubmit!(by: @world.requester) }
      order_request.reload.edit!({ needed_by: Date.current + 5 }, by: @world.requester)
      order_request.resubmit!(by: @world.requester)
      assert_predicate order_request.reload, :submitted?

      other = submitted_request(@world, needed_by: nil)
      other.decide!(:approved, by: @world.mentor)
      assert_equal [ other ], Orders::ToBuy.new(@world.buyer).lines.map(&:order_request)
      buy(@world, other.order_lines.to_a)
      other.reload.mark_all_received!(by: @world.requester)
      assert_predicate other.reload, :received?
      other.close!(by: @world.requester)
      assert_nil other.reload.needed_by
    end
  end

  test "Duplicate and a feature's draft start with no date and no ASAP" do
    with_orders(@world) do
      copy = submitted_request(@world, asap: true).order_again(by: @world.requester)
      assert_nil copy.needed_by
      assert_not_predicate copy, :asap?

      reorder = OrderRequest.draft_for(person: @world.requester, team: @world.robotics, lines: [ { description: "Belts" } ])
      assert_predicate reorder, :draft?
      assert_nil reorder.needed_by
    end
  end

  test "the form refuses a bad date unless it's asked to keep the draft" do
    with_orders(@world) do
      params = { "purpose" => "Spares", "needed_by" => (Date.current - 1).iso8601, "lines" => { "0" => { "description" => "Gear" } } }
      form = ->(**options) { Orders::RequestForm.new(OrderRequest.new(requested_by: @world.requester, team: @world.robotics), by: @world.requester, params: params, **options) }

      strict = form.call
      assert_not strict.save
      assert_equal [ "Choose today or later." ], strict.errors

      kept = form.call(keep_draft: true)
      assert kept.save
      assert_equal "Choose today or later.", kept.due_error
      assert_equal "Spares", kept.order_request.purpose
      assert_nil kept.order_request.needed_by

      params["needed_by"] = "soon"
      unreadable = form.call
      assert_not unreadable.save
      assert_equal [ "Choose a due date." ], unreadable.errors
    end
  end

  test "to-dos and To approve put ASAP first, then the soonest date, with none last" do
    with_orders(@world) do
      none = submitted_request(@world, needed_by: nil)
      soon = submitted_request(@world, needed_by: Date.current + 1)
      asap_none = submitted_request(@world, needed_by: nil, asap: true)
      asap_later = submitted_request(@world, needed_by: Date.current + 9, asap: true)

      waiting = Orders::WaitingOn.new(@world.mentor)
      assert_equal [ asap_later, asap_none, soon, none ], waiting.to_approve
      assert_equal [ asap_later, asap_none, soon, none ], waiting.todos.map(&:order_request)
      assert_equal [ true, true, false, false ], waiting.todos.map(&:asap)
    end
  end

  test "the buyer's row says when anything on it is ASAP, and so does the requester's receive row" do
    with_orders(@world) do
      approved_request(@world, needed_by: Date.current + 2)
      assert_equal false, Orders::WaitingOn.new(@world.buyer).todos.sole.asap
      assert_equal false, Orders::WaitingOn.new(@world.teammate).asap_to_buy?

      order_request = approved_request(@world, asap: true)
      row = Orders::WaitingOn.new(@world.buyer).todos.sole
      assert row.asap
      assert_equal Date.current + 2, row.needed_by

      buy(@world, order_request.order_lines.to_a)
      assert Orders::WaitingOn.new(@world.requester).todos.find { |todo| todo.kind == :receive }.asap
    end
  end

  test "To buy puts ASAP items and their stores first, after Vendor not chosen" do
    with_orders(@world) do
      store = ->(name, days, asap: false) do
        approved_request(@world, needed_by: Date.current + days, asap: asap, lines: [ { description: "#{name} #{days}", other_vendor_name: name, price: 1 } ])
      end
      store.call("Alpha", 1)
      store.call("Beta", 5)
      store.call("Beta", 20, asap: true)
      approved_request(@world, needed_by: nil, lines: [ { description: "Unsure" } ])

      groups = Orders::ToBuy.new(@world.buyer).groups
      assert_equal [ "Vendor not chosen", "Beta", "Alpha" ], groups.map(&:name)
      assert_equal [ "Beta 20", "Beta 5" ], groups.second.lines.map(&:description)
    end
  end

  test "ASAP is a flag of its own for approvers, beside the date's" do
    with_orders(@world) do
      order_request = submitted_request(@world, needed_by: Date.new(2026, 11, 10), asap: true)
      flags = Orders::ApprovalFlags.new(order_request).request_flags.index_by(&:key)

      assert_equal "ASAP", flags[:asap].text
      assert_equal "Due Nov 10, which has passed", flags[:past].text
      order_request.update_columns(asap: false, needed_by: Date.current + 2)
      assert_equal [ "Due Nov 18" ], Orders::ApprovalFlags.new(order_request).request_flags.select { |flag| flag.key.in?(%i[soon asap]) }.map(&:text)
    end
  end

  test "notices, reminders and the summary say when it's due and that it's ASAP" do
    notices_on do
      order_request = submitted_request(@world, title: "Belts", needed_by: Date.current + 2, asap: true)
      assert_match "#{@world.robotics.name}, ASAP, due by Wed Nov 18. It's waiting", email_to(@world.mentor)

      clear_enqueued_jobs
      Orders::Reminders.needed_soon
      assert_match "Belts is ASAP, due by Wed Nov 18, and nothing is ordered yet", email_to(@world.mentor)

      clear_enqueued_jobs
      order_request.decide!(:approved, by: @world.mentor)
      assert_match "ready to buy, ASAP, due by Wed Nov 18.", email_to(@world.buyer)
      assert_match "Belts</a>, #{@world.robotics.name}, ASAP, due by Wed Nov 18", Orders::Digest.new(@world.buyer, since: 1.day.ago).body

      clear_enqueued_jobs
      submitted_request(@world, title: "Old").update_columns(needed_by: nil)
      assert_match(/Old<\/a>, .*, no due date, asked by/, Orders::Digest.new(@world.mentor, since: 1.day.ago).body)
    end
  end

  test "the summary lists what's ready to buy ASAP first, then by due date" do
    with_orders(@world) do
      none = approved_request(@world, needed_by: nil)
      soon = approved_request(@world, needed_by: Date.current + 1)
      asap = approved_request(@world, needed_by: Date.current + 9, asap: true)

      assert_equal [ asap, soon, none ], Orders::Digest.new(@world.buyer, since: 1.day.ago).to_buy
    end
  end

  test "reports and their CSV have ASAP after the due date, and overdue items put ASAP first" do
    with_orders(@world) do
      approved_request(@world, title: "Late", needed_by: Date.current - 5)
      approved_request(@world, title: "Late and urgent", needed_by: Date.current - 2, asap: true)
      submitted_request(@world, title: "Old", needed_by: nil)
      reports = Orders::Reports.new(@world.admin)

      csv = CSV.parse(Orders::Reports.to_csv(reports.report("open")))
      headers = csv.find { |row| row.first == "Request" }
      assert_equal [ "Due by", "ASAP" ], headers[5, 2]
      assert_equal [ "2026-11-14", "Yes" ], csv.find { |row| row.first == "Late and urgent" }[5, 2]
      assert_equal [ "No due date", "No" ], csv.find { |row| row.first == "Old" }[5, 2]

      overdue = reports.report("overdue").tables.sole
      assert_equal [ "Item", "Request", "Team", "Due by", "ASAP", "Days late" ], overdue.headers.first(6)
      assert_equal [ "Late and urgent", "Late" ], overdue.rows.map(&:second)
    end
  end

  test "the migration adds ASAP as false to requests already there, and comes off again" do
    order_request = with_orders(@world) { submitted_request(@world, needed_by: nil) }
    migrate = ->(direction) { ActiveRecord::Migration.suppress_messages { AddAsapToOrderRequests.new.migrate(direction) } }

    migrate.call(:down)
    OrderRequest.reset_column_information
    assert_not_includes OrderRequest.column_names, "asap"
    migrate.call(:up)
    OrderRequest.reset_column_information
    assert_equal false, OrderRequest.find(order_request.id).asap
    column = OrderRequest.columns_hash["asap"]
    assert_equal [ false, "false" ], [ column.null, column.default ]
  ensure
    OrderRequest.reset_column_information
  end
end
