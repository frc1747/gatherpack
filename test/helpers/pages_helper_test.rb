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

  # With it off, <%= %> prints data as HTML, so a script tag in the output may
  # have come from a record rather than the page's author.
  test "with the setting off, scripts are left as written" do
    [
      [ "<script>a()</script>", "<script>a()</script>" ],
      [ %(<SCRIPT type="module">a()</SCRIPT>), %(<SCRIPT type="module">a()</SCRIPT>) ],
      [ %(<script src="/a.js"></script>), %(<script src="/a.js"></script>) ],
      [ "<script>a()</script>", %(<%= "<script>a()</script>" %>) ]
    ].each do |expected, content|
      html = render_page(content, escape: false, nonce: "abc123")

      assert_equal expected, html
      assert html.html_safe?
    end
  end

  test "with the setting on, a script tag printed as text is escaped, not given the nonce" do
    assert_equal "&lt;script&gt;a()&lt;/script&gt;", render_page(%(<%= "<script>a()</script>" %>), nonce: "abc123")
  end

  test "a bare script tag gets the request's nonce" do
    assert_script_nonce %(<script nonce="abc123">a()</script>), "<script>a()</script>"
  end

  test "a script tag keeps its case and attributes" do
    assert_script_nonce %(<SCRIPT nonce="abc123" type="module">a()</SCRIPT>), %(<SCRIPT type="module">a()</SCRIPT>)
    assert_script_nonce %(<script nonce="abc123" src="/a.js?nonce=1" data-nonce="x" defer></script>), %(<script src="/a.js?nonce=1" data-nonce="x" defer></script>)
    assert_script_nonce %(<script nonce="abc123"\n  data-if="a > b">a()</script>), %(<script\n  data-if="a > b">a()</script>)
  end

  test "each script tag gets the nonce, including one printed by the page's code" do
    content = %(<script>a()</script><%= raw "<script>b()</script>" %>)

    assert_script_nonce %(<script nonce="abc123">a()</script><script nonce="abc123">b()</script>), content
  end

  test "a script tag that has a nonce is left alone" do
    [
      %(<script nonce="mine">a()</script>),
      %(<script type="module" NONCE = 'mine'>a()</script>),
      %(<script data-if="a > b" nonce=mine>a()</script>),
      %(<%= javascript_tag "a()", nonce: "mine" %>)
    ].each do |content|
      html = render_page(content, nonce: "abc123")

      assert_includes html, "mine"
      assert_not_includes html, "abc123"
    end
  end

  test "text that only mentions script is left alone" do
    assert_script_nonce "<p>The script: script> &lt;script&gt;</p><script-card></script-card><scripts></scripts>",
      "<p>The script: script> &lt;script&gt;</p><script-card></script-card><scripts></scripts>"
  end

  test "a script tag written inside a script, comment, attribute or text box is left alone" do
    [
      [ %(<script nonce="abc123">w.write("<script>b()<\\/script><script src=x>")</script>), %(<script>w.write("<script>b()<\\/script><script src=x>")</script>) ],
      [ %(<!-- <script> --><script nonce="abc123">a()</script>), %(<!-- <script> --><script>a()</script>) ],
      [ %(<textarea><script>a()</script></textarea>), %(<textarea><script>a()</script></textarea>) ],
      [ %(<div data-html="<script>"></div><script nonce="abc123">a()</script>), %(<div data-html="<script>"></div><script>a()</script>) ]
    ].each do |expected, content|
      assert_script_nonce expected, content
    end
  end

  test "a tag left open at the end is left alone" do
    assert_script_nonce %(<script nonce="abc123">a()</script><p>b</p><script src="/c.js"), %(<script>a()</script><p>b</p><script src="/c.js")
    assert_script_nonce %(<p title="<script>"), %(<p title="<script>")
  end

  test "an attribute quote left open keeps the rest of the output inside the tag" do
    assert_script_nonce %(<p title="foo ><script>a()</script>), %(<p title="foo ><script>a()</script>)
    assert_script_nonce %(<script nonce="abc123">a()</script><p title='x><script>b()</script>), %(<script>a()</script><p title='x><script>b()</script>)
  end

  # A browser reads "<!--" in a script as the start of an escaped section, and a
  # "<script" inside that as one more level, which its "</script" closes.
  test "a script's end is found as a browser finds it" do
    [
      [ %{<script nonce="abc123">const s = "<!-- <script>x</script> <script>y</script> -->";</script><script nonce="abc123">b()</script>},
        %{<script>const s = "<!-- <script>x</script> <script>y</script> -->";</script><script>b()</script>} ],
      [ %{<script nonce="abc123">a("<!--")</script><script nonce="abc123">b()</script>}, %{<script>a("<!--")</script><script>b()</script>} ],
      [ %{<script nonce="abc123">a("<!-- <script>")</script>"-->")</script><script nonce="abc123">b()</script>},
        %{<script>a("<!-- <script>")</script>"-->")</script><script>b()</script>} ],
      [ %{<script nonce="abc123">a("<!--><script>")</script><script nonce="abc123">b()</script>}, %{<script>a("<!--><script>")</script><script>b()</script>} ],
      [ %{<script nonce="abc123">a("<script>")</script><script nonce="abc123">b()</script>}, %{<script>a("<script>")</script><script>b()</script>} ]
    ].each do |expected, content|
      assert_script_nonce expected, content
    end
  end

  # HTML's whitespace is space, tab, line feed, form feed and carriage return; a
  # vertical tab is part of the tag's name.
  test "only HTML's whitespace ends a script tag's name" do
    [
      [ %{<script\v>a()</script><script nonce="abc123">b()</script>}, %{<script\v>a()</script><script>b()</script>} ],
      [ %{<script nonce="abc123">a("</script\v><script>x")</script><script nonce="abc123">b()</script>},
        %{<script>a("</script\v><script>x")</script><script>b()</script>} ],
      [ %(<script nonce="abc123"\fsrc="/a.js"></script>), %(<script\fsrc="/a.js"></script>) ]
    ].each do |expected, content|
      assert_script_nonce expected, content
    end
  end

  # In SVG and MathML, <title/>, <style/> and <script/> have no content.
  test "a self-closed title, style or script has no text" do
    [
      [ %{<svg><title/></svg><script nonce="abc123">run()</script>}, %{<svg><title/></svg><script>run()</script>} ],
      [ %{<svg><style/></svg><script nonce="abc123">run()</script>}, %{<svg><style/></svg><script>run()</script>} ],
      [ %{<svg><script nonce="abc123" href="/a.js"/></svg><script nonce="abc123">run()</script>},
        %{<svg><script href="/a.js"/></svg><script>run()</script>} ],
      [ %{<a href=x/><title>a<script>b</title><script nonce="abc123">run()</script>},
        %{<a href=x/><title>a<script>b</title><script>run()</script>} ]
    ].each do |expected, content|
      assert_script_nonce expected, content
    end
  end

  # A browser reads "<?", "<!" and "</" before a non-letter as a comment up to the
  # next ">", and an end tag's attributes as part of it.
  test "a script tag inside a bogus comment or an end tag is left alone" do
    [
      [ %{<?xml <script> ?><script nonce="abc123">run()</script>}, %{<?xml <script> ?><script>run()</script>} ],
      [ %{<!x <script>><script nonce="abc123">run()</script>}, %{<!x <script>><script>run()</script>} ],
      [ %{</1 <script>><script nonce="abc123">run()</script>}, %{</1 <script>><script>run()</script>} ],
      [ %{</div title="<script>"><script nonce="abc123">run()</script>}, %{</div title="<script>"><script>run()</script>} ],
      [ %{</p a="<script src=x>"><script nonce="abc123">run()</script>}, %{</p a="<script src=x>"><script>run()</script>} ],
      [ %{<!DOCTYPE html><script nonce="abc123">run()</script>}, %{<!DOCTYPE html><script>run()</script>} ]
    ].each do |expected, content|
      assert_script_nonce expected, content
    end
  end

  # Text the author printed as html_safe, from a record, can be anything.
  test "output with many tags left open takes linear time" do
    [
      "<a " * 20_000,
      %(<a x="<a" ) * 6_000 + "<",
      %(<a x=<a ) * 7_500,
      "<script " * 7_500,
      "<!-- " * 12_000,
      "</a " * 15_000,
      "<!x " * 15_000,
      "<a/" * 20_000,
      "<script><!--" + "<script></script>" * 4_000,
      "<script><!--<script>" + "</script><script>" * 4_000
    ].each do |text|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      render_page("<%= raw text %>", nonce: "abc123", locals: { text: text })

      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 0.5, "Slow on #{text.first(20).inspect} * n"
    end
  end

  test "with no nonce, scripts are left as written" do
    [ true, false ].each do |escape|
      assert_equal "<script>a()</script>", render_page("<script>a()</script>", escape: escape)
    end
  end

  test "a syntax error message doesn't get a nonce" do
    [ true, false ].each do |escape|
      assert_not_includes render_page("<script><% if %>", escape: escape, nonce: "abc123"), "abc123"
    end
  end

  test "a Markdown page is left alone" do
    page = Page.new(title: "Roster", content: "`<script>a()</script>` and <script>b()</script>", dynamic: false)
    without_nonce = format_page_content(page)
    @nonce = "abc123"

    assert_equal without_nonce, format_page_content(page)
    assert_not_includes format_page_content(page), "nonce"
  end

  # The view helper a controller provides, which reads the request's nonce.
  def content_security_policy_nonce
    @nonce
  end

  private

  def assert_script_nonce(expected, content)
    html = render_page(content, nonce: "abc123")

    assert_equal expected, html
    assert html.html_safe?
  end

  def render_page(content, escape: true, nonce: nil, locals: {})
    @nonce = nonce
    page = Page.new(title: "Roster", content: content, dynamic: true)
    locals.each { |name, value| define_singleton_method(name) { value } }
    with_settings(pages_escape_output: escape.to_s) { format_page_content(page) }
  end
end
