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

  test "a child who manages their own team can't remove or reverse their minor guardianship" do
    @child.memberships.sole.update!(manager: true)

    assert_not_removable @child, relationship(:minor)
  end

  test "an admin who is the child can remove and reverse their minor guardianship" do
    @child.user.update!(admin: true)

    assert_removable @child, relationship(:minor)
  end

  test "a manager can't remove or reverse a minor guardianship of a child who is an admin or architect" do
    link = relationship(:minor)

    [ :admin, :architect ].each do |flag|
      @child.user.update!(admin: false, architect: false)
      @child.user.update!(flag => true)

      assert_not_removable @child_manager, link
    end
  end

  test "a manager can't remove or reverse a minor guardianship of a child who manages a team outside their reach" do
    Membership.create!(person: @child, team: Team.create!(name: "Leadership", team_type: team_types(:one)), manager: true)

    assert_not_removable @child_manager, relationship(:minor)
  end

  test "managing a side of a consented guardianship doesn't count when that person is outside the manager's reach" do
    leadership = Team.create!(name: "Leadership", team_type: team_types(:one))
    Membership.create!(person: @guardian, team: leadership, manager: true)
    @child.user.update!(admin: true)
    link = relationship(:consented)

    [ @guardian_manager, @child_manager ].each { |person| assert_not_removable person, link }
  end

  test "a relationship with no child is refused" do
    type = RelationshipType.create!(parent_label: "Parent", child_label: "Child", permission: :added_by_admin, guardianship: :minor)
    link = Relationship.new(parent: @guardian, relationship_type: type)

    [ @guardian_manager, @child_manager ].each { |person| assert_not_removable person, link }
  end

  test "a user without a person can't remove or reverse a relationship" do
    user = User.create!(email: "nobody@example.com", password: "Password1!")

    [ :minor, :consented ].each do |guardianship|
      policy = RelationshipPolicy.new(user, relationship(guardianship))

      assert_not policy.destroy?
      assert_not policy.reverse?
    end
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
