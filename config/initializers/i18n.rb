# frozen_string_literal: true

require "fast_gettext/translation_repository/db"
FastGettext::TranslationRepository::Db.require_models

FastGettext.add_text_domain 'app', :type => :db, :model => TranslationKey

FastGettext.default_text_domain = 'app'
AVAILABLE_LOCALES = FastGettext.available_locales = ['en', 'he', 'ru']

FastGettext.default_locale = Rails.application.config.i18n.default_locale.to_s

begin
  require 'deployment_helpers'
  # The code below requires DB connection, which can be unavailable during assets precompilation
  # so we do it only when it is not an assets compilation rake task
  unless DeploymentHelpers.assets_compilation? || DeploymentHelpers.db_rake_task?
    WillPaginate::ViewHelpers.pagination_options[:previous_label] = s_('paginator - previous page|&laquo; Previous')
    WillPaginate::ViewHelpers.pagination_options[:next_label] = s_('paginator - previous page|Next &raquo;')
  end
end
