# Records a Meta "Recibo de tus fondos" email as ad spend in comunidad-antesis.
# A retryable error re-raises, so the rule is not marked applied and the next
# listener cycle retries; an email the app cannot use gets a Gmail label.
begin
  result = AdSpend::IngestClient.new.deliver(message)
  puts "[record_meta_ad_funds] #{result.status} #{result.body}"
rescue AdSpend::IngestClient::RejectedError => e
  puts "[record_meta_ad_funds] rejected: #{e.message}"
  begin
    gmail_client.modify_message(
      message_id: message.to_h.with_indifferent_access[:id],
      add_label_ids: [ gmail_client.ensure_label_id("meta-ad-funds-failed") ]
    )
  rescue StandardError => label_error
    puts "[record_meta_ad_funds] could not add meta-ad-funds-failed label: #{label_error.class} #{label_error.message}"
  end
end
