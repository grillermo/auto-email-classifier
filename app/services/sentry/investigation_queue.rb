# frozen_string_literal: true

require "json"
require "time"
require "uri"

module Sentry
  # Creates Claudio investigation tasks for Sentry alert emails (or manually via
  # rake), mirroring AdSpend::IngestClient. Keeps at most one investigation open
  # per app at a time; retryable failures raise RetryableError so the listener
  # leaves the email in the inbox and tries again on the next cycle.
  class InvestigationQueue
    class RetryableError < StandardError; end

    DEFAULT_URL = "http://192.168.1.3:4610"
    DEFAULT_APP = "daisolar-chat"
    DEFAULT_ALERT_RULE_ID = "6569384"
    OPEN_STATUSES = %w[ draft on_hold queued running completing ].freeze
    STALE_AFTER = 24 * 60 * 60
    ISSUE_MARKER_PATTERN = /^sentry-issue-id:\s*(\d+)\s*$/
    URL_PATTERN = %r{https?://[^\s<>")']+}
    ISSUE_PATH_PATTERN = %r{\A(?:/organizations/[^/]+)?/issues/(\d+)/?\z}
    DIGEST_PROJECT_PATTERN = /^Notifications for ([a-z0-9_-]+)\b/i

    Outcome = Data.define(:issue_id, :action, :task_id)
    Result = Data.define(:issues, :outcomes)

    def initialize(
      url: ENV.fetch("CLAUDIO_URL", DEFAULT_URL),
      app: DEFAULT_APP,
      alert_rule_id: DEFAULT_ALERT_RULE_ID,
      sentry_project: app,
      http: HTTP,
      clock: -> { Time.current }
    )
      @base_url = url.to_s.chomp("/")
      @app = app.to_s
      @alert_rule_id = alert_rule_id.to_s
      @sentry_project = sentry_project.to_s
      @http = http
      @clock = clock
    end

    def extract_issue_ids(body)
      text = body.to_s
      digest_project = text[DIGEST_PROJECT_PATTERN, 1]
      digest_allowed = digest_project.nil? || digest_project.casecmp?(sentry_project)

      text.scan(URL_PATTERN).filter_map do |raw_url|
        issue_id_from_url(raw_url, digest_allowed: digest_allowed)
      end.uniq
    end

    def process_email(message)
      msg = message.to_h.with_indifferent_access
      issue_ids = extract_issue_ids(msg[:body])
      return Result.new(issues: [], outcomes: []) if issue_ids.empty?

      sent_at = parse_time(msg[:date])
      message_id = msg[:id].to_s.strip
      tasks = fetch_tasks
      outcomes = issue_ids.map do |issue_id|
        enqueue_one(
          issue_id: issue_id,
          tasks: tasks,
          sent_at: sent_at,
          client_key: message_id.empty? ? nil : client_key_for(message_id, issue_id)
        )
      end

      Result.new(issues: issue_ids, outcomes: outcomes)
    end

    def enqueue_issue(issue_id)
      normalized = issue_id.to_s.strip
      raise ArgumentError, "invalid Sentry issue id: #{issue_id.inspect}" unless normalized.match?(/\A\d+\z/)

      tasks = fetch_tasks
      enqueue_one(issue_id: normalized, tasks: tasks, sent_at: nil, client_key: nil)
    end

    def title_for(issue_id)
      "Investigate Sentry issue #{issue_id}"
    end

    def prompt_for(issue_id)
      <<~PROMPT
        Investigate Sentry issue #{issue_id}.

        Investigate only, one task, no deploy. Do not change app code; commit only the investigation document.
        Follow `docs/sentry-triage.md`.

        sentry-issue-id: #{issue_id}
      PROMPT
    end

    def client_key_for(message_id, issue_id)
      "sentry-investigation:#{message_id}:#{issue_id}"
    end

    private

    attr_reader :base_url, :app, :alert_rule_id, :sentry_project, :http, :clock

    def enqueue_one(issue_id:, tasks:, sent_at:, client_key:)
      if sent_at && covered_since?(tasks, issue_id, sent_at)
        return Outcome.new(issue_id: issue_id, action: :already_covered, task_id: nil)
      end

      if (blocker = open_investigation(tasks))
        raise RetryableError, "another investigation is open: task ##{blocker["id"]} (#{blocker["status"]})"
      end

      create_task(issue_id: issue_id, client_key: client_key, tasks: tasks)
    end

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

    def fetch_tasks
      response = http.timeout(30).get("#{base_url}/api/tasks")
      body = parse_json(response.body.to_s)
      unless response.code == 200 && body.is_a?(Array)
        raise RetryableError, "claudio GET /api/tasks answered #{response.code} #{truncate_body(body)}"
      end

      body
    rescue HTTP::Error, SystemCallError, IOError => e
      raise RetryableError, "claudio unreachable at #{base_url}: #{e.class} #{e.message}"
    end

    def create_task(issue_id:, client_key:, tasks:)
      payload = {
        app: app,
        title: title_for(issue_id),
        prompt: prompt_for(issue_id)
      }
      payload[:client_key] = client_key if client_key

      response = http.timeout(30).post("#{base_url}/api/tasks", json: payload)
      body = parse_json(response.body.to_s)

      if [ 200, 201 ].include?(response.code) && body.is_a?(Hash)
        tasks << {
          "id" => body["id"],
          "app" => body["app"] || app,
          "prompt" => body["prompt"] || payload[:prompt],
          "status" => body["status"] || "on_hold",
          "created_at" => body["created_at"] || clock.call.utc.iso8601
        }
        return Outcome.new(issue_id: issue_id, action: :created, task_id: body["id"])
      end

      if response.code == 404 && client_key
        return Outcome.new(issue_id: issue_id, action: :deleted, task_id: nil)
      end

      raise RetryableError, "claudio POST /api/tasks answered #{response.code} #{truncate_body(body)}"
    rescue HTTP::Error, SystemCallError, IOError => e
      raise RetryableError, "claudio unreachable at #{base_url}: #{e.class} #{e.message}"
    end

    def investigation_tasks(tasks)
      tasks.select do |task|
        task.is_a?(Hash) && task["app"] == app && !task_issue_id(task).nil?
      end
    end

    def task_issue_id(task)
      task["prompt"].to_s[ISSUE_MARKER_PATTERN, 1]
    end

    def covered_since?(tasks, issue_id, sent_at)
      investigation_tasks(tasks).any? do |task|
        next false unless task_issue_id(task) == issue_id

        created_at = parse_time(task["created_at"])
        created_at && created_at >= sent_at
      end
    end

    def open_investigation(tasks)
      now = clock.call.utc
      investigation_tasks(tasks).find do |task|
        next false unless OPEN_STATUSES.include?(task["status"])

        created_at = parse_time(task["created_at"])
        created_at.nil? || (now - created_at) < STALE_AFTER
      end
    end

    def parse_json(body)
      JSON.parse(body)
    rescue JSON::ParserError
      body
    end

    def truncate_body(body)
      body.to_s[0, 200]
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
