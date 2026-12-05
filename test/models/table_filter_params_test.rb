require "test_helper"

class TableFilterParamsTest < ActiveSupport::TestCase
  Row = Struct.new(:name, :team, :amount, :due)

  ROWS = [
    Row.new("Ben", "Build", "$1,200", "2026-03-01"),
    Row.new("ana", "Code", "$90", "2025-12-24"),
    Row.new("Cleo", "Build", "$5", ""),
    Row.new("Dev", "", "", "2026-01-15")
  ].freeze

  COLUMNS = {
    "Name" => ->(row) { row.name },
    "Team" => ->(row) { row.team },
    "amount" => ->(row) { row.amount },
    "Due" => ->(row) { row.due }
  }.freeze

  # Ben and Cleo share a team but load in reverse name order, so a Name
  # tie-breaker after Team shows.
  TIED_ROWS = [
    Row.new("Cleo", "Build"),
    Row.new("ana", "Code"),
    Row.new("Ben", "Build"),
    Row.new("Dev", "")
  ].freeze

  def names(filters = nil, rows: ROWS, **options)
    TableFilterParams.new(filters, **options).apply(rows, COLUMNS).map(&:name)
  end

  test "with nothing carried, every row in its own order" do
    assert_equal %w[Ben ana Cleo Dev], names
    assert_not TableFilterParams.new(nil).active?
  end

  test "one chosen value keeps the rows whose cell is exactly it" do
    assert_equal %w[Ben Cleo], names({ "Team" => "Build" })
    assert_equal [], names({ "Team" => "build" })
    assert_equal [], names({ "Team" => "Buil" })
  end

  test "several chosen values keep rows with any of them, and blank is a value" do
    assert_equal %w[Ben Cleo Dev], names({ "Team" => [ "Build", "" ] })
  end

  test "filters on several columns combine" do
    assert_equal %w[Cleo], names({ "Team" => [ "Build" ], "amount" => [ "$5", "$90" ] })
  end

  test "cell text is compared with its whitespace collapsed and trimmed" do
    rows = [ Row.new("Eli", "  Build\n  team ") ]
    assert_equal rows, TableFilterParams.new({ "Team" => " Build  team" }).apply(rows, COLUMNS)
  end

  test "unknown keys are ignored, for filters and for the sort" do
    assert_equal %w[Ben ana Cleo Dev], names({ "Shirt size" => "M" }, sort: "Shirt size", dir: "desc")
    assert_equal %w[Ben Cleo], names({ "Team" => "Build", "Shirt size" => "M" })
  end

  test "text sorts in natural order without case, blanks last; desc reverses with blanks first" do
    assert_equal %w[ana Ben Cleo Dev], names(sort: "Name")
    assert_equal %w[Dev Cleo Ben ana], names(sort: "Name", dir: "desc")
    assert_equal %w[Ben Cleo ana Dev], names(sort: "Team")
    assert_equal %w[Dev ana Ben Cleo], names(sort: "Team", dir: "desc")
  end

  test "numbers compare as numbers ignoring $ and commas" do
    assert_equal %w[Cleo ana Ben Dev], names(sort: "amount")
    assert_equal %w[Dev Ben ana Cleo], names(sort: "amount", dir: "desc")
  end

  test "dates compare as dates" do
    assert_equal %w[ana Dev Ben Cleo], names(sort: "Due")
    assert_equal %w[Cleo Ben Dev ana], names(sort: "Due", dir: "desc")
  end

  test "digit runs in text compare by size, and numbers come before text" do
    rows = %w[Item10 item2 Item1 7 Älpha alpha].map { |name| Row.new(name) }
    sorted = TableFilterParams.new(nil, sort: "Name").apply(rows, COLUMNS).map(&:name)
    assert_equal %w[7 Älpha alpha Item1 item2 Item10], sorted
  end

  test "text in other scripts sorts by its alphabet, not dropped to placeholders" do
    rows = %w[Вера Борис анна Ёлка Zoe].map { |name| Row.new(name) }
    sorted = TableFilterParams.new(nil, sort: "Name").apply(rows, COLUMNS).map(&:name)
    assert_equal %w[Zoe анна Борис Вера Ёлка], sorted
  end

  test "a filter param that isn't a set of keys counts as no filters" do
    [ "x", [ "x" ], ActionController::Parameters.new(tf: "x")[:tf], ActionController::Parameters.new(tf: [ "x" ])[:tf] ].each do |filters|
      carried = TableFilterParams.new(filters, sort: "Name")
      assert_equal({}, carried.filters)
      assert_equal %w[ana Ben Cleo Dev], carried.apply(ROWS, COLUMNS).map(&:name)
    end
  end

  test "a sort param that isn't a single key is ignored" do
    assert_equal %w[Ben ana Cleo Dev], names(sort: [ "Name" ])
    assert_equal %w[Ben ana Cleo Dev], names(sort: { "Name" => "x" })
  end

  test "the sort is stable for equal values in both directions" do
    rows = [ Row.new("A", "x"), Row.new("B", "X"), Row.new("C", "x") ]
    assert_equal %w[A B C], TableFilterParams.new(nil, sort: "Team").apply(rows, COLUMNS).map(&:name)
    assert_equal %w[A B C], TableFilterParams.new(nil, sort: "Team", dir: "desc").apply(rows, COLUMNS).map(&:name)
  end

  test "several sort keys: the first decides and the next ones break its ties" do
    rows = [ Row.new("Cleo", "Veggie"), Row.new("ana", "Cheese"), Row.new("Ben", "Veggie"), Row.new("Dev", "Cheese") ]
    sorted = ->(**options) { TableFilterParams.new(nil, **options).apply(rows, COLUMNS).map(&:name) }

    assert_equal %w[ana Dev Ben Cleo], sorted.call(sort: "Team,Name", dir: "asc,asc")
    assert_equal %w[Ben Cleo ana Dev], sorted.call(sort: "Team,Name", dir: "desc,asc")
    assert_equal %w[Dev ana Cleo Ben], sorted.call(sort: "Team,Name", dir: "asc,desc")
    assert_equal %w[ana Ben Cleo Dev], sorted.call(sort: "Name,Team", dir: "asc,asc")
  end

  test "a single sort key with one direction works as before" do
    assert_equal %w[Dev Cleo Ben ana], names(sort: "Name", dir: "desc")
    assert_equal %w[ana Ben Cleo Dev], names(sort: "Name", dir: "asc")
  end

  test "missing directions are ascending and extra ones are ignored" do
    assert_equal %w[Cleo Ben ana Dev], names(sort: "Team", rows: TIED_ROWS)
    assert_equal %w[Ben Cleo ana Dev], names(sort: "Team,Name", dir: "asc", rows: TIED_ROWS)
    assert_equal %w[Ben Cleo ana Dev], names(sort: "Team,Name", rows: TIED_ROWS)
    assert_equal %w[Dev ana Ben Cleo], names(sort: "Team,Name", dir: "desc", rows: TIED_ROWS)
    assert_equal %w[Dev Cleo Ben ana], names(sort: "Name", dir: "desc,asc,asc")
  end

  test "unknown sort keys are dropped with their direction, and at most three are kept" do
    assert_equal %w[Dev ana Ben Cleo], names(sort: "Shirt size,Team,Name", dir: "asc,desc,asc", rows: TIED_ROWS)
    assert_equal %w[Ben Cleo ana Dev], names(sort: "Team,,Name", rows: TIED_ROWS)
    assert_equal %w[Cleo Ben ana Dev], names(sort: "Team,,Name", dir: "asc,asc,desc", rows: TIED_ROWS)

    rows = [ Row.new("B", "x", "1", "2026-01-01"), Row.new("A", "x", "1", "2026-01-01") ]
    four = TableFilterParams.new(nil, sort: "Team,amount,Due,Name", dir: "asc,asc,desc,asc").apply(rows, COLUMNS)
    assert_equal %w[B A], four.map(&:name)
  end

  test "a sort key's escaped commas and percent signs are read back" do
    columns = { "Name" => ->(row) { row.name }, "Team, 100%" => ->(row) { row.team } }
    rows = [ Row.new("Ben", "Code"), Row.new("ana", "Build"), Row.new("Abe", "Code") ]
    carried = TableFilterParams.new(nil, sort: "Team%2C 100%25,Name", dir: "desc,asc")
    assert_equal %w[Abe Ben ana], carried.apply(rows, columns).map(&:name)
  end

  test "only the first 20 pieces of a sort list are read, and a long one returns promptly" do
    assert_equal %w[Dev Cleo Ben ana], names(sort: ",#{",,," * 6}Name", dir: ",,,,,,,,,,,,,,,,,,,desc")
    assert_equal %w[Ben ana Cleo Dev], names(sort: "#{"," * 20}Name")

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    assert_equal %w[Ben ana Cleo Dev], names(sort: "x#{"," * 4000}Name", dir: "asc," * 4000)
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 0.5
  end

  test "an escaped key the columns don't name keeps the next keys' directions in place" do
    assert_equal %w[Dev Cleo Ben ana], names(sort: "Paid%2C or owed,Name", dir: "asc,desc")
    assert_equal %w[Dev Cleo Ben ana], names(sort: "Paid,Name", dir: "asc,desc")
  end

  test "reads request parameters as the carry sends them" do
    params = ActionController::Parameters.new(tf: { "Team" => [ "Build" ], "amount" => "$5" }, tf_sort: "Name", tf_dir: "desc")
    carried = TableFilterParams.new(params[:tf], sort: params[:tf_sort], dir: params[:tf_dir])

    assert carried.active?
    assert_equal %w[Cleo], carried.apply(ROWS, COLUMNS).map(&:name)
    assert_equal %w[Cleo Ben], TableFilterParams.new({ "Team" => "Build" }, sort: "Name", dir: "desc").apply(ROWS, COLUMNS).map(&:name)
  end
end
