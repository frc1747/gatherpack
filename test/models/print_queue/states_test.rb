require "test_helper"
require "support/print_queue_world"

class PrintQueue::StatesTest < ActiveSupport::TestCase
  include PrintQueueWorld

  setup { @world = build_print_queue_world }

  def actions
    PrintQueue::Actions
  end

  def request_of(print)
    PrintRequest.find(print.print_part.print_request_id)
  end

  test "sending needs a part, a file or link on each, and what it's for" do
    with_print_queue(@world) do
      empty = draft_print_request(@world, parts: [])
      assert_refused(/at least one part/) { actions.submit(empty, by: @world.requester) }

      bare = draft_print_request(@world, parts: [ { name: "Bracket", file: nil }, { name: "Clip" } ])
      assert_refused(/Add a file or a link for Bracket\./) { actions.submit(bare, by: @world.requester) }
      actions.edit_part(bare.print_parts.first, { url: "cad.example/bracket" }, by: @world.requester)
      actions.edit(bare, { purpose: "" }, by: @world.requester)
      assert_refused(/what it's for/) { actions.submit(bare, by: @world.requester) }
      actions.edit(bare, { purpose: "Camera mount" }, by: @world.requester)

      assert_refused { actions.submit(bare, by: @world.teammate) }
      actions.submit(bare, by: @world.requester)
      assert bare.reload.open?
      assert_equal "https://cad.example/bracket", bare.print_parts.first.url
      assert_equal %w[submitted], bare.events.map(&:action)
      assert_refused(/already sent/) { actions.submit(bare, by: @world.requester) }
    end
  end

  test "only web links are kept" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [])
      [ "javascript:alert(1)", "data:text/html,hi", "not a link" ].each do |url|
        assert_refused(/web link/) { actions.add_part(draft, { name: "Bracket", url: url }, by: @world.requester) }
      end
    end
  end

  test "requests are numbered in the order they're made" do
    with_print_queue(@world) do
      first = draft_print_request(@world)
      second = draft_print_request(@world)
      assert_operator second.number, :>, first.number
      assert_equal "##{first.number}", first.number_text
    end
  end

  test "a print goes from taken to collected, and the request is done" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      words = [ print_request.state_words ]
      print = actions.take(print_request, by: @world.printer_a, expected_on: Date.current).first
      words << request_of(print).state_words
      actions.start(print, by: @world.printer_a)
      assert_equal print.print_part.current_file, print.print_file
      actions.printed(print, by: @world.printer_a, grams: "12.5", filament_owner: "own")
      actions.drop_off(print, by: @world.printer_a, place: print_shelf)
      words << request_of(print).state_words
      actions.collect(print, by: @world.requester)
      words << request_of(print).state_words

      assert_equal [ "Waiting for someone to print it", "Being printed", "Ready to pick up", "Done" ], words
      print.reload
      assert_equal [ 12.5, "own" ], [ print.grams, print.filament_owner ]
      assert [ print.taken_at, print.started_at, print.printed_at, print.ready_at, print.collected_at ].all?
      assert request_of(print).finished_at
      assert_equal %w[submitted taken started printed dropped_off collected done], request_of(print).events.map(&:action)
    end
  end

  test "start can be skipped, and the version printed is still recorded" do
    with_print_queue(@world) do
      print = print_at(@world, :taken)
      actions.printed(print, by: @world.printer_a)
      assert_equal print.print_part.current_file, print.reload.print_file
    end
  end

  test "steps out of order, or by someone else, are refused" do
    with_print_queue(@world) do
      taken = print_at(@world, :taken)
      printed = print_at(@world, :printed)
      collected = print_at(@world, :collected)
      a = @world.printer_a

      assert_refused { actions.drop_off(taken, by: a, place: print_shelf) }
      assert_refused { actions.collect(taken, by: @world.requester) }
      assert_refused { actions.collect(printed, by: @world.requester) }
      assert_refused { actions.start(printed, by: a) }
      assert_refused { actions.printed(printed, by: a) }
      assert_refused { actions.give_back(printed, by: a) }
      assert_refused { actions.drop_off(collected, by: a, place: print_shelf) }
      assert_refused { actions.change_expected(collected, by: a, on: Date.tomorrow) }
      assert_refused(/Say where/) { actions.drop_off(printed, by: a, place: nil) }
      [ @world.printer_b, @world.print_manager, @world.requester, nil ].each do |person|
        assert_refused(/Someone else/) { actions.start(taken, by: person) }
        assert_refused(/Someone else/) { actions.printed(taken, by: person) }
        assert_refused(/Someone else/) { actions.drop_off(printed, by: person, place: print_shelf) } unless person == @world.print_manager
        assert_refused(/Someone else/) { actions.change_expected(taken, by: person, on: Date.tomorrow) }
      end
      ready = print_at(@world, :ready)
      assert_refused { actions.collect(ready, by: @world.teammate) }
      assert_refused { actions.collect(ready, by: a) }
    end
  end

  test "a manager can drop off a finished print for whoever has it" do
    with_print_queue(@world) do
      { print_shelf => "ready", handed_over_place => "collected" }.each do |place, status|
        print = print_at(@world, :printed)
        actions.drop_off(print, by: @world.print_manager, place: place)

        assert_equal [ status, @world.printer_a ], [ print.reload.status, print.person ]
        event = request_of(print).events.find { |entry| entry.action.in?(%w[dropped_off handed_over]) }
        assert_equal [ @world.print_manager, [ @world.printer_a ] ], [ event.actor, event.print_people ]
      end
    end
  end

  test "handed over counts as collected" do
    with_print_queue(@world) do
      print = print_at(@world, :printed)
      actions.drop_off(print, by: @world.printer_a, place: handed_over_place)

      assert print.reload.collected?
      assert_nil print.ready_at
      assert request_of(print).done?
      assert_equal %w[handed_over done], request_of(print).events.last(2).map(&:action)
    end
  end

  test "several prints are dropped off together, with one entry for each request" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 2 }, { name: "Clip", quantity: 1 } ])
      prints = actions.take(print_request, by: @world.printer_a, expected_on: Date.current)
      other = print_at(@world, :taken)
      (prints + [ other ]).each { |print| actions.printed(print, by: @world.printer_a) }
      seen = []
      ActiveSupport::Notifications.subscribed(->(*, payload) { seen << payload[:event] }, "print_request_event.gatherpack") do
        actions.drop_off(prints + [ other ], by: @world.printer_a, place: print_shelf)
      end

      assert_equal [ [ "dropped_off", 1 ], [ "dropped_off", 2 ] ], seen.map { |event| [ event.action, event.prints.size ] }.sort
      late = print_at(@world, :taken)
      assert_refused(/1 × Bracket isn't printed yet/) { actions.drop_off([ late, print_at(@world, :printed) ], by: @world.printer_a, place: print_shelf) }
    end
  end

  test "fewer good than taken: the rest are printed again by the same person" do
    with_print_queue(@world) do
      print = print_at(@world, :printing, quantity: 3)
      assert_refused(/what happens to the rest/) { actions.printed(print, by: @world.printer_a, good: 2) }
      assert_refused(/0 to 3/) { actions.printed(print, by: @world.printer_a, good: 4) }
      actions.printed(print, by: @world.printer_a, good: "2", rest: "again")

      assert_equal [ [ "printed", 2 ], [ "taken", 1 ] ], print.print_part.reload.print_jobs.map { |job| [ job.status, job.quantity ] }.sort
      assert_equal [ @world.printer_a ], print.print_part.print_jobs.map(&:person).uniq
      assert_equal 0, print.print_part.still_to_print
    end
  end

  test "fewer good than taken: the rest go back in the queue" do
    with_print_queue(@world) do
      print = print_at(@world, :printing, quantity: 3)
      actions.printed(print, by: @world.printer_a, good: 2, rest: :queue)

      assert_equal [ "printed", 2 ], [ print.reload.status, print.quantity ]
      assert_equal 1, print.print_part.reload.still_to_print
    end
  end

  test "none came out: it's theirs to try again, or back in the queue with its grams" do
    with_print_queue(@world) do
      print = print_at(@world, :printing, quantity: 2)
      actions.printed(print, by: @world.printer_a, good: 0, rest: :again, grams: 10)
      assert_equal [ "taken", nil ], [ print.reload.status, print.started_at ]

      actions.printed(print, by: @world.printer_a, good: 0, rest: :queue, grams: 5)
      assert_equal [ "given_back", 15 ], [ print.reload.status, print.grams ]
      assert_equal 2, print.print_part.reload.still_to_print
      assert_refused(/Grams/) { actions.printed(print_at(@world, :taken), by: @world.printer_a, grams: "NaN") }
    end
  end

  test "a problem with some of a print puts that many back and leaves the rest" do
    with_print_queue(@world) do
      print = print_at(@world, :collected, quantity: 3)
      assert request_of(print).done?
      rejected = actions.problem(print, by: @world.requester, quantity: 1, comment: "Snapped", fix: :again)

      assert_equal [ "rejected", 1, "Snapped" ], [ rejected.status, rejected.quantity, rejected.note ]
      assert_equal [ "collected", 2 ], [ print.reload.status, print.quantity ]
      assert request_of(print).open?, "reopened"
      assert_nil request_of(print).finished_at
      assert_equal 1, print.print_part.reload.still_to_print
      assert_equal [ request_of(print) ], PrintRequest.to_take.to_a
      assert_equal [ @world.printer_a ], request_of(print).events.last.print_people
    end
  end

  test "a problem with the design holds the part until a new version is added" do
    with_print_queue(@world) do
      print = print_at(@world, :ready)
      part = print.print_part
      actions.problem(print, by: @world.requester, comment: "Holes too small", fix: "design")

      assert part.reload.waiting_for_file?
      assert_equal [ 1, 0 ], [ part.still_to_print, part.to_take ]
      assert_empty PrintRequest.to_take
      assert_refused(/being fixed/) { actions.take(request_of(print), by: @world.printer_b, expected_on: Date.current, parts: { part.id => 1 }) }

      assert_equal "Waiting for a new file", request_of(print).state_words
      [ nil, {} ].each do |parts|
        assert_refused("The design of Bracket is being fixed.") { actions.take(request_of(print), by: @world.printer_b, expected_on: Date.current, parts: parts) }
      end

      actions.replace_file(part, print_upload("cube.3mf"), by: @world.requester)
      assert_equal [ request_of(print) ], PrintRequest.to_take.to_a
      assert_equal "Waiting for someone to print it", request_of(print).state_words
    end
  end

  test "it's waiting for a file only when nothing else is going on" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket" }, { name: "Clip" } ])
      prints = actions.take(print_request, by: @world.printer_a, expected_on: Date.current)
      prints.each { |print| actions.printed(print, by: @world.printer_a) }
      actions.drop_off(prints, by: @world.printer_a, place: print_shelf)
      actions.problem(prints.first, by: @world.requester, comment: "Holes too small", fix: :design)
      assert_equal "Ready to pick up (1 of 2)", print_request.reload.state_words

      actions.collect(prints.last, by: @world.requester)
      assert_equal "Waiting for a new file", print_request.reload.state_words
    end
  end

  test "a part already printed needs no file, but its link can't be taken away" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "One" }, { name: "Two" }, { name: "Three", file: nil, url: "https://cad.example/three" } ])
      one, two, three = print_request.print_parts.to_a
      prints = actions.take(print_request, by: @world.printer_a, expected_on: Date.current)
      prints.each { |print| actions.printed(print, by: @world.printer_a) }
      actions.drop_off(prints, by: @world.printer_a, place: handed_over_place)
      [ one, two ].each { |part| part.current_file.file.purge }
      actions.problem(prints.first, by: @world.requester, comment: "Snapped")
      actions.replace_file(one, print_upload, by: @world.requester)

      actions.edit_part(two, { note: "Fits well" }, by: @world.requester)
      assert_refused(/file or a link for Two/) { actions.edit_part(two, { quantity: 2 }, by: @world.requester) }
      assert_refused(/file or a link for Three/) { actions.edit_part(three, { url: "" }, by: @world.requester) }
      actions.ask_for_changes(print_request, by: @world.printer_a, comment: "Thicker, please")
      actions.resubmit(print_request, by: @world.requester)
      assert print_request.reload.open?
    end
  end

  test "problems are refused without a reason, from others, too early or once a request is over" do
    with_print_queue(@world) do
      ready = print_at(@world, :ready, quantity: 2)
      assert_refused(/what's wrong/) { actions.problem(ready, by: @world.requester, comment: " ") }
      assert_refused(/1 to 2/) { actions.problem(ready, by: @world.requester, comment: "Bent", quantity: 3) }
      assert_refused { actions.problem(ready, by: @world.teammate, comment: "Bent") }
      assert_refused(/once the print is ready/) { actions.problem(print_at(@world, :printed), by: @world.requester, comment: "Bent") }

      part_left = open_print_request(@world, parts: [ { name: "Bracket", quantity: 2 } ])
      print = actions.take(part_left, by: @world.printer_a, expected_on: Date.current, parts: { part_left.print_parts.first.id => 1 }).first
      actions.printed(print, by: @world.printer_a)
      actions.cancel(part_left, by: @world.requester)
      actions.drop_off(print, by: @world.printer_a, place: print_shelf)
      assert_refused(/is over/) { actions.problem(print, by: @world.requester, comment: "Bent") }
      actions.collect(print, by: @world.requester)
      assert part_left.reload.cancelled?, "handing over never reopens it"
    end
  end

  test "changes: back to the requester, taken prints carry on, then sent again" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 2 } ])
      part = print_request.print_parts.first
      print = actions.take(print_request, by: @world.printer_a, expected_on: Date.current, parts: { part.id => 1 }).first
      sent_at = print_request.reload.submitted_at

      assert_refused(/what needs to change/) { actions.ask_for_changes(print_request, by: @world.printer_b, comment: "") }
      assert_refused { actions.ask_for_changes(print_request, by: @world.teammate, comment: "Too thin") }
      actions.ask_for_changes(print_request, by: @world.printer_b, comment: "Too thin")
      assert_equal "Needs changes", print_request.reload.state_words
      assert_empty PrintRequest.to_take
      assert_refused(/isn't in the queue/) { actions.take(print_request, by: @world.printer_b, expected_on: Date.current) }
      actions.start(print, by: @world.printer_a)

      assert_refused { actions.resubmit(print_request, by: @world.teammate) }
      actions.resubmit(print_request, by: @world.requester, comment: "Thicker now")
      assert print_request.reload.open?
      assert_equal sent_at, print_request.submitted_at, "keeps its place"
    end
  end

  test "declining is for managers, and stops prints not finished" do
    with_print_queue(@world) do
      print = print_at(@world, :printing)
      [ @world.printer_a, @world.requester ].each { |person| assert_refused { actions.decline(request_of(print), by: person) } }
      actions.decline(request_of(print), by: @world.print_manager, comment: "Not something we print")

      assert request_of(print).declined?
      assert print.reload.given_back?
      assert_equal [ @world.printer_a ], request_of(print).events.last.print_people
      assert_refused { actions.decline(request_of(print), by: @world.print_manager) }
    end
  end

  test "cancelling is open until everything is ready" do
    with_print_queue(@world) do
      print = print_at(@world, :printed)
      assert_refused { actions.cancel(request_of(print), by: @world.print_manager) }
      ready = print_at(@world, :ready)
      assert_refused(/Everything is ready/) { actions.cancel(request_of(ready), by: @world.requester) }

      actions.cancel(request_of(print), by: @world.requester)
      assert request_of(print).cancelled?
      assert print.reload.printed?, "can still be handed over"
      actions.drop_off(print, by: @world.printer_a, place: handed_over_place)
      assert request_of(print).cancelled?
      assert_refused(/can't be changed/) { actions.edit(request_of(print), { purpose: "Else" }, by: @world.requester) }
    end
  end

  test "a quantity can't go below what's taken, and lowering it to that can finish the request" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 5 } ])
      part = print_request.print_parts.first
      print = actions.take(print_request, by: @world.printer_a, expected_on: Date.current, parts: { part.id => 3 }).first

      assert_refused(/3 of Bracket are already taken/) { actions.edit_part(part, { quantity: 2 }, by: @world.requester) }
      actions.edit_part(part, { quantity: 4 }, by: @world.requester)
      assert_equal 1, part.reload.still_to_print
      assert_equal [ @world.printer_a ], print_request.events.last.print_people

      actions.printed(print, by: @world.printer_a)
      actions.drop_off(print, by: @world.printer_a, place: handed_over_place)
      assert print_request.reload.open?, "one still to print"
      actions.edit_part(part, { quantity: 3 }, by: @world.requester)
      assert print_request.reload.done?
    end
  end

  test "done only once every print is collected" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 1 }, { name: "Clip", quantity: 1 } ])
      prints = actions.take(print_request, by: @world.printer_a, expected_on: Date.current)
      prints.each { |print| actions.printed(print, by: @world.printer_a) }
      actions.drop_off(prints, by: @world.printer_a, place: print_shelf)
      actions.collect(prints.first, by: @world.requester)
      assert_equal "Ready to pick up (1 of 2)", print_request.reload.state_words
      actions.follow(print_request, by: @world.follower)
      actions.collect(prints.last, by: @world.follower)
      assert print_request.reload.done?
    end
  end

  test "the site can collect prints left waiting, but a signed-out person can't" do
    with_print_queue(@world) do
      print = print_at(@world, :ready)
      actions.collect(print, by: nil)
      assert request_of(print).done?
      assert_nil request_of(print).events.last.actor
      assert_refused { actions.comment(request_of(print), by: nil, comment: "Hi") }
    end
  end

  test "changing the expected date is recorded once" do
    with_print_queue(@world) do
      print = print_at(@world, :taken)
      2.times { actions.change_expected(print, by: @world.printer_a, on: Date.current + 3) }
      changed = request_of(print).events.where(action: "expected_changed")
      assert_equal [ [ Date.current.iso8601, (Date.current + 3).iso8601 ] ], changed.map { |event| event.field_changes["expected_on"] }
    end
  end

  test "editing records what changed by name, but not in a draft" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      actions.edit_part(draft.print_parts.first, { print_material_id: PrintMaterial.find_by!(name: "PLA").id }, by: @world.requester)
      assert_empty draft.events
      actions.submit(draft, by: @world.requester)
      actions.edit_part(draft.reload.print_parts.first, { print_material_id: PrintMaterial.find_by!(name: "PETG").id, walls: 4 }, by: @world.requester)

      assert_equal({ "print_material" => %w[PLA PETG], "walls" => [ nil, 4 ] }, draft.events.last.field_changes)
      assert_refused { actions.edit_part(draft.print_parts.first, { print_material_id: SecureRandom.uuid }, by: @world.requester) }
      assert_refused { actions.edit_part(draft.print_parts.first, { name: "Mine" }, by: @world.teammate) }
    end
  end

  test "parts come off until someone has printed them, but one always stays" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket" }, { name: "Clip" } ])
      bracket, clip = print_request.print_parts.to_a
      print = actions.take(print_request, by: @world.printer_a, expected_on: Date.current, parts: { bracket.id => 1 }).first
      assert_refused(/already taken Bracket/) { actions.remove_part(bracket, by: @world.requester) }

      actions.give_back(print, by: @world.printer_a)
      actions.remove_part(bracket, by: @world.requester)
      assert_equal [ clip ], print_request.reload.print_parts.to_a
      assert_equal "Bracket", print_request.events.last.field_changes["removed"]
      assert_refused(/at least one part/) { actions.remove_part(clip, by: @world.requester) }
    end
  end

  test "a part someone used filament on stays, for the filament report" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket" }, { name: "Clip" } ])
      bracket, clip = print_request.print_parts.to_a
      failed, untried = actions.take(print_request, by: @world.printer_a, expected_on: Date.current)
      actions.printed(failed, by: @world.printer_a, good: 0, rest: :queue, grams: 120, filament_owner: "own")
      actions.give_back(untried, by: @world.printer_a)

      assert_refused(/already used filament on Bracket/) { actions.remove_part(bracket, by: @world.requester) }
      assert_equal 120, failed.reload.grams
      actions.remove_part(clip, by: @world.requester)
      assert_equal [ bracket ], print_request.reload.print_parts.to_a
    end
  end

  test "the requester or a manager keeps a request's files, over or not" do
    with_print_queue(@world) do
      print_request = request_of(print_at(@world, :collected))
      actions.keep_files(print_request, by: @world.requester)
      assert print_request.reload.keep_files?
      actions.keep_files(print_request, by: @world.print_manager, on: false)
      assert_not print_request.reload.keep_files?

      kept = print_request.events.where(action: "files_kept")
      assert_equal [ [ @world.requester, [ false, true ] ], [ @world.print_manager, [ true, false ] ] ],
        kept.map { |event| [ event.actor, event.field_changes["keep_files"] ] }
      [ @world.printer_a, @world.teammate, @world.guardian, nil ].each do |person|
        assert_refused { actions.keep_files(print_request, by: person) }
      end
    end
  end

  test "flags take what a form sends, and only a change is recorded" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      manager = @world.print_manager
      assert_no_difference -> { print_request.events.count } do
        [ nil, "", "false", "0", false ].each do |off|
          actions.set_do_first(print_request, by: manager, on: off)
          actions.keep_files(print_request, by: manager, on: off)
        end
      end

      assert_difference -> { print_request.events.count }, 1 do
        [ "1", "true", true ].each { |on| actions.set_do_first(print_request, by: manager, on: on) }
      end
      assert print_request.reload.do_first?
      assert_equal({ "do_first" => [ false, true ] }, print_request.events.last.field_changes)
      actions.set_do_first(print_request, by: manager, on: nil)
      assert_not print_request.reload.do_first?
    end
  end

  test "a request holds 30 parts" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [])
      30.times { |n| draft.print_parts.create!(name: "Part #{n}", position: n) }
      assert_refused(/30 parts/) { actions.add_part(draft, { name: "One more" }, by: @world.requester) }
    end
  end

  test "drafts are deleted; anything sent is kept with its timeline" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      assert_refused { actions.discard_draft(draft, by: @world.teammate) }
      actions.discard_draft(draft, by: @world.requester)
      assert_not PrintRequest.exists?(draft.id)

      sent = open_print_request(@world)
      assert_refused(/Cancel the request/) { actions.discard_draft(sent, by: @world.requester) }
      assert_raises(ActiveRecord::ReadOnlyRecord) { sent.events.first.update!(comment: "Else") }
      assert_raises(ActiveRecord::ReadOnlyRecord) { sent.events.first.destroy }
    end
  end

  test "comments and following are for people who see the request" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      actions.comment(print_request, by: @world.teammate, comment: "Same bracket as mine?")
      assert_refused(/Write a comment/) { actions.comment(print_request, by: @world.teammate, comment: " ") }
      assert_refused { actions.comment(print_request, by: @world.guardian, comment: "Hi") }
      assert_refused { actions.follow(print_request, by: @world.guardian) }
      assert_refused { actions.follow(print_request, by: @world.requester) }
      2.times { actions.follow(print_request, by: @world.follower) }
      assert_equal [ @world.follower ], print_request.reload.followers.to_a
      actions.unfollow(print_request, by: @world.follower)
      assert_empty print_request.reload.followers
    end
  end

  test "a duplicate is a draft with the same parts and the current files" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 2, note: "Two halves" }, { name: "Clip", file: "cube.3mf" } ])
      bracket, clip = print_request.print_parts.to_a
      actions.replace_file(bracket, print_upload("cube-text.stl"), by: @world.requester)
      actions.add_file(bracket, print_upload("drawing.png"), by: @world.requester)
      clip.current_file.file.purge

      copy = actions.duplicate(print_request, by: @world.teammate)
      assert copy.draft?
      assert_equal @world.teammate, copy.requested_by
      assert_equal "Bracket (copy)", copy.title
      assert_equal [ [ "Bracket", 2, "Two halves" ], [ "Clip", 1, nil ] ], copy.print_parts.map { |part| [ part.name, part.quantity, part.note ] }
      assert_equal [ [ "cube-text.stl", 1 ], [ "drawing.png", 1 ] ], copy.print_parts.first.print_files.map { |file| [ file.filename, file.version ] }
      assert_not copy.print_parts.last.design?, "its file was cleared"

      bracket.reload.current_file.file.purge_later
      assert copy.print_parts.first.current_file.file.download.present?, "the copy keeps the file"
      assert_refused { actions.duplicate(print_request, by: @world.guardian) }
    end
  end

  test "hooks run for the request and for each print" do
    with_print_queue(@world) do
      PrintQueue::HOOK_EVENTS.each do |event|
        Hook.create!(name: event, event: event, code: "ActiveSupport::Notifications.instrument('print_hook.test', event: '#{event}', model: model)")
      end
      ran = []
      ActiveSupport::Notifications.subscribed(->(*, payload) { ran << [ payload[:event], payload[:model].class.name ] }, "print_hook.test") do
        print = print_at(@world, :collected)
        actions.problem(print, by: @world.requester, comment: "Bent")
        actions.decline(request_of(print), by: @world.admin)
      end

      assert_equal [ [ "print_requests - submitted", "PrintRequest" ], [ "print_jobs - taken", "PrintJob" ], [ "print_jobs - ready", "PrintJob" ],
        [ "print_requests - done", "PrintRequest" ], [ "print_jobs - problem", "PrintJob" ], [ "print_requests - declined", "PrintRequest" ] ], ran
      assert_empty (PrintQueue::HOOK_EVENTS + [ "print_requests - create", "printers - update" ]) - Hook.catalog
    end
  end
end
