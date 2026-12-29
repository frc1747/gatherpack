# Emails about 3D prints, sent like the other GatherPack notices: one
# SendEmailJob per recipient through the email gateway, so no one sees
# anyone else's address, and nothing is sent (but nothing fails) when no
# gateway is set up. Nothing is sent while the print queue is turned off.
#
# Each notice has one public method here, so a connector (push, chat) can
# prepend onto it and reach the same people. They're called from
# PrintQueue::EventNotices, which the request's timeline entries drive, and
# from the jobs in PrintQueue::Reminders. The person who made a change (by:)
# isn't told about their own action. Every method returns the number of
# people it went to.
#
# Each person hears as PrintQueue::Config.delivery_for says. Notices that
# can wait go only to those who chose an email each time; the rest find them
# in their summary (PrintQueue::Digest). Urgent ones go to everyone who
# didn't choose off, and aren't repeated in the summary. Each public method
# picks its people that way before #deliver, so a connector that prepends
# onto #deliver reaches the same people.
class PrintNotices
  include ERB::Util

  # Sent, or sent again with something left to take: the print team. Urgent
  # when it's needed soon.
  def submitted(print_request, again: false, by: nil)
    urgent = PrintQueue::Reminders.soon?(print_request.needed_by)
    heading = again ? "Sent again" : "New 3D print request"
    deliver(hearing_now(PrintQueue::Recipients.print_team, urgent: urgent), "#{heading}: #{print_request.display_title}", by: by) do
      "<p>#{h(print_request.requested_by.display_name)} #{again ? "changed and sent again" : "asked for"} " \
        "#{h(print_request.display_title)}#{h(needed_by_text(print_request))}. " \
        "It's waiting for someone to print it.</p><p>What it's for: #{h(print_request.purpose)}</p>#{details(print_request)}"
    end
  end

  # Sent again with nothing left to take: whoever has a print of it.
  def sent_again(print_request, holders:, by: nil)
    deliver(hearing_now(holders, urgent: true), "Sent again: #{print_request.display_title}", by: by) do
      "<p>#{h(print_request.requested_by.display_name)} changed #{h(print_request.display_title)}, which you're printing, and sent it again. " \
        "Check it before you go on.</p>#{details(print_request)}"
    end
  end

  # An edit made it needed soon, with parts still to take: the print team,
  # as for a new urgent request. except: those told about the edit itself.
  def now_needed_soon(print_request, except: [], by: nil)
    deliver(hearing_now(PrintQueue::Recipients.print_team - except, urgent: true), "Needed soon: #{print_request.display_title}", by: by) do
      "<p>#{h(print_request.display_title)} is now due by #{h(day(print_request.needed_by))}#{" (ASAP)" if print_request.asap?}. " \
        "Nobody has taken #{h(left_to_take(print_request))} yet.</p><p>What it's for: #{h(print_request.purpose)}</p>#{details(print_request)}"
    end
  end

  # Someone took parts of it, with the date they gave: the requester and
  # followers.
  def taken(print_request, prints, by: nil)
    print = prints.first
    deliver(hearing_now(asking(print_request)), "Taken: #{print_request.display_title}", by: by) do
      "<p>#{h(print.person.display_name)} is going to print #{h(list(prints))}#{h(expected_text(print.expected_on))}.</p>#{details(print_request)}"
    end
  end

  # The person printing gave another date: the requester and followers.
  def expected_changed(print_request, prints, by: nil)
    deliver(hearing_now(asking(print_request)), "New date: #{print_request.display_title}", by: by) do
      "<p>#{h(list(prints))} should now be ready on #{h(day(prints.first.expected_on))}.</p>#{details(print_request)}"
    end
  end

  # Prints went back in the queue. Whoever had them is told at once when
  # someone else put them back; the requester and followers hear as they
  # chose.
  def given_back(print_request, prints, comment: nil, by: nil)
    holders = prints.map(&:person).uniq
    told = deliver(hearing_now(holders, urgent: true), "Back in the queue: #{print_request.display_title}", by: by) do
      "<p>#{h(list(prints))} went back in the queue, so you don't need to print #{prints.sum(&:quantity) == 1 ? "it" : "them"}.</p>" \
        "#{comment_text(comment)}#{details(print_request)}"
    end
    told + deliver(hearing_now(asking(print_request) - holders), "Back in the queue: #{print_request.display_title}", by: by) do
      "<p>#{h(list(prints))} went back in the queue, waiting for someone else to print.</p>#{comment_text(comment)}#{details(print_request)}"
    end
  end

  # Prints are at a pickup place: the requester and followers. One notice,
  # however many were dropped off together.
  def ready(print_request, prints, by: nil)
    deliver(hearing_now(asking(print_request), urgent: true), "Ready to pick up: #{print_request.display_title}", by: by) do
      "<p>#{h(list(prints))} #{prints.sum(&:quantity) == 1 ? "is" : "are"} ready to pick up#{h(place_text(prints))}. " \
        "Look for #{h(print_request.number_text)}.</p>#{details(print_request)}"
    end
  end

  # Sent back: the requester and followers, with the comment.
  def changes_requested(print_request, comment: nil, by: nil)
    deliver(hearing_now(asking(print_request), urgent: true), "Needs changes: #{print_request.display_title}", by: by) do
      "<p>#{h(by&.display_name || "Someone")} asked for changes to #{h(print_request.display_title)}.</p>" \
        "#{comment_text(comment)}<p>Once it's changed and sent again, it goes back in the queue.</p>#{details(print_request)}"
    end
  end

  # Declined: the requester and followers, with the comment, and whoever has
  # a print of it, so they stop.
  def declined(print_request, holders: [], comment: nil, by: nil)
    people = asking(print_request)
    told = deliver(hearing_now(people, urgent: true), "Declined: #{print_request.display_title}", by: by) do
      "<p>#{h(by&.display_name || "A manager")} declined #{h(print_request.display_title)}.</p>#{comment_text(comment)}#{details(print_request)}"
    end
    told + stop(print_request, holders - people, "Declined", "was declined", comment: comment, by: by)
  end

  # Cancelled: whoever has a print of it.
  def cancelled(print_request, holders:, comment: nil, by: nil)
    stop(print_request, holders, "Cancelled", "was cancelled", comment: comment, by: by)
  end

  # A part has a new version of its file: whoever has a print of it.
  # reprint: what they already printed is wanted again from the new one.
  def file_replaced(print_request, part, holders:, reprint: false, by: nil)
    deliver(hearing_now(holders, urgent: true), "New file: #{part.name}", by: by) do
      again = reprint ? "Those already started or printed went back in the queue, to be printed again from the new file." : "Use the new one for anything you haven't started."
      "<p>#{h(part.name)} on #{h(print_request.display_title)} has a new version of its file. #{again}</p>#{details(print_request)}"
    end
  end

  # The request or a part of it changed: whoever has a print of it. changes:
  # what changed, a line of plain text each.
  def edited(print_request, part = nil, holders:, changes: [], by: nil)
    subject = part&.name || print_request.display_title
    deliver(hearing_now(holders, urgent: true), "Changed: #{subject}", by: by) do
      rows = changes.map { |change| "<li>#{h(change)}</li>" }.join
      "<p>#{h(by&.display_name || "Someone")} changed #{h(subject)}, which you're printing.</p>#{"<ul>#{rows}</ul>" if rows.present?}#{details(print_request)}"
    end
  end

  # Something wrong with a print: whoever printed it.
  def problem(print_request, prints, comment: nil, by: nil)
    deliver(hearing_now(prints.map(&:person), urgent: true), "Problem with a 3D print: #{print_request.display_title}", by: by) do
      follow_up = prints.any? { |print| print.print_part.waiting_for_file? } ? "The design is being fixed, so there's nothing to do until the new file is added." : "It's back in the queue to be printed again."
      "<p>#{h(by&.display_name || "Someone")} reported a problem with #{h(list(prints))}.</p>#{comment_text(comment)}<p>#{follow_up}</p>#{details(print_request)}"
    end
  end

  # A comment: the requester, followers and whoever has a print of it.
  def commented(print_request, comment:, by: nil)
    people = asking(print_request) + PrintQueue::Recipients.holders(print_request)
    deliver(hearing_now(people), "Comment: #{print_request.display_title}", by: by) do
      "<p>#{h(by&.display_name || "Someone")} commented on #{h(print_request.display_title)}:</p>#{comment_text(comment)}#{details(print_request)}"
    end
  end

  # Needed soon with parts nobody has taken: the print team.
  def needed_soon(print_request)
    deliver(hearing_now(PrintQueue::Recipients.print_team, urgent: true), "Needed soon: #{print_request.display_title}") do
      "<p>#{h(print_request.display_title)} #{print_request.needed_by < PrintQueue.today ? "was" : "is"} due by #{h(day(print_request.needed_by))}#{" (ASAP)" if print_request.asap?}, " \
        "and nobody has taken #{h(left_to_take(print_request))} yet.</p>#{details(print_request)}"
    end
  end

  # Prints past the date the person gave: that person, one email for all of
  # them.
  def overdue(person, prints)
    deliver(hearing_now([ person ], urgent: true), "Past their date: your 3D prints") do
      "<p>These are past the date you gave:</p>#{late_list(prints)}" \
        "#{late_steps(prints, unfinished: "mark it printed, give a new date, or put it back in the queue", printed: "drop it off, or give a new date")}" \
        "<p>#{link(urls.print_queue_prints_url, "Open To print")}</p>"
    end
  end

  # Prints days past their date: the print team's managers, one email for
  # all of them.
  def overdue_managers(prints)
    deliver(hearing_now(PrintQueue::Recipients.managers, urgent: true), "3D prints past their date") do
      "<p>These 3D prints are well past the date given for them:</p>#{late_list(prints) { |print| ", with #{print.person.display_name}" }}" \
        "#{late_steps(prints, unfinished: "you can put it back in the queue for someone else", printed: "you can drop it off if you have it, or put it back in the queue if it never turned up")}"
    end
  end

  # Prints nobody has picked up: the requester and followers.
  def not_picked_up(print_request, prints)
    deliver(hearing_now(asking(print_request), urgent: true), "Still waiting for you: #{print_request.display_title}") do
      "<p>#{h(list(prints))} #{prints.sum(&:quantity) == 1 ? "is" : "are"} still waiting to be picked up#{h(place_text(prints))}. " \
        "If you already have #{prints.sum(&:quantity) == 1 ? "it" : "them"}, open the request and choose Got it.</p>#{details(print_request)}"
    end
  end

  # The print queue's own daily summary (PrintQueue::Digest), sent while
  # Summaries isn't there to carry it. Nothing goes when it's empty.
  def digest(person, digest)
    return 0 if digest.empty?

    deliver([ person ], "3D printing summary") { "#{digest.body}#{choice_link}" }
  end

  private

  # The people who hear a notice as it happens: those whose choice is an
  # email each time or, for an urgent notice, anything but off.
  def hearing_now(people, urgent: false)
    people.compact.uniq.select do |person|
      delivery = PrintQueue::Config.delivery_for(person)
      urgent ? delivery != :off : delivery == :each
    end
  end

  # Sends one email per person with an address and returns how many. The
  # block gives the body. The person named by by: isn't included.
  def deliver(people, subject, by: nil)
    return 0 unless PrintQueue.enabled?

    people = people.compact.uniq.reject { |person| person == by }.select { |person| person.user&.email.present? }
    return 0 if people.empty?

    body = yield
    gateway = Gateway[:email_sending]
    people.each do |person|
      SendEmailJob.perform_later(gateway, person.user.email, "#{Settings[:title]} - #{subject}", "<p>Hi #{h(person.first_name)},</p>#{body}")
    end
    people.size
  end

  def stop(print_request, holders, heading, what_happened, comment:, by:)
    deliver(hearing_now(holders, urgent: true), "#{heading}: #{print_request.display_title}", by: by) do
      "<p>#{h(print_request.display_title)} #{what_happened}. Please stop printing it. Anything already printed can still be handed over.</p>" \
        "#{comment_text(comment)}#{details(print_request)}"
    end
  end

  def asking(print_request)
    PrintQueue::Recipients.requester_and_followers(print_request)
  end

  def list(prints)
    prints.map(&:identifier_name).to_sentence
  end

  def late_list(prints)
    rows = prints.map do |print|
      extra = block_given? ? yield(print) : ""
      print_request = print.print_part.print_request
      state = print.printed? ? ", printed but not dropped off" : ""
      "<li>#{h(print.identifier_name)} for #{link_to_request(print_request)} (#{h(print_request.number_text)}), due #{h(day(print.expected_on))}#{h(extra)}#{state}</li>"
    end
    "<ul>#{rows.join}</ul>"
  end

  # What to do about the late prints, for the kinds there are.
  def late_steps(prints, unfinished:, printed:)
    done, not_done = prints.partition(&:printed?)
    steps = []
    steps << "<p>For one that isn't printed yet: #{unfinished}.</p>" if not_done.any?
    steps << "<p>For one that's already printed: #{printed}.</p>" if done.any?
    steps.join
  end

  def left_to_take(print_request)
    print_request.print_parts.select { |part| part.to_take.positive? }.map { |part| "#{part.to_take} × #{part.name}" }.to_sentence
  end

  def details(print_request)
    rows = print_request.print_parts.map { |part| "<li>#{h(part.quantity)} × #{h(part.name)}</li>" }
    "<ul>#{rows.join}</ul><p>#{link_to_request(print_request, "Open the request")} (#{h(print_request.number_text)})</p>"
  end

  def comment_text(comment)
    comment.present? ? "<p>#{h(comment)}</p>" : ""
  end

  def place_text(prints)
    places = prints.filter_map { |print| print.pickup_place&.name }.uniq
    places.any? ? " (#{places.to_sentence})" : ""
  end

  def needed_by_text(print_request)
    PrintQueue.due_text(print_request)
  end

  def expected_text(date)
    date ? ", expected #{day(date)}" : ""
  end

  def day(date)
    date.strftime("%a %b %-d")
  end

  # Where people choose for themselves (Summaries' Email notices page), when
  # that page is there.
  def choice_link
    return "" unless defined?(GatherPack::Digests) && GatherPack::Digests.respond_to?(:delivery_for) && GatherPack::Digests.enabled?

    url = "#{urls.root_url.chomp("/")}/email_notices"
    Rails.application.routes.recognize_path(url)
    "<p>#{link(url, "Change how you hear about 3D prints")}</p>"
  rescue ActionController::RoutingError
    ""
  end

  def link_to_request(print_request, text = nil)
    link(urls.print_queue_request_url(print_request), text || print_request.display_title)
  end

  def link(url, text)
    "<a href=\"#{h(url)}\">#{h(text)}</a>"
  end

  def urls
    Rails.application.routes.url_helpers
  end
end
