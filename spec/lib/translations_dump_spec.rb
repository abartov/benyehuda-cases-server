require 'rails_helper'
require 'securerandom'
require Rails.root.join('lib/translations_dump').to_s

RSpec.describe TranslationsDump do
  let(:out_path) { Rails.root.join('tmp', "translations_dump_spec_#{SecureRandom.hex(4)}.json").to_s }

  after { File.delete(out_path) if File.exist?(out_path) }

  def create_key(key, texts)
    translation_key = TranslationKey.create!(key: key)
    texts.each do |locale, text|
      TranslationText.create!(translation_key: translation_key, locale: locale, text: text)
    end
  end

  def export(locales: %w[en he])
    described_class.run(locales: locales, out: out_path)
  end

  it 'writes locale => key => text and skips other locales' do
    create_key('Spec plain key', 'en' => 'Plain', 'he' => 'פשוט', 'ru' => 'Простой')
    data = export

    expect(data.keys).to eq(%w[en he])
    expect(data['en']['Spec plain key']).to eq('Plain')
    expect(data['he']['Spec plain key']).to eq('פשוט')
    expect(JSON.parse(File.read(out_path))).to eq(data)
  end

  it 'fills English from the msgid when the en translation is blank or absent' do
    create_key('Spec blank en', 'en' => '   ', 'he' => 'ריק')
    create_key('Spec missing en', 'he' => 'חסר')
    create_key('task event|Spec context', 'he' => 'הקשר')
    create_key('1 spec item||||%d spec items', 'en' => '||||', 'he' => 'פריט||||%d פריטים')
    data = export

    expect(data['en']['Spec blank en']).to eq('Spec blank en')
    expect(data['en']['Spec missing en']).to eq('Spec missing en')
    expect(data['en']['task event|Spec context']).to eq('Spec context')
    expect(data['en']['1 spec item||||%d spec items']).to eq('1 spec item||||%d spec items')
  end

  it 'skips blank and absent he translations' do
    create_key('Spec blank he', 'en' => 'Blank', 'he' => '')
    create_key('Spec missing he', 'en' => 'Only English')
    data = export

    expect(data['he']).not_to have_key('Spec blank he')
    expect(data['he']).not_to have_key('Spec missing he')
    expect(data['en']['Spec missing he']).to eq('Only English')
  end

  it 'keeps namespace and plural encoding in keys and values' do
    create_key('task event|Approve', 'he' => 'אישור')
    create_key('1 spec item||||%d spec items', 'he' => 'פריט||||%d פריטים')
    data = export

    expect(data['he']['task event|Approve']).to eq('אישור')
    expect(data['he']['1 spec item||||%d spec items']).to eq('פריט||||%d פריטים')
  end

  it 'leaves out keys with no translation in an exported locale' do
    create_key('Spec fully blank', 'en' => '', 'he' => '   ')
    create_key('Spec ru only', 'ru' => 'Только русский')
    data = export

    expect(data['en'].keys).not_to include('Spec fully blank', 'Spec ru only')
    expect(data['he'].keys).not_to include('Spec fully blank', 'Spec ru only')
  end

  it 'does not invent English when en is not requested' do
    create_key('Spec he only', 'he' => 'רק עברית')
    data = export(locales: %w[he])

    expect(data.keys).to eq(%w[he])
    expect(data['he']['Spec he only']).to eq('רק עברית')
  end
end