# frozen_string_literal: true

# Rails applies config.i18n and loads the locale files after the config
# initializers, so translations can only be read here.
Rails.application.config.after_initialize do
  WillPaginate::ViewHelpers.pagination_options[:previous_label] = I18n.t('pagination.previous')
  WillPaginate::ViewHelpers.pagination_options[:next_label] = I18n.t('pagination.next')
end
