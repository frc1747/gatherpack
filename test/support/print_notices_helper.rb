# Reads the 3D print notices a test sent. Needs ActiveJob::TestHelper.
module PrintNoticesHelper
  def enqueued_emails
    enqueued_jobs.select { |job| job[:job] == SendEmailJob }.map { |job| job[:args][1..3] }
  end

  # The addresses the emails went to, sorted. One listed twice got two.
  def emailed
    enqueued_emails.map(&:first).sort
  end

  def addresses(*people)
    people.map { |person| person.user.email }.sort
  end

  # The body of the first email sent to the person.
  def email_to(person)
    enqueued_emails.find { |address, _subject, _body| address == person.user.email }&.last
  end

  # The addresses of the emails the block sent.
  def emailed_by
    clear_enqueued_jobs
    yield
    emailed
  end

  # Gives people their own choices for the block, as Summaries does, whether
  # or not it's merged here. choices: { person => :each, :daily, :weekly or
  # :off }; anyone else gets the site's.
  def with_choices(choices)
    config = PrintQueue::Config.singleton_class
    original = PrintQueue::Config.method(:delivery_for)
    config.define_method(:delivery_for) { |person| choices.fetch(person) { PrintQueue::Config.notices } }
    yield
  ensure
    config.define_method(:delivery_for, original)
  end

  # Makes PrintNotices' own method raise for the block, also when a connector
  # is prepended onto the class: instance_method alone would give the
  # connector's.
  def with_failing_notice(name)
    original = PrintNotices.instance_method(name)
    original = original.super_method until original.owner == PrintNotices
    visibility = PrintNotices.private_method_defined?(name) ? :private : :public
    PrintNotices.define_method(name) { |*, **| raise "no mail today" }
    yield
  ensure
    PrintNotices.define_method(name, original)
    PrintNotices.send(visibility, name)
  end

  # What GatherPack::Digests.handles? says for the block, whether or not
  # that seam is merged here.
  def with_summaries(handles:)
    added = !defined?(GatherPack::Digests)
    GatherPack.const_set(:Digests, Module.new) if added
    seam = GatherPack::Digests
    original = seam.method(:handles?) unless added
    seam.define_singleton_method(:handles?) { |_key| handles }
    yield
  ensure
    if added
      GatherPack.send(:remove_const, :Digests)
    else
      seam.define_singleton_method(:handles?, original)
    end
  end
end
