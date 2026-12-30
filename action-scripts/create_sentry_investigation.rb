# Queues a Claudio investigation task in daisolar-chat for each Sentry alert
# issue in the email. RetryableError re-raises so the rule is not marked
# applied, the email stays in the inbox, and the next listener cycle retries.
msg = message.to_h.with_indifferent_access
result = Sentry::InvestigationQueue.new.process_email(msg)

if result.issues.empty?
  puts "[create_sentry_investigation] message=#{msg[:id]} no alert link"
else
  summary = result.outcomes.map do |outcome|
    suffix = outcome.task_id ? "(##{outcome.task_id})" : ""
    "#{outcome.issue_id}:#{outcome.action}#{suffix}"
  end.join(", ")
  puts "[create_sentry_investigation] message=#{msg[:id]} #{summary}"
end
