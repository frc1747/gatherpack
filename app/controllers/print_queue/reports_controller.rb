module PrintQueue
  # The filament report: how much was printed, and with whose filament.
  class ReportsController < BaseController
    # GET /print_queue/report(.csv)
    # from= and to= are days, the last year unless given. The CSV has the
    # rows the page's heading filters show, in their order.
    def show
      authorize :print_report
      @report = PrintQueue::FilamentReport.new(from: day(:from), to: day(:to))
      respond_to do |format|
        format.html
        format.csv { send_data @report.to_csv(shown_rows), type: "text/csv", filename: "filament-#{@report.from.iso8601}-to-#{@report.to.iso8601}.csv" }
      end
    end

    private

    def shown_rows
      TableFilterParams.new(params[:tf], sort: params[:tf_sort], dir: params[:tf_dir]).apply(@report.rows, PrintQueue::FilamentReport::COLUMNS)
    end

    def day(name)
      Date.iso8601(params[name].to_s)
    rescue Date::Error
      nil
    end
  end
end
