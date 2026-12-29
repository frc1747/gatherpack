# A name in another table, as something a Ransack search can compare: true
# when any row the block picks has a name that matches. It asks with EXISTS
# rather than a join, so a request with two matching parts is found once.
#
#   PrintQueue::NameMatch.new(PrintPart, :name) { |parts| parts[:print_request_id].eq(requests[:id]) }
#
# Comparing is all it can do. On its own it stands for no value (NULL), so a
# search that puts it in a function (part_name_length_eq) finds nothing.
module PrintQueue
  class NameMatch < Arel::Nodes::Grouping
    def initialize(model, column, &rows)
      super(Arel.sql("NULL::text"))
      @table = model.arel_table.alias("named_#{model.table_name}")
      @column = column
      @rows = rows
    end

    Arel::Predications.public_instance_methods.each do |predicate|
      define_method(predicate) { |*args| any_row_where(@table[@column].public_send(predicate, *args)) }
    end

    private

    def any_row_where(matches)
      Arel::SelectManager.new(@table).project(Arel.sql("1")).where(@rows.call(@table).and(matches)).exists
    end
  end
end
