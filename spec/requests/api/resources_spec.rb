# frozen_string_literal: true

require 'rails_helper'

RSpec.describe '/api/resources', type: :request do
  describe 'GET /index' do
    it 'has title_es json' do
      create(:resource, title_es: 'some text')

      get '/api/resources', params: { format: :json }

      expect(response).to have_http_status(:success)
      expect(response.content_type).to include('application/json')

      json = JSON.parse(response.body)
      expect(json).to be_an(Array)
      expect(json).not_to be_empty
      expect(json.first['title_es']).to eq('some text')
    end
  end

  # The site shows the license at the foot of each card of a concepts
  # resource, next to its authors (#248).
  describe 'GET /show' do
    it 'gives the license and where it is explained' do
      resource = create(:resource, license: 'CC-BY-SA-4.0')

      get "/api/resources/#{resource.slug}", params: { format: :json }

      expect(response.parsed_body).to include('license' => 'CC-BY-SA-4.0',
                                              'license_url' => 'https://creativecommons.org/licenses/by-sa/4.0/')
    end

    it 'gives no license when it has none' do
      resource = create(:resource)

      get "/api/resources/#{resource.slug}", params: { format: :json }

      expect(response.parsed_body).to include('license' => nil, 'license_url' => nil)
    end
  end
end
