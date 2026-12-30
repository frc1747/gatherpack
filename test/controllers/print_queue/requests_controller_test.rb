require "test_helper"
require "support/print_queue_world"

class PrintQueue::RequestsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include PrintQueueWorld

  setup do
    host! "localhost"
    @world = build_print_queue_world
  end

  # A page that isn't found drops the sign-in, so sign in again after one.
  def as(person)
    sign_out :user
    sign_in person.user if person
  end

  # -- Who gets in -------------------------------------------------------------

  test "everyone who can ask sees a sent request; a guardian and someone signed out don't" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      PrintQueue::Actions.follow(print_request, by: @world.follower)

      (@world.people - [ @world.guardian ]).each do |person|
        as person
        get print_queue_request_path(print_request)
        assert_response :success, person.first_name
        get download_all_print_queue_request_path(print_request)
        assert_response :success, person.first_name
      end

      as @world.guardian
      get print_queue_request_path(print_request)
      assert_response :not_found
      as @world.guardian
      get download_all_print_queue_request_path(print_request)
      assert_response :not_found
      as @world.guardian
      [ print_queue_requests_path, new_print_queue_request_path ].each do |path|
        get path
        assert_redirected_to root_path
      end

      as nil
      [ print_queue_requests_path, new_print_queue_request_path, print_queue_request_path(print_request),
        edit_print_queue_request_path(print_request), download_all_print_queue_request_path(print_request) ].each do |path|
        get path
        assert_redirected_to new_user_session_path
      end
    end
  end

  test "a draft is its requester's alone" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      [ @world.teammate, @world.printer_a, @world.print_manager, @world.admin ].each do |person|
        [ print_queue_request_path(draft), edit_print_queue_request_path(draft), download_all_print_queue_request_path(draft) ].each do |path|
          as person
          get path
          assert_response :not_found, person.first_name
        end
        as person
        get print_queue_requests_path(show: "all")
        assert_select "tr##{dom_id_for(draft)}", count: 0
      end
      as @world.requester
      get print_queue_request_path(draft)
      assert_response :success
    end
  end

  # Each change, by everyone: only those named get through.
  test "each action is refused to those it isn't for" do
    open_actions = {
      cancel: %i[requester],
      decline: %i[print_manager club_manager admin],
      ask_for_changes: %i[printer_a print_manager club_manager admin],
      comment: %i[requester follower teammate printer_a print_manager club_manager admin],
      follow: %i[teammate printer_a print_manager club_manager admin],
      do_first: %i[print_manager club_manager admin],
      keep_files: %i[requester print_manager club_manager admin],
      duplicate: %i[requester follower teammate printer_a print_manager club_manager admin]
    }
    people = %i[requester follower teammate printer_a print_manager club_manager admin guardian]
    with_print_queue(@world) do
      open_actions.each do |action, allowed|
        people.each do |name|
          print_request = open_print_request(@world)
          PrintQueue::Actions.follow(print_request, by: @world.follower)
          before = PrintRequestEvent.count + PrintRequest.count
          as @world[name]
          PrintQueue::Current.reset
          post public_send(:"#{action}_print_queue_request_path", print_request), params: { comment: "Because" }
          changed = PrintRequestEvent.count + PrintRequest.count > before
          next if action == :follow && name == :follower # already does

          assert_equal allowed.include?(name), changed, "#{action} by #{name}"
        end
      end
    end
  end

  test "only the requester edits, sends or deletes" do
    with_print_queue(@world) do
      sent = open_print_request(@world)
      PrintQueue::Actions.ask_for_changes(sent, by: @world.printer_a, comment: "Too thin")
      [ @world.follower, @world.teammate, @world.printer_a, @world.print_manager, @world.admin ].each do |person|
        as person
        get edit_print_queue_request_path(sent)
        assert_redirected_to root_path
        patch print_queue_request_path(sent), params: { print_request: { purpose: "Mine now" } }
        assert_redirected_to root_path
        post resubmit_print_queue_request_path(sent)
        assert_redirected_to root_path
        delete print_queue_request_path(sent)
        assert_redirected_to root_path
      end
      assert_equal [ "Holds the camera", "changes_requested" ], sent.reload.values_at(:purpose, :status)

      as @world.requester
      post resubmit_print_queue_request_path(sent)
      assert_redirected_to print_queue_request_path(sent)
      assert sent.reload.open?
    end
  end

  test "submit is the requester's alone" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      %i[follower teammate printer_a print_manager club_manager admin guardian].each do |name|
        as @world[name]
        post submit_print_queue_request_path(draft)
        assert_response :not_found, name.to_s
      end
      as nil
      post submit_print_queue_request_path(draft)
      assert_redirected_to new_user_session_path
      assert draft.reload.draft?

      as @world.requester
      post submit_print_queue_request_path(draft)
      assert_redirected_to print_queue_request_path(draft)
      assert draft.reload.open?
      post submit_print_queue_request_path(draft)
      assert_redirected_to root_path
    end
  end

  test "only someone following stops following" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      PrintQueue::Actions.follow(print_request, by: @world.follower)
      %i[requester teammate printer_a print_manager club_manager admin guardian].each do |name|
        as @world[name]
        delete follow_print_queue_request_path(print_request)
        assert_response name == :guardian ? :not_found : :redirect, name.to_s
      end
      assert_equal [ @world.follower ], print_request.reload.followers.to_a
      as @world.follower
      delete follow_print_queue_request_path(print_request)
      assert_redirected_to print_queue_request_path(print_request)
      assert_empty print_request.reload.followers
    end
  end

  test "signed out, nothing can be changed" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      PrintQueue::Actions.follow(print_request, by: @world.follower)
      before = [ print_request.reload.attributes, PrintRequest.count, PrintRequestEvent.count ]
      as nil
      changes = %i[submit resubmit cancel decline ask_for_changes comment follow do_first keep_files duplicate].map do |action|
        -> { post public_send(:"#{action}_print_queue_request_path", print_request), params: { comment: "Because" } }
      end
      changes << -> { delete follow_print_queue_request_path(print_request) }
      changes << -> { delete print_queue_request_path(print_request) }
      changes << -> { patch print_queue_request_path(print_request), params: { print_request: { purpose: "Mine" } } }
      changes << -> { post print_queue_requests_path, params: { print_request: { purpose: "Mine" } } }
      changes.each do |change|
        change.call
        assert_redirected_to new_user_session_path
      end
      assert_equal before, [ print_request.reload.attributes, PrintRequest.count, PrintRequestEvent.count ]
    end
  end

  test "nothing while the feature is off" do
    with_print_queue(@world, feature_print_queue: "false") do
      as @world.requester
      get print_queue_requests_path
      assert_redirected_to root_path
    end
  end

  test "until a print team is chosen, admins are pointed to Setup" do
    with_print_queue(@world, prints_team: "") do
      as @world.admin
      [ print_queue_requests_path, new_print_queue_request_path ].each do |path|
        get path
        assert_select "a[href=?]", print_queue_settings_path, text: "Choose who prints first"
      end
      as @world.requester
      get print_queue_requests_path
      assert_redirected_to root_path
    end
  end

  # -- The list ----------------------------------------------------------------

  test "opens on My requests for someone with any, else on Open" do
    with_print_queue(@world) do
      mine = open_print_request(@world, title: "Camera mount")
      as @world.requester
      get print_queue_requests_path
      assert_select "select[name=show] option[selected]", "My requests"
      assert_rows mine

      as @world.teammate
      get print_queue_requests_path
      assert_select "select[name=show] option[selected]", "Open"
      assert_rows mine
      PrintQueue::Actions.cancel(mine, by: @world.requester)
      get print_queue_requests_path
      assert_rows
      get print_queue_requests_path(show: "all")
      assert_rows mine
      assert_select "td", "Cancelled"
    end
  end

  test "My requests holds drafts and those they follow, and a draft opens its form" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      followed = open_print_request(@world, by: @world.teammate)
      PrintQueue::Actions.follow(followed, by: @world.requester)
      open_print_request(@world, by: @world.teammate)
      as @world.requester
      get print_queue_requests_path
      assert_rows draft, followed
      assert_select "a[href=?]", edit_print_queue_request_path(draft)
    end
  end

  test "searches by number, name, part, purpose and requester, one row each" do
    with_print_queue(@world) do
      hit = open_print_request(@world, title: "Camera mount", purpose: "Takes hits",
        parts: [ { name: "Bracket left" }, { name: "Bracket right" } ])
      other = open_print_request(@world, by: @world.teammate, title: "Badge", purpose: "A gift", parts: [ { name: "Plate" } ])
      as @world.follower
      [ "##{hit.number}", hit.number.to_s, "camera", "bracket", "takes h", "requester ex" ].each do |text|
        get print_queue_requests_path(show: "all", search: text)
        assert_response :success
        assert_rows hit
      end
      get print_queue_requests_path(show: "all", search: "nothing like it")
      assert_rows
      assert_select "p", "Nothing here yet."

      get print_queue_requests_path(show: "all", search: "a", q: { s: "requested_by_name desc" })
      assert_equal [ other, hit ].map { |row| dom_id_for(row) }, css_select("tbody tr:not([data-row-details])").map { |row| row["id"] }
      # Sorting keeps the search.
      assert_select "th a[href*=?]", "search=a"
      get print_queue_requests_path(show: "all", q: { s: "number asc" })
      assert_equal [ hit, other ].map { |row| dom_id_for(row) }, css_select("tbody tr:not([data-row-details])").map { |row| row["id"] }
    end
  end

  test "digits find a number or a name; with # only the number" do
    with_print_queue(@world) do
      first = open_print_request(@world)
      named = open_print_request(@world, title: "#{first.number} bearing holder")
      as @world.requester
      get print_queue_requests_path(show: "all", search: first.number.to_s)
      assert_rows first, named
      get print_queue_requests_path(show: "all", search: "##{first.number}")
      assert_rows first
      # Still only among those the search is limited to.
      get print_queue_requests_path(show: "done", search: first.number.to_s)
      assert_rows
    end
  end

  test "How strong? shows what each strength is good for, after Not sure" do
    with_print_queue(@world) do
      as @world.requester
      get edit_print_queue_request_path(draft_print_request(@world))
      assert_equal [ "Not sure", "Just for looks: models, mockups, test fits", "Normal: most parts", "Strong: takes load or hits" ],
        css_select("select[name$='[print_strength_id]'] option").map(&:text)
    end
  end

  test "without script, Remove asks before it removes" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Left" }, { name: "Right" } ])
      left, right = print_request.print_parts.to_a
      extra = PrintQueue::Actions.add_file(right, print_upload("drawing.png"), by: @world.requester)
      as @world.requester
      patch print_queue_request_path(print_request), params: { ask_remove_part: left.id }
      follow_redirect!
      assert_select ".alert p", "Remove Left and its files? This happens right away and can't be undone."
      assert_select ".alert button[name=remove_part][value=?]", left.id
      assert PrintPart.exists?(left.id)

      patch print_queue_request_path(print_request), params: { ask_remove_file: extra.id }
      follow_redirect!
      assert_select "details[open] .alert p", /\ARemove drawing\.png from Right\?/
      assert_select ".alert button[name=remove_file][value=?]", extra.id
      assert PrintFile.exists?(extra.id)
    end
  end

  test "sorts by requester with pages, and with a search" do
    with_print_queue(@world) do
      first = open_print_request(@world, by: @world.builder, title: "Camera mount", parts: [ { name: "Bracket" }, { name: "Bracket two" } ])
      (Kaminari.config.default_per_page + 1).times do |index|
        PrintRequest.create!(requested_by: @world.teammate, purpose: "Spare", status: :open, submitted_at: Time.current, title: "Spare #{index}")
      end
      as @world.requester
      get print_queue_requests_path(show: "all", q: { s: "requested_by_name asc" })
      assert_response :success
      assert_equal Kaminari.config.default_per_page, css_select("tbody tr:not([data-row-details])").size
      assert_equal dom_id_for(first), css_select("tbody tr:not([data-row-details])").first["id"]
      assert_select ".pagination a[href*=?]", "page=2"
      get print_queue_requests_path(show: "all", page: 2, q: { s: "requested_by_name asc" })
      assert_equal 2, css_select("tbody tr:not([data-row-details])").size

      get print_queue_requests_path(show: "all", search: "spare", q: { s: "requested_by_name desc" })
      assert_equal Kaminari.config.default_per_page, css_select("tbody tr:not([data-row-details])").size
      assert_select ".pagination a[href*=?]", "search=spare"
      get print_queue_requests_path(show: "all", search: "bracket", q: { s: "requested_by_name desc" })
      assert_rows first
    end
  end

  test "the list asks no more queries for more requests" do
    with_print_queue(@world) do
      as @world.teammate
      open_print_request(@world)
      get print_queue_requests_path(show: "all")
      few = count_queries { get print_queue_requests_path(show: "all") }
      4.times { open_print_request(@world, parts: [ { name: "A" }, { name: "B" } ]) }
      assert_operator count_queries { get print_queue_requests_path(show: "all") }, :<=, few
    end
  end

  # -- The form ----------------------------------------------------------------

  test "without script, files, a link and the fields all go with the form" do
    with_print_queue(@world) do
      as @world.requester
      get new_print_queue_request_path
      assert_response :success
      assert_select "input[type=file][multiple][name=?]", "print_request[files][]"

      post print_queue_requests_path, params: { print_request: { purpose: "Holds the camera", needed_by: Date.current.iso8601, asap: "1",
        files: [ "", print_upload("cube-binary.stl", as: "left.stl"), print_upload("cube.3mf", as: "right.3mf") ],
        link: { url: "models.example/part/3", name: "Knob" } } }
      draft = PrintRequest.find_by!(requested_by: @world.requester)
      assert_redirected_to edit_print_queue_request_path(draft)
      assert_equal %w[left right Knob], draft.print_parts.map(&:name)
      assert_equal "https://models.example/part/3", draft.print_parts.last.url
      assert_equal [ Date.current, true ], [ draft.needed_by, draft.asap ]

      part = draft.print_parts.first
      petg = PrintMaterial.find_by!(name: "PETG")
      patch print_queue_request_path(draft), params: { send_request: "1", print_request: { purpose: "Holds the camera", asap: "0",
        needed_by: 5.days.from_now.to_date.iso8601, parts: { part.id => { name: "Left bracket", quantity: "4", print_material_id: petg.id,
          walls: "5", units: "inches", extras: [ print_upload("drawing.pdf") ] } } } }
      assert_redirected_to print_queue_request_path(draft)
      assert draft.reload.open?
      part.reload
      assert_equal [ "Left bracket", 4, petg.id, 5, "inches" ], part.values_at(:name, :quantity, :print_material_id, :walls, :units)
      assert_equal [ "drawing.pdf" ], part.extra_files.map(&:filename)
      assert_equal [ 5.days.from_now.to_date, false ], [ draft.needed_by, draft.asap ]
    end
  end

  test "a refused field keeps what was typed and saves nothing" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [ { name: "One" }, { name: "Two" }, { name: "Three" } ])
      one, two, three = draft.print_parts.to_a
      as @world.requester
      patch print_queue_request_path(draft), params: { print_request: { purpose: "New purpose", parts: {
        one.id => { name: "Uno", quantity: "2" }, two.id => { name: "Dos", quantity: "0" }, three.id => { name: "Tres", quantity: "3" } } } }
      assert_response :unprocessable_entity
      assert_select ".alert", /Two: Quantity must be in 1\.\.999/
      [ "Uno", "Dos", "Tres" ].each { |name| assert_select "input[value=?]", name }
      assert_equal [ "Holds the camera", %w[One Two Three] ], [ draft.reload.purpose, draft.print_parts.map(&:name) ]
    end
  end

  test "one refused file doesn't lose the others, or the draft" do
    with_print_queue(@world) do
      as @world.requester
      post print_queue_requests_path, params: { print_request: { purpose: "Two files",
        files: [ print_upload("sliced.3mf"), print_upload("cube-text.stl", as: "good.stl") ] } }
      assert_response :unprocessable_entity
      assert_select ".alert", /sliced\.3mf: This file is already sliced for one printer/
      draft = PrintRequest.find_by!(requested_by: @world.requester)
      assert_equal %w[good], draft.print_parts.map(&:name)
      assert_select "form[action=?] input[name=_method][value=patch]", print_queue_request_path(draft)
    end
  end

  test "sending says what's missing" do
    with_print_queue(@world) do
      as @world.requester
      post print_queue_requests_path, params: { send_request: "1", print_request: { purpose: "Nothing on it" } }
      assert_response :unprocessable_entity
      assert_select ".alert", /Add at least one part\./
      draft = draft_print_request(@world, purpose: nil)
      patch print_queue_request_path(draft), params: { send_request: "1", print_request: { purpose: "" } }
      assert_response :unprocessable_entity
      assert_select ".alert", /Say what it's for\./
      assert draft.reload.draft?
    end
  end

  test "the script starts a draft and saves it as JSON" do
    with_print_queue(@world) do
      as @world.requester
      json = { "Accept" => "application/json" }
      post print_queue_requests_path, params: { print_request: { purpose: "Typing" } }, headers: json
      assert_response :success
      draft = PrintRequest.find_by!(requested_by: @world.requester)
      assert_equal print_queue_request_path(draft), response.parsed_body["update_url"]
      assert_equal print_queue_request_files_path(draft), response.parsed_body["files_url"]

      patch print_queue_request_path(draft), params: { print_request: { purpose: "x" * 1001 } }, headers: json
      assert_response :unprocessable_entity
      assert_match(/too long/, response.parsed_body["errors"].first)
      assert_equal "Typing", draft.reload.purpose
    end
  end

  test "Remove works without script, and keeps what else was typed" do
    with_print_queue(@world) do
      draft = draft_print_request(@world, parts: [ { name: "One" }, { name: "Two" } ])
      one, two = draft.print_parts.to_a
      extra = PrintQueue::Actions.add_file(two, print_upload("drawing.png"), by: @world.requester)
      as @world.requester
      patch print_queue_request_path(draft), params: { remove_part: one.id, print_request: { parts: { two.id => { quantity: "7" } } } }
      assert_redirected_to edit_print_queue_request_path(draft)
      assert_equal [ [ "Two", 7 ] ], draft.reload.print_parts.map { |part| [ part.name, part.quantity ] }
      patch print_queue_request_path(draft), params: { remove_file: extra.id }
      assert_not PrintFile.exists?(extra.id)

      # Never another request's.
      other = draft_print_request(@world)
      patch print_queue_request_path(draft), params: { remove_part: other.print_parts.first.id }
      assert_response :not_found
      patch print_queue_request_path(draft), params: { remove_file: other.print_parts.first.current_file.id }
      assert_response :not_found
    end
  end

  test "a part of another request sent with the form is left alone" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      other = open_print_request(@world, by: @world.teammate).print_parts.first
      as @world.requester
      patch print_queue_request_path(draft), params: { print_request: { parts: { other.id => { name: "Taken over" }, "junk" => "x" } } }
      assert_equal "Bracket", other.reload.name
    end
  end

  test "changing a sent request keeps what's taken, and tells the timeline" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 3 } ])
      part = print_request.print_parts.first
      PrintQueue::Actions.take(print_request, by: @world.printer_a, expected_on: Date.current, parts: { part.id => 2 })
      as @world.requester
      patch print_queue_request_path(print_request), params: { print_request: { parts: { part.id => { quantity: "1" } } } }
      assert_response :unprocessable_entity
      assert_select ".alert", /2 of Bracket are already taken/
      patch print_queue_request_path(print_request), params: { print_request: { parts: { part.id => { quantity: "5" } } } }
      follow_redirect!
      assert_select "#timeline li", /Changed · Bracket.*How many: 3 → 5/m
    end
  end

  test "asking for fewer can finish a request, with every part on the form and another changed too" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "A", quantity: 2 }, { name: "B", quantity: 1 } ])
      a, b = print_request.print_parts.to_a
      prints = PrintQueue::Actions.take(print_request, by: @world.printer_a, expected_on: Date.current, parts: { a.id => 1, b.id => 1 })
      prints.each { |print| PrintQueue::Actions.printed(print, by: @world.printer_a) }
      PrintQueue::Actions.drop_off(prints, by: @world.printer_a, place: handed_over_place)
      as @world.requester
      patch print_queue_request_path(print_request), params: { print_request: { purpose: print_request.purpose, parts: {
        a.id => form_fields(a).merge(quantity: "1"), b.id => form_fields(b).merge(note: "Fits well") } } }
      assert_redirected_to print_queue_request_path(print_request)
      assert print_request.reload.done?
      assert_equal [ 1, "Fits well" ], [ a.reload.quantity, b.reload.note ]
    end
  end

  test "Send again on a request that saving just finished goes to its page" do
    with_print_queue(@world) do
      print = print_at(@world, :collected, print_request: open_print_request(@world))
      part = print.print_part
      part.update!(quantity: 2)
      part.print_request.update!(status: :changes_requested, finished_at: nil)
      as @world.requester
      patch print_queue_request_path(part.print_request), params: { send_request: "1", print_request: { parts: { part.id => { quantity: "1" } } } }
      assert_redirected_to print_queue_request_path(part.print_request)
      assert part.print_request.reload.done?
    end
  end

  test "saving with nothing changed leaves no timeline entry" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "A" }, { name: "B" } ])
      as @world.requester
      assert_no_difference -> { PrintRequestEvent.count } do
        patch print_queue_request_path(print_request), params: { print_request: { purpose: print_request.purpose, needed_by: print_request.needed_by.iso8601, asap: "0",
          parts: print_request.print_parts.to_h { |part| [ part.id, form_fields(part) ] } } }
      end
      assert_redirected_to print_queue_request_path(print_request)
    end
  end

  test "Due by is a plain date from today on, with ASAP beside it" do
    with_print_queue(@world) do
      as @world.requester
      get new_print_queue_request_path
      assert_select "label", text: "Due by *"
      assert_select "input[type=date][name=?][min=?]:not([value])", "print_request[needed_by]", Date.current.iso8601
      assert_select "input[type=checkbox][name=?]:not([checked])", "print_request[asap]"
      assert_select "input[type=radio]", 0

      # One whose date has passed can still have the rest changed.
      late = open_print_request(@world, needed_by: Date.current)
      late.update_columns(needed_by: 2.days.ago.to_date)
      get edit_print_queue_request_path(late)
      assert_select "input[type=date][min=?]", late.needed_by.iso8601
      patch print_queue_request_path(late), params: { print_request: { purpose: "Another", needed_by: late.needed_by.iso8601, asap: "0" } }
      assert_equal "Another", late.reload.purpose
      patch print_queue_request_path(late), params: { print_request: { needed_by: 1.day.ago.to_date.iso8601 } }
      assert_response :unprocessable_content
      assert_match "Choose today or later.", response.body
    end
  end

  test "the page, the list and the timeline show the date and ASAP, and a date that's missing" do
    with_print_queue(@world) do
      soon = open_print_request(@world, title: "Soon", needed_by: Date.current + 2)
      PrintQueue::Actions.edit(soon, { asap: true }, by: @world.requester)
      none = open_print_request(@world, title: "None")
      none.update_columns(needed_by: nil)

      as @world.requester
      get print_queue_request_path(soon)
      assert_select ".card-header", /Due by #{I18n.l(soon.needed_by, format: :long)}\s+ASAP/
      assert_select ".card-header .badge.text-bg-danger", "ASAP"
      assert_select "#timeline li", "Marked ASAP"
      get print_queue_request_path(none)
      assert_select ".card-header", /No due date/
      get print_queue_requests_path(show: "all")
      assert_select "th", /Due by/
      assert_select "tr##{ActionView::RecordIdentifier.dom_id(soon)} td[data-filter-value=Yes]", "Yes"
      assert_select "tr##{ActionView::RecordIdentifier.dom_id(none)}", /No due date/
    end
  end

  test "a change to the whole request names no part, even when it affects one print" do
    with_print_queue(@world) do
      %i[cancel decline].each do |ending|
        print_request = open_print_request(@world, parts: [ { name: "Bracket A" }, { name: "Bracket B" } ])
        part = print_request.print_parts.first
        PrintQueue::Actions.take(print_request, by: @world.printer_a, expected_on: Date.current, parts: { part.id => 1 })
        PrintQueue::Actions.edit(print_request, { purpose: "Something else" }, by: @world.requester)
        PrintQueue::Actions.edit_part(part, { note: "Careful" }, by: @world.requester)
        PrintQueue::Actions.public_send(ending, print_request, by: ending == :cancel ? @world.requester : @world.print_manager)
        as @world.requester
        get print_queue_request_path(print_request)
        lines = css_select("#timeline li > div:first-child").map { |line| line.text.strip }
        assert_equal [ "Sent", "Took it to print · 1 × Bracket A", "Changed", "Changed · Bracket A", ending == :cancel ? "Cancelled" : "Declined" ], lines
      end
    end
  end

  test "the timeline says how many came out, not whose filament or how much" do
    with_print_queue(@world) do
      print = print_at(@world, :taken, quantity: 3)
      print.print_part.print_request.events.create!(action: "printed", actor: @world.printer_a, print_part: print.print_part, print_job: print,
        field_changes: { "good" => 2, "of" => 3, "rest" => "queue", "grams" => "12.5", "filament_owner" => "own" })
      as @world.requester
      get print_queue_request_path(print.print_part.print_request)
      assert_equal [ "2 of 3 came out. The rest went back in the queue." ], css_select("#timeline li:last-child li").map(&:text)
    end
  end

  test "someone else's name, and what anyone types, is shown as text" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, purpose: "<script>alert(1)</script>",
        parts: [ { name: "<b>Part</b>", note: "<img src=x onerror=alert(1)>" } ])
      PrintQueue::Actions.comment(print_request, by: @world.teammate, comment: "<a href='javascript:alert(1)'>hi</a>")
      as @world.printer_a
      get print_queue_request_path(print_request)
      assert_select "main script, main b, main img, main a[href^=javascript]", count: 0
    end
  end

  # -- The page ----------------------------------------------------------------

  test "the state says who has it, when it's expected and where to pick it up" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Bracket", quantity: 2 } ])
      as @world.requester
      get print_queue_request_path(print_request)
      assert_select ".screen-state-line", "Waiting for someone to print it"

      print = PrintQueue::Actions.take(print_request, by: @world.printer_a, expected_on: Date.tomorrow).first
      get print_queue_request_path(print_request)
      assert_select ".screen-state-line", "Being printed · Printera Example has 2, expected #{I18n.l(Date.tomorrow, format: :short)}"

      PrintQueue::Actions.printed(print, by: @world.printer_a)
      PrintQueue::Actions.drop_off(print, by: @world.printer_a, place: print_shelf)
      get print_queue_request_path(print_request)
      assert_select ".screen-state-line", "Ready to pick up · Print shelf"
      assert_select "form[action=?] button", collect_print_queue_prints_path(ids: [ print.id ]), text: "Got it"

      # Only for those who'd collect it.
      as @world.teammate
      get print_queue_request_path(print_request)
      assert_select "button", text: "Got it", count: 0
      assert_select "summary", text: /Report a problem/, count: 0
    end
  end

  test "each viewer gets their own actions" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      expected = {
        requester: [ "Edit", "Download all", "Duplicate", "Cancel request" ],
        teammate: [ "Download all", "Duplicate", "Follow" ],
        printer_a: [ "Download all", "Duplicate", "Follow", "Ask for changes" ],
        print_manager: [ "Download all", "Duplicate", "Follow", "Ask for changes", "Decline" ]
      }
      buttons = { requester: [ "Keep these files" ], teammate: [], printer_a: [], print_manager: [ "Do first", "Keep these files" ] }
      expected.each do |name, labels|
        as @world[name]
        get print_queue_request_path(print_request)
        assert_equal labels, css_select(".screen-action-row li:not(.d-md-none) .dropdown-item").map { |item| item.text.strip }, name.to_s
        assert_empty css_select(".screen-action-row .btn:not(.dropdown-toggle)"), name.to_s
        assert_equal buttons[name], css_select("#queue_buttons > form button").map { |item| item.text.strip }, name.to_s
      end
    end
  end

  test "asking for changes takes a comment, which the requester sees with Send again" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      as @world.printer_a
      get print_queue_request_path(print_request, step: "decline")
      assert_select "label", text: "Why is it declined?", count: 0
      get print_queue_request_path(print_request, step: "ask_for_changes")
      assert_select "form[action=?] textarea[required]", ask_for_changes_print_queue_request_path(print_request)
      ids = css_select("main [id]").map { |node| node["id"] }
      assert_equal ids.uniq, ids
      post ask_for_changes_print_queue_request_path(print_request), params: { comment: "" }
      assert_equal "Say what needs to change.", flash[:alert]
      post ask_for_changes_print_queue_request_path(print_request), params: { comment: "This wall is too thin to print." }

      as @world.requester
      get print_queue_request_path(print_request)
      assert_select ".alert", /Printera Example asked for changes: This wall is too thin to print\./
      assert_select ".screen-action-row button", "Send again"
      get edit_print_queue_request_path(print_request)
      assert_select ".alert", /This wall is too thin/
      patch print_queue_request_path(print_request), params: { send_request: "1", print_request: { purpose: "Thicker now" } }
      assert print_request.reload.open?
      follow_redirect!
      assert_select "#timeline li", /Sent again/
    end
  end

  test "do first, keep files and follow go both ways" do
    with_print_queue(@world) do
      print_request = open_print_request(@world)
      as @world.print_manager
      post do_first_print_queue_request_path(print_request, on: "1")
      assert print_request.reload.do_first?
      post do_first_print_queue_request_path(print_request, on: "0")
      assert_not print_request.reload.do_first?
      post keep_files_print_queue_request_path(print_request, on: "1")
      assert print_request.reload.keep_files?
      post keep_files_print_queue_request_path(print_request, on: "0")
      assert_not print_request.reload.keep_files?
      post follow_print_queue_request_path(print_request)
      get print_queue_request_path(print_request)
      assert_select "#timeline", /Also following: Printmanager Example/
      delete follow_print_queue_request_path(print_request)
      assert_empty print_request.print_request_followers.reload
    end
  end

  test "Duplicate opens the copy, and says when files have to be uploaded again" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "Kept" }, { name: "Cleared" } ])
      as @world.teammate
      post duplicate_print_queue_request_path(print_request)
      copy = PrintRequest.find_by!(requested_by: @world.teammate)
      assert_redirected_to edit_print_queue_request_path(copy)
      assert_nil flash[:alert]

      print_request.print_parts.last.current_file.file.purge
      post duplicate_print_queue_request_path(print_request)
      assert_equal "The files for Cleared weren't kept. Upload them again.", flash[:alert]
    end
  end

  test "Delete draft removes it; a sent one can't be" do
    with_print_queue(@world) do
      draft = draft_print_request(@world)
      as @world.requester
      delete print_queue_request_path(draft)
      assert_redirected_to print_queue_requests_path
      assert_not PrintRequest.exists?(draft.id)
    end
  end

  # -- Download all --------------------------------------------------------------

  test "Download all is one zip of the current files and extras, named as single downloads and never twice the same" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, title: "Camera mount",
        parts: [ { name: "Bracket" }, { name: "Bracket", file: "cube-text.stl" }, { name: "bracket" }, { name: "Plate", file: nil, url: "https://models.example/1" } ])
      first = print_request.print_parts.first
      PrintQueue::Actions.replace_file(first, print_upload("cube.3mf"), by: @world.requester)
      PrintQueue::Actions.add_file(first, print_upload("drawing.pdf"), by: @world.requester)
      as @world.printer_a
      get download_all_print_queue_request_path(print_request)

      assert_response :success
      assert_equal "application/zip", response.media_type
      assert_equal "nosniff", response.headers["X-Content-Type-Options"]
      assert_match(/\Aattachment; filename="#{print_request.number}-camera-mount.zip"/, response.headers["Content-Disposition"])
      zip = unzip(response.body)
      assert_equal %w[Bracket-v2-x1.3mf Bracket-drawing.pdf Bracket-v1-x1.stl bracket-v1-x1-2.stl], zip.keys
      assert_equal file_fixture("print_queue/cube.3mf").binread, zip["Bracket-v2-x1.3mf"]
      assert_equal file_fixture("print_queue/cube-text.stl").binread, zip["Bracket-v1-x1.stl"]
    end
  end

  test "Download all leaves out cleared files, and says so when none are left" do
    with_print_queue(@world) do
      print_request = open_print_request(@world, parts: [ { name: "One" }, { name: "Two" } ])
      print_request.print_parts.first.current_file.file.purge
      as @world.requester
      get download_all_print_queue_request_path(print_request)
      assert_equal %w[Two-v1-x1.stl], unzip(response.body).keys
      print_request.print_parts.last.current_file.file.purge
      get download_all_print_queue_request_path(print_request)
      assert_equal "None of this request's files are kept here.", flash[:alert]
    end
  end

  private

  # A part's fields as the form sends them: all of them, blanks included.
  def form_fields(part)
    part.attributes.slice(*PrintPart::EDITABLE_FIELDS).transform_values(&:to_s)
  end

  def dom_id_for(record)
    ActionView::RecordIdentifier.dom_id(record)
  end

  def assert_rows(*requests)
    assert_equal requests.map { |row| dom_id_for(row) }.sort, css_select("tbody tr:not([data-row-details])").map { |row| row["id"] }.sort
  end

  def unzip(body)
    Zip::File.open_buffer(StringIO.new(body)) { |zip| return zip.entries.to_h { |entry| [ entry.name, entry.get_input_stream.read ] } }
  end

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
