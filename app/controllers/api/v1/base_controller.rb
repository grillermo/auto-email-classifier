# frozen_string_literal: true

require "ipaddr"

module Api
  module V1
    class BaseController < ActionController::API
      TARGET_EMAIL = "guillermo.siliceo@gmail.com"

      LAN_RANGES = [
        IPAddr.new("127.0.0.0/8"),
        IPAddr.new("::1/128"),
        IPAddr.new("10.0.0.0/8"),
        IPAddr.new("172.16.0.0/12"),
        IPAddr.new("192.168.0.0/16")
      ].freeze

      before_action :require_lan_request!
      before_action :authenticate_api_token!

      rescue_from Google::Apis::ClientError do |e|
        status = e.status_code == 404 ? :not_found : :unprocessable_entity
        render json: { error: e.message }, status: status
      end

      private

      def require_lan_request!
        if request.headers["CF-Connecting-IP"].present? || !lan_ip?(request.remote_ip)
          render json: { error: "LAN access only" }, status: :forbidden
        end
      end

      def lan_ip?(ip_str)
        return false if ip_str.blank?

        addr = IPAddr.new(ip_str)
        LAN_RANGES.any? { |range| range.include?(addr) }
      rescue IPAddr::InvalidAddressError
        false
      end

      def authenticate_api_token!
        header = request.headers["Authorization"].to_s
        raw_token = header.start_with?("Bearer ") ? header.delete_prefix("Bearer ").strip : nil
        @current_api_token = ApiToken.authenticate(raw_token)

        unless @current_api_token
          render json: { error: "Unauthorized" }, status: :unauthorized
          return
        end

        @current_api_token.touch_last_used!
      end

      def gmail_client
        return @gmail_client if defined?(@gmail_client)

        auth = GmailAuthentication.find_by(email: TARGET_EMAIL)
        if auth.nil? || auth.status_needs_reauth?
          render json: { error: "Gmail account #{TARGET_EMAIL} requires re-authentication in auto-email-classifier" },
                 status: :service_unavailable
          @gmail_client = nil
        else
          @gmail_client = Gmail::Client.for_authentication(auth)
        end
      end
    end
  end
end
