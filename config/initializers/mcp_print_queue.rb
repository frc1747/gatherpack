# MCP connector: the 3D print queue. See config/initializers/mcp.rb. Registers only when the
# print queue exists in this build; each tool also requires it to be on. Runs after mcp.rb,
# which resets the registry, but before print_queue.rb, which registers the feature, so it looks
# for the feature's code rather than Mcp.feature_registered?.
#
# Comments, what a request is for and a part's notes can say anything about members, so they
# stay out of the Rails log, on refused calls too. reason isn't an argument, but a client may
# send one, which is refused only after the log line. Matches both the params and the wrapper's
# copy; a request's parts keep their key path inside the list. mcp.rb already filters note. This
# covers MCP calls only: the pages' own params aren't filtered here.
Rails.application.config.filter_parameters += %w[comment reason purpose parts.note parts.must_fit parts.finishing]
  .map { |name| "params.arguments.#{name}" }

Rails.application.config.to_prepare do
  next unless defined?(PrintRequest)

  # Reads
  Mcp.register_tool(Mcp::Tools::ListPrintRequests)
  Mcp.register_tool(Mcp::Tools::GetPrintRequest)
  Mcp.register_tool(Mcp::Tools::PrintsWaitingOnMe)
  Mcp.register_tool(Mcp::Tools::ListPrinters)

  # Writes
  Mcp.register_tool(Mcp::Tools::CreatePrintRequest)
  Mcp.register_tool(Mcp::Tools::TakePrintRequest)
  Mcp.register_tool(Mcp::Tools::UpdatePrint)
  Mcp.register_tool(Mcp::Tools::CommentOnPrintRequest)
end
