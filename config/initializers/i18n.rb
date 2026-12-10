# frozen_string_literal: true

# Rails applies config.i18n and loads the locale files after the config
# initializers, so translations can only be read here.
Rails.application.config.after_initialize do
  if Rails.env.test?
    # config.i18n.raise_on_missing_translations covers t() in controllers and
    # views only; direct I18n.t lookups in models, services and mailers need this.
    I18n.exception_handler = ->(exception, *) { raise exception }
  end

  WillPaginate::ViewHelpers.pagination_options[:previous_label] = I18n.t('pagination.previous')
  WillPaginate::ViewHelpers.pagination_options[:next_label] = I18n.t('pagination.next')
end
