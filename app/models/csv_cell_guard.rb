# Guards CSV downloads against spreadsheet formulas: text that a spreadsheet
# would run as one gets a leading quote. Only strings are touched, so numbers
# (a negative quantity, say) stay numbers.
module CsvCellGuard
  FORMULA_START = /\A[=+\-@\t\r]/

  def self.cell(value)
    value.is_a?(String) && value.match?(FORMULA_START) ? "'#{value}" : value
  end

  def self.row(values)
    values.map { |value| cell(value) }
  end
end
