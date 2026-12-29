crumb :print_queue_prints do
  link "To print", print_queue_prints_path
end

crumb :print_queue_printers do
  link "Printers", print_queue_printers_path
end

crumb :print_queue_printer do |printer|
  if printer.new_record?
    link "New printer", new_print_queue_printer_path
  else
    link printer.name_was, print_queue_printer_path(printer)
  end
  parent :print_queue_printers
end

crumb :print_queue_report do
  link "Filament report", print_queue_report_path
  parent :print_queue_printers
end

crumb :print_queue_settings do
  link "3D Printing setup", print_queue_settings_path
  parent :setup
end
