# frozen_string_literal: true

require "test_helper"
require "rake"

class SentryRakeTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("sentry:investigate")
    Rake::Task["sentry:investigate"].reenable
  end

  teardown do
    Rake::Task["sentry:investigate"].reenable if Rake::Task.task_defined?("sentry:investigate")
  end

  test "invokes Sentry::InvestigationQueue#enqueue_issue and prints the created task id" do
    received = nil
    fake_queue = Object.new
    fake_queue.define_singleton_method(:enqueue_issue) do |issue_id|
      received = issue_id
      Sentry::InvestigationQueue::Outcome.new(issue_id: issue_id, action: :created, task_id: 88)
    end

    out, err = stub_method(Sentry::InvestigationQueue, :new, fake_queue) do
      capture_io { Rake::Task["sentry:investigate"].invoke("7922990008") }
    end

    assert_equal "7922990008", received
    assert_includes out, "Queued investigation for Sentry issue 7922990008: Claudio task #88"
    assert_empty err
  end

  test "aborts with usage when issue_id is omitted" do
    _out, err = capture_io do
      assert_raises(SystemExit) { Rake::Task["sentry:investigate"].invoke }
    end

    assert_includes err, "Usage: bin/rails 'sentry:investigate[<issue_number>]'"
  end

  test "aborts with a clear message on ArgumentError or RetryableError" do
    fake_queue = Object.new
    fake_queue.define_singleton_method(:enqueue_issue) do |_issue_id|
      raise Sentry::InvestigationQueue::RetryableError, "another investigation is open: task #12 (running)"
    end

    _out, err = stub_method(Sentry::InvestigationQueue, :new, fake_queue) do
      capture_io do
        assert_raises(SystemExit) { Rake::Task["sentry:investigate"].invoke("7922990008") }
      end
    end

    assert_includes err, "sentry:investigate failed: another investigation is open: task #12 (running)"
  end

  test "aborts with a clear message on ArgumentError" do
    _out, err = capture_io do
      assert_raises(SystemExit) { Rake::Task["sentry:investigate"].invoke("DAISOLAR-CHAT-2") }
    end

    assert_includes err, "sentry:investigate failed: invalid Sentry issue id: \"DAISOLAR-CHAT-2\""
  end

  test "aborts cleanly when outcome is not created with a task_id" do
    fake_queue = Object.new
    fake_queue.define_singleton_method(:enqueue_issue) do |issue_id|
      Sentry::InvestigationQueue::Outcome.new(issue_id: issue_id, action: :deleted, task_id: nil)
    end

    out, err = stub_method(Sentry::InvestigationQueue, :new, fake_queue) do
      capture_io do
        assert_raises(SystemExit) { Rake::Task["sentry:investigate"].invoke("7922990008") }
      end
    end

    assert_not_includes out, "Claudio task #"
    assert_includes err, "sentry:investigate failed: unexpected outcome deleted (task_id=nil)"
  end
end
