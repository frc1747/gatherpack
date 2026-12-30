require_relative "mcp_world"
require_relative "mcp_scope_assertions"
require_relative "print_queue_world"

# The 3D print queue world (print_queue_world.rb) for its MCP tools, with McpWorld's tool
# helpers. Each test gets MCP and the print queue turned on, with the world's teams.
#
#   call_as(@world.printer_a, "take_print_request", print_request_id: ...)   # => Mcp::Tool::Result
module McpPrintQueueWorld
  VIEWERS = %i[admin club_manager requester follower teammate builder printer_a printer_b print_manager resin_printer guardian].freeze

  def self.included(base)
    base.include McpWorld
    base.include McpScopeAssertions
    base.include PrintQueueWorld
    base.setup do
      host! "localhost" if respond_to?(:host!)
      @world = build_print_queue_world
      @restore_print_queue = apply_settings(print_queue_settings(@world))
      PrintQueue::Current.reset
    end
    base.teardown do
      @restore_print_queue&.call
      PrintQueue::Current.reset
    end
  end

  def viewer(name)
    @world.public_send(name)
  end

  def call_as(person, name, **arguments)
    PrintQueue::Current.reset
    call_tool(name, user: person.user, **arguments)
  end

  # The call's result, once it has succeeded.
  def value_as(person, name, **arguments)
    result = call_as(person, name, **arguments)
    assert_nil result.error, "#{name} as #{person.identifier_name}"
    result.value
  end

  def ids_of(value)
    value["items"].map { |item| item["id"] }
  end
end
