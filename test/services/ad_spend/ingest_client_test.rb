# frozen_string_literal: true

require "test_helper"

class AdSpend::IngestClientTest < ActiveSupport::TestCase
  class FakeHttp
    FakeResponse = Struct.new(:code, :body)
    attr_reader :posted, :auth_header

    def initialize(code: 201, body: '{"id":1}', error: nil)
      @code = code
      @body = body
      @error = error
    end

    def timeout(_seconds) = self

    def auth(header)
      @auth_header = header
      self
    end

    def post(url, json:)
      raise @error if @error

      @posted = { url: url, json: json }
      FakeResponse.new(@code, @body)
    end
  end

  MESSAGE = {
    "id" => "1a1fb282eb9367e3",
    "subject" => "Recibo de tus fondos de Meta (identificador de la cuenta: 1085301487796105)",
    "body" => "Fondos agregados: MX$1,000.00 MXN",
    "date" => "Fri, 20 Nov 2026 22:51:15 +0000"
  }.freeze

  def deliver(http)
    AdSpend::IngestClient.new(url: "http://localhost:4020/webhooks/meta-ad-funds", token: "tok", http: http).deliver(MESSAGE)
  end

  test "posts the email with the bearer token" do
    http = FakeHttp.new
    result = deliver(http)

    assert_equal 201, result.status
    assert_equal "Bearer tok", http.auth_header
    assert_equal "http://localhost:4020/webhooks/meta-ad-funds", http.posted[:url]
    assert_equal(
      { subject: MESSAGE["subject"], body: MESSAGE["body"], received_at: MESSAGE["date"], gmail_message_id: MESSAGE["id"] },
      http.posted[:json]
    )
  end

  test "an already recorded receipt is a success" do
    assert_equal 200, deliver(FakeHttp.new(code: 200)).status
  end

  test "a bad token, a server error or no server is retryable" do
    assert_raises(AdSpend::IngestClient::RetryableError) { deliver(FakeHttp.new(code: 401)) }
    assert_raises(AdSpend::IngestClient::RetryableError) { deliver(FakeHttp.new(code: 404)) }
    assert_raises(AdSpend::IngestClient::RetryableError) { deliver(FakeHttp.new(code: 502)) }
    assert_raises(AdSpend::IngestClient::RetryableError) { deliver(FakeHttp.new(error: Errno::ECONNREFUSED.new)) }
  end

  test "an email the app cannot use is rejected for good" do
    error = assert_raises(AdSpend::IngestClient::RejectedError) { deliver(FakeHttp.new(code: 422, body: '{"error":"unparseable"}')) }
    assert_includes error.message, "unparseable"
  end
end
