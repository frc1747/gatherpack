require "test_helper"

class CsvCellGuardTest < ActiveSupport::TestCase
  test "text a spreadsheet would run as a formula gets a leading quote" do
    [ "=1+1", "+1", "-2", "@SUM(A1)", "\t=1", "\r=1" ].each do |text|
      assert_equal "'#{text}", CsvCellGuard.cell(text)
    end
  end

  test "other text and values that aren't text are unchanged" do
    [ "M4 screw", "a=b", "12", "", "first\n=second", nil, -2, 1.5, Date.new(2026, 1, 2) ].each do |value|
      assert_equal [ value ], CsvCellGuard.row([ value ])
    end
  end
end
