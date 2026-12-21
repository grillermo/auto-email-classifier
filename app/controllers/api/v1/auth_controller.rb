# frozen_string_literal: true

require "digest"
require "securerandom"

module Api
  module V1
    class AuthController < BaseController
      skip_before_action :authenticate_api_token!

      OTP_CACHE_KEY = "api/v1/auth/otp_digest"
      OTP_RATE_KEY = "api/v1/auth/otp_rate"
      OTP_TTL = 5.minutes
      MAX_OTP_PER_WINDOW = 5

      def otp
        webhook_url = ENV["SLACK_OTP_WEBHOOK_URL"]
        if webhook_url.blank?
          render json: { error: "SLACK_OTP_WEBHOOK_URL is not configured" }, status: :service_unavailable
          return
        end

        attempts = Rails.cache.read(OTP_RATE_KEY).to_i
        if attempts >= MAX_OTP_PER_WINDOW
          render json: { error: "Too many OTP requests, try again later" }, status: :too_many_requests
          return
        end

        code = SecureRandom.random_number(1_000_000).to_s.rjust(6, "0")
        Rails.cache.write(OTP_CACHE_KEY, Digest::SHA256.hexdigest(code), expires_in: OTP_TTL)
        Rails.cache.write(OTP_RATE_KEY, attempts + 1, expires_in: OTP_TTL)

        label = params[:label].to_s.strip.presence || "unknown"
        HTTP.post(webhook_url, json: { text: "Email MCP login code for *#{label}*: `#{code}` (expires in 5 min)" })

        render json: { status: "otp_sent" }, status: :accepted
      end

      def verify
        code = params[:code].to_s.strip
        expected_digest = Rails.cache.read(OTP_CACHE_KEY)

        if code.blank? || expected_digest.blank? ||
           !ActiveSupport::SecurityUtils.secure_compare(expected_digest, Digest::SHA256.hexdigest(code))
          render json: { error: "Invalid or expired code" }, status: :unauthorized
          return
        end

        Rails.cache.delete(OTP_CACHE_KEY)
        raw_token, _record = ApiToken.issue(label: params[:label])

        render json: { token: raw_token }, status: :ok
      end
    end
  end
end
