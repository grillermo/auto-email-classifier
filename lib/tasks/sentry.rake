# frozen_string_literal: true

namespace :sentry do
  desc "Create a Claudio investigation task for a Sentry issue number (e.g. bin/rails 'sentry:investigate[7922990008]')"
  task :investigate, [ :issue_id ] => :environment do |_task, args|
    issue_id = args[:issue_id].to_s.strip
    abort "Usage: bin/rails 'sentry:investigate[<issue_number>]'" if issue_id.empty?

    outcome = Sentry::InvestigationQueue.new.enqueue_issue(issue_id)
    unless outcome.action == :created && outcome.task_id
      abort "sentry:investigate failed: unexpected outcome #{outcome.action} (task_id=#{outcome.task_id.inspect})"
    end

    puts "Queued investigation for Sentry issue #{outcome.issue_id}: Claudio task ##{outcome.task_id}"
  rescue ArgumentError, Sentry::InvestigationQueue::RetryableError => e
    abort "sentry:investigate failed: #{e.message}"
  end
end
