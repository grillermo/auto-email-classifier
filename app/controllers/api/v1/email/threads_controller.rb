# frozen_string_literal: true

module Api
  module V1
    module Email
      class ThreadsController < Api::V1::BaseController
        def show
          client = gmail_client
          return unless client

          render json: client.fetch_thread(params[:id])
        end
      end
    end
  end
end
