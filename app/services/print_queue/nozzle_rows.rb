# The nozzles on the printer form: a row each, as typed, saved with the
# printer. params:
#
#   nozzles         { row key => { size, print_nozzle_type_id, remove } }
#   default_nozzle  the key of the default's row
#
# A row left blank, or with remove, is no nozzle. Rows are matched to the
# printer's nozzles by size and type, so changing one removes a nozzle and
# adds another, each on record.
module PrintQueue
  class NozzleRows
    Row = Struct.new(:key, :nozzle, :size, :default, :errors, keyword_init: true) do
      delegate :print_nozzle_type_id, to: :nozzle
    end

    attr_reader :rows

    # params: nil when the form's rows weren't sent, which changes nothing.
    def initialize(printer, params = nil)
      @printer = printer
      @posted = params.present?
      @rows = @posted ? posted_rows(params.to_h.deep_stringify_keys) : saved_rows
    end

    # The row shown as the default: the one chosen, else the first.
    def default_key
      (rows.find(&:default) || rows.first)&.key
    end

    def valid?
      seen = []
      rows.each do |row|
        row.nozzle.valid?
        row.errors = row.nozzle.errors.map { |error| error.attribute == :size ? "Size #{error.message}" : "Choose a type from the list" }
        row.errors = [ "Give its size" ] if row.size.blank?
        same = [ row.nozzle.size, row.print_nozzle_type_id ]
        row.errors << "This size and type is here twice" if row.errors.empty? && same.in?(seen)
        seen << same
      end
      rows.all? { |row| row.errors.empty? }
    end

    # In the caller's transaction, once the printer is saved and valid? says
    # so.
    def save!
      return unless @posted

      Printer.lock.find(@printer.id)
      @printer.printer_nozzles.reset
      kept, gone = @printer.printer_nozzles.partition { |nozzle| rows.any? { |row| same?(row.nozzle, nozzle) } }
      chosen = nil
      rows.each do |row|
        nozzle = kept.find { |one| same?(row.nozzle, one) } || add(row)
        chosen = nozzle if row.default
      end
      chosen.reload.make_default! if chosen && !chosen.default?
      gone.each { |nozzle| nozzle.reload.destroy! }
      @printer.printer_nozzles.reset
    end

    private

    def saved_rows
      @printer.printer_nozzles.map do |nozzle|
        Row.new(key: nozzle.id, nozzle: nozzle, size: nozzle.size.to_s("F").delete_suffix(".0"), default: nozzle.default?, errors: [])
      end
    end

    def posted_rows(params)
      # Shown again under keys of their own: the form's blank row uses its
      # key again, and of two rows with one key only the last is sent.
      params["nozzles"].to_h.each_with_index.filter_map do |(key, values), index|
        size, type = values.to_h.values_at("size", "print_nozzle_type_id").map { |value| value.to_s.strip }
        next if values.to_h["remove"] == "1"
        next if size.blank? && type.blank?

        nozzle = PrinterNozzle.new(size: size, print_nozzle_type_id: type.presence)
        # Its printer is checked with the others, and may not be saved yet.
        nozzle.printer = Printer.new
        Row.new(key: "typed#{index}", nozzle: nozzle, size: size, default: key == params["default_nozzle"], errors: [])
      end
    end

    def add(row)
      @printer.printer_nozzles.create!(size: row.nozzle.size, print_nozzle_type_id: row.print_nozzle_type_id)
    end

    def same?(one, other)
      one.size == other.size && one.print_nozzle_type_id == other.print_nozzle_type_id
    end
  end
end
