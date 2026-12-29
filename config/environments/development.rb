# frozen_string_literal: true

require 'active_support/core_ext/integer/time'

# From the credentials, development takes only the login: the rest are the
# secrets of QA and production (their databases, the S3 bucket they share,
# mail, Xero) and must not act from here. A variable already set wins.
Rails.application.credentials[:env].to_h.slice(:GOOGLE_CLIENT_ID, :GOOGLE_CLIENT_SECRET)
     .each { |name, value| ENV[name.to_s] ||= value.to_s }

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # In the development environment your application's code is reloaded any time
  # it changes. This slows down response time but is perfect for development
  # since you don't have to restart the web server when you make code changes.
  config.enable_reloading = true

  # To enable local front end connection
  # Docker container name for this app
  config.hosts << "eventer_devcontainer-app-1" 

  # Do not eager load code on boot.
  config.eager_load = false

  # Show full error reports.
  config.consider_all_requests_local = true

  # Enable server timing
  config.server_timing = true

  # Enable/disable caching. By default caching is disabled.
  # Run rails dev:cache to toggle caching.
  if Rails.root.join('tmp/caching-dev.txt').exist?
    config.action_controller.perform_caching = true
    config.action_controller.enable_fragment_cache_logging = true

    config.cache_store = :memory_store
    config.public_file_server.headers = {
      'Cache-Control' => "public, max-age=#{2.days.to_i}"
    }
  else
    config.action_controller.perform_caching = false

    config.cache_store = :null_store
  end

  # Store uploaded files on the local file system (see config/storage.yml for options).
  config.active_storage.service = :local

  # Don't care if the mailer can't send.
  config.action_mailer.raise_delivery_errors = false

  config.action_mailer.perform_caching = false

  # Print deprecation notices to the Rails logger.
  config.active_support.deprecation = :log

  # Raise exceptions for disallowed deprecations.
  config.active_support.disallowed_deprecation = :raise

  # Tell Active Support which deprecation messages to disallow.
  config.active_support.disallowed_deprecation_warnings = []

  # Raise an error on page load if there are pending migrations.
  config.active_record.migration_error = :page_load

  # Highlight code that triggered database queries in logs.
  config.active_record.verbose_query_logs = true

  # Highlight code that enqueued background job in logs.
  config.active_job.verbose_enqueue_logs = true

  config.logger = Logger.new('log/development.log', 10, 50.megabytes)

  # # Do not fallback to assets pipeline if a precompiled asset is missed.
  config.assets.compile = true
  config.assets.debug = true

  # # Asset digests allow you to set far-future Expires headers.
  # config.assets.digest = true

  # # Adds additional error checking when serving assets at runtime.
  # config.assets.raise_runtime_errors = true
  # Suppress logger output for asset requests.
  config.assets.quiet = false

  # Raises error for missing translations.
  # config.i18n.raise_on_missing_translations = true

  # Annotate rendered view with file names.
  # config.action_view.annotate_rendered_view_with_filenames = true

  # Uncomment if you wish to allow Action Cable access from any origin.

  # Raise error when a before_action's only/except options reference missing actions
  config.action_controller.raise_on_missing_callback_actions = true
end
