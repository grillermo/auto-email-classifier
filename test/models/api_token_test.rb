# frozen_string_literal: true

require "test_helper"

class ApiTokenTest < ActiveSupport::TestCase
  test "issue creates a token with SHA256 digest and returns raw token and record" do
    raw_token, record = ApiToken.issue(label: "macmini")

    assert_equal 64, raw_token.length
    assert record.persisted?
    assert_equal "macmini", record.label
    assert_equal ApiToken.digest(raw_token), record.token_digest
  end

  test "issue defaults blank label to unknown" do
    _, record = ApiToken.issue(label: "   ")

    assert_equal "unknown", record.label
  end

  test "authenticate returns record for valid raw token" do
    raw_token, record = ApiToken.issue(label: "test-client")

    assert_equal record, ApiToken.authenticate(raw_token)
  end

  test "authenticate returns nil for wrong or blank token" do
    ApiToken.issue(label: "test-client")

    assert_nil ApiToken.authenticate("wrong-token")
    assert_nil ApiToken.authenticate("")
    assert_nil ApiToken.authenticate(nil)
  end

  test "touch_last_used! sets last_used_at when nil and throttles updates within an hour" do
    _, record = ApiToken.issue(label: "throttle-test")
    assert_nil record.last_used_at

    record.touch_last_used!
    first_used_at = record.reload.last_used_at
    assert_not_nil first_used_at

    travel 30.minutes do
      record.touch_last_used!
      assert_equal first_used_at, record.reload.last_used_at
    end

    travel 2.hours do
      record.touch_last_used!
      assert_operator record.reload.last_used_at, :>, first_used_at
    end
  end
end
