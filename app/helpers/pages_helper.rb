module PagesHelper
  # An attribute in an HTML start tag. Possessive, so a ">" or "<script" inside a
  # quoted value stays part of the value. A quote left open runs to the end, as
  # it does in a browser.
  HTML_ATTRIBUTE = /[^\s\/>][^\s\/>=]*+(?:\s*+=\s*+(?:"[^"]*+(?:"|\z)|'[^']*+(?:'|\z)|[^\s>]++))?/
  HTML_ATTRIBUTES = /(?<attributes>(?:[\s\/]++|#{HTML_ATTRIBUTE})*+)/
  # A comment or a start tag. An element whose content a browser reads as text is
  # matched with its content, so a "<script" written inside isn't taken for a tag.
  # A tag with no ">" runs to the end, so every match moves past what it read and
  # the scan takes linear time.
  HTML_COMMENT_OR_TAG = %r{
    <!--(?:-?>|.*?(?:--!?>|\z)) |
    <(?<text_element>script|style|textarea|title|iframe|xmp|noembed|noframes|noscript)(?=[\s/>])
      #{HTML_ATTRIBUTES}> .*?(?=</\k<text_element>[\s/>]|\z) |
    <[a-z][^\s/>]*+ #{HTML_ATTRIBUTES} (?:>|\z)
  }mix

  def format_page_content(page)
    if page.dynamic
      begin
        if Settings[:pages_escape_output]
          # The ERB that Rails views use, so <%= %> escapes anything that isn't
          # html_safe. escape: false is what ActionView passes for HTML.
          erb = ActionView::Template::Handlers::ERB::Erubi.new(page.content, escape: false, trim: true)
          add_script_nonce(with_output_buffer { eval(erb.src, binding, "(erb)") }.to_s)
        else
          ERB.new(page.content).result(binding).html_safe
        end
      rescue SyntaxError => e
        "<pre>Syntax error in page content: \n#{e.message}\n</pre>".html_safe
      end
    else
      md page.content
    end
  end

  def page_permissions
    permissions = %w[user team]
    if current_user.person.manager?
      permissions << "manager"
    end
    if current_user.person.admin?
      permissions.unshift "public"
      permissions << "admin"
    end
    permissions
  end

  private

  # Adds the request's content security policy nonce to each <script> tag that has
  # none, so a dynamic page's scripts run when the policy is enforced. Only for
  # escaped output, where a script tag is one the page's author wrote or printed
  # as html_safe, so it's as trusted as the page's ERB.
  def add_script_nonce(html)
    nonce = try(:content_security_policy_nonce)
    return html unless nonce

    String.new(html).gsub(HTML_COMMENT_OR_TAG) do |token|
      tag = Regexp.last_match
      next token unless tag[:text_element]&.casecmp?("script")
      next token if tag[:attributes].scan(HTML_ATTRIBUTE).any? { |attribute| attribute.match?(/\Anonce\s*(=|\z)/i) }

      token.dup.insert("<script".length, %( nonce="#{nonce}"))
    end.html_safe
  end
end
