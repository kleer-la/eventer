# frozen_string_literal: true

# /up: Kamal only routes traffic to a new container once this answers 200.
class HealthController < Rails::HealthController
  def show
    missing = RequiredEnv.missing
    return super if missing.empty?

    # Logged, not rendered: /up is public.
    Rails.logger.error("[Health] Missing environment variables: #{missing.join(', ')}")
    render_down
  end
end
