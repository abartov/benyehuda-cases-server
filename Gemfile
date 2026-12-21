# frozen_string_literal: true

ruby '3.4.13'

source 'https://rubygems.org'

gem 'ostruct' # TODO: remove after aasm upgrade otherwise it issues warning in ruby 3.4
gem 'activerecord-session_store'
gem 'builder'
gem 'json', '~>2'
gem 'marcel', '~>1'
gem 'rack', '>=2.1.4'
gem 'rails', '~> 8.1.4'
gem 'rails-i18n', '~> 8.1.0'
gem 'rake'
gem 'rexml' # required by xml-simple but not yet listed as a dependency in 1.18
gem 'sassc-rails'
gem 'aasm', '~> 4' # , '~>3.4'
gem 'airbrake'
gem 'authlogic' # , '~>4.0'
gem 'bootsnap'
gem 'daemons'
gem 'fastercsv'
gem 'formtastic'
gem 'gravtastic', '2.2.0'
gem 'haml'
gem 'haml-rails'
gem 'has_scope'
gem 'hoe', '2.8.0'
gem 'httparty' # for downloading task attachments as one PDF
gem 'inherited_resources'
gem 'memoist' # replacement for ActionSupport::Memoizable
gem 'mime-types', require: 'mime/types'
gem 'mysql2', '~> 0.4'
gem 'rails_autolink'
gem 'RubyInline'
gem 'ruby_parser', require: false
gem 'scrypt', '~> 3.1.0'
gem 'thinking-sphinx'
gem 'tzinfo'
gem 'rufus-scheduler'
gem 'sentry-rails'

group :development do
  gem 'ed25519'
  gem 'bcrypt_pbkdf'
end
gem 'will_paginate', require: 'will_paginate'

gem 'aws-sdk-s3', '~> 1'
gem 'kt-paperclip' # the maintained version of paperclip
# gem 'ruby-vips' # for concatenating JPEGs and PDFs with less memory

gem 'image_science', require: false
gem 'mini_magick'
gem 'nokogiri'
gem 'rails-jquery-autocomplete', '>= 1.0.5' # for auto-completion

gem 'grape' # for API
gem 'grape-entity' # for Grape entities exposure
gem 'puma'
gem 'scanf' # no longer stdlib in Ruby 2.7+

group :test, :development do
  gem 'dotenv-rails'
  gem 'factory_bot_rails'
  # gem 'ZenTest', '4.0.0'
  gem 'grape-entity-matchers'
  gem 'overcommit', require: false
  gem 'rspec'
  gem 'rspec-rails'
  # gem 'inaction_mailer', :require => 'inaction_mailer/force_load'
  #  gem 'query_trace', :require => 'query_trace'
  gem 'debug'
  gem 'listen'
  gem 'rubocop', '~> 1.87.0', require: false
  gem 'rubocop-factory_bot', require: false
  gem 'rubocop-rails', require: false
  gem 'rubocop-rspec', require: false
  gem 'rubocop-rspec_rails', require: false
end

group :test do
  gem 'database_cleaner-active_record'
  gem 'capybara'
  gem 'selenium-webdriver'
end

group :development do
  gem 'web-console'
end
