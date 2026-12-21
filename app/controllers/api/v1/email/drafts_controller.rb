# frozen_string_literal: true

module Api
  module V1
    module Email
      class DraftsController < Api::V1::BaseController
        def index
          client = gmail_client
          return unless client

          max_results = (params[:max_results].presence || 20).to_i.clamp(1, 50)
          render json: client.list_drafts(max_results: max_results, page_token: params[:page_token].presence)
        end

        def show
          client = gmail_client
          return unless client

          render json: client.fetch_draft(params[:id])
        end

        def create
          client = gmail_client
          return unless client

          if params[:body].blank?
            render json: { error: "body is required" }, status: :unprocessable_entity
            return
          end

          draft = client.create_draft(
            to: params[:to].presence,
            subject: params[:subject].presence,
            body: params[:body],
            cc: params[:cc].presence,
            bcc: params[:bcc].presence,
            reply_to_message_id: params[:reply_to_message_id].presence
          )
          render json: draft, status: :created
        end

        def update
          client = gmail_client
          return unless client

          missing = %i[to subject body].select { |k| params[k].blank? }
          if missing.any?
            render json: { error: "Missing required fields: #{missing.join(', ')}" }, status: :unprocessable_entity
            return
          end

          draft = client.update_draft(
            draft_id: params[:id],
            to: params[:to],
            subject: params[:subject],
            body: params[:body],
            cc: params[:cc].presence,
            bcc: params[:bcc].presence,
            thread_id: params[:thread_id].presence
          )
          render json: draft, status: :ok
        end

        def destroy
          client = gmail_client
          return unless client

          client.delete_draft(params[:id])
          render json: { deleted: true, id: params[:id] }, status: :ok
        end
      end
    end
  end
end
