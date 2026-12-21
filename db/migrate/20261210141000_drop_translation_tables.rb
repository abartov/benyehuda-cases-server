class DropTranslationTables < ActiveRecord::Migration[6.1]
  def up
    drop_table :translation_texts
    drop_table :translation_keys
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end