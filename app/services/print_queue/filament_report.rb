require "csv"

module PrintQueue
  # How many prints were made between two days and the filament they used, by
  # person, material and whose filament it was. It reads the "printed"
  # timeline entries, one for each attempt, so each counts on the day it was
  # recorded and nothing done to the print later moves it. An attempt where
  # nothing came out counts only when its filament was weighed.
  class FilamentReport
    # "1,234.5", as the page shows it.
    module GramsText
      def grams_text(amount = grams)
        ActiveSupport::NumberHelper.number_to_delimited(ActiveSupport::NumberHelper.number_to_rounded(amount, precision: 1, strip_insignificant_zeros: true))
      end
    end
    include GramsText

    Row = Struct.new(:person, :material, :filament_owner, :prints, :grams, :unweighed, keyword_init: true) { include GramsText }

    # Each heading, and its cell's text as the page shows it, so the CSV can
    # follow the page's heading filters (TableFilterParams).
    COLUMNS = {
      "Person" => ->(row) { row.person.identifier_name },
      "Material" => ->(row) { row.material },
      "Whose filament" => ->(row) { row.filament_owner },
      "Prints" => ->(row) { row.prints.to_s },
      "Grams" => ->(row) { row.grams_text },
      "Prints without a weight" => ->(row) { row.unweighed.to_s }
    }.freeze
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
      @rows ||= attempts.group_by { |event| [ event.print_job.person, material_of(event), event.field_changes["filament_owner"] ] }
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

    def to_csv(rows = self.rows)
      CSV.generate do |csv|
        csv << COLUMNS.keys
        rows.each do |row|
          csv << [ csv_text(row.person.identifier_name), csv_text(row.material), row.filament_owner, row.prints, row.grams.to_f, row.unweighed ]
        end
        csv << [ "Total", nil, nil, rows.sum(&:prints), rows.sum(&:grams).to_f, rows.sum(&:unweighed) ]
      end
    end

    private

    def row(person, material, owner, group)
      Row.new(person: person, material: material || NOT_SAID, filament_owner: FILAMENT_OWNERS.fetch(owner, NOT_SAID),
        prints: group.size, grams: group.sum { |event| event.field_changes["grams"].to_d }, unweighed: group.count { |event| event.field_changes["grams"].nil? })
    end

    # The name of the filament this attempt really used, else of the one
    # asked for. One no longer on the list was merged into what the print has
    # now, unless the print has been started again since: then it's the name
    # it had.
    def material_of(event)
      print = event.print_job
      id, name = event.field_changes.values_at("material_id", "material")
      return print.print_part.print_material&.name if id.nil?

      materials[id] || (print.print_material&.name if latest_try?(event)) || name
    end

    def latest_try?(event)
      @latest_tries ||= PrintRequestEvent.where(action: %w[started printed], print_job_id: attempts.map(&:print_job_id)).group(:print_job_id).maximum(:created_at)
      event.created_at == @latest_tries[event.print_job_id]
    end

    def materials
      @materials ||= PrintMaterial.pluck(:id, :name).to_h
    end

    # A part whose prints were all given back can be removed, and they go
    # with it.
    def attempts
      @attempts ||= PrintRequestEvent.where(action: "printed", created_at: from.in_time_zone...to.next_day.in_time_zone)
        .where.not(print_job_id: nil).includes(print_job: [ :person, :print_material, { print_part: :print_material } ])
        .reject { |event| event.field_changes["good"].to_i.zero? && event.field_changes["grams"].nil? }
    end

    # Text that a spreadsheet would run as a formula gets a leading quote.
    def csv_text(text)
      text.match?(/\A[=+\-@\t\r]/) ? "'#{text}" : text
    end
  end
end
