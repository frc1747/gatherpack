require "test_helper"

class PeopleHelperTest < ActionView::TestCase
  include FontAwesomeHelper

  NAME = "<img src=x onerror=alert(1)>"

  test "person_time_clock_as_badge escapes the period name" do
    period = TimeClockPeriod.create!(name: NAME, team: teams(:one), start_time: 1.day.ago, end_time: 1.day.from_now)

    html = person_time_clock_as_badge(people(:one), 3, period)

    assert_not html.include?(NAME), "person_time_clock_as_badge emits the period name unescaped: #{html}"
    assert_includes html, "&lt;img src=x onerror=alert(1)&gt;"
    assert_includes html, %(<i class="fa-fw fa-solid fa-hourglass-half"></i>)
  end

  test "person_time_clock_as_badge counts unallocated hours without a period" do
    assert_includes person_time_clock_as_badge(people(:one), 2), "2 unallocated hours"
  end

  test "an avatar that is a resizable image of an allowed type gets a variant" do
    attach_avatar(Rails.root.join("app/assets/images/default_profile.png").binread, "avatar.png")

    assert avatar_shown?(people(:one).avatar)
    assert_includes get_avatar_url_64(people(:one).avatar), "/representations/"
  end

  test "an avatar stored as a resizable type outside the allowed list shows the default picture" do
    attach_avatar("GIF89a\x01\x00\x01\x00\x00\x00\x00;".b, "avatar.gif")

    assert_equal "image/gif", people(:one).avatar.blob.content_type
    assert_not avatar_shown?(people(:one).avatar)
    assert_equal asset_path("default_profile.png"), get_avatar_url_64(people(:one).avatar)
  end

  test "an avatar whose type was never identified from its bytes shows the default picture" do
    svg = %(<svg xmlns="http://www.w3.org/2000/svg"/>)
    blob = ActiveStorage::Blob.create_before_direct_upload!(filename: "avatar.png", byte_size: svg.bytesize, checksum: Digest::MD5.base64digest(svg), content_type: "image/png")
    blob.upload_without_unfurling(StringIO.new(svg))
    ActiveStorage::Attachment.create!(record: people(:one), name: "avatar", blob: blob)
    people(:one).reload

    assert_not people(:one).avatar.blob.identified?
    assert_not avatar_shown?(people(:one).avatar)
    assert_equal asset_path("default_profile.png"), get_avatar_url_512(people(:one).avatar)
  end

  test "an avatar whose upload was just refused shows the default picture on the form shown again" do
    svg = %(   <svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"/>)
    blob = ActiveStorage::Blob.create_before_direct_upload!(filename: "avatar.png", byte_size: svg.bytesize, checksum: Digest::MD5.base64digest(svg), content_type: "image/png")
    blob.upload_without_unfurling(StringIO.new(svg))
    person = people(:one)

    assert_not person.update(avatar: blob.signed_id)
    assert_not avatar_shown?(person.avatar)
    assert_equal asset_path("default_profile.png"), get_avatar_url_512(person.avatar)
  end

  private

  # Stores the file as an avatar the way one saved before uploads were
  # checked would be, without the model's validation.
  def attach_avatar(bytes, filename)
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(bytes), filename: filename)
    ActiveStorage::Attachment.create!(record: people(:one), name: "avatar", blob: blob)
    people(:one).reload
  end
end
