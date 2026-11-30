require "test_helper"

class ApplicationRecordNeatIdTest < ActiveSupport::TestCase
  setup do
    @team = Team.create!(name: "Robotics", team_type: team_types(:one))
    @person = Person.create!(first_name: "Sam", last_name: "Student")
  end

  test "an id from no known model is not found: the record is invalid" do
    token = Token.new(value: "424240", tokenable_nid: "bogus_x")

    assert_nil token.tokenable
    assert_not token.valid?
    assert_includes token.errors[:tokenable_nid], "doesn't match any record"
  end

  test "an id of a known model that matches no record is not found" do
    token = Token.new(value: "424240", tokenable_nid: "per_doesnotexist")

    assert_not token.valid?
    assert_includes token.errors[:tokenable_nid], "doesn't match any record"
  end

  test "a good id given after a bad one clears the error" do
    token = Token.new(value: "424240", tokenable_nid: "bogus_x")
    token.tokenable_nid = @person.neat_id.to_s

    assert_equal @person, token.tokenable
    assert token.valid?, token.errors.full_messages.to_sentence
  end

  test "reloading a record forgets an id that matched nothing" do
    token = Token.create!(value: "424240", tokenable: @person)
    token.tokenable_nid = "bogus_x"
    assert_not token.valid?

    token.reload

    assert token.valid?, token.errors.full_messages.to_sentence
  end

  test "a list of ids with one from no known model is not found" do
    @person.teams_nids = [ @team.neat_id.to_s, "bogus_x" ]

    assert_not @person.valid?
    assert_includes @person.errors[:teams_nids], "doesn't match any record"
    assert_empty @person.reload.teams
  end

  test "a list of good ids is assigned" do
    @person.teams_nids = [ @team.neat_id.to_s ]

    assert_equal [ @team ], @person.teams.to_a
  end
end
