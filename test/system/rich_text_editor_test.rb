require "application_system_test_case"

class RichTextEditorTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  HOSTILE_HTML = <<~HTML.freeze
    <p>Meeting notes</p>
    <img src="x" onerror="window.trixHostileRan = true">
    <script>window.trixHostileRan = true</script>
  HTML

  setup do
    sign_in users(:one)
    visit person_path(people(:one))

    execute_script(<<~JS)
      window.trixHostileRan = false
      const form = document.createElement("form")
      form.innerHTML = '<input type="hidden" id="rich_text_body" name="body"><trix-editor input="rich_text_body"></trix-editor>'
      document.body.append(form)
    JS
    assert_selector "trix-editor[contenteditable]"
  end

  test "loading hostile HTML keeps neither the onerror handler nor the script" do
    execute_script("document.querySelector('trix-editor').editor.loadHTML(arguments[0])", HOSTILE_HTML)

    assert_hostile_html_dropped
  end

  test "pasting hostile HTML keeps neither the onerror handler nor the script" do
    execute_script("document.querySelector('trix-editor').editor.insertHTML(arguments[0])", HOSTILE_HTML)

    assert_hostile_html_dropped
  end

  private
    def assert_hostile_html_dropped
      assert_selector "trix-editor", text: "Meeting notes"
      assert_field "rich_text_body", type: :hidden, with: /Meeting notes/

      editor_html = evaluate_script("document.querySelector('trix-editor').innerHTML")
      saved_body = find_field("rich_text_body", type: :hidden).value
      [ editor_html, saved_body ].each do |html|
        assert_no_match(/onerror/i, html)
        assert_no_match(/<script/i, html)
        assert_no_match(/trixHostileRan/, html)
      end
      assert_equal false, evaluate_script("window.trixHostileRan")
    end
end
