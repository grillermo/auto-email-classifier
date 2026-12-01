# frozen_string_literal: true

module AdSpend
  # Posts one Meta "Recibo de tus fondos" email to comunidad-antesis's
  # POST /webhooks/meta-ad-funds, mirroring Statements::IngestClient.
  class IngestClient
    class RetryableError < StandardError; end
    class RejectedError < StandardError; end

    DEFAULT_URL = "http://localhost:4020/webhooks/meta-ad-funds"
    DEFAULT_TOKEN_ENV_FILE = File.expand_path("~/c/comunidad-antesis/.env")

    Response = Data.define(:status, :body)

    def initialize(url: ENV.fetch("AD_SPEND_INGEST_URL", DEFAULT_URL), token: nil, http: HTTP)
      @url = url
      @token = token
      @http = http
    end

    # Returns a Response for 201 (recorded) and 200 (already recorded). Raises
    # RetryableError when the server or network is down or our token is wrong
    # (401), and RejectedError when the app cannot use this email (422).
    def deliver(message)
      message = message.to_h.with_indifferent_access
      response = http.timeout(30).auth("Bearer #{token}").post(
        url,
        json: { subject: message[:subject], body: message[:body], received_at: message[:date], gmail_message_id: message[:id] }
      )
      result = Response.new(status: response.code, body: parse(response.body.to_s))

      return result if [ 200, 201 ].include?(result.status)
      raise RetryableError, "comunidad-antesis answered #{result.status} #{result.body}" if result.status == 401 || result.status >= 500

      raise RejectedError, "comunidad-antesis answered #{result.status} #{result.body}"
    rescue HTTP::Error, SystemCallError, IOError => e
      raise RetryableError, "comunidad-antesis unreachable at #{url}: #{e.class} #{e.message}"
    end

    private

    attr_reader :url, :http

    # The ingest token lives in comunidad-antesis's .env on the same machine,
    # so it is read from there instead of being copied into this app.
    def token
      @token ||= ENV["AD_SPEND_INGEST_TOKEN"].presence || token_from_env_file ||
        raise(RetryableError, "no ingest token: set AD_SPEND_INGEST_TOKEN or add it to #{DEFAULT_TOKEN_ENV_FILE}")
    end

    def token_from_env_file
      return unless File.file?(DEFAULT_TOKEN_ENV_FILE)

      Dotenv.parse(DEFAULT_TOKEN_ENV_FILE, overwrite: true)["AD_SPEND_INGEST_TOKEN"].presence
    end

    def parse(body)
      JSON.parse(body)
    rescue JSON::ParserError
      body.first(200)
    end
  end
end
