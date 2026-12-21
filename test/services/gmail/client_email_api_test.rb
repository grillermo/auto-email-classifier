# frozen_string_literal: true

require "test_helper"

class Gmail::ClientEmailApiTest < ActiveSupport::TestCase
  Header = Struct.new(:name, :value, keyword_init: true)
  PartBody = Struct.new(:data, :attachment_id, :size, keyword_init: true)
  Part = Struct.new(:mime_type, :filename, :headers, :body, :parts, keyword_init: true)
  FakeMessage = Struct.new(:id, :thread_id, :snippet, :label_ids, :payload, keyword_init: true)
  FakeThread = Struct.new(:id, :messages, keyword_init: true)
  FakeDraft = Struct.new(:id, :message, keyword_init: true)
  FakeLabel = Struct.new(:id, :name, keyword_init: true)
  FakeListResponse = Struct.new(:messages, :drafts, :labels, :next_page_token, keyword_init: true)
  FakeAttachment = Struct.new(:data, :size, keyword_init: true)

  def build_client_with_fake_service(fake_service)
    client = Gmail::Client.allocate
    client.instance_variable_set(:@user_id, "me")
    client.instance_variable_set(:@service, fake_service)
    client.instance_variable_set(:@label_name_to_id, nil)
    client
  end

  test "build_rfc2822_message builds headers and body with CRLF" do
    client = build_client_with_fake_service(Object.new)

    raw = client.send(
      :build_rfc2822_message,
      to: "alice@example.com",
      cc: "bob@example.com",
      bcc: "carol@example.com",
      subject: "Hello\r\nInjected: bad",
      body: "Line 1\nLine 2",
      in_reply_to: "<msg1@example.com>",
      references: "<msg0@example.com> <msg1@example.com>"
    )

    headers_part, body_part = raw.split("\r\n\r\n", 2)
    lines = headers_part.split("\r\n")

    assert_includes lines, "To: alice@example.com"
    assert_includes lines, "Cc: bob@example.com"
    assert_includes lines, "Bcc: carol@example.com"
    assert_includes lines, "Subject: Hello Injected: bad"
    assert_includes lines, "In-Reply-To: <msg1@example.com>"
    assert_includes lines, "References: <msg0@example.com> <msg1@example.com>"
    assert_includes lines, "MIME-Version: 1.0"
    assert_includes lines, "Content-Type: text/plain; charset=UTF-8"
    assert_equal "Line 1\nLine 2", body_part
  end

  test "extract_attachments recursively collects attachment parts" do
    client = build_client_with_fake_service(Object.new)

    nested_attachment = Part.new(
      mime_type: "application/pdf",
      filename: "invoice.pdf",
      body: PartBody.new(attachment_id: "att_1", size: 2048),
      parts: nil
    )
    inline_text = Part.new(
      mime_type: "text/plain",
      filename: "",
      body: PartBody.new(data: "hello", attachment_id: nil, size: 5),
      parts: nil
    )
    top_attachment = Part.new(
      mime_type: "image/png",
      filename: "logo.png",
      body: PartBody.new(attachment_id: "att_2", size: 512),
      parts: nil
    )
    payload = Part.new(
      mime_type: "multipart/mixed",
      filename: nil,
      body: PartBody.new,
      parts: [
        Part.new(mime_type: "multipart/alternative", parts: [inline_text, nested_attachment]),
        top_attachment
      ]
    )

    attachments = client.send(:extract_attachments, payload)

    assert_equal [
      { attachment_id: "att_1", filename: "invoice.pdf", mime_type: "application/pdf", size: 2048 },
      { attachment_id: "att_2", filename: "logo.png", mime_type: "image/png", size: 512 }
    ], attachments
    assert_equal [], client.send(:extract_attachments, nil)
  end

  test "resolve_label_id matches system labels, exact ids, and case-insensitive names" do
    fake_service = Object.new
    fake_service.define_singleton_method(:list_user_labels) do |_user_id|
      FakeListResponse.new(labels: [
        FakeLabel.new(id: "Label_42", name: "Receipts"),
        FakeLabel.new(id: "Label_99", name: "Work/Urgent")
      ])
    end

    client = build_client_with_fake_service(fake_service)

    assert_equal "INBOX", client.resolve_label_id("INBOX")
    assert_equal "Label_42", client.resolve_label_id("Label_42")
    assert_equal "Label_42", client.resolve_label_id("receipts")
    assert_equal "Label_99", client.resolve_label_id("WORK/URGENT")
    assert_nil client.resolve_label_id("NonExistent")
    assert_nil client.resolve_label_id("")
    assert_nil client.resolve_label_id(nil)
  end

  test "create_draft constructs threaded reply headers using Reply-To and avoids duplicate Re:" do
    captured = {}
    original_message = FakeMessage.new(
      id: "orig_1",
      thread_id: "thread_9",
      payload: Part.new(
        headers: [
          Header.new(name: "From", value: "sender@example.com"),
          Header.new(name: "Reply-To", value: "reply@example.com"),
          Header.new(name: "Subject", value: "Project Update"),
          Header.new(name: "Message-ID", value: "<orig1@example.com>"),
          Header.new(name: "References", value: "<root@example.com>")
        ]
      )
    )

    fake_service = Object.new
    fake_service.define_singleton_method(:get_user_message) do |_user_id, message_id, format:|
      captured[:fetched_id] = message_id
      captured[:fetched_format] = format
      original_message
    end
    fake_service.define_singleton_method(:create_user_draft) do |_user_id, draft|
      captured[:draft] = draft
      FakeDraft.new(id: "draft_1", message: FakeMessage.new(id: "msg_draft_1", thread_id: "thread_9"))
    end

    client = build_client_with_fake_service(fake_service)
    result = client.create_draft(body: "Thanks!", reply_to_message_id: "orig_1")

    assert_equal "orig_1", captured[:fetched_id]
    assert_equal "full", captured[:fetched_format]

    assert_equal "draft_1", result[:id]
    assert_equal "msg_draft_1", result[:message_id]
    assert_equal "thread_9", result[:thread_id]
    assert_equal "reply@example.com", result[:to]
    assert_equal "Re: Project Update", result[:subject]

    draft_msg = captured[:draft].message
    assert_equal "thread_9", draft_msg.thread_id
    assert_includes draft_msg.raw, "To: reply@example.com\r\n"
    assert_includes draft_msg.raw, "Subject: Re: Project Update\r\n"
    assert_includes draft_msg.raw, "In-Reply-To: <orig1@example.com>\r\n"
    assert_includes draft_msg.raw, "References: <root@example.com> <orig1@example.com>\r\n"
    assert_includes draft_msg.raw, "\r\n\r\nThanks!"

    # Verify google-apis-gmail_v1 serializes raw as base64url once (not double-encoded)
    json = JSON.parse(draft_msg.to_json)
    assert_equal draft_msg.raw, Base64.urlsafe_decode64(json["raw"])
  end

  test "create_draft reply falls back to From and preserves existing Re: prefix" do
    captured = {}
    original_message = FakeMessage.new(
      id: "orig_2",
      thread_id: "thread_10",
      payload: Part.new(
        headers: [
          Header.new(name: "From", value: "sender@example.com"),
          Header.new(name: "Subject", value: "re: Already Replied"),
          Header.new(name: "Message-ID", value: "<orig2@example.com>")
        ]
      )
    )

    fake_service = Object.new
    fake_service.define_singleton_method(:get_user_message) { |_u, _id, format:| original_message }
    fake_service.define_singleton_method(:create_user_draft) do |_u, draft|
      captured[:draft] = draft
      FakeDraft.new(id: "draft_2", message: FakeMessage.new(id: "msg_draft_2", thread_id: "thread_10"))
    end

    client = build_client_with_fake_service(fake_service)
    result = client.create_draft(body: "Got it", reply_to_message_id: "orig_2")

    assert_equal "sender@example.com", result[:to]
    assert_equal "re: Already Replied", result[:subject]
    assert_includes captured[:draft].message.raw, "References: <orig2@example.com>\r\n"
  end

  test "fetch_attachment returns metadata and strict base64 encoded data" do
    raw_bytes = "\x89PNG\r\n\x1a\n".b
    fake_service = Object.new
    fake_service.define_singleton_method(:get_user_message_attachment) do |_u, _msg_id, _att_id|
      FakeAttachment.new(data: raw_bytes, size: raw_bytes.bytesize)
    end
    fake_service.define_singleton_method(:get_user_message) do |_u, _msg_id, format:|
      FakeMessage.new(
        id: "m1",
        payload: Part.new(
          parts: [
            Part.new(
              mime_type: "image/png",
              filename: "pic.png",
              body: PartBody.new(attachment_id: "att_9", size: raw_bytes.bytesize)
            )
          ]
        )
      )
    end

    client = build_client_with_fake_service(fake_service)
    result = client.fetch_attachment(message_id: "m1", attachment_id: "att_9")

    assert_equal "pic.png", result[:filename]
    assert_equal "image/png", result[:mime_type]
    assert_equal raw_bytes.bytesize, result[:size]
    assert_equal Base64.strict_encode64(raw_bytes), result[:data_base64]
  end

  test "search_messages, fetch_thread, list_drafts, fetch_draft, update_draft, and delete_draft" do
    deleted = []
    fake_msg = FakeMessage.new(
      id: "m1",
      thread_id: "t1",
      snippet: "Hello snippet",
      label_ids: ["INBOX"],
      payload: Part.new(
        mime_type: "text/plain",
        headers: [
          Header.new(name: "Date", value: "Mon, 1 Jan 2026 10:00:00 +0000"),
          Header.new(name: "From", value: "a@example.com"),
          Header.new(name: "To", value: "b@example.com"),
          Header.new(name: "Subject", value: "Hi"),
          Header.new(name: "Message-ID", value: "<m1@example.com>")
        ],
        body: PartBody.new(data: Base64.urlsafe_encode64("Body text"))
      )
    )

    fake_service = Object.new
    fake_service.define_singleton_method(:list_user_messages) do |_u, **_opts|
      FakeListResponse.new(messages: [FakeMessage.new(id: "m1")], next_page_token: "next_1")
    end
    fake_service.define_singleton_method(:get_user_message) { |_u, _id, **_opts| fake_msg }
    fake_service.define_singleton_method(:get_user_thread) do |_u, id, format:|
      FakeThread.new(id: id, messages: [fake_msg])
    end
    fake_service.define_singleton_method(:list_user_drafts) do |_u, **_opts|
      FakeListResponse.new(drafts: [FakeDraft.new(id: "d1")], next_page_token: nil)
    end
    fake_service.define_singleton_method(:get_user_draft) do |_u, id, format:|
      FakeDraft.new(id: id, message: fake_msg)
    end
    fake_service.define_singleton_method(:update_user_draft) do |_u, id, _draft|
      FakeDraft.new(id: id, message: FakeMessage.new(id: "m_upd", thread_id: "t1"))
    end
    fake_service.define_singleton_method(:delete_user_draft) do |_u, id|
      deleted << id
    end

    client = build_client_with_fake_service(fake_service)

    search = client.search_messages(query: "hi")
    assert_equal "next_1", search[:next_page_token]
    assert_equal 1, search[:messages].size
    assert_equal "Hi", search[:messages].first[:subject]

    thread = client.fetch_thread("t1")
    assert_equal "t1", thread[:id]
    assert_equal "<m1@example.com>", thread[:messages].first[:message_id_header]

    drafts = client.list_drafts
    assert_equal "d1", drafts[:drafts].first[:id]

    draft = client.fetch_draft("d1")
    assert_equal "Body text", draft[:body]

    updated = client.update_draft(draft_id: "d1", to: "b@example.com", subject: "Updated", body: "New body")
    assert_equal "m_upd", updated[:message_id]

    client.delete_draft("d1")
    assert_equal ["d1"], deleted
  end
end
