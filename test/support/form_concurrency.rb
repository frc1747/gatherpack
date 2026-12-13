# For tests that race two threads over one response. Each thread needs its own
# connection, which has to see committed rows, so the including test runs
# without a wrapping transaction and this cleans up after it.
module FormConcurrency
  extend ActiveSupport::Concern

  HOOK_EVENTS = [ "form_submissions - create", "form_submissions - submitted", "form_submissions - activated", "form_responses - completed" ].freeze
  # Other hooks a test can pause a request at (#pause_at) or count.
  PAUSE_EVENTS = [ "form_submissions - update", "form_responses - create" ].freeze

  included do
    self.use_transactional_tests = false

    setup do
      @started_at = Time.current
      @hooks = (HOOK_EVENTS + PAUSE_EVENTS).map do |event|
        Hook.create!(name: event, event: event, code: "ActiveSupport::Notifications.instrument('form_hook.test', event: '#{event}')")
      end
      @subject = people(:one)
      @form = Form.create!(title: "Concurrent answers", team: teams(:one), status: :draft)
      @form.form_audience_rules.create!(effect: :include, target_type: :person, person: @subject)
      @question = @form.form_questions.create!(kind: :input, label: "Sandwich", data_type: :string)
      @form.update!(status: :open)
      @pauses = ActiveSupport::Notifications.subscribe("form_hook.test") do |*, payload|
        next unless Thread.current.thread_variable_get(:form_pause_at) == payload[:event]

        Thread.current.thread_variable_set(:form_pause_at, nil)
        Thread.current.thread_variable_get(:form_paused) << true
        wait_for_lock_waiter
      end
    end

    teardown do
      ActiveSupport::Notifications.unsubscribe(@pauses)
      @form.form_responses.destroy_all
      @form.destroy!
      @hooks.each(&:destroy!)
      AuditLog.where(created_at: @started_at..).delete_all
    end
  end

  private

  # Runs the block and returns how often each of `counted` ran during it.
  def count_hooks(counted = HOOK_EVENTS, &block)
    events = Concurrent::Array.new
    ActiveSupport::Notifications.subscribed(->(*, payload) { events << payload[:event] }, "form_hook.test", &block)
    events.select { |event| counted.include?(event) }.tally
  end

  # Makes this thread stop at the event's hook (holding whatever locks it has
  # by then) until another connection is waiting on a lock, or 5 seconds
  # pass. Pushes to `paused` when it stops.
  def pause_at(event, paused)
    Thread.current.thread_variable_set(:form_pause_at, event)
    Thread.current.thread_variable_set(:form_paused, paused)
  end

  def wait_for_lock_waiter
    connection = ActiveRecord::Base.connection_pool.checkout
    deadline = 5.seconds.from_now
    sql = "SELECT count(*) FROM pg_locks JOIN pg_stat_activity USING (pid) WHERE NOT granted AND datname = current_database()"
    sleep 0.02 until connection.uncached { connection.select_value(sql) }.positive? || Time.current > deadline
  ensure
    ActiveRecord::Base.connection_pool.checkin(connection) if connection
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
