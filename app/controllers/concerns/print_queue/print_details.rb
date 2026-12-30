module PrintQueue
  # Loads what print_queue/prints/_print_row shows about each print, in one
  # go for them all.
  module PrintDetails
    private

    def with_details(prints)
      ActiveRecord::Associations::Preloader.new(records: prints.to_a, associations: [ :person, :printer, :print_file, :print_material, :print_color,
        { print_part: [ :print_material, :print_color, :print_strength,
          { print_request: %i[requested_by print_parts], print_files: { file_attachment: :blob } } ] } ]).call
      prints
    end
  end
end
