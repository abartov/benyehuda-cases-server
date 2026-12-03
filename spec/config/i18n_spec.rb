require 'rails_helper'

RSpec.describe 'I18n configuration' do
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
end