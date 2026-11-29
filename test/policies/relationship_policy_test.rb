require "test_helper"

class RelationshipPolicyTest < ActiveSupport::TestCase
  setup do
    guardians_team = Team.create!(name: "Guardians", team_type: team_types(:one))
    childrens_team = Team.create!(name: "Children", team_type: team_types(:one))

    @admin = create_person("Ada", admin: true)
    @guardian = create_person("Gail")
    @child = create_person("Cal")
    @guardian_manager = create_person("Gus")
    @child_manager = create_person("Cora")
    Membership.create!(person: @guardian, team: guardians_team)
    Membership.create!(person: @child, team: childrens_team)
    Membership.create!(person: @guardian_manager, team: guardians_team, manager: true)
    Membership.create!(person: @child_manager, team: childrens_team, manager: true)
  end

  test "an admin can remove and reverse a minor guardianship" do
    assert_removable @admin, relationship(:minor)
  end

  test "a manager of the child can remove and reverse a minor guardianship" do
    assert_removable @child_manager, relationship(:minor)
  end

  test "a manager of only the guardian can't remove or reverse a minor guardianship" do
    assert_not_removable @guardian_manager, relationship(:minor)
  end

  test "neither side of a minor guardianship can remove or reverse it" do
    link = relationship(:minor)

    assert_not_removable @guardian, link
    assert_not_removable @child, link
  end

  test "a guardian who manages their own team can't remove or reverse a minor guardianship" do
    @guardian.memberships.first.update!(manager: true)

    assert_not_removable @guardian, relationship(:minor)
  end

  test "either side of a consented guardianship, or a manager of either, can remove and reverse it" do
    link = relationship(:consented)

    [ @admin, @guardian, @child, @guardian_manager, @child_manager ].each do |person|
      assert_removable person, link
    end
  end

  test "only the people in a relationship without guardianship, or an admin, can remove and reverse it" do
    link = relationship(:none)

    [ @admin, @guardian, @child ].each { |person| assert_removable person, link }
    [ @guardian_manager, @child_manager ].each { |person| assert_not_removable person, link }
  end

  private

  def relationship(guardianship)
    type = RelationshipType.create!(parent_label: "Parent", child_label: "Child", permission: :added_by_admin, guardianship: guardianship)
    Relationship.create!(parent: @guardian, child: @child, relationship_type: type, created_by: @admin)
  end

  def create_person(name, admin: false)
    user = User.create!(email: "#{name.downcase}@example.com", password: "Password1!", admin: admin)
    Person.create!(user: user, first_name: name, last_name: "Example", display_name: "#{name} Example")
  end

  def assert_removable(person, link)
    policy = RelationshipPolicy.new(person.user, link)

    assert policy.destroy?, "#{person.first_name} should be able to remove it"
    assert policy.reverse?, "#{person.first_name} should be able to reverse it"
  end

  def assert_not_removable(person, link)
    policy = RelationshipPolicy.new(person.user, link)

    assert_not policy.destroy?, "#{person.first_name} shouldn't be able to remove it"
    assert_not policy.reverse?, "#{person.first_name} shouldn't be able to reverse it"
  end
end
