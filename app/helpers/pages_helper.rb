module PagesHelper
  # An attribute in an HTML start tag. Possessive, so a ">" or "<script" inside a
  # quoted value stays part of the value. A quote left open runs to the end, as
  # it does in a browser.
  HTML_ATTRIBUTE = /[^\s\/>][^\s\/>=]*+(?:\s*+=\s*+(?:"[^"]*+(?:"|\z)|'[^']*+(?:'|\z)|[^\s>]++))?/
  HTML_COMMENT = /<!--(?:-?>|.*?(?:--!?>|\z))/m
  # A start tag. One with no ">" runs to the end, as it does in a browser, so a
  # match never fails once "<" and a letter are found and the scan stays linear.
  HTML_START_TAG = /<(?<name>[a-z][^\s\/>]*+)(?<attributes>(?:[\s\/]++|#{HTML_ATTRIBUTE})*+)(?<end>>|\z)/i
  # Elements whose content a browser reads as text up to their end tag.
  HTML_TEXT_ELEMENTS = %w[ iframe noembed noframes noscript style textarea title xmp ].freeze
  # What changes how a browser reads a script's text: "<!--" starts an escaped
  # section, a "<script" inside one starts a further level that "</script"
  # closes, and "-->" ends both.
  SCRIPT_DATA_TOKEN = %r{<!--|-->|</?script(?=[\s/>])}i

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
  # as html_safe, so it's as trusted as the page's ERB. Reads the HTML as a
  # browser does, so a "<script" in a comment, an attribute or a script's text is
  # left alone.
  def add_script_nonce(html)
    nonce = try(:content_security_policy_nonce)
    return html unless nonce

    scanner = StringScanner.new(String.new(html))
    output = +""
    until scanner.eos?
      if (text = scanner.scan(/[^<]+/) || scanner.scan(HTML_COMMENT))
        output << text
      elsif (tag = scanner.scan(HTML_START_TAG))
        name = scanner[:name].downcase
        # A tag left open at the end isn't a tag to a browser.
        closed = scanner[:end] == ">"
        if name == "script" && closed
          tag = tag.dup.insert("<script".length, %( nonce="#{nonce}")) unless nonce_attribute?(scanner[:attributes])
          output << tag << script_text(scanner)
        else
          output << tag
          output << element_text(scanner, name) if closed && HTML_TEXT_ELEMENTS.include?(name)
        end
      else
        output << scanner.getch
      end
    end
    output.html_safe
  end

  def nonce_attribute?(attributes)
    attributes.scan(HTML_ATTRIBUTE).any? { |attribute| attribute.match?(/\Anonce\s*(=|\z)/i) }
  end

  def element_text(scanner, name)
    scanner.scan(%r{.*?(?=</#{name}[\s/>])}mi) || scanner.rest.tap { scanner.terminate }
  end

  # A script's text, up to the "</script" that ends it.
  def script_text(scanner)
    start = scanner.pos
    state = :data
    while scanner.skip_until(SCRIPT_DATA_TOKEN)
      case scanner.matched.downcase
      when "<!--"
        state = :escaped if state == :data
        # Its dashes can also be the start of "-->".
        scanner.pos -= 2
      when "-->"
        state = :data
      when "<script"
        state = :double_escaped if state == :escaped
      when "</script"
        if state == :double_escaped
          state = :escaped
        else
          scanner.pos -= scanner.matched.length
          return scanner.string.byteslice(start...scanner.pos)
        end
      end
    end
    scanner.terminate
    scanner.string.byteslice(start..)
  end
end
