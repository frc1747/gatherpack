# Be sure to restart your server when you modify this file.

# Define an application-wide HTTP permissions policy. For further
# information see: https://developer.mozilla.org/docs/Web/HTTP/Headers/Permissions-Policy
#
# Rails' config.permissions_policy still sends the older Feature-Policy header,
# so the Permissions-Policy header is set directly. The camera is used by photo
# capture; Stripe payments redirect to Stripe Checkout rather than embedding it.
permissions_policy = [
  "camera=(self)",
  "microphone=()",
  "geolocation=()",
  "usb=()",
  "payment=()",
  "gyroscope=()",
  "magnetometer=()",
  "accelerometer=()"
].join(", ")

Rails.application.config.action_dispatch.default_headers["Permissions-Policy"] = permissions_policy

# Files in public/ don't get the default headers.
Rails.application.config.public_file_server.headers =
  Rails.application.config.public_file_server.headers.to_h.merge("Permissions-Policy" => permissions_policy)

# Pages from other sites can't keep a handle on this app's windows. Sign-ins and
# Stripe Checkout are full-page redirects, so none of them needs one.
Rails.application.config.action_dispatch.default_headers["Cross-Origin-Opener-Policy"] = "same-origin"
