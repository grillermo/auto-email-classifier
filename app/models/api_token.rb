# frozen_string_literal: true

require "digest"
require "securerandom"

class ApiToken < ApplicationRecord
  validates :token_digest, presence: true, uniqueness: true
  validates :label, presence: true

  def self.issue(label: "unknown")
    raw_token = SecureRandom.hex(32)
    record = create!(
      token_digest: digest(raw_token),
      label: label.to_s.strip.presence || "unknown"
    )
    [raw_token, record]
  end

  def self.authenticate(raw_token)
    return nil if raw_token.blank?

    candidate_digest = digest(raw_token)
    record = find_by(token_digest: candidate_digest)
    return nil unless record
    return nil unless ActiveSupport::SecurityUtils.secure_compare(record.token_digest, candidate_digest)

    record
  end

  def self.digest(raw_token)
    Digest::SHA256.hexdigest(raw_token.to_s)
  end

  def touch_last_used!
    return if last_used_at.present? && last_used_at > 1.hour.ago

    update_column(:last_used_at, Time.current)
  end
end
