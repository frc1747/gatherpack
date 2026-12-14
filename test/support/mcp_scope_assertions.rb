# For tools that take a person's ID, or look people up some other way: someone
# the caller can't see must get the same answer as no one at all, so a tool can't
# be used to tell real people from made-up ones. Include after McpWorld.
#
#   assert_hidden_like_unknown("get_person", user: user(:beta_member), hidden: person(:ward))
#   assert_hidden_like_unknown("add_team_member", user: user(:alpha_manager), hidden: person(:beta_member),
#     team_id: @alpha.neat_id)
module McpScopeAssertions
  # A Person ID in the right format that names no one.
  def made_up_person_id
    Person.neat_id(SecureRandom.uuid)
  end

  # Runs the tool as user with argument (person_id by default) set to hidden's ID,
  # then to a made-up one, the other arguments the same. Asserts the first gives
  # error and the two answers are identical. Returns the hidden person's answer.
  #
  # With visible: (someone user can see), it runs once more with that person and
  # asserts the answer isn't "Not found", so the other arguments are ones user can
  # reach and the comparison really is about the person.
  def assert_hidden_like_unknown(tool, user:, hidden:, argument: :person_id, error: "Not found", visible: nil, **arguments)
    assert Person.exists?(hidden.id), "#{hidden.identifier_name} must exist for the comparison to mean anything"

    answer = assert_same_tool_answer(tool, user: user,
      hidden: arguments.merge(argument => hidden.neat_id), unknown: arguments.merge(argument => made_up_person_id))
    assert_equal error, answer[:error], "#{tool} as #{user.person.identifier_name} for #{hidden.identifier_name}"
    if visible
      assert_not_equal "Not found", call_tool(tool, user: user, **arguments, argument => visible.neat_id).error,
        "#{tool} as #{user.person.identifier_name}: the other arguments must be ones they can reach"
    end
    answer
  end

  # Runs the tool as user with each set of arguments and asserts the answers are
  # identical: the error, the whole response and the call log's outcome and
  # message. Returns the first answer.
  def assert_same_tool_answer(tool, user:, hidden:, unknown:)
    answers = [ hidden, unknown ].map do |arguments|
      result = call_tool(tool, user: user, **arguments)
      row = McpToolCall.order(:created_at).last
      { error: result.error, response: result.to_response.to_h.to_json, log: [ row.outcome, row.error_message ] }
    end

    assert_equal answers.first, answers.last, "#{tool} as #{user.person.identifier_name} tells #{hidden} from #{unknown}"
    answers.first
  end
end
