require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module CasesServer
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Active Storage is not used here, and generating variants would require the image_processing gem.
    config.active_storage.variant_processor = :disabled

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets plugins tasks])

    # Custom directories with classes and modules you want to be autoloadable.
    # config.autoload_paths += %W(#{config.root}/extras)
    config.autoload_paths += %W(#{config.root}/app/middleware/)

    config.time_zone = 'Jerusalem'
    config.active_record.default_timezone = :local

    config.i18n.default_locale = :he
    config.i18n.available_locales = %i(he en)
    config.i18n.enforce_available_locales = true
    config.i18n.fallbacks = %i(he)
  end
end
