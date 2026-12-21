# frozen_string_literal: true

require "test_helper"

module Api
  module V1
    class AuthControllerTest < ActionDispatch::IntegrationTest
      setup do
        @original_cache = Rails.cache
        Rails.cache = ActiveSupport::Cache::MemoryStore.new
        @original_webhook = ENV["SLACK_OTP_WEBHOOK_URL"]
      end

      teardown do
        Rails.cache = @original_cache
        ENV["SLACK_OTP_WEBHOOK_URL"] = @original_webhook
      end

      test "rejects requests with CF-Connecting-IP header with 403" do
        post "/api/v1/auth/otp",
             headers: { "CF-Connecting-IP" => "203.0.113.10" },
             env: { "REMOTE_ADDR" => "192.168.1.10" }

        assert_response :forbidden
      end

      test "rejects requests from public REMOTE_ADDR with 403" do
        post "/api/v1/auth/otp",
             env: { "REMOTE_ADDR" => "8.8.8.8" }

        assert_response :forbidden
      end

      test "returns 503 when SLACK_OTP_WEBHOOK_URL is not configured" do
        ENV["SLACK_OTP_WEBHOOK_URL"] = nil

        post "/api/v1/auth/otp",
             env: { "REMOTE_ADDR" => "192.168.1.10" }

        assert_response :service_unavailable
        assert_equal "SLACK_OTP_WEBHOOK_URL is not configured", response.parsed_body["error"]
      end

      test "otp posts 6-digit code to Slack and verify exchanges it once for a bearer token" do
        ENV["SLACK_OTP_WEBHOOK_URL"] = "https://hooks.slack.com/services/T000/B000/XXXX"
        posted_url = nil
        posted_payload = nil

        stub_method(HTTP, :post, ->(url, json:) {
          posted_url = url
          posted_payload = json
          Struct.new(:status).new(200)
        }) do
          post "/api/v1/auth/otp",
               params: { label: "macmini" },
               as: :json,
               env: { "REMOTE_ADDR" => "192.168.1.10" }
        end

        assert_response :accepted
        assert_equal({ "status" => "otp_sent" }, response.parsed_body)
        assert_equal "https://hooks.slack.com/services/T000/B000/XXXX", posted_url
        assert_match(/Email MCP login code for \*macmini\*: `(\d{6})`/, posted_payload[:text])

        code = posted_payload[:text][/(\d{6})/, 1]

        post "/api/v1/auth/verify",
             params: { code: code, label: "macmini" },
             as: :json,
             env: { "REMOTE_ADDR" => "192.168.1.10" }

        assert_response :ok
        raw_token = response.parsed_body["token"]
        assert raw_token.present?
        assert_not_nil ApiToken.authenticate(raw_token)

        # Second verify with the same code fails (single-use)
        post "/api/v1/auth/verify",
             params: { code: code, label: "macmini" },
             as: :json,
             env: { "REMOTE_ADDR" => "192.168.1.10" }

        assert_response :unauthorized
      end

      test "rate limits OTP requests after MAX_OTP_PER_WINDOW" do
        ENV["SLACK_OTP_WEBHOOK_URL"] = "https://hooks.slack.com/services/T000/B000/XXXX"

        stub_method(HTTP, :post, ->(_url, json:) { Struct.new(:status).new(200) }) do
          AuthController::MAX_OTP_PER_WINDOW.times do
            post "/api/v1/auth/otp", env: { "REMOTE_ADDR" => "192.168.1.10" }
            assert_response :accepted
          end

          post "/api/v1/auth/otp", env: { "REMOTE_ADDR" => "192.168.1.10" }
          assert_response :too_many_requests
        end
      end
    end
  end
end
