# A link is a web page: http or https with a host. Anything else
# (javascript:, data:) isn't stored or shown as a link. Blank is allowed.
#
#   validates :url, web_link: true
#   WebLinkValidator.web_link?(url) # before linking to a stored value
class WebLinkValidator < ActiveModel::EachValidator
  SCHEMES = %w[http https].freeze
  MESSAGE = "must start with http:// or https://"

  def self.web_link?(url)
    uri = URI.parse(url.to_s.strip)
    SCHEMES.include?(uri.scheme&.downcase) && uri.host.present?
  rescue URI::Error
    false
  end

  def validate_each(record, attribute, value)
    return if value.blank? || self.class.web_link?(value)

    record.errors.add(attribute, MESSAGE)
  end
end
