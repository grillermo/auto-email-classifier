# frozen_string_literal: true

require "test_helper"

class Sentry::CreateSentryInvestigationScriptTest < ActiveSupport::TestCase
  class FakeGmailClient
    attr_reader :modifications, :mark_read_ids

    def initialize
      @modifications = []
      @mark_read_ids = []
    end

    def ensure_label_id(name) = "label-#{name}"

    def modify_message(message_id:, add_label_ids: [], remove_label_ids: [])
      @modifications << { message_id: message_id, add: add_label_ids, remove: remove_label_ids }
    end

    def mark_message_read(id)
      @mark_read_ids << id
    end
  end

  def load_fixture(name)
    JSON.parse(Rails.root.join("test/fixtures/files/sentry/#{name}.json").read)
  end

  def sentry_rule
    Rule.new(
      name: "Daisolar Chat Sentry",
      priority: 1,
      definition: {
        match_mode: "all",
        conditions: [
          { field: "sender", operator: "contains", value: "noreply@md.getsentry.com" },
          { field: "subject", operator: "contains", value: "DAISOLAR-CHAT-" }
        ],
        actions: [
          { type: "run_script", script: "create_sentry_investigation.rb" },
          { type: "add_label", label: "Sentry" },
          { type: "mark_read" },
          { type: "remove_label", label: "INBOX" }
        ]
      }
    )
  end

  test "logs each event outcome and lets subsequent rule actions label, mark read, and archive the email" do
    fake_queue = Object.new
    fake_queue.define_singleton_method(:process_email) do |_msg|
      Sentry::InvestigationQueue::Result.new(
        issues: [ "7925087483", "7922990008" ],
        outcomes: [
          Sentry::InvestigationQueue::Outcome.new(issue_id: "7925087483", result: :started, reason: nil, run_id: 14, task_id: 42),
          Sentry::InvestigationQueue::Outcome.new(issue_id: "7922990008", result: :waiting, reason: nil, run_id: 15, task_id: nil)
        ]
      )
    end

    gmail = FakeGmailClient.new
    output = nil
    stub_method(Sentry::InvestigationQueue, :new, fake_queue) do
      output = capture_io do
        Rules::ActionExecutor.new(
          rule: sentry_rule,
          message: load_fixture("single_alert"),
          gmail_client: gmail
        ).execute!
      end.first
    end

    assert_includes output, "[create_sentry_investigation] message=msg-single-alert-1 7925087483:started (task #42), 7922990008:waiting (run #15)"
    assert_equal [ "msg-single-alert-1" ], gmail.mark_read_ids
    assert_equal [ "label-Sentry" ], gmail.modifications.first[:add]
    assert_equal [ "label-INBOX" ], gmail.modifications.last[:remove]
  end

  test "logs 'no alert link' and still labels, marks read, and archives non-alert emails" do
    fake_queue = Object.new
    fake_queue.define_singleton_method(:process_email) do |_msg|
      Sentry::InvestigationQueue::Result.new(issues: [], outcomes: [])
    end

    gmail = FakeGmailClient.new
    output = nil
    stub_method(Sentry::InvestigationQueue, :new, fake_queue) do
      output = capture_io do
        Rules::ActionExecutor.new(
          rule: sentry_rule,
          message: load_fixture("resolved_activity"),
          gmail_client: gmail
        ).execute!
      end.first
    end

    assert_includes output, "[create_sentry_investigation] message=msg-resolved-1 no alert link"
    assert_equal [ "msg-resolved-1" ], gmail.mark_read_ids
    assert_equal [ "label-Sentry" ], gmail.modifications.first[:add]
    assert_equal [ "label-INBOX" ], gmail.modifications.last[:remove]
  end

  test "re-raises RetryableError before labeling, marking read, or removing from inbox" do
    fake_queue = Object.new
    fake_queue.define_singleton_method(:process_email) do |_msg|
      raise Sentry::InvestigationQueue::RetryableError, "claudio POST /events answered 404"
    end

    gmail = FakeGmailClient.new
    stub_method(Sentry::InvestigationQueue, :new, fake_queue) do
      assert_raises(Sentry::InvestigationQueue::RetryableError) do
        Rules::ActionExecutor.new(
          rule: sentry_rule,
          message: load_fixture("single_alert"),
          gmail_client: gmail
        ).execute!
      end
    end

    assert_empty gmail.mark_read_ids
    assert_empty gmail.modifications
  end
end
