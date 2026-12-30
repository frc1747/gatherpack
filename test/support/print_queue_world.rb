require "support/settings_test_helper"

# Builds people, teams and requests for 3D print queue tests without
# fixtures:
#
#   club (parent)               club_manager
#   ├── robotics (can ask)      requester, follower, teammate
#   │   └── build               builder
#   └── printing (print team)   printer_a, printer_b, print_manager
#       └── resin               resin_printer
#   families                    guardian (can't ask)
#
# Plus an admin on no team, and the lists' starting rows. Wrap a test in
# with_print_queue(world) { } to turn the feature on with those teams.
module PrintQueueWorld
  include SettingsTestHelper

  World = Struct.new(:club, :robotics, :build, :printing, :resin, :families, :admin, :club_manager, :requester, :follower,
    :teammate, :builder, :printer_a, :printer_b, :print_manager, :resin_printer, :guardian, keyword_init: true) do
    def people
      to_h.values.grep(Person)
    end

    def teams
      to_h.values.grep(Team)
    end
  end

  def build_print_queue_world
    PrintQueue::Lists.seed!
    club = print_queue_team("Club")
    robotics = print_queue_team("Robotics", parent: club)
    build = print_queue_team("Build", parent: robotics)
    printing = print_queue_team("Printing", parent: club)
    resin = print_queue_team("Resin", parent: printing)
    families = print_queue_team("Families")

    World.new(
      club: club, robotics: robotics, build: build, printing: printing, resin: resin, families: families,
      admin: print_queue_person("Admin", admin: true),
      club_manager: print_queue_person("Clubmanager", teams: { club => true }),
      requester: print_queue_person("Requester", teams: [ robotics ]),
      follower: print_queue_person("Follower", teams: [ robotics ]),
      teammate: print_queue_person("Teammate", teams: [ robotics ]),
      builder: print_queue_person("Builder", teams: [ build ]),
      printer_a: print_queue_person("Printera", teams: [ printing ]),
      printer_b: print_queue_person("Printerb", teams: [ printing ]),
      print_manager: print_queue_person("Printmanager", teams: { printing => true }),
      resin_printer: print_queue_person("Resinprinter", teams: [ resin ]),
      guardian: print_queue_person("Guardian", teams: [ families ])
    )
  end

  def print_queue_settings(world, **overrides)
    { feature_print_queue: "true", prints_team: world.printing.id, prints_requesters: world.robotics.id,
      prints_notices: "daily", prints_keep_files_months: "12" }.merge(overrides)
  end

  def with_print_queue(world, **overrides)
    with_settings(print_queue_settings(world, **overrides)) do
      PrintQueue::Current.reset
      yield
    ensure
      PrintQueue::Current.reset
    end
  end

  def print_queue_team(name, parent: nil)
    team_type = TeamType.first || TeamType.create!(name: "Group")
    Team.create!(name: "#{name} #{SecureRandom.hex(3)}", team_type: team_type, parent: parent)
  end

  def print_queue_person(name, admin: false, teams: [])
    user = User.create!(email: "#{name.downcase}-#{SecureRandom.hex(4)}@example.com", password: "password123", admin: admin)
    person = Person.create!(first_name: name, last_name: "Example", display_name: "#{name} Example", user: user)
    Array(teams).each { |team, manager| Membership.create!(person: person, team: team, manager: manager || false) }
    person
  end

  # Adds or removes someone's place on a team, as seen by the next check.
  def join_team(person, team, manager: false)
    Membership.create!(person: person, team: team, manager: manager)
    PrintQueue::Current.reset
  end

  def leave_team(person, team)
    Membership.find_by!(person: person, team: team).destroy!
    PrintQueue::Current.reset
  end

  # A fixture from test/fixtures/files/print_queue as a form upload:
  # cube-binary.stl, cube-text.stl, cube.3mf, block.step, sliced.3mf,
  # not-a-model.zip, drawing.png, drawing.pdf. as: gives it another name.
  def print_upload(fixture = "cube-binary.stl", as: fixture, type: "application/octet-stream")
    Rack::Test::UploadedFile.new(file_fixture("print_queue/#{fixture}"), type, true, original_filename: as)
  end

  # A draft with the given parts: PrintPart attributes, with file: a fixture
  # name (a cube when left out; nil for none). It's due in a month unless
  # needed_by: says otherwise.
  def draft_print_request(world, parts: [ { name: "Bracket", quantity: 1 } ], by: world.requester, **attributes)
    print_request = PrintQueue::Actions.start_draft(by: by, attributes: { purpose: "Holds the camera", needed_by: PrintQueue.today + 30 }.merge(attributes))
    parts.each do |part|
      file = part.fetch(:file, "cube-binary.stl")
      PrintQueue::Actions.add_part(print_request, part.except(:file), by: by, upload: file && print_upload(file))
    end
    print_request.reload
  end

  # A request in the queue.
  def open_print_request(world, by: world.requester, **options)
    print_request = draft_print_request(world, by: by, **options)
    PrintQueue::Actions.submit(print_request, by: by)
    print_request.reload
  end

  # The single print of a request with one part, taken and moved on to the
  # status given.
  def print_at(world, status, print_request: nil, by: world.printer_a, quantity: 1, expected_on: Date.current, **options)
    print_request ||= open_print_request(world, parts: [ { name: "Bracket", quantity: quantity } ], **options)
    print = PrintQueue::Actions.take(print_request, by: by, expected_on: expected_on).first
    steps = %i[taken printing printed ready collected]
    steps[1..steps.index(status)].each do |step|
      case step
      when :printing then PrintQueue::Actions.start(print, by: by)
      when :printed then PrintQueue::Actions.printed(print, by: by)
      when :ready then PrintQueue::Actions.drop_off(print, by: by, place: print_shelf)
      when :collected then PrintQueue::Actions.collect(print, by: print_request.requested_by)
      end
    end
    print.reload
  end

  def print_shelf
    PrintPickupPlace.find_by!(name: "Print shelf")
  end

  def handed_over_place
    PrintPickupPlace.find_by!(handed_over: true)
  end

  # How many queries the block makes, cached ones too, as which of them are
  # cached varies between requests in a test. Each count starts without what
  # the last request remembered, as a real one does.
  def queries_for(&block)
    PrintQueue::Current.reset
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end

  def assert_refused(message = nil, &block)
    error = assert_raises(PrintQueue::Refused, &block)
    assert_match message, error.message if message
    error
  end
end
