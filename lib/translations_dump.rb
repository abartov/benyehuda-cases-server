# frozen_string_literal: true

require "json"
require "fileutils"

# Dumps the gettext translations from the database as a single JSON object:
#   { "en" => { key => text }, "he" => { key => text } }
# Read-only. Blank translations are skipped, and English is filled from the
# key's msgid, which is what fast_gettext returns for an untranslated string.
# Keys with no translation in any exported locale are left out.
module TranslationsDump
  PLURAL_SEPARATOR = "||||"
  NAMESPACE_SEPARATOR = "|"

  module_function

  def run(locales: nil, out: nil)
    locales ||= (ENV["LOCALES"] || "en,he").split(",").map(&:strip).reject(&:empty?)
    out ||= ENV["OUT"] ||
            Rails.root.join("tmp", "translations_export_#{Time.now.utc.strftime('%Y%m%d-%H%M%S')}.json").to_s

    translations = locales.index_with { {} }
    keys = []

    TranslationKey.in_batches(of: 500) do |batch|
      batch.includes(:translations).each do |translation_key|
        translated = false
        translation_key.translations.each do |text|
          next unless translations.key?(text.locale)
          next if blank?(text.text)

          translations[text.locale][translation_key.key] = text.text
          translated = true
        end
        keys << translation_key.key if translated
      end
    end

    keys.each { |key| translations["en"][key] ||= english_text(key) } if translations.key?("en")

    translations = translations.transform_values { |texts| texts.sort.to_h }

    FileUtils.mkdir_p(File.dirname(out))
    File.write(out, JSON.pretty_generate(translations))
    puts "Wrote #{out}: #{translations.map { |locale, texts| "#{locale}=#{texts.size}" }.join(', ')}"

    translations
  end

  # A plural text stores its forms separated by "||||"; a text made of
  # separators only counts as untranslated.
  def blank?(text)
    text.nil? || text.split(PLURAL_SEPARATOR, -1).all? { |form| form.strip.empty? }
  end

  # The English text of a key is its msgid: the gettext namespace is dropped
  # and the plural forms are kept joined by the separator.
  def english_text(key)
    singular, plural = key.split(PLURAL_SEPARATOR, 2)
    msgid = singular.split(NAMESPACE_SEPARATOR, 2).last
    plural ? "#{msgid}#{PLURAL_SEPARATOR}#{plural}" : msgid
  end
end