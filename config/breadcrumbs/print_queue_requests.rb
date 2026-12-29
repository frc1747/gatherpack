crumb :print_queue_requests do
  link "3D print requests", print_queue_requests_path
end

crumb :print_request do |print_request|
  link print_request.display_title, print_queue_request_path(print_request)
  parent :print_queue_requests
end

crumb :new_print_request do
  link "New request", new_print_queue_request_path
  parent :print_queue_requests
end

crumb :edit_print_request do |print_request|
  link "Edit", edit_print_queue_request_path(print_request)
  parent :print_request, print_request
end
