require "test_helper"

class MarkdownSafetyTest < ActionView::TestCase
  tests ApplicationHelper

  # Member-written Markdown that tries to get script into the page.
  {
    "a javascript: link" => "[x](javascript:alert(1))",
    "a mixed-case javascript: link" => "[x](JaVaScRiPt:alert(1))",
    "an entity-encoded javascript: link" => "[x](&#106;avascript:alert(1))",
    "a data: link" => "[x](data:text/html,<script>alert(1)</script>)",
    "an img tag with an event handler" => "<img src=x onerror=alert(1)>",
    "an svg tag with an event handler" => "<svg onload=alert(1)>",
    "an image URL that breaks out of its attribute" => %(![t](x" onerror="alert(1)))
  }.each do |description, source|
    test "md neutralizes #{description}" do
      html = md(source)
      elements = Nokogiri::HTML5.fragment(html).css("*")

      assert_no_match(/<svg|<script/i, html)
      elements.each do |element|
        assert_not_includes %w[svg script], element.name

        element.attribute_nodes.each do |attribute|
          assert_no_match(/\Aon/i, attribute.name, "event handler in #{html.inspect}")
          next unless %w[href src].include?(attribute.name)

          # Browsers ignore whitespace and control characters in a scheme.
          url = attribute.value.gsub(/[[:space:][:cntrl:]]/, "")
          assert_no_match(/\A(javascript|data):/i, url, "unsafe URL in #{html.inspect}")
        end
      end
    end
  end
end
