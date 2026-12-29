# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RequiredEnv do
  def with_env(values)
    saved = values.keys.index_with { |name| ENV.fetch(name, nil) }
    values.each { |name, value| ENV[name] = value }
    yield
  ensure
    saved.each { |name, value| ENV[name] = value }
  end

  it 'asks production (QA too: both run as production) for what the site cannot work without' do
    expect(described_class::BY_ENVIRONMENT['production'])
      .to include('DATABASE_URL', 'SECRET_KEY_BASE', 'GOOGLE_CLIENT_ID', 'KEVENTER_AWS_ACCESS_KEY_ID',
                  'RECAPTCHA_SECRET_KEY', 'CONTACT_US_SECRET', 'CACHE_RESET_TOKEN', 'WEBSITE_URL', 'XERO_CLIENT_ID')
  end

  # Mail goes through the Workspace relay by IP: no user, no password.
  it 'does not ask for what is optional' do
    expect(described_class::BY_ENVIRONMENT['production'])
      .not_to include('KEVENTER_SMTP_USERNAME', 'KEVENTER_SMTP_PASSWORD', 'TTS_API_SECRET')
  end

  it 'names the required variables that are blank' do
    with_env('GOOGLE_CLIENT_ID' => '', 'GOOGLE_CLIENT_SECRET' => 'x') do
      expect(described_class.missing('development')).to eq(%w[GOOGLE_CLIENT_ID])
    end
  end

  it 'asks nothing of the test environment' do
    expect(described_class.missing('test')).to eq([])
  end
end
