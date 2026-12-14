require "test_helper"
require_relative "../support/settings_test_helper"

class PhoneClockInCodeTest < ActiveSupport::TestCase
  include SettingsTestHelper

  setup do
    @person = Person.create!(first_name: "Pat", last_name: "Phone")
  end

  test "a code works once, for the person it was issued to" do
    code = PhoneClockInCode.issue!(@person)

    assert_match PhoneClockInCode::FORMAT, code
    assert_equal @person, PhoneClockInCode.redeem(code)
    assert_nil PhoneClockInCode.redeem(code)
  end

  test "a code stops working when its minute is up" do
    code = PhoneClockInCode.issue!(@person)

    travel PhoneClockInCode::LIFETIME + 1.second do
      assert_nil PhoneClockInCode.redeem(code)
    end
  end

  test "the code before the latest still works while it lasts, so a scan during the change isn't lost" do
    code = PhoneClockInCode.issue!(@person)

    travel PhoneClockInCode::REFRESH_EVERY do
      PhoneClockInCode.issue!(@person)
      assert_equal @person, PhoneClockInCode.redeem(code)
    end
  end

  test "issuing a code clears the person's expired ones" do
    PhoneClockInCode.issue!(@person)

    travel PhoneClockInCode::LIFETIME + 1.second do
      PhoneClockInCode.issue!(@person)
      assert_equal 1, PhoneClockInCode.where(person: @person).count
    end
  end

  test "a code counts as scanned once the kiosk has used it up, for its own person only" do
    record = PhoneClockInCode.issue_record!(@person)
    other = Person.create!(first_name: "Olly", last_name: "Other")
    others = PhoneClockInCode.issue_record!(other)

    refute PhoneClockInCode.scanned?(@person, [ record.id ])
    refute PhoneClockInCode.scanned?(@person, [])
    PhoneClockInCode.redeem(others.code)
    refute PhoneClockInCode.scanned?(@person, [ record.id ])

    PhoneClockInCode.redeem(record.code)
    assert PhoneClockInCode.scanned?(@person, [ record.id ])
  end

  test "scanning the code before the latest counts as scanned" do
    earlier = PhoneClockInCode.issue_record!(@person)
    latest = PhoneClockInCode.issue_record!(@person)

    PhoneClockInCode.redeem(earlier.code)
    assert PhoneClockInCode.scanned?(@person, [ latest.id, earlier.id ])
    refute PhoneClockInCode.scanned?(@person, [ latest.id ])
  end

  test "only a digest of the code is stored" do
    code = PhoneClockInCode.issue!(@person)

    refute_includes PhoneClockInCode.sole.attributes.values.map(&:to_s).join(" "), code
  end

  test "a code typed with Caps Lock on still works" do
    assert_equal @person, PhoneClockInCode.redeem(PhoneClockInCode.issue!(@person).swapcase)
  end

  test "card values aren't taken for phone codes" do
    [ "174712345678", "5700ABCDEF12", "GPC", "GPC12345678", "", nil ].each do |value|
      refute PhoneClockInCode.code?(value), "#{value.inspect} was taken for a phone code"
    end
  end

  test "offered to someone with a period to clock in to or an open punch, while on" do
    refute PhoneClockInCode.offered_to?(@person)

    with_settings(feature_phone_clock_in: "true") do
      refute PhoneClockInCode.offered_to?(@person)

      team = Team.create!(name: "Robotics", team_type: team_types(:one))
      Membership.create!(person: @person, team: team)
      TimeClockPeriod.create!(name: "Build", team: team, start_time: Date.yesterday, end_time: Date.tomorrow, permission: :added_by_user)
      assert PhoneClockInCode.offered_to?(Person.find(@person.id))
    end
  end
end
