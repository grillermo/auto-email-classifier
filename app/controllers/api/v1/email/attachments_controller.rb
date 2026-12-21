# frozen_string_literal: true

module Api
  module V1
    module Email
      class AttachmentsController < Api::V1::BaseController
        def show
          client = gmail_client
          return unless client

          render json: client.fetch_attachment(message_id: params[:message_id], attachment_id: params[:id])
        end
      end
    end
  end
end
