# frozen_string_literal: true

require "json"
require "securerandom"
require "time"
require "uri"

module Sentry
  # Sends Sentry alerts to Claudio's "Sentry investigations" loop, one event per
  # issue (from an alert email, or manually via rake). Claudio decides what to do
  # with each: start it, let it wait its turn, or skip it. Any answer other than
  # a well-formed 200 raises RetryableError, so the listener leaves the email in
  # the inbox and sends the same event keys again on the next cycle.
  class InvestigationQueue
    class RetryableError < StandardError; end

    DEFAULT_URL = "http://192.168.1.3:4610"
    DEFAULT_LOOP_SLUG = "sentry-investigations"
    DEFAULT_SENTRY_PROJECT = "daisolar-chat"
    DEFAULT_ALERT_RULE_ID = "6569384"
    EVENT_RESULTS = %w[ started waiting skipped duplicate ].freeze
    URL_PATTERN = %r{https?://[^\s<>")']+}
    ISSUE_PATH_PATTERN = %r{\A(?:/organizations/[^/]+)?/issues/(\d+)/?\z}
    DIGEST_PROJECT_PATTERN = /^Notifications for ([a-z0-9_-]+)\b/i

    # result is one of EVENT_RESULTS as a symbol; reason is set when it is :skipped
    # ("paused" or "covered"); task_id is nil until the run has a task.
    Outcome = Data.define(:issue_id, :result, :reason, :run_id, :task_id) do
      def to_s
        label = [ result, reason ].compact.join(" ")
        "#{issue_id}:#{label} (#{task_id ? "task ##{task_id}" : "run ##{run_id}"})"
      end
    end
    Result = Data.define(:issues, :outcomes)

    def initialize(
      url: ENV.fetch("CLAUDIO_URL", DEFAULT_URL),
      loop_slug: DEFAULT_LOOP_SLUG,
      alert_rule_id: DEFAULT_ALERT_RULE_ID,
      sentry_project: DEFAULT_SENTRY_PROJECT,
      http: HTTP
    )
      @events_url = "#{url.to_s.chomp("/")}/api/loops/#{loop_slug}/events"
      @alert_rule_id = alert_rule_id.to_s
      @sentry_project = sentry_project.to_s
      @http = http
    end

    def extract_issue_ids(body)
      text = body.to_s
      digest_project = text[DIGEST_PROJECT_PATTERN, 1]
      digest_allowed = digest_project.nil? || digest_project.casecmp?(sentry_project)

      text.scan(URL_PATTERN).filter_map do |raw_url|
        issue_id_from_url(raw_url, digest_allowed: digest_allowed)
      end.uniq
    end

    # Stops at the first failure. The retry sends every issue again, and Claudio
    # answers "duplicate" for the ones it already has.
    def process_email(message)
      msg = message.to_h.with_indifferent_access
      issue_ids = extract_issue_ids(msg[:body])
      sent_at = parse_time(msg[:date])
      message_id = msg[:id].to_s.strip
      # Without an id every such alert would share one key, and Claudio would
      # answer "duplicate" to all but the first.
      raise RetryableError, "email with Sentry alerts has no message id" if message_id.empty? && issue_ids.any?

      outcomes = issue_ids.map do |issue_id|
        send_event(issue_id: issue_id, source: message_id, occurred_at: sent_at)
      end

      Result.new(issues: issue_ids, outcomes: outcomes)
    end

    # A manual request is always a new event, so its key is unique. Without
    # occurred_at Claudio uses its own clock, so an earlier run never covers it.
    def enqueue_issue(issue_id)
      normalized = issue_id.to_s.strip
      raise ArgumentError, "invalid Sentry issue id: #{issue_id.inspect}" unless normalized.match?(/\A\d+\z/)

      send_event(issue_id: normalized, source: "manual-#{SecureRandom.uuid}", occurred_at: nil)
    end

    private

    attr_reader :events_url, :alert_rule_id, :sentry_project, :http

    def issue_id_from_url(raw_url, digest_allowed:)
      cleaned = raw_url.gsub("&amp;", "&").sub(/[.,;:]+\z/, "")
      uri = URI.parse(cleaned)
      return nil unless sentry_host?(uri.host)

      match = uri.path.to_s.match(ISSUE_PATH_PATTERN)
      return nil unless match

      params = URI.decode_www_form(uri.query.to_s).to_h
      if single_alert_params?(params)
        match[1]
      elsif digest_allowed && params["referrer"] == "digest_email"
        match[1]
      end
    rescue URI::InvalidURIError, ArgumentError
      nil
    end

    def sentry_host?(host)
      return false if host.nil? || host.empty?

      downcased = host.downcase
      downcased == "sentry.io" || downcased.end_with?(".sentry.io")
    end

    def single_alert_params?(params)
      params["alert_type"] == "email" && params["alert_rule_id"] == alert_rule_id
    end

    def send_event(issue_id:, source:, occurred_at:)
      payload = {
        key: "sentry-investigation:#{source}:#{issue_id}",
        subject: issue_id,
        vars: { issue_id: issue_id }
      }
      payload[:occurred_at] = occurred_at.iso8601 if occurred_at

      response = http.timeout(30).post(events_url, json: payload)
      body = parse_json(response.body.to_s)
      unless response.code == 200 && body.is_a?(Hash) && EVENT_RESULTS.include?(body["result"])
        raise RetryableError, "claudio POST #{events_url} answered #{response.code} #{body.to_s[0, 200]}"
      end

      Outcome.new(
        issue_id: issue_id,
        result: body["result"].to_sym,
        reason: body["reason"],
        run_id: body["run_id"],
        task_id: body["task_id"]
      )
    rescue HTTP::Error, SystemCallError, IOError => e
      raise RetryableError, "claudio unreachable at #{events_url}: #{e.class} #{e.message}"
    end

    def parse_json(body)
      JSON.parse(body)
    rescue JSON::ParserError
      body
    end

    def parse_time(value)
      return nil if value.nil? || value.to_s.strip.empty?
      return value.utc if value.respond_to?(:utc)

      Time.parse(value.to_s).utc
    rescue ArgumentError
      nil
    end
  end
end
