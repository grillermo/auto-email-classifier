# frozen_string_literal: true

module Api
  module V1
    module Email
      class LabelsController < Api::V1::BaseController
        def index
          client = gmail_client
          return unless client

          render json: { labels: client.list_labels }
        end
      end
    end
  end
end
