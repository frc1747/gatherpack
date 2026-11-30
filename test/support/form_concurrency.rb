# For tests that race two threads over one response. Each thread needs its own
# connection, which has to see committed rows, so the including test runs
# without a wrapping transaction and this cleans up after it.
module FormConcurrency
  extend ActiveSupport::Concern

  HOOK_EVENTS = [ "form_submissions - create", "form_submissions - submitted", "form_submissions - activated", "form_responses - completed" ].freeze

  included do
    self.use_transactional_tests = false

    setup do
      @started_at = Time.current
      @hooks = HOOK_EVENTS.map do |event|
        Hook.create!(name: event, event: event, code: "ActiveSupport::Notifications.instrument('form_hook.test', event: '#{event}')")
      end
      @subject = people(:one)
      @form = Form.create!(title: "Concurrent answers", team: teams(:one), status: :draft)
      @form.form_audience_rules.create!(effect: :include, target_type: :person, person: @subject)
      @question = @form.form_questions.create!(kind: :input, label: "Sandwich", data_type: :string)
      @form.update!(status: :open)
    end

    teardown do
      @form.destroy!
      @hooks.each(&:destroy!)
      AuditLog.where(created_at: @started_at..).delete_all
    end
  end

  private

  # Runs the block and returns how often each hook event ran during it.
  def count_hooks(&block)
    events = Concurrent::Array.new
    ActiveSupport::Notifications.subscribed(->(*, payload) { events << payload[:event] }, "form_hook.test", &block)
    events.tally
  end

  def in_thread
    Thread.new { yield }.tap { |thread| thread.report_on_exception = false }
  end

  # One draft started, submitted and activated. `started: false` when the
  # draft was there already.
  def once_each(started: true)
    HOOK_EVENTS.drop(started ? 0 : 1).index_with(1)
  end
end
