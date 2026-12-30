module PagesHelper
  # HTML's whitespace is " \t\n\f\r"; Ruby's \s also takes a vertical tab, which
  # a browser reads as part of a tag's name.
  #
  # An attribute in an HTML tag. Possessive, so a ">" or "<script" inside a
  # quoted value stays part of the value. A quote left open runs to the end, as
  # it does in a browser.
  HTML_ATTRIBUTE = %r{[^ \t\n\f\r/>][^ \t\n\f\r/>=]*+(?:[ \t\n\f\r]*+=[ \t\n\f\r]*+(?:"[^"]*+(?:"|\z)|'[^']*+(?:'|\z)|[^ \t\n\f\r>]++))?}
  HTML_COMMENT = /<!--(?:-?>|.*?(?:--!?>|\z))/m
  # "<!" that doesn't start a comment, "<?", and "</" before something other
  # than a letter: a browser reads each as a comment up to the next ">". In SVG
  # and MathML, "<![CDATA[" runs to "]]>" instead; it's read the HTML way here.
  HTML_BOGUS_COMMENT = %r{<(?:[!?]|/(?![a-z>]))[^>]*+(?:>|\z)}i
  # A start tag, and an end tag with any attributes it has. One with no ">" runs
  # to the end, as it does in a browser, so a match never fails once "<" and a
  # letter are found and the scan stays linear.
  HTML_START_TAG = %r{<(?<name>[a-z][^ \t\n\f\r/>]*+)(?<attributes>(?:[ \t\n\f\r]++|/(?!>)|#{HTML_ATTRIBUTE})*+)(?<end>/?>|\z)}i
  HTML_END_TAG = %r{</[a-z][^ \t\n\f\r/>]*+(?:[ \t\n\f\r/]++|#{HTML_ATTRIBUTE})*+(?:>|\z)}i
  # Elements whose content a browser reads as text up to their end tag.
  HTML_TEXT_ELEMENTS = %w[ iframe noembed noframes noscript script style textarea title xmp ].freeze
  # Ones that SVG and MathML have too, where "<script/>", "<style/>" and
  # "<title/>" have no content. Read the SVG way here, since only in SVG or
  # MathML would a page close one itself. Where either reading (this one or the
  # CDATA one above) differs from a browser's, it can only add a nonce inside
  # text or leave a script without one; it never makes a script run.
  SELF_CLOSING_TEXT_ELEMENTS = %w[ script style title ].freeze
  # What changes how a browser reads a script's text: "<!--" starts an escaped
  # section, a "<script" inside one starts a further level that "</script"
  # closes, and "-->" ends both.
  SCRIPT_DATA_TOKEN = %r{<!--|-->|</?script(?=[ \t\n\f\r/>])}i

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
      if (text = scanner.scan(/[^<]+/) || scanner.scan(HTML_COMMENT) || scanner.scan(HTML_BOGUS_COMMENT) ||
          scanner.scan(HTML_END_TAG))
        output << text
      elsif (tag = scanner.scan(HTML_START_TAG))
        name = scanner[:name].downcase
        # A tag left open at the end isn't a tag to a browser.
        closed = scanner[:end].present?
        if name == "script" && closed && !nonce_attribute?(scanner[:attributes])
          tag = tag.dup.insert("<script".length, %( nonce="#{nonce}"))
        end
        output << tag
        if closed && HTML_TEXT_ELEMENTS.include?(name) && !(scanner[:end] == "/>" && SELF_CLOSING_TEXT_ELEMENTS.include?(name))
          output << (name == "script" ? script_text(scanner) : element_text(scanner, name))
        end
      else
        output << scanner.getch
      end
    end
    output.html_safe
  end

  def nonce_attribute?(attributes)
    attributes.scan(HTML_ATTRIBUTE).any? { |attribute| attribute.match?(/\Anonce[ \t\n\f\r]*+(=|\z)/i) }
  end

  def element_text(scanner, name)
    scanner.scan(%r{.*?(?=</#{name}[ \t\n\f\r/>])}mi) || scanner.rest.tap { scanner.terminate }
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
