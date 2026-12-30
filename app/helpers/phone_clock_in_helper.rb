require "rqrcode"

module PhoneClockInHelper
  # Lets the kiosk's scan form drop a card or phone code the scanner reads again.
  def kiosk_scan_form_attributes
    return {} unless PhoneClockInCode.enabled?

    { data: { controller: "kiosk-repeat-scan", kiosk_repeat_scan_prefix_value: PhoneClockInCode::PREFIX, action: "submit->kiosk-repeat-scan#check" } }
  end

  # The code as an inline SVG. Always black on white with a clear margin: a
  # scanner can't read it inverted in a dark theme.
  def phone_clock_in_qr(code)
    RQRCode::QRCode.new(code, level: :m, mode: :alphanumeric).as_svg(module_size: 8, offset: 32, use_path: true, viewbox: true,
      color: "000", fill: "fff", svg_attributes: { class: "phone-clock-in-qr", role: "img", "aria-label": "Your clock-in code" })
      .sub(/\A<\?xml[^>]*\?>/, "").html_safe
  end
end
