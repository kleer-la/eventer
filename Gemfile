# frozen_string_literal: true

source 'https://rubygems.org'

ruby '~> 4.0.10'
gem 'rails', '~> 8.0'

group :development do
  gem 'kamal', '~> 2.0'
  gem 'brakeman'
  gem 'bundler-audit', require: false
  gem 'debug', '>= 1.0.0'
  gem 'derailed_benchmarks'
  gem 'listen'
  gem 'rubocop'
  gem 'ruby-lsp', '>= 0.23', require: false # Add ruby-lsp gem
  gem 'stackprof'
end

group :development, :test do
  # https://github.com/lemurheavy/coveralls-ruby/issues/161 (thor>=0.20 => railties >=5.0)
  gem 'pdf-inspector', require: 'pdf/inspector'
  gem 'rspec-mocks'
  gem 'rspec-rails'
  gem 'simplecov', '~> 1.3'
  gem 'sqlite3', '~> 2.0'
end

group :test do
  gem 'capybara'
  gem 'factory_bot_rails', require: false
  gem 'faker'
  gem 'selenium-webdriver' # , '~> 3'
  gem 'webmock'
end

group :test, :production do
  gem 'pg', '~> 1.00'
end
group :assets do
  gem 'dartsass-sprockets'
end

# See https://github.com/sstephenson/execjs#readme for more supported runtimes
# gem 'therubyracer'
# gem 'mini_racer'
# gem 'execjs', '~> 2.7.0'    # fail with 2.8.1

gem 'haml'
gem 'haml-rails'
gem 'jquery-rails'

gem 'nokogiri'
# Gemas para idetificación y autorización de usuarios
gem 'cancancan'
gem 'devise', '~> 5.0'

gem 'comma'
gem 'benchmark' # delayed_job requires it; no longer a default gem in Ruby 4.0
gem 'ostruct' # FileStoreService requires it; no longer a default gem in Ruby 4.0
gem 'delayed_job_active_record'
gem 'dimensions' # knowing the heigt of an image - for certificates pdf
gem 'formtastic'
gem 'formtastic-bootstrap'
gem 'gruff', require: false # radar chart for assessments; required by CustomSpider
gem 'importmap-rails'
gem 'liquid'
gem 'matrix', '~> 0.4' # needed to solve an error when migrating to ruby 3.1 (prawn related)
gem 'money', '~> 7.1'
gem 'prawn'
gem 'prawn_rails'
gem 'redcarpet'
gem 'valid_email'

gem 'recaptcha', require: 'recaptcha/rails' # , :github => "ambethia/recaptcha"

## Gemfile for Rails 3+, Sinatra, and Merb
gem 'will_paginate'

gem 'puma'
gem 'rack-ssl-enforcer'
gem 'rails-controller-testing' # assigns (rails 5)

gem 'responders', '~> 3.0'

gem 'friendly_id' # slug for blog Articles

# Xero API
gem 'jwt'
gem 'sprockets-rails'
gem 'xero-ruby', '~> 18.2', require: false # required by XeroClientService

gem 'activeadmin'
gem 'activeadmin_addons'
# ActiveAdmin's filters run on ransack. Since 6.x every association and attribute
# a filter touches must be in the model's ransackable_* allowlist (#241);
# spec/features/admin/screens_render_spec.rb and filters_spec.rb catch a missing one.
gem 'ransack', '~> 6.1'

# MCP server: lets Claude read and edit blog articles over OAuth 2.1
gem 'doorkeeper', '~> 5.9'
# Login with Google for the session-handoff accounts (HandoffUser, #201)
gem 'omniauth-google-oauth2'
gem 'omniauth-rails_csrf_protection'
gem 'fast-mcp'

gem 'aws-sdk-cloudfront', '~> 1.0'
gem 'aws-sdk-s3', '~> 1.0'
gem 'mini_magick'

gem 'addressable', '~> 2.8'
