module FlashHelper
  # The messages a page draws. When a session times out, Devise leaves
  # flash[:timedout] = true beside its message, as a marker for its own
  # redirects; the layouts print every entry, so it showed as "true". It is
  # dropped only when a page reads the flash, as Devise still needs it (and
  # loading the flash earlier would use up the message) on the redirects
  # before that page.
  def flash
    super.tap { |messages| messages.delete(:timedout) }
  end
end
