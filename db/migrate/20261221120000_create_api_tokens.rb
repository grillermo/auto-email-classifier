# frozen_string_literal: true

class CreateApiTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :api_tokens, id: :uuid do |t|
      t.string :token_digest, null: false
      t.string :label, null: false, default: "unknown"
      t.datetime :last_used_at

      t.timestamps
    end

    add_index :api_tokens, :token_digest, unique: true
  end
end
