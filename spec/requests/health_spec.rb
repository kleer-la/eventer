# frozen_string_literal: true

require 'rails_helper'

# /up: Kamal only sends traffic to a new container once it answers 200, so a
# deploy missing a secret keeps the previous version serving.
RSpec.describe 'GET /up', type: :request do
  it 'is up when nothing the environment needs is missing' do
    get '/up'

    expect(response).to have_http_status(:ok)
  end

  it 'is down when a required variable is missing, naming it only in the log' do
    allow(RequiredEnv).to receive(:missing).and_return(%w[CACHE_RESET_TOKEN])
    allow(Rails.logger).to receive(:error)

    get '/up'

    expect(response).to have_http_status(:internal_server_error)
    expect(response.body).not_to include('CACHE_RESET_TOKEN')
    expect(Rails.logger).to have_received(:error).with(/CACHE_RESET_TOKEN/)
  end
end
