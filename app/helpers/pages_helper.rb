module PagesHelper
  def format_page_content(page)
    if page.dynamic
      begin
        if Settings[:pages_escape_output]
          # The ERB that Rails views use, so <%= %> escapes anything that isn't
          # html_safe. escape: false is what ActionView passes for HTML.
          erb = ActionView::Template::Handlers::ERB::Erubi.new(page.content, escape: false, trim: true)
          with_output_buffer { eval(erb.src, binding, "(erb)") }.to_s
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
end
