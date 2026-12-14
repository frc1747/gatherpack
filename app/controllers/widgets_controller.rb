class WidgetsController < InternalController
  before_action :require_widgets_feature, except: :code
  # The code endpoint is loaded by a script tag. It answers a 404 itself when
  # signed out or turned off, since a redirect would leave a notice and make
  # the script's URL where signing in lands. And it checks the request comes
  # from this site's own pages instead of Rails' cross-origin check, which a
  # script tag never passes.
  skip_before_action :check_for_user, only: :code
  skip_after_action :verify_same_origin_request, only: :code
  before_action :set_widget, only: %i[ show edit update destroy ]

  # GET /widgets
  def index
    authorize Widget
    @widgets = policy_scope(Widget).includes(:team).in_order.group_by(&:placement)
  end

  # GET /widgets/1 (a preview of the widget alone)
  def show
  end

  # GET /widgets/1/body (the content of the widget's dashboard card)
  def body
    @widget = Widget.find(params[:id])
    authorize @widget, :body?
    render layout: false
  end

  # GET /widgets/1/code.js (the widget's JavaScript, which its body loads as
  # a script, so it runs without eval under a Content Security Policy). It
  # defines function (root, widget) { ... } under the widget's id and the
  # version the body asked for. A 404 for widgets the viewer can't see or
  # that have no JavaScript, and for requests from other sites' pages.
  def code
    skip_authorization
    return head :not_found unless current_user && GatherPack::Features.enabled?(:widgets) && same_site_request?

    widget = Widget.find(params[:id])
    return head :not_found unless widget.javascript.present? && policy(widget).body?

    key = "#{widget.neat_id}:#{params[:v].to_s.gsub(/\D/, "")}"
    return unless stale?(etag: [ widget, key ])

    render body: "(window.GatherPackWidgets ||= {})[#{key.to_json}] = function (root, widget) {\n#{widget.javascript}\n}\n",
      content_type: "text/javascript"
  rescue ActiveRecord::RecordNotFound
    # The same empty 404 as a widget the viewer can't see.
    head :not_found
  end

  # GET /widgets/new
  def new
    @widget = authorize Widget.new(placement: params[:placement].presence || "right")
  end

  # GET /widgets/1/edit
  def edit
  end

  # POST /widgets
  def create
    @widget = authorize Widget.new(widget_params)

    if @widget.save
      redirect_to @widget, notice: "Widget was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  # PATCH/PUT /widgets/1
  def update
    if @widget.update(widget_params)
      redirect_to @widget, notice: "Widget was successfully updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  # DELETE /widgets/1
  def destroy
    @widget.destroy!
    redirect_to widgets_url, notice: "Widget was successfully destroyed.", status: :see_other
  end

  private
    def require_widgets_feature
      redirect_to root_path, notice: "Dashboard widgets are turned off" unless GatherPack::Features.enabled?(:widgets)
    end

    # Browsers say where a request comes from; older ones don't, and then
    # SameSite session cookies keep other sites' pages signed out.
    def same_site_request?
      request.headers["Sec-Fetch-Site"].in?([ nil, "same-origin" ])
    end

    def set_widget
      @widget = authorize Widget.find(params[:id])
    end

    # ERB and JavaScript run code, so only architects can turn them on or
    # change them. That includes the content of a widget that already runs
    # as ERB.
    def widget_params
      fields = [ :title, :show_title, :stylesheet, :style_mode, :refresh_seconds, :placement, :position, :viewer, :team_id, :enabled ]
      if architect?
        fields += [ :content, :dynamic, :javascript ]
      elsif !@widget&.dynamic
        fields << :content
      end
      params.require(:widget).permit(*fields)
    end
end
