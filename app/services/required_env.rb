# frozen_string_literal: true

# The environment variables each environment cannot run without: /up answers
# 500 when one is blank (HealthController), so a deploy that lacks a secret
# leaves the previous version serving. QA runs as production, so it is asked
# the same. The values come from the env: section of the Rails credentials
# (bin/secret, .kamal/secrets).
class RequiredEnv
  LOGIN = %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET].freeze
  # Left out, because the site works without them: the SMTP user and password
  # (the Workspace relay goes by IP), the TTS secret, the Xero webhook key and
  # the handoff login.
  PRODUCTION = [
    *LOGIN, 'SECRET_KEY_BASE', 'DATABASE_URL', 'WEBSITE_URL', 'CACHE_RESET_TOKEN', 'CONTACT_US_SECRET',
    'RECAPTCHA_SITE_KEY', 'RECAPTCHA_SECRET_KEY',
    'KEVENTER_AWS_ACCESS_KEY_ID', 'KEVENTER_AWS_SECRET_ACCESS_KEY', 'KEVENTER_CDN_DISTRIBUTION_ID',
    'XERO_CLIENT_ID', 'XERO_CLIENT_SECRET', 'XERO_REDIRECT_URI', 'XERO_SCOPES'
  ].freeze

  BY_ENVIRONMENT = { 'development' => LOGIN, 'test' => [], 'production' => PRODUCTION }.freeze

  def self.missing(environment = Rails.env)
    BY_ENVIRONMENT.fetch(environment.to_s, []).select { |name| ENV[name].blank? }
  end
end
