# frozen_string_literal: true

require "test_helper"

module Api
  module V1
    class EmailApiTest < ActionDispatch::IntegrationTest
      setup do
        @user = User.create!(
          email: "owner@example.com",
          provider: "google_oauth2",
          uid: "uid-#{SecureRandom.hex(4)}"
        )
        @auth = GmailAuthentication.create!(
          user: @user,
          email: Api::V1::BaseController::TARGET_EMAIL,
          access_token: "test-access-token",
          refresh_token: "test-refresh-token",
          token_expires_at: 1.hour.from_now,
          status: :active
        )
        @raw_token, @token_record = ApiToken.issue(label: "test-client")
      end

      def auth_headers
        { "Authorization" => "Bearer #{@raw_token}" }
      end

      def lan_env
        { "REMOTE_ADDR" => "192.168.1.10" }
      end

      test "returns 401 Unauthorized without Bearer token" do
        get "/api/v1/email/labels", env: lan_env

        assert_response :unauthorized
        assert_equal "Unauthorized", response.parsed_body["error"]
      end

      test "returns 503 Service Unavailable when target GmailAuthentication is missing" do
        @auth.destroy!

        get "/api/v1/email/labels", headers: auth_headers, env: lan_env

        assert_response :service_unavailable
        assert_match(/requires re-authentication/, response.parsed_body["error"])
      end

      test "returns 503 Service Unavailable when target GmailAuthentication needs_reauth" do
        @auth.update!(status: :needs_reauth)

        get "/api/v1/email/labels", headers: auth_headers, env: lan_env

        assert_response :service_unavailable
        assert_match(/requires re-authentication/, response.parsed_body["error"])
      end

      test "GET /api/v1/email/labels returns labels" do
        fake_client = Object.new
        fake_client.define_singleton_method(:list_labels) do
          [{ id: "INBOX", name: "INBOX", type: "system" }]
        end

        stub_method(Gmail::Client, :for_authentication, ->(_auth) { fake_client }) do
          get "/api/v1/email/labels", headers: auth_headers, env: lan_env
        end

        assert_response :ok
        assert_equal({ "labels" => [{ "id" => "INBOX", "name" => "INBOX", "type" => "system" }] }, response.parsed_body)
      end

      test "GET /api/v1/email/messages resolves label and returns summaries" do
        captured = {}
        fake_client = Object.new
        fake_client.define_singleton_method(:resolve_label_id) { |label| label == "INBOX" ? "INBOX" : nil }
        fake_client.define_singleton_method(:search_messages) do |query:, label_ids:, max_results:, page_token:|
          captured[:query] = query
          captured[:label_ids] = label_ids
          captured[:max_results] = max_results
          captured[:page_token] = page_token
          { messages: [{ id: "m1", subject: "Invoice #1" }], next_page_token: nil }
        end

        stub_method(Gmail::Client, :for_authentication, ->(_auth) { fake_client }) do
          get "/api/v1/email/messages",
              params: { query: "invoice", label: "INBOX", max_results: 100 },
              headers: auth_headers,
              env: lan_env
        end

        assert_response :ok
        assert_equal "invoice", captured[:query]
        assert_equal ["INBOX"], captured[:label_ids]
        assert_equal 50, captured[:max_results]
        assert_equal([{ "id" => "m1", "subject" => "Invoice #1" }], response.parsed_body["messages"])
      end

      test "GET /api/v1/email/messages returns 404 for unknown label" do
        fake_client = Object.new
        fake_client.define_singleton_method(:resolve_label_id) { |_label| nil }

        stub_method(Gmail::Client, :for_authentication, ->(_auth) { fake_client }) do
          get "/api/v1/email/messages",
              params: { label: "NoSuchLabel" },
              headers: auth_headers,
              env: lan_env
        end

        assert_response :not_found
        assert_equal "Label not found: NoSuchLabel", response.parsed_body["error"]
      end

      test "GET /api/v1/email/messages/:id returns detailed message" do
        fake_client = Object.new
        fake_client.define_singleton_method(:fetch_detailed_message) do |id|
          { id: id, subject: "Hello", body_text: "World" }
        end

        stub_method(Gmail::Client, :for_authentication, ->(_auth) { fake_client }) do
          get "/api/v1/email/messages/msg_123", headers: auth_headers, env: lan_env
        end

        assert_response :ok
        assert_equal({ "id" => "msg_123", "subject" => "Hello", "body_text" => "World" }, response.parsed_body)
      end

      test "GET /api/v1/email/threads/:id returns thread messages" do
        fake_client = Object.new
        fake_client.define_singleton_method(:fetch_thread) do |id|
          { id: id, messages: [{ id: "m1" }, { id: "m2" }] }
        end

        stub_method(Gmail::Client, :for_authentication, ->(_auth) { fake_client }) do
          get "/api/v1/email/threads/thr_456", headers: auth_headers, env: lan_env
        end

        assert_response :ok
        assert_equal({ "id" => "thr_456", "messages" => [{ "id" => "m1" }, { "id" => "m2" }] }, response.parsed_body)
      end

      test "GET /api/v1/email/messages/:message_id/attachments/:id returns attachment JSON" do
        captured = {}
        fake_client = Object.new
        fake_client.define_singleton_method(:fetch_attachment) do |message_id:, attachment_id:|
          captured[:message_id] = message_id
          captured[:attachment_id] = attachment_id
          { data_base64: "aGVsbG8=", size: 5 }
        end

        stub_method(Gmail::Client, :for_authentication, ->(_auth) { fake_client }) do
          get "/api/v1/email/messages/msg_123/attachments/att_789", headers: auth_headers, env: lan_env
        end

        assert_response :ok
        assert_equal "msg_123", captured[:message_id]
        assert_equal "att_789", captured[:attachment_id]
        assert_equal({ "data_base64" => "aGVsbG8=", "size" => 5 }, response.parsed_body)
      end

      test "GET/POST/PATCH/DELETE /api/v1/email/drafts CRUD works and passes reply_to_message_id" do
        captured = {}
        fake_client = Object.new
        fake_client.define_singleton_method(:list_drafts) do |max_results:, page_token:|
          captured[:list] = { max_results: max_results, page_token: page_token }
          { drafts: [{ id: "d1" }], next_page_token: nil }
        end
        fake_client.define_singleton_method(:fetch_draft) do |id|
          { id: id, subject: "Draft 1", body_text: "Hi" }
        end
        fake_client.define_singleton_method(:create_draft) do |to:, subject:, body:, cc:, bcc:, reply_to_message_id:|
          captured[:create] = {
            to: to, subject: subject, body: body, cc: cc, bcc: bcc, reply_to_message_id: reply_to_message_id
          }
          { id: "d_new", thread_id: "t1" }
        end
        fake_client.define_singleton_method(:update_draft) do |draft_id:, to:, subject:, body:, cc:, bcc:, thread_id:|
          captured[:update] = {
            draft_id: draft_id, to: to, subject: subject, body: body, cc: cc, bcc: bcc, thread_id: thread_id
          }
          { id: draft_id, thread_id: thread_id }
        end
        fake_client.define_singleton_method(:delete_draft) do |id|
          captured[:deleted_id] = id
          true
        end

        stub_method(Gmail::Client, :for_authentication, ->(_auth) { fake_client }) do
          get "/api/v1/email/drafts", headers: auth_headers, env: lan_env
          assert_response :ok
          assert_equal 20, captured[:list][:max_results]
          assert_equal([{ "id" => "d1" }], response.parsed_body["drafts"])

          get "/api/v1/email/drafts/d1", headers: auth_headers, env: lan_env
          assert_response :ok
          assert_equal "d1", response.parsed_body["id"]

          post "/api/v1/email/drafts",
               params: { body: "Reply text", reply_to_message_id: "orig_99" },
               as: :json,
               headers: auth_headers,
               env: lan_env
          assert_response :created
          assert_equal "orig_99", captured[:create][:reply_to_message_id]
          assert_equal "Reply text", captured[:create][:body]
          assert_equal "d_new", response.parsed_body["id"]

          post "/api/v1/email/drafts",
               params: { to: "a@example.com" },
               as: :json,
               headers: auth_headers,
               env: lan_env
          assert_response :unprocessable_entity

          patch "/api/v1/email/drafts/d_new",
                params: { to: "a@example.com", subject: "Updated", body: "New body", thread_id: "t1" },
                as: :json,
                headers: auth_headers,
                env: lan_env
          assert_response :ok
          assert_equal "d_new", captured[:update][:draft_id]
          assert_equal "Updated", captured[:update][:subject]

          patch "/api/v1/email/drafts/d_new",
                params: { to: "a@example.com" },
                as: :json,
                headers: auth_headers,
                env: lan_env
          assert_response :unprocessable_entity

          delete "/api/v1/email/drafts/d_new", headers: auth_headers, env: lan_env
          assert_response :ok
          assert_equal "d_new", captured[:deleted_id]
          assert_equal({ "deleted" => true, "id" => "d_new" }, response.parsed_body)
        end
      end
    end
  end
end
