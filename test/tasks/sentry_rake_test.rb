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

  # Runs the task against a queue whose enqueue_issue is the block.
  def investigate(issue_id, &enqueue)
    fake_queue = Object.new
    fake_queue.define_singleton_method(:enqueue_issue, &enqueue)
    stub_method(Sentry::InvestigationQueue, :new, fake_queue) do
      capture_io { invoke_task(issue_id) }
    end
  end

  def invoke_task(issue_id)
    Rake::Task["sentry:investigate"].invoke(issue_id)
    @aborted = false
  rescue SystemExit
    @aborted = true
  end

  def outcome(result, reason: nil, run_id: 14, task_id: nil)
    Sentry::InvestigationQueue::Outcome.new(
      issue_id: "7922990008", result: result, reason: reason, run_id: run_id, task_id: task_id
    )
  end

  test "sends the issue and prints the started task" do
    received = nil
    answer = outcome(:started, task_id: 88)
    out, err = investigate("7922990008") { |issue_id| received = issue_id; answer }

    assert_equal "7922990008", received
    assert_includes out, "Started the investigation of Sentry issue 7922990008: Claudio task #88"
    assert_empty err
    assert_not @aborted
  end

  test "a waiting event is a success that names the run" do
    answer = outcome(:waiting, run_id: 15)
    out, err = investigate("7922990008") { |_| answer }

    assert_includes out, "waits for the open investigation to finish: loop run #15"
    assert_empty err
    assert_not @aborted
  end

  test "aborts when the loop is paused, because nothing will run" do
    answer = outcome(:skipped, reason: "paused", run_id: 16)
    out, err = investigate("7922990008") { |_| answer }

    assert @aborted
    assert_empty out
    assert_includes err, "started nothing: 7922990008:skipped paused (run #16)"
    assert_includes err, "Run now"
  end

  test "aborts with usage when issue_id is omitted" do
    _out, err = investigate(nil) { |_| flunk "must not be called" }

    assert @aborted
    assert_includes err, "Usage: bin/rails 'sentry:investigate[<issue_number>]'"
  end

  test "aborts with the message of a RetryableError" do
    _out, err = investigate("7922990008") do |_|
      raise Sentry::InvestigationQueue::RetryableError, "claudio POST /events answered 404"
    end

    assert @aborted
    assert_includes err, "sentry:investigate failed: claudio POST /events answered 404"
  end

  test "aborts on an id that is not a number" do
    _out, err = capture_io { invoke_task("DAISOLAR-CHAT-2") }

    assert @aborted
    assert_includes err, "sentry:investigate failed: invalid Sentry issue id: \"DAISOLAR-CHAT-2\""
  end
end
