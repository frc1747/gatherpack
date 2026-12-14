# The signed-in person's own clock-in code, for the time kiosk to scan. The
# page loads without one and asks for it by POST, so a link preview or a page
# kept by the browser never holds a code.
class PhoneClockInCodesController < InternalController
  TEST_STORE = ActiveSupport::Cache::MemoryStore.new

  before_action :require_feature
  before_action -> { authorize PhoneClockInCode }
  before_action :refuse_impersonation
  rate_limit to: 30, within: 1.minute, by: -> { current_user.id }, only: :create,
    store: Rails.env.test? ? TEST_STORE : Rails.cache

  # GET /clock_in_code
  def show
  end

  # POST /clock_in_code
  def create
    response.headers["Cache-Control"] = "no-store"
    @code = PhoneClockInCode.issue!(current_user.person)
    render partial: "code", formats: :html
  end

  private

  def require_feature
    return if PhoneClockInCode.enabled?

    skip_authorization
    redirect_to root_path, notice: "Clock-in codes are turned off."
  end

  # The code stands for the person holding the phone, so an admin viewing the
  # site as someone else doesn't get theirs.
  def refuse_impersonation
    redirect_to root_path, notice: "You can't get someone else's clock-in code." if current_user != true_user
  end
end
