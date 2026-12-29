# Per web request memo for PrintQueue::Access and PrintQueue::WaitingOn,
# cleared by Rails between requests (and between tests).
module PrintQueue
  class Current < ActiveSupport::CurrentAttributes
    attribute :access, default: -> { {} }
    attribute :waiting_on, default: -> { {} }
  end
end
