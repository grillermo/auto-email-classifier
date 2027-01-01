# Sends each Sentry alert issue in the email to Claudio's Sentry loop, which
# starts, queues or skips the investigation. RetryableError re-raises so the rule
# is not marked applied, the email stays in the inbox, and the next listener
# cycle retries.
msg = message.to_h.with_indifferent_access
result = Sentry::InvestigationQueue.new.process_email(msg)

summary = result.issues.empty? ? "no alert link" : result.outcomes.join(", ")
puts "[create_sentry_investigation] message=#{msg[:id]} #{summary}"
