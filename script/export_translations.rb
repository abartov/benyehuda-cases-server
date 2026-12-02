# frozen_string_literal: true

# Dumps the gettext translations from the database into one JSON file:
#   { "en" => { key => text }, "he" => { key => text } }
# Blank translations are skipped; keys are kept verbatim, so the gettext
# namespace ("ns|msgid") and plural ("msgid||||msgid_plural") separators remain.
# English is filled from the msgid when the database has no translation, which
# is what fast_gettext returns at runtime. Keys with no translation in any
# exported locale are left out.
# Read-only: nothing is written to the database.
#
# Usage:
#   bundle exec rails runner script/export_translations.rb
#   # or in `rails console`:
#   load Rails.root.join("script/export_translations.rb")
#
# Environment variables:
#   LOCALES  comma separated locales to export (default: en,he)
#   OUT      output file (default: tmp/translations_export_<timestamp>.json)
require Rails.root.join("lib/translations_dump").to_s

TranslationsDump.run