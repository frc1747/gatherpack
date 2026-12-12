require "test_helper"

class MembershipApplicationTest < ActiveSupport::TestCase
  setup do
    @team = teams(:one)
    @team.update!(join_permission: :requires_approval)
    @person = Person.create!(first_name: "Carol", last_name: "Carter", display_name: "Carol Carter")
    @application = MembershipApplication.create!(team: @team, person: @person)
  end

  test "approving a pending application creates the membership" do
    @application.approve!

    assert @application.reload.approved?
    assert_not_nil @application.reviewed_at
    assert Membership.exists?(team: @team, person: @person)
  end

  test "denying a pending application creates no membership" do
    @application.deny!

    assert @application.reload.denied?
    assert_not_nil @application.reviewed_at
    assert_not Membership.exists?(team: @team, person: @person)
  end

  test "a denied application can't be approved" do
    @application.deny!

    assert_raises(MembershipApplication::AlreadyDecided) { @application.approve! }
    assert @application.reload.denied?
    assert_not Membership.exists?(team: @team, person: @person)
  end

  test "an application can't be approved twice" do
    @application.approve!

    assert_raises(MembershipApplication::AlreadyDecided) { @application.approve! }
    assert_equal 1, Membership.where(team: @team, person: @person).count
  end

  test "an approved application can't be denied" do
    @application.approve!
    reviewed_at = @application.reload.reviewed_at

    assert_raises(MembershipApplication::AlreadyDecided) { @application.deny! }
    assert @application.reload.approved?
    assert_equal reviewed_at, @application.reviewed_at
    assert Membership.exists?(team: @team, person: @person)
  end

  test "a copy loaded before the decision can't decide it again" do
    stale = MembershipApplication.find(@application.id)
    @application.deny!

    assert_raises(MembershipApplication::AlreadyDecided) { stale.approve! }
    assert @application.reload.denied?
    assert_not Membership.exists?(team: @team, person: @person)
  end

  test "changes made before the decision are saved with it" do
    @application.reviewer_notes = "Welcome"
    @application.approve!

    assert_equal "Welcome", @application.reload.reviewer_notes
  end
end

# Two decisions on one application at once, each on its own database
# connection. This needs committed data, so it doesn't run in a transaction
# and removes what it made afterwards.
class MembershipApplicationConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @team = Team.create!(name: "Race Team", team_type: team_types(:one), join_permission: :requires_approval)
    @person = Person.create!(first_name: "Racer", last_name: "Test", display_name: "Racer Test")
    @application = MembershipApplication.create!(team: @team, person: @person)
  end

  teardown do
    memberships = Membership.where(team_id: @team.id)
    made_ids = memberships.ids + [ @application.id, @person.id, @team.id ]
    memberships.delete_all
    MembershipApplication.where(id: @application.id).delete_all
    Person.where(id: @person.id).delete_all
    Team.where(id: @team.id).delete_all
    AuditLog.where(item_id: made_ids).delete_all
  end

  test "only one of two simultaneous approvals goes through" do
    results = race(:approve!, :approve!)

    assert_equal [ :already_decided, :decided ], results.sort
    assert_equal 1, Membership.where(team: @team, person: @person).count
    assert @application.reload.approved?
  end

  test "only one of a simultaneous approval and denial goes through" do
    results = race(:approve!, :deny!)

    assert_equal [ :already_decided, :decided ], results.sort
    assert_equal @application.reload.approved?, Membership.exists?(team: @team, person: @person)
  end

  private

  # Runs each decision in its own thread, with its own connection and its own
  # copy of the application, loaded before either decides.
  def race(*decisions)
    barrier = Concurrent::CyclicBarrier.new(decisions.size)
    threads = decisions.map do |decision|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          application = MembershipApplication.find(@application.id)
          barrier.wait
          application.public_send(decision)
          :decided
        rescue MembershipApplication::AlreadyDecided
          :already_decided
        end
      end
    end
    threads.map(&:value)
  end
end
