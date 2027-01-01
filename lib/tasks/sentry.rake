# frozen_string_literal: true

namespace :sentry do
  desc "Ask Claudio's Sentry loop to investigate an issue number (e.g. bin/rails 'sentry:investigate[7922990008]')"
  task :investigate, [ :issue_id ] => :environment do |_task, args|
    issue_id = args[:issue_id].to_s.strip
    abort "Usage: bin/rails 'sentry:investigate[<issue_number>]'" if issue_id.empty?

    outcome = Sentry::InvestigationQueue.new.enqueue_issue(issue_id)
    case outcome.result
    when :started
      puts "Started the investigation of Sentry issue #{outcome.issue_id}: Claudio task ##{outcome.task_id}"
    when :waiting
      puts "Sentry issue #{outcome.issue_id} waits for the open investigation to finish: loop run ##{outcome.run_id}"
    else
      abort "sentry:investigate started nothing: #{outcome}. If the loop is paused, use Run now in the Claudio app."
    end
  rescue ArgumentError, Sentry::InvestigationQueue::RetryableError => e
    abort "sentry:investigate failed: #{e.message}"
  end
end
