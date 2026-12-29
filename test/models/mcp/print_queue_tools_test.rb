require "test_helper"
require_relative "../../support/mcp_print_queue_world"

# The 3D print queue connector: which tools it adds, and the gates every tool has.
class Mcp::PrintQueueToolsTest < ActionDispatch::IntegrationTest
  include McpPrintQueueWorld

  READS = %w[list_print_requests get_print_request prints_waiting_on_me list_printers].freeze
  WRITES = %w[create_print_request take_print_request update_print comment_on_print_request].freeze

  # Valid arguments for each tool, so only the gate under test can refuse the call.
  def arguments_for(name)
    @print_request ||= open_print_request(@world)
    @print ||= print_at(@world, :taken)
    {
      "get_print_request" => { print_request_id: @print_request.neat_id },
      "create_print_request" => { parts: [ { name: "Clip" } ] },
      "take_print_request" => { print_request_id: @print_request.neat_id, expected_on: Date.current.iso8601 },
      "update_print" => { print_id: @print.neat_id, action: "start" },
      "comment_on_print_request" => { print_request_id: @print_request.neat_id, comment: "Thanks" }
    }.fetch(name, {})
  end

  def names(tools)
    tools.map(&:tool_name)
  end

  test "registers four reads and four writes, each gated on the feature" do
    tools = Mcp.tools.select { |tool| tool.features == [ :print_queue ] }
    assert_equal (READS + WRITES).sort, names(tools).sort
    assert_equal WRITES.sort, names(tools.select(&:write?)).sort
  end

  test "the tools are listed while the feature is on, and gone while it's off" do
    ctx = mcp_context(@world.admin.user, scopes: "mcp_write")
    with_settings(mcp_write_enabled: "true") do
      assert_empty (READS + WRITES) - names(Mcp.available_tools(ctx))
      with_feature(:print_queue, false) { assert_empty (READS + WRITES) & names(Mcp.available_tools(ctx)) }
    end
    (READS + WRITES).each do |name|
      arguments = arguments_for(name)
      with_feature(:print_queue, false) { assert_equal "Feature off", call_as(@world.printer_a, name, **arguments).error, name }
    end
  end

  test "a token without the scope can't call them, and lists none of them" do
    (READS + WRITES).each do |name|
      result = call_as(@world.printer_a, name, scopes: "", **arguments_for(name))
      assert_equal [ "Not allowed", :denied ], [ result.error, result.outcome ], name
    end
    assert_empty (READS + WRITES) & names(Mcp.available_tools(mcp_context(@world.printer_a.user, scopes: "")))
  end

  test "a read-only token, or changes turned off, refuses every write and changes nothing" do
    WRITES.each { |name| arguments_for(name) }
    assert_no_difference([ "PrintRequest.count", "PrintJob.count", "PrintRequestEvent.count" ]) do
      WRITES.each do |name|
        assert_equal "Not allowed", call_as(@world.printer_a, name, scopes: "mcp_read", **arguments_for(name)).error, name
        assert_equal "Writes disabled", call_as(@world.printer_a, name, writes_enabled: false, **arguments_for(name)).error, name
      end
    end
    assert_predicate @print.reload, :taken?
  end

  test "over HTTP a token reaches the tools with its own person's view" do
    print_request = open_print_request(@world)
    call = ->(person) do
      PrintQueue::Current.reset
      mcp_post(mcp_token(person.user), "tools/call", { name: "get_print_request", arguments: { print_request_id: print_request.neat_id } })["result"]
    end
    assert_equal print_request.neat_id, call.call(@world.teammate).dig("structuredContent", "id")
    assert_equal true, call.call(@world.guardian)["isError"]
  end

  test "comments, notes and purposes stay out of the Rails log" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    arguments = { "comment" => "c", "reason" => "r", "purpose" => "p", "title" => "t",
      "parts" => [ { "note" => "n", "must_fit" => "m", "finishing" => "f", "name" => "Clip" } ] }
    [ { "params" => { "arguments" => arguments } }, { "mcp" => { "params" => { "arguments" => arguments } } } ].each do |params|
      logged = filter.filter(params)
      logged = (logged["mcp"] || logged)["params"]["arguments"]
      assert_equal [ "[FILTERED]" ] * 3 + [ "t" ], logged.values_at("comment", "reason", "purpose", "title")
      assert_equal [ "[FILTERED]" ] * 3 + [ "Clip" ], logged["parts"].first.values_at("note", "must_fit", "finishing", "name")
    end
  end
end
