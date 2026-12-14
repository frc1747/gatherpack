require "test_helper"
require_relative "../support/settings_test_helper"

class WidgetsHelperTest < ActionView::TestCase
  include SettingsTestHelper
  # h, which views have
  include ERB::Util

  TAGS = %(<%= "<b>x</b>" %>)

  test "with the setting on, printed text is shown as text" do
    assert_equal "&lt;b&gt;x&lt;/b&gt;", render_widget(TAGS)
  end

  test "with the setting off, printed text renders as HTML" do
    assert_equal "<b>x</b>", render_widget(TAGS, escape: false)
  end

  test "without the setting, printed text renders as HTML" do
    assert_equal "<b>x</b>", render_widget(TAGS, escape: nil)
  end

  test "with the setting on, raw and html_safe strings render as HTML" do
    assert_equal "<b>x</b>", render_widget(%(<%= raw "<b>x</b>" %>))
    assert_equal "<b>x</b>", render_widget(%(<%= "<b>x</b>".html_safe %>))
    assert_equal "<b>x</b>", render_widget(%(<%== "<b>x</b>" %>))
  end

  test "with the setting on, helper output renders as HTML" do
    assert_equal %(<a href="/x">a</a>), render_widget(%(<%= link_to "a", "/x" %>))
    assert_equal "<b>y</b>", render_widget(%(<%= content_tag :b, "y" %>))
  end

  test "with the setting on, helpers escape the text they're given" do
    assert_equal "<b>&lt;i&gt;</b>", render_widget(%(<%= content_tag :b, "<i>" %>))
  end

  test "with the setting on, a helper can take a block" do
    assert_equal %(<div><span>&lt;i&gt;</span></div>), render_widget(%(<%= content_tag :div do %><span><%= "<i>" %></span><% end %>))
  end

  test "with the setting on, if and each blocks render their HTML" do
    content = <<~ERB
      <% if true %>
        <b>yes</b>
      <% else %>
        <b>no</b>
      <% end %>
      <% [ "<i>" ].each do |name| %><li><%= name %></li><% end %>
    ERB

    html = render_widget(content)

    assert_includes html, "<b>yes</b>"
    assert_not_includes html, "<b>no</b>"
    assert_includes html, "<li>&lt;i&gt;</li>"
  end

  test "with the setting on, h doesn't double-escape" do
    assert_equal "&lt;b&gt;x&lt;/b&gt;", render_widget(%(<%= h("<b>x</b>") %>))
  end

  test "a widget can use the widget local whatever the setting" do
    [ true, false, nil ].each do |escape|
      assert_equal "Countdown", render_widget("<%= widget.title %>", escape: escape)
    end
  end

  test "text outside the tags renders the same whatever the setting" do
    content = %(It's a \\ "path" <%% a %> 100%)

    [ true, false, nil ].each do |escape|
      assert_equal %(It's a \\ "path" <% a %> 100%), render_widget(content, escape: escape)
    end
  end

  test "a widget that renders nothing is still hidden" do
    [ true, false, nil ].each do |escape|
      content = "<% if false %>\n  <b>x</b>\n<% end %>\n<%= nil %>"
      html = render_widget(content, escape: escape)

      assert widget_blank?(Widget.new(content: content, dynamic: true), html)
    end
  end

  test "the result is html_safe, and the view's own output is left alone" do
    [ true, false, nil ].each do |escape|
      before = output_buffer.to_s.dup
      html = render_widget(%(a<% concat "b" if false %>c), escape: escape)

      assert html.html_safe?
      assert_equal "ac", html
      assert_equal before, output_buffer.to_s
    end
  end

  test "an error shows the notice and leaves the view's output in place" do
    [ true, false, nil ].each do |escape|
      [ "<% 1 / 0 %>", "<% if %>" ].each do |content|
        buffer = output_buffer

        assert_includes render_widget(content, escape: escape), "This widget couldn&#39;t be shown."
        assert_same buffer, output_buffer
      end
    end
  end

  test "a syntax error shown to admins names the widget's ERB, not a server file" do
    @current_user = User.new(admin: true)

    [ true, false, nil ].each do |escape|
      html = render_widget("<% if %>", escape: escape)

      assert_includes html, "(erb):1"
      assert_not_includes html, Rails.root.to_s
    end
  end

  private

  attr_reader :current_user

  # escape is the Pages setting's value; nil renders without it registered.
  def render_widget(content, escape: true)
    widget = Widget.new(id: SecureRandom.uuid, title: "Countdown", content: content, dynamic: true)
    with_escape_setting(escape) { render_widget_content(widget) }
  end

  # Another branch registers the setting, so register or remove it here, and put
  # back whatever the app had. Registering writes to a throwaway store.
  def with_escape_setting(value)
    registry = Settings.instance.settings
    original = registry.delete(:pages_escape_output)
    with_settings({}) do
      next yield if value.nil?

      Settings.instance.send(:add_setting, :pages_escape_output, :boolean, "Escape text output in Pages", "false", "Pages", "")
      with_settings(pages_escape_output: value.to_s) { yield }
    end
  ensure
    original ? registry[:pages_escape_output] = original : registry.delete(:pages_escape_output)
  end
end
