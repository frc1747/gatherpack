require "test_helper"

class TrixAssetTest < ActionDispatch::IntegrationTest
  test "the trix the importmap serves bundles a DOMPurify with the advisories fixed" do
    asset = Rails.application.assets.load_path.find(Rails.application.importmap.packages["trix"].path)

    assert_equal Rails.root.join("vendor/javascript/trix-dompurify.js"), asset.path

    get "/assets/#{asset.digested_path}"

    assert_response :success
    assert_equal [ "@license DOMPurify 3.5.0" ], response.body.scan(/@license DOMPurify \S+/)
    assert_not response.body.include?("3.4.2"), "the served trix still mentions DOMPurify 3.4.2"
  end
end
