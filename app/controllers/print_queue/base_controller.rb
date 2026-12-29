# Base of every 3D print queue controller: turns requests away while the
# feature is off, and shows a refused action as a flash (or as JSON errors,
# to page script).
module PrintQueue
  class BaseController < InternalController
    before_action :require_feature

    rescue_from PrintQueue::Refused do |error|
      if prefetch?
        head :forbidden
      elsif request.format.json?
        render json: { errors: [ error.message ] }, status: :unprocessable_entity
      else
        redirect_back fallback_location: print_queue_requests_path, alert: error.message
      end
    end

    private

    def current_person
      current_user.person
    end

    # A refused page that the browser only prefetched (a hover) must not
    # leave its "not allowed" flash for whatever page the member opens next.
    def pundit_not_authorized
      prefetch? ? head(:forbidden) : super
    end

    def prefetch?
      request.headers["X-Sec-Purpose"].to_s.start_with?("prefetch") || request.headers["Sec-Purpose"].to_s.start_with?("prefetch")
    end

    def require_feature
      return if PrintQueue.enabled?

      prefetch? ? head(:forbidden) : redirect_to(root_path, notice: "3D printing is turned off")
    end
  end
end
