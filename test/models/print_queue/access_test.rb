require "test_helper"
require "support/print_queue_world"

class PrintQueue::AccessTest < ActiveSupport::TestCase
  include PrintQueueWorld

  setup { @world = build_print_queue_world }

  def access(person)
    PrintQueue::Access.new(person)
  end

  def names(people)
    people.map(&:first_name).sort
  end

  test "who can ask, who prints and who manages" do
    with_print_queue(@world) do
      assert_equal %w[Admin Builder Clubmanager Follower Printera Printerb Printmanager Requester Resinprinter Teammate],
        names(@world.people.select { |person| access(person).may_ask? })
      assert_equal %w[Printera Printerb Printmanager Resinprinter], names(@world.people.select { |person| access(person).prints? })
      assert_equal %w[Admin Clubmanager Printmanager], names(@world.people.select { |person| access(person).manages? })
    end
  end

  test "nobody signed in, or a login with no person, gets nothing" do
    with_print_queue(@world, prints_requesters: "") do
      assert_not access(nil).may_ask?
      assert_not access(nil).prints?
      assert_not access(nil).manages?
      assert_not access(nil).sees?(open_print_request(@world))
    end
  end

  test "blank requesters means everyone signed in, guardians too" do
    with_print_queue(@world, prints_requesters: "") do
      assert access(@world.guardian).may_ask?
      assert_not access(@world.guardian).prints?
    end
  end

  test "until a print team is chosen only admins get in, and nothing can be sent" do
    with_print_queue(@world, prints_team: "", prints_requesters: "") do
      assert_equal %w[Admin], names(@world.people.select { |person| access(person).may_ask? || access(person).prints? || access(person).manages? })
      draft = draft_print_request(@world, by: @world.admin)
      assert_refused(/Choose who prints first/) { PrintQueue::Actions.submit(draft, by: @world.admin) }
    end
  end

  test "a chosen team that's gone lets nobody in" do
    with_print_queue(@world, prints_requesters: SecureRandom.uuid) do
      assert_not access(@world.requester).may_ask?
      assert access(@world.printer_a).may_ask?
    end
    with_print_queue(@world, prints_team: "not an id") { assert_not access(@world.printer_a).prints? }
  end

  test "renaming a team doesn't cut anyone off" do
    with_print_queue(@world) do
      @world.printing.update!(name: "Makers")
      assert access(@world.printer_a).prints?
    end
  end

  test "a draft is its requester's alone; once sent everyone who can ask sees it" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      assert_equal %w[Requester], names(@world.people.select { |person| access(person).sees?(draft) })

      PrintQueue::Actions.submit(draft, by: @world.requester)
      assert_equal %w[Guardian], names(@world.people.reject { |person| access(person).sees?(draft) })
    end
  end

  test "a manager can keep the files of a request, but not of someone's draft" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      [ @world.admin, @world.print_manager ].each do |manager|
        assert_not PrintRequestPolicy.new(manager.user, draft).keep_files?
        assert_refused { PrintQueue::Actions.keep_files(draft, by: manager) }
      end
      assert_not draft.reload.keep_files?

      assert PrintRequestPolicy.new(@world.requester.user, draft).keep_files?
      PrintQueue::Actions.keep_files(draft, by: @world.requester)
      assert draft.reload.keep_files?
    end
  end

  test "only the requester edits, until the request is over" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      assert_equal %w[Requester], names(@world.people.select { |person| access(person).can_edit?(print_request) })

      PrintQueue::Actions.cancel(print_request, by: @world.requester)
      assert_not access(@world.requester).can_edit?(print_request)
    end
  end

  test "policies answer each row of who does what" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      PrintQueue::Actions.follow(print_request, by: @world.follower)
      allowed = ->(question) do
        names(@world.people.select { |person| PrintRequestPolicy.new(person.user, print_request.reload).public_send(question) })
      end

      askers = %w[Admin Builder Clubmanager Follower Printera Printerb Printmanager Requester Resinprinter Teammate]
      %i[index? show? create? comment? duplicate? download_all?].each { |question| assert_equal askers, allowed.(question), question }
      assert_equal askers - %w[Requester], allowed.(:follow?)
      assert_equal %w[Follower], allowed.(:unfollow?)
      %i[update? cancel?].each { |question| assert_equal %w[Requester], allowed.(question), question }
      assert_equal %w[Follower Requester], allowed.(:receive?)
      assert_equal %w[Admin Clubmanager Printmanager Requester], allowed.(:keep_files?)
      assert_equal %w[Printera Printerb Printmanager Resinprinter], allowed.(:take?)
      assert_equal %w[Admin Clubmanager Printera Printerb Printmanager Resinprinter], allowed.(:ask_for_changes?)
      %i[decline? do_first?].each { |question| assert_equal %w[Admin Clubmanager Printmanager], allowed.(question), question }
      assert_empty allowed.(:destroy?)
    end
  end

  test "printers, prints, the report and setup" do
    with_print_queue(@world) do
      own = Printer.create!(name: "Mine", owner: @world.printer_a)
      group = Printer.create!(name: "Shop")
      allowed = ->(&question) { names(@world.people.select { |person| question.call(person.user) }) }

      team = %w[Admin Clubmanager Printera Printerb Printmanager Resinprinter]
      assert_equal team, allowed.() { |user| PrinterPolicy.new(user, Printer).index? }
      assert_equal team, allowed.() { |user| PrintJobPolicy.new(user, PrintJob).index? }
      assert_equal team, allowed.() { |user| PrinterPolicy::Scope.new(user, Printer).resolve.any? }
      assert_equal %w[Admin Clubmanager Printera Printmanager], allowed.() { |user| PrinterPolicy.new(user, own).update? }
      assert_equal %w[Admin Clubmanager Printmanager], allowed.() { |user| PrinterPolicy.new(user, group).update? }
      assert_equal %w[Admin Clubmanager Printmanager], allowed.() { |user| PrintReportPolicy.new(user, :print_report).show? }
      assert_equal %w[Admin], allowed.() { |user| PrintSettingsPolicy.new(user, :print_settings).update? }

      group.owner = @world.printer_a
      assert_not PrinterPolicy.new(@world.printer_a.user, group).update?, "can't claim the group's"
      assert PrinterPolicy.new(@world.printer_a.user, Printer.new(owner: @world.printer_a)).create?
      assert_not PrinterPolicy.new(@world.printer_a.user, Printer.new).create?

      own.owner = @world.printer_b
      assert_not PrinterPolicy.new(@world.printer_a.user, own).update?, "can't give it away"
      assert_not PrinterPolicy.new(@world.printer_b.user, own).update?, "can't take it"
    end
  end

  test "who may do each step of a print" do
    with_print_queue(@world) do
      allowed = ->(print, question) { names(@world.people.select { |person| PrintJobPolicy.new(person.user, print).public_send(question) }) }
      managers = %w[Admin Clubmanager Printmanager]
      taken = print_at(@world, :taken)
      printed = print_at(@world, :printed)

      %i[start? printed? expected?].each { |question| assert_equal %w[Printera], allowed.(taken, question), question }
      assert_equal (managers + %w[Printera]).sort, allowed.(taken, :give_back?)
      assert_empty allowed.(taken, :drop_off?)
      assert_equal (managers + %w[Printera]).sort, allowed.(printed, :drop_off?)
      assert_equal managers, allowed.(printed, :give_back?), "not whoever has it"
      assert_empty allowed.(print_at(@world, :ready), :give_back?)
    end
  end

  test "searching by who asked reaches their name and nothing else about them" do
    with_print_queue(@world) do
      mine = open_print_request(@world)
      theirs = open_print_request(@world, by: @world.builder)
      @world.requester.update!(address: "12 Mill Lane")
      search = ->(query) { PrintRequest.ransack(query).result.to_a }

      assert_equal [ mine ], search.(requested_by_name_i_cont: "requester")
      assert_equal [ theirs, mine ], search.(s: "requested_by_name asc")
      assert_equal [ mine, theirs ], search.(s: "requested_by_name desc")
      assert_equal [ mine ], search.(requested_by_name_i_cont: "requester", part_name_i_cont: "brack", s: "requested_by_name asc")
      assert_empty PrintRequest.ransackable_associations
      { requested_by_address_cont: "nowhere", requested_by_tokens_value_start: "x", requested_by_user_email_cont: "nobody",
        print_parts_name_cont: "nowhere", print_parts_print_request_requested_by_address_cont: "nowhere", followers_address_cont: "nowhere" }.each do |key, value|
        assert_equal 2, search.(key => value).size, "#{key} is ignored"
      end
    end
  end

  test "no way of comparing a name in a search fails" do
    with_print_queue(@world) do
      open_print_request(@world)
      count = 0
      failed = []
      Ransack.predicates.keys.each do |predicate|
        %w[part_name requested_by_name].each do |name|
          [ "Bracket", "5", "true", "", "%", [ "Bracket", "5" ] ].each do |value|
            [ {}, { distinct: true } ].each do |options|
              count += 1
              PrintRequest.transaction(requires_new: true) { PrintRequest.ransack("#{name}_#{predicate}" => value).result(**options).to_a }
            rescue StandardError => e
              failed << "#{name}_#{predicate} #{value.inspect}: #{e.class} #{e.message.lines.first}"
            end
          end
        end
      end

      assert_empty failed
      assert_operator count, :>, 500
      assert_empty PrintRequest.ransack(part_name_length_eq: 7).result
      assert_equal 1, PrintRequest.ransack(part_name_start: "Brack").result.size
      assert_equal 1, PrintRequest.ransack(part_name_in: %w[Bracket Clip]).result.size
      assert_empty PrintRequest.ransack(part_name_blank: true).result
    end
  end

  test "a request is listed once however many of its parts match, distinct or not" do
    with_print_queue(@world) do
      two = open_print_request(@world, parts: [ { name: "Left bracket" }, { name: "Right bracket" } ])
      one = open_print_request(@world, by: @world.builder, parts: [ { name: "Bracket" }, { name: "Clip" } ])
      open_print_request(@world, parts: [ { name: "Gear" } ])
      parts = { part_name_i_cont: "bracket" }

      [ {}, { distinct: true } ].each do |options|
        search = ->(query) { PrintRequest.ransack(query).result(**options) }
        assert_equal [ two, one ].sort_by(&:id), search.(parts).sort_by(&:id)
        assert_equal @world.builder, search.(s: "requested_by_name asc").first.requested_by
        assert_equal [ one, two ], search.(parts.merge(s: "requested_by_name asc")).to_a
        assert_equal [ two, one ], search.(parts.merge(s: "requested_by_name desc")).to_a
        assert_equal [ two ], search.(parts.merge(requested_by_name_i_cont: "requester", s: "requested_by_name asc")).to_a

        page = search.(parts.merge(s: "requested_by_name desc")).includes(:print_parts).page(1).per(1)
        assert_equal [ [ two ], 2 ], [ page.to_a, page.total_count ]
        assert_equal 1, search.(part_name_eq: "Clip").size
        assert_equal 3, search.(s: "part_name asc").size, "not something to sort by"
      end
    end
  end

  test "scopes show drafts to their requester only, and a guardian nothing" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      draft = draft_print_request(@world)
      seen = ->(person) { PrintRequestPolicy::Scope.new(person.user, PrintRequest).resolve.to_a }

      assert_equal [ sent, draft ].sort_by(&:id), seen.(@world.requester).sort_by(&:id)
      assert_equal [ sent ], seen.(@world.teammate)
      assert_equal [ sent ], seen.(@world.admin)
      assert_empty seen.(@world.guardian)
      assert_empty PrintFilePolicy::Scope.new(@world.guardian.user, PrintFile).resolve
      assert_equal 1, PrintFilePolicy::Scope.new(@world.teammate.user, PrintFile).resolve.count
    end
  end

  test "someone who leaves the print team loses access, and their unstarted prints and printers go" do
    with_print_queue(@world, prints_requesters: @world.robotics.id) do
      print = print_at(@world, :taken, by: @world.printer_a)
      printer = Printer.create!(name: "Mine", owner: @world.printer_a)

      leave_team(@world.printer_a, @world.printing)

      assert print.reload.given_back?
      assert_not printer.reload.active?
      event = print.print_part.print_request.events.last
      assert_equal [ "given_back", nil, "No longer on the print team" ], [ event.action, event.actor, event.comment ]
      assert_not access(@world.printer_a).may_ask?
      assert_not access(@world.printer_a).sees?(print.print_part.print_request)
    end
  end

  test "teams changed on the person's form count as leaving too" do
    with_print_queue(@world) do
      print = print_at(@world, :taken, by: @world.printer_a)
      @world.printer_a.reload.update!(team_ids: [ @world.robotics.id ])

      assert print.reload.given_back?
    end
  end

  test "a print already started stays with someone who leaves, to hand over" do
    with_print_queue(@world) do
      print = print_at(@world, :printing, by: @world.printer_a)
      leave_team(@world.printer_a, @world.printing)

      assert print.reload.printing?
      assert access(@world.printer_a).sees?(print.print_part.print_request)
      assert PrintJobPolicy.new(@world.printer_a.user, PrintJob).index?
      PrintQueue::Actions.printed(print, by: @world.printer_a)
      PrintQueue::Actions.drop_off(print, by: @world.printer_a, place: print_shelf)
      assert_not access(@world.printer_a).sees?(print.print_part.print_request)
    end
  end

  test "a print started just as its holder leaves stays theirs" do
    with_print_queue(@world) do
      print = print_at(@world, :taken)
      seen_as_taken = PrintJob.find(print.id)
      PrintQueue::Actions.start(print, by: @world.printer_a)

      assert_refused(/isn't finished/) { PrintQueue::Actions.give_back(seen_as_taken, by: nil) }
      assert print.reload.printing?
      PrintQueue::Actions.give_back(print_at(@world, :taken), by: nil)
    end
  end

  test "moving between the print team and a team below it isn't leaving" do
    with_print_queue(@world) do
      print = print_at(@world, :taken, by: @world.printer_a)
      @world.printer_a.reload.update!(team_ids: [ @world.resin.id ])
      assert print.reload.taken?

      join_team(@world.printer_a, @world.printing)
      leave_team(@world.printer_a, @world.resin)
      assert print.reload.taken?
    end
  end
end
