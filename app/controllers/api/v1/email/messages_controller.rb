# frozen_string_literal: true

module Api
  module V1
    module Email
      class MessagesController < Api::V1::BaseController
        def index
          client = gmail_client
          return unless client

          label_ids = nil
          if params[:label].present?
            resolved = client.resolve_label_id(params[:label])
            if resolved.nil?
              render json: { error: "Label not found: #{params[:label]}" }, status: :not_found
              return
            end
            label_ids = [resolved]
          end

          max_results = (params[:max_results].presence || 20).to_i.clamp(1, 50)
          result = client.search_messages(
            query: params[:query].presence,
            label_ids: label_ids,
            max_results: max_results,
            page_token: params[:page_token].presence
          )
          render json: result
        end

        def show
          client = gmail_client
          return unless client

          render json: client.fetch_detailed_message(params[:id])
        end
      end
    end
  end
end
