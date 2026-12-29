# The names of a request's parts, as something a search can compare: true
# when any one of them matches. It asks with EXISTS rather than a join, so a
# request with two matching parts is found once (PrintRequest's part_name).
class PrintPart
  class AnyName
    def initialize(print_requests)
      @print_requests = print_requests
    end

    Arel::Predications.public_instance_methods.each do |predicate|
      define_method(predicate) { |*args| any_part_where { |name| name.public_send(predicate, *args) } }
    end

    private

    def any_part_where
      parts = PrintPart.arel_table.alias("named_parts")
      same_request = parts[:print_request_id].eq(@print_requests[:id])
      Arel::SelectManager.new(parts).project(Arel.sql("1")).where(same_request.and(yield(parts[:name]))).exists
    end
  end
end
