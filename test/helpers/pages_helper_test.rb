require "test_helper"
require_relative "../support/settings_test_helper"

class PagesHelperTest < ActionView::TestCase
  include SettingsTestHelper
  # md and h, which views have
  include ApplicationHelper
  include ERB::Util

  TAGS = %(<%= "<b>x</b>" %>)

  test "the setting is a boolean in the pages group, off by default" do
    setting = Settings.get(:pages_escape_output)

    assert_equal :boolean, setting.setting_type
    assert_equal "false", setting.default_value
    assert_equal "Pages", setting.group
    assert_equal "Escape text output in Pages", setting.name
    assert_equal "Text printed with <%= %> is shown as text, not HTML. Turn on after checking your Pages still look right.", setting.description
  end

  test "with the setting off, printed text renders as HTML" do
    assert_equal "<b>x</b>", render_page(TAGS, escape: false)
  end

  test "with the setting on, printed text is shown as text" do
    assert_equal "&lt;b&gt;x&lt;/b&gt;", render_page(TAGS)
  end

  test "with the setting on, raw and html_safe strings render as HTML" do
    assert_equal "<b>x</b>", render_page(%(<%= raw "<b>x</b>" %>))
    assert_equal "<b>x</b>", render_page(%(<%= "<b>x</b>".html_safe %>))
    assert_equal "<b>x</b>", render_page(%(<%== "<b>x</b>" %>))
  end

  test "with the setting on, helper output renders as HTML" do
    assert_equal %(<a href="/x">a</a>), render_page(%(<%= link_to "a", "/x" %>))
    assert_equal "<b>y</b>", render_page(%(<%= content_tag :b, "y" %>))
    assert_equal "<p><strong>y</strong></p>", render_page(%(<%= md "**y**" %>)).strip
  end

  test "with the setting on, helpers escape the text they're given" do
    assert_equal "<b>&lt;i&gt;</b>", render_page(%(<%= content_tag :b, "<i>" %>))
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

    html = render_page(content)

    assert_includes html, "<b>yes</b>"
    assert_not_includes html, "<b>no</b>"
    assert_includes html, "<li>&lt;i&gt;</li>"
  end

  test "with the setting on, h doesn't double-escape" do
    assert_equal "&lt;b&gt;x&lt;/b&gt;", render_page(%(<%= h("<b>x</b>") %>))
  end

  test "with the setting on, a helper can take a block" do
    assert_equal %(<div><span>&lt;i&gt;</span></div>), render_page(%(<%= content_tag :div do %><span><%= "<i>" %></span><% end %>))
  end

  test "a page can use the page local with the setting on or off" do
    [ true, false ].each do |escape|
      assert_equal "Roster", render_page("<%= page.title %>", escape: escape)
    end
  end

  test "text outside the tags renders the same with the setting on or off" do
    content = %(It's a \\ "path" <%% a %> 100%)

    [ true, false ].each do |escape|
      assert_equal %(It's a \\ "path" <% a %> 100%), render_page(content, escape: escape)
    end
  end

  test "with the setting on, lines holding only code or a comment are trimmed, as in views" do
    content = "<%# note %>\r\n<% # another %>\r\n<% name = page.title # the title %>\r\n<b><%= name %></b>"

    assert_equal "<b>Roster</b>", render_page(content)
  end

  test "the result is html_safe, and the view's own output is left alone" do
    [ true, false ].each do |escape|
      before = output_buffer.to_s.dup
      html = render_page(%(a<% concat "b" if false %>c), escape: escape)

      assert html.html_safe?
      assert_equal "ac", html
      assert_equal before, output_buffer.to_s
    end
  end

  test "a syntax error is reported in place of the page" do
    [ true, false ].each do |escape|
      assert_includes render_page("<% if %>", escape: escape), "Syntax error in page content"
    end
  end

  test "with the setting on, a syntax error doesn't show where the server's code is" do
    html = render_page("<% if %>")

    assert_includes html, "(erb):1:"
    assert_not_includes html, "pages_helper.rb"
    assert_not_includes html, Rails.root.to_s
  end

  test "an error in a page leaves the view's output in place" do
    buffer = output_buffer

    assert_raises(ZeroDivisionError) { render_page("<% 1 / 0 %>") }
    assert_same buffer, output_buffer
  end

  private

  def render_page(content, escape: true)
    page = Page.new(title: "Roster", content: content, dynamic: true)
    with_settings(pages_escape_output: escape.to_s) { format_page_content(page) }
  end
end
