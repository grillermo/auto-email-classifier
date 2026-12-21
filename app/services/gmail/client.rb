# frozen_string_literal: true

require "base64"
require "google/apis/gmail_v1"

module Gmail
  class Client
    APPLICATION_NAME = "Email Rule Automation"
    DEFAULT_TOKEN_PATH = Gmail::Authorization::DEFAULT_TOKEN_PATH
    AUTHORIZATION_USER_ID = Gmail::Authorization::USER_ID
    MAX_RESULTS_LIMIT = 500

    SYSTEM_LABELS = %w[
      CATEGORY_FORUMS
      CATEGORY_PERSONAL
      CATEGORY_PROMOTIONS
      CATEGORY_SOCIAL
      CATEGORY_UPDATES
      CHAT
      DRAFT
      IMPORTANT
      INBOX
      SENT
      SPAM
      STARRED
      TRASH
      UNREAD
      YELLOW_STAR
    ].freeze

    def self.for_authentication(gmail_authentication)
      manager = Gmail::OauthManager.new(gmail_authentication: gmail_authentication)
      credentials = manager.ensure_credentials!
      allocate.tap { |c| c.send(:initialize_with_credentials, credentials) }
    end

    def initialize(user_id: "me", token_path: Gmail::Authorization.default_token_path)
      @user_id = user_id
      @authorization = Gmail::Authorization.new(token_path: token_path)
      @service = Google::Apis::GmailV1::GmailService.new
      @service.client_options.application_name = APPLICATION_NAME
      @service.authorization = authorization.required_credentials(user_id: AUTHORIZATION_USER_ID)
      @label_name_to_id = nil
    end

    def profile
      service.get_user_profile(user_id)
    end

    def list_labels
      response = service.list_user_labels(user_id)
      Array(response.labels).map do |label|
        {
          "id" => label.id,
          "name" => label.name
        }
      end
    end

    def resolve_label_id(label_name_or_id)
      return nil if label_name_or_id.blank?
      return label_name_or_id if SYSTEM_LABELS.include?(label_name_or_id)

      labels = list_labels
      exact_id = labels.find { |label| label["id"] == label_name_or_id }
      return exact_id["id"] if exact_id

      by_name = labels.find { |label| label["name"]&.casecmp?(label_name_or_id) }
      by_name&.dig("id")
    end

    def search_messages(query: nil, label_ids: nil, max_results: 20, page_token: nil)
      response = service.list_user_messages(
        user_id,
        q: query,
        label_ids: label_ids,
        max_results: max_results,
        page_token: page_token
      )

      messages = Array(response.messages).map do |msg|
        meta = service.get_user_message(
          user_id,
          msg.id,
          format: "metadata",
          metadata_headers: %w[Date From To Subject]
        )
        headers = meta.payload&.headers || []

        {
          id: meta.id,
          thread_id: meta.thread_id,
          date: find_header(headers, "Date"),
          from: find_header(headers, "From"),
          to: find_header(headers, "To"),
          subject: find_header(headers, "Subject"),
          snippet: meta.snippet,
          label_ids: meta.label_ids || []
        }
      end

      {
        messages: messages,
        next_page_token: response.next_page_token
      }
    end

    def fetch_detailed_message(message_id)
      message = service.get_user_message(user_id, message_id, format: "full")
      normalize_detailed_message(message)
    end

    def fetch_thread(thread_id)
      thread = service.get_user_thread(user_id, thread_id, format: "full")
      {
        id: thread.id,
        messages: Array(thread.messages).map { |msg| normalize_detailed_message(msg) }
      }
    end

    def fetch_attachment(message_id:, attachment_id:)
      attachment = service.get_user_message_attachment(user_id, message_id, attachment_id)
      message = service.get_user_message(user_id, message_id, format: "full")
      meta = extract_attachments(message.payload).find { |a| a[:attachment_id] == attachment_id }

      {
        filename: meta&.dig(:filename),
        mime_type: meta&.dig(:mime_type),
        size: attachment.size || meta&.dig(:size),
        data_base64: Base64.strict_encode64(attachment.data.to_s)
      }
    end

    def list_drafts(max_results: 20, page_token: nil)
      response = service.list_user_drafts(
        user_id,
        max_results: max_results,
        page_token: page_token
      )

      drafts = Array(response.drafts).map do |draft_ref|
        draft = service.get_user_draft(user_id, draft_ref.id, format: "metadata")
        message = draft.message
        headers = message&.payload&.headers || []

        {
          id: draft.id,
          message_id: message&.id,
          thread_id: message&.thread_id,
          to: find_header(headers, "To"),
          subject: find_header(headers, "Subject"),
          snippet: message&.snippet,
          date: find_header(headers, "Date")
        }
      end

      {
        drafts: drafts,
        next_page_token: response.next_page_token
      }
    end

    def fetch_draft(draft_id)
      draft = service.get_user_draft(user_id, draft_id, format: "full")
      message = draft.message
      headers = message&.payload&.headers || []

      {
        id: draft.id,
        message_id: message&.id,
        thread_id: message&.thread_id,
        from: find_header(headers, "From"),
        to: find_header(headers, "To"),
        cc: find_header(headers, "Cc"),
        bcc: find_header(headers, "Bcc"),
        subject: find_header(headers, "Subject"),
        body: extract_best_body(message&.payload),
        date: find_header(headers, "Date"),
        attachments: extract_attachments(message&.payload)
      }
    end

    def create_draft(to: nil, subject: nil, body:, cc: nil, bcc: nil, reply_to_message_id: nil)
      resolved_to = to
      resolved_subject = subject
      thread_id = nil
      in_reply_to = nil
      references = nil

      if reply_to_message_id.present?
        original = service.get_user_message(user_id, reply_to_message_id, format: "full")
        orig_headers = original.payload&.headers || []

        thread_id = original.thread_id
        orig_message_id = find_header(orig_headers, "Message-ID")
        orig_references = find_header(orig_headers, "References")
        in_reply_to = orig_message_id
        references = [orig_references, orig_message_id].compact_blank.join(" ").presence

        if resolved_to.blank?
          resolved_to = find_header(orig_headers, "Reply-To").presence || find_header(orig_headers, "From")
        end

        if resolved_subject.blank?
          orig_subject = find_header(orig_headers, "Subject").to_s
          resolved_subject = orig_subject.match?(/\ARe:/i) ? orig_subject : "Re: #{orig_subject}"
        end
      end

      raw_rfc2822 = build_rfc2822_message(
        to: resolved_to,
        subject: resolved_subject,
        body: body,
        cc: cc,
        bcc: bcc,
        in_reply_to: in_reply_to,
        references: references
      )

      message = Google::Apis::GmailV1::Message.new(raw: raw_rfc2822, thread_id: thread_id)
      draft = Google::Apis::GmailV1::Draft.new(message: message)
      created = service.create_user_draft(user_id, draft)

      {
        id: created.id,
        message_id: created.message&.id,
        thread_id: created.message&.thread_id,
        to: resolved_to,
        subject: resolved_subject
      }
    end

    def update_draft(draft_id:, to:, subject:, body:, cc: nil, bcc: nil, thread_id: nil)
      raw_rfc2822 = build_rfc2822_message(
        to: to,
        subject: subject,
        body: body,
        cc: cc,
        bcc: bcc
      )

      message = Google::Apis::GmailV1::Message.new(raw: raw_rfc2822, thread_id: thread_id)
      draft = Google::Apis::GmailV1::Draft.new(message: message)
      updated = service.update_user_draft(user_id, draft_id, draft)

      {
        id: updated.id,
        message_id: updated.message&.id,
        thread_id: updated.message&.thread_id,
        to: to,
        subject: subject
      }
    end

    def delete_draft(draft_id)
      service.delete_user_draft(user_id, draft_id)
    end

    def list_message_ids(query:, max_results: 100)
      messages = []
      page_token = nil

      loop do
        remaining = max_results - messages.size
        page_size = [remaining, MAX_RESULTS_LIMIT].min
        break if page_size <= 0

        response = service.list_user_messages(
          user_id,
          q: query,
          max_results: page_size,
          page_token: page_token
        )

        break if response.messages.nil? || response.messages.empty?

        messages.concat(response.messages)
        break if messages.size >= max_results || response.next_page_token.nil?

        page_token = response.next_page_token
      end

      messages.take(max_results).map(&:id)
    end

    def fetch_message(message_id)
      service.get_user_message(user_id, message_id, format: "full")
    end

    def fetch_normalized_message(message_id)
      message = fetch_message(message_id)
      headers = message.payload&.headers || []

      {
        id: message.id,
        thread_id: message.thread_id,
        date: find_header(headers, "Date"),
        from: find_header(headers, "From"),
        to: find_header(headers, "To"),
        subject: find_header(headers, "Subject"),
        snippet: message.snippet,
        body: extract_best_body(message.payload),
        label_ids: message.label_ids || [],
        raw: message
      }
    end

    def modify_message(message_id:, add_label_ids: [], remove_label_ids: [])
      request = Google::Apis::GmailV1::ModifyMessageRequest.new(
        add_label_ids: add_label_ids,
        remove_label_ids: remove_label_ids
      )
      service.modify_message(user_id, message_id, request)
    end

    def mark_message_read(message_id)
      modify_message(message_id: message_id, remove_label_ids: ["UNREAD"])
    end

    def trash_message(message_id)
      service.trash_user_message(user_id, message_id)
    end

    def ensure_label_id(label_name)
      return label_name if SYSTEM_LABELS.include?(label_name)

      map = label_name_to_id
      return map[label_name] if map.key?(label_name)

      created = service.create_user_label(
        user_id,
        Google::Apis::GmailV1::Label.new(
          name: label_name,
          label_list_visibility: "labelShow",
          message_list_visibility: "show"
        )
      )

      @label_name_to_id = nil
      created.id
    end

    def send_plain_text(to:, subject:, body:, from: "me")
      raw_message = <<~MESSAGE
        From: #{from}
        To: #{to}
        Subject: #{subject}
        MIME-Version: 1.0
        Content-Type: text/plain; charset=UTF-8

        #{body}
      MESSAGE

      encoded = Base64.urlsafe_encode64(raw_message, padding: false)
      message = Google::Apis::GmailV1::Message.new(raw: encoded)
      service.send_user_message(user_id, message)
    end

  private

    attr_reader :authorization, :service, :user_id

    def initialize_with_credentials(credentials)
      @user_id = "me"
      @service = Google::Apis::GmailV1::GmailService.new
      @service.client_options.application_name = APPLICATION_NAME
      @service.authorization = credentials
      @label_name_to_id = nil
    end

    def label_name_to_id
      @label_name_to_id ||= begin
        response = service.list_user_labels(user_id)
        Array(response.labels).index_by(&:name).transform_values(&:id)
      end
    end

    def find_header(headers, name)
      headers.find { |header| header.name.casecmp?(name) }&.value
    end

    def extract_best_body(payload)
      plain_text = extract_body_with_encoding(payload, "text/plain")
      return plain_text unless plain_text.empty?

      html = extract_body_with_encoding(payload, "text/html")
      return strip_html(html) unless html.empty?

      ""
    end

    def extract_body_with_encoding(payload, mime_type)
      return "" if payload.nil?

      if payload.mime_type == mime_type && payload.body&.data
        return decode_body_with_encoding(payload.body.data, payload.headers)
      end

      Array(payload.parts).each do |part|
        if part.mime_type == mime_type && part.body&.data
          return decode_body_with_encoding(part.body.data, part.headers)
        end

        result = extract_body_with_encoding(part, mime_type)
        return result unless result.empty?
      end

      ""
    end

    def decode_body_with_encoding(encoded_data, headers)
      return "" if encoded_data.nil? || encoded_data.empty?

      content_type = find_header(headers || [], "Content-Type")
      charset = extract_charset(content_type) || "UTF-8"

      decoded = begin
        Base64.urlsafe_decode64(encoded_data)
      rescue ArgumentError
        encoded_data.dup
      end

      decoded.encode("UTF-8", charset, invalid: :replace, undef: :replace)
    rescue Encoding::InvalidByteSequenceError, Encoding::UndefinedConversionError
      decoded.force_encoding("UTF-8")
    end

    def extract_charset(content_type)
      return nil if content_type.nil?

      match = content_type.match(/charset=["']?([^"';\s]+)["']?/i)
      match&.[](1)
    end

    def strip_html(content)
      ActionController::Base.helpers.strip_tags(content)
    end

    def normalize_detailed_message(message)
      headers = message.payload&.headers || []

      {
        id: message.id,
        thread_id: message.thread_id,
        date: find_header(headers, "Date"),
        from: find_header(headers, "From"),
        to: find_header(headers, "To"),
        cc: find_header(headers, "Cc"),
        subject: find_header(headers, "Subject"),
        message_id_header: find_header(headers, "Message-ID"),
        references: find_header(headers, "References"),
        snippet: message.snippet,
        body: extract_best_body(message.payload),
        label_ids: message.label_ids || [],
        attachments: extract_attachments(message.payload)
      }
    end

    def extract_attachments(payload)
      return [] if payload.nil?

      attachments = []
      collect_attachments(payload, attachments)
      attachments
    end

    def collect_attachments(part, attachments)
      if part.filename.present? && part.body&.attachment_id.present?
        attachments << {
          attachment_id: part.body.attachment_id,
          filename: part.filename,
          mime_type: part.mime_type,
          size: part.body.size
        }
      end

      Array(part.parts).each do |subpart|
        collect_attachments(subpart, attachments)
      end
    end

    def build_rfc2822_message(to:, subject:, body:, cc: nil, bcc: nil, in_reply_to: nil, references: nil)
      headers = []
      headers << "To: #{sanitize_header_value(to)}" if to.present?
      headers << "Cc: #{sanitize_header_value(cc)}" if cc.present?
      headers << "Bcc: #{sanitize_header_value(bcc)}" if bcc.present?
      headers << "Subject: #{sanitize_header_value(subject)}" if subject.present?
      headers << "In-Reply-To: #{sanitize_header_value(in_reply_to)}" if in_reply_to.present?
      headers << "References: #{sanitize_header_value(references)}" if references.present?
      headers << "MIME-Version: 1.0"
      headers << "Content-Type: text/plain; charset=UTF-8"

      "#{headers.join("\r\n")}\r\n\r\n#{body}"
    end

    def sanitize_header_value(value)
      value.to_s.gsub(/[\r\n]+/, " ").strip
    end
  end
end
