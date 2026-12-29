require "csv"

module PrintQueue
  # How many prints were made between two days and the filament they used, by
  # person, material and whose filament it was. A print counts on the day it
  # came out; one that failed counts only when its filament was weighed.
  class FilamentReport
    Row = Struct.new(:person, :material, :filament_owner, :prints, :grams, :unweighed, keyword_init: true)

    HEADERS = [ "Person", "Material", "Whose filament", "Prints", "Grams", "Prints without a weight" ].freeze
    FILAMENT_OWNERS = { "group" => "The group's", "own" => "Their own" }.freeze
    NOT_SAID = "Not said".freeze

    attr_reader :from, :to

    # A day that isn't given: a year back, and today.
    def initialize(from: nil, to: nil)
      @to = to || Date.current
      @from = from || @to.prev_year
      @from, @to = @to, @from if @from > @to
    end

    def rows
      @rows ||= prints.group_by { |print| [ print.person, print.print_part.print_material, print.filament_owner ] }
        .map { |(person, material, owner), group| row(person, material, owner, group) }
        .sort_by { |row| [ row.person.identifier_name.downcase, row.material.downcase, row.filament_owner ] }
    end

    def total_prints
      rows.sum(&:prints)
    end

    def total_grams
      rows.sum(&:grams)
    end

    def unweighed
      rows.sum(&:unweighed)
    end

    def to_csv
      CSV.generate do |csv|
        csv << HEADERS
        rows.each do |row|
          csv << [ csv_text(row.person.identifier_name), csv_text(row.material), row.filament_owner, row.prints, row.grams.to_f, row.unweighed ]
        end
        csv << [ "Total", nil, nil, total_prints, total_grams.to_f, unweighed ]
      end
    end

    private

    def row(person, material, owner, group)
      # Reporting a problem with some of a print splits it. The pieces came
      # out at the same moment, and are still one print here.
      whole = group.group_by { |print| print.printed_at ? [ print.print_part_id, print.printed_at ] : print.id }.values
      Row.new(person: person, material: material&.name || NOT_SAID, filament_owner: FILAMENT_OWNERS.fetch(owner, NOT_SAID),
        prints: whole.size, grams: group.sum { |print| print.grams.to_d }, unweighed: whole.count { |pieces| pieces.none?(&:grams) })
    end

    def prints
      day = "COALESCE(print_jobs.printed_at, print_jobs.given_back_at, print_jobs.updated_at)"
      PrintJob.where("print_jobs.printed_at IS NOT NULL OR print_jobs.grams IS NOT NULL")
        .where("#{day} >= ? AND #{day} < ?", from.in_time_zone, to.next_day.in_time_zone)
        .includes(:person, print_part: :print_material).to_a
    end

    # Text that a spreadsheet would run as a formula gets a leading quote.
    def csv_text(text)
      text.match?(/\A[=+\-@\t\r]/) ? "'#{text}" : text
    end
  end
end
