require 'rails_helper'

RSpec.describe 'I18n configuration' do
  def locale_keys(locale)
    data = YAML.safe_load(Rails.root.join("config/locales/#{locale}.yml").read, aliases: true)
    flatten_keys(data.fetch(locale))
  end

  def flatten_keys(hash, prefix = nil)
    hash.each_with_object([]) do |(key, value), keys|
      full_key = [prefix, key].compact.join('.')
      value.is_a?(Hash) ? keys.concat(flatten_keys(value, full_key)) : keys << full_key
    end
  end

  it 'uses BY_LANGUAGE or Hebrew as the default locale' do
    expect(I18n.default_locale).to eq(ENV.fetch('BY_LANGUAGE', 'he').to_sym)
    expect(I18n.available_locales).to contain_exactly(:he, :en)
  end

  it 'raises on a missing translation' do
    expect { I18n.t('definitely.missing.translation_key') }
      .to raise_error(I18n::MissingTranslation)
  end

  it 'sets the pagination labels in the default locale' do
    expect(WillPaginate::ViewHelpers.pagination_options[:previous_label])
      .to eq(I18n.t('pagination.previous'))
    expect(WillPaginate::ViewHelpers.pagination_options[:next_label])
      .to eq(I18n.t('pagination.next'))
  end

  it 'defines the same keys in Hebrew and English' do
    en = locale_keys('en')
    he = locale_keys('he')

    expect(he - en).to be_empty, "missing from en.yml: #{(he - en).sort.join(', ')}"
    expect(en - he).to be_empty, "missing from he.yml: #{(en - he).sort.join(', ')}"
  end
end