require 'rails_helper'

RSpec.describe 'Uploading a scan folder under an existing folder', type: :system, js: true do
  let(:admin) { create(:user, :admin, :active_user) }

  around do |ex|
    old = ScanStorage.instance_variable_get(:@backend)
    ScanStorage.backend = ScanStorage::DiskBackend.new
    ex.run
    FileUtils.rm_rf(ScanStorage::DiskBackend.root)
    ScanStorage.backend = old
  end

  before do
    allow_any_instance_of(ApplicationController).to receive(:require_user).and_return(true)
    allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
    ScanStorage.upload('Publisher', 'cover.jpg', StringIO.new('x'))
    ScanStorage.upload('Publisher/1950', 'old.jpg', StringIO.new('x'))
    FileUtils.mkdir_p(Rails.root.join('spec/fixtures/files'))
    File.binwrite(Rails.root.join('spec/fixtures/files/scan.jpg'), 'x') unless File.exist?(Rails.root.join('spec/fixtures/files/scan.jpg'))
  end

  def toggle(name)
    find('.tree-name', text: name, exact_text: true).find(:xpath, 'preceding-sibling::button[contains(@class, "tree-toggle")]').click
  end

  it 'browses the tree lazily and uploads into the selected folder' do
    visit new_scan_folder_path
    expect(page).to have_css('#parent-display', text: I18n.t('scans.parent_folder_root'))
    expect(page).to have_css('.tree-name', text: 'Publisher')
    expect(page).to have_no_css('.tree-file') # nothing below the top level is fetched yet

    toggle('Publisher')
    expect(page).to have_css('.tree-file', text: 'cover.jpg')
    toggle('1950')
    expect(page).to have_css('.tree-file', text: 'old.jpg')

    find('.tree-name', text: '1950').click
    expect(page).to have_css('#parent-display', text: 'Publisher/1950')
    expect(page).to have_css('.tree-name.selected', text: '1950')

    fill_in 'name', with: 'New Book'
    attach_file 'files', Rails.root.join('spec/fixtures/files/scan.jpg')
    click_button I18n.t('scans.upload')

    expect(page).to have_content(I18n.t('scans.folder_created'))
    sf = ScanFolder.find_by!(name: 'Publisher/1950/New Book')
    expect(sf.folder_tags.map(&:name)).to match_array %w[Publisher 1950]
    expect(sf.copyright_expiration_year).to eq 1950
  end

  it 'names each expand control after its folder' do
    visit new_scan_folder_path
    expect(page).to have_css(".tree-toggle[aria-label='#{I18n.t('scans.browse_toggle', folder: 'Publisher')}'][aria-expanded='false']")
  end

  it 'retries loading a folder whose contents failed to load' do
    calls = 0
    allow(ScanStorage).to receive(:browse).and_wrap_original do |m, path|
      raise ArgumentError, 'transient' if path == 'Publisher' && (calls += 1) == 1

      m.call(path)
    end
    visit new_scan_folder_path
    toggle('Publisher')
    expect(page).to have_css('.tree-note', text: I18n.t('scans.browse_failed'))
    toggle('Publisher') # collapse
    toggle('Publisher') # reopen: fetched again
    expect(page).to have_css('.tree-file', text: 'cover.jpg')
  end

  it 'goes back to the top level when the selection is cleared' do
    visit new_scan_folder_path
    find('.tree-name', text: 'Publisher').click
    expect(page).to have_css('#parent-display', text: 'Publisher')
    click_button I18n.t('scans.parent_folder_clear')
    expect(page).to have_css('#parent-display', text: I18n.t('scans.parent_folder_root'))
    expect(page).to have_no_css('.tree-name.selected')
    expect(find('#parent', visible: false).value).to eq ''
  end

  it 'creates an empty folder under a chosen one, then uploads into it' do
    visit new_scan_folder_path
    click_link I18n.t('scans.new_folder')
    toggle('Publisher')
    find('.tree-name', text: '1950').click
    fill_in 'name', with: 'Series'
    click_button I18n.t('scans.create_folder')

    expect(page).to have_content(I18n.t('scans.empty_folder_created', folder: 'Publisher/1950/Series'))
    expect(page).to have_css('#parent-display', text: 'Publisher/1950/Series')
    expect(ScanFolder.where(name: 'Publisher/1950/Series')).to be_empty

    fill_in 'name', with: 'Book'
    attach_file 'files', Rails.root.join('spec/fixtures/files/scan.jpg')
    click_button I18n.t('scans.upload')
    expect(page).to have_content(I18n.t('scans.folder_created'))
    expect(ScanFolder.find_by!(name: 'Publisher/1950/Series/Book').folder_tags.map(&:name)).to match_array %w[Publisher 1950 Series]
  end

  it 'shows an empty folder in the tree' do
    ScanStorage.create_folder('Fresh')
    visit new_scan_folder_path
    toggle('Fresh')
    expect(page).to have_css('.tree-note', text: I18n.t('scans.browse_empty'))
  end

  context 'deleting empty folders' do
    before do
      ScanStorage.create_folder('Fresh')
      ScanStorage.create_folder('Fresh/Inner')
    end

    it 'deletes an empty folder from the tree, then offers to delete its now-empty parent' do
      visit new_folder_scan_folders_path
      toggle('Fresh')
      toggle('Inner')
      find('.tree-name', text: 'Inner').click
      accept_confirm(I18n.t('scans.confirm_delete_empty_folder', folder: 'Fresh/Inner')) do
        click_button I18n.t('scans.delete_empty_folder')
      end
      expect(page).to have_no_css('.tree-name', text: 'Inner')
      expect(page).to have_css('#parent-display', text: I18n.t('scans.parent_folder_root'))
      expect(ScanStorage.folder_exists?('Fresh/Inner')).to be false

      accept_confirm { click_button I18n.t('scans.delete_empty_folder') }
      expect(page).to have_no_css('.tree-name', text: 'Fresh')
      expect(page).to have_css('.tree-name', text: 'Publisher')
      expect(ScanStorage.folder_exists?('Fresh')).to be false
    end

    it 'drops (and deselects) an unmarked parent that vanished along with its last child' do
      ScanStorage.create_folder('Publisher/Ghost/Inner') # Ghost exists only through Inner's marker
      visit new_folder_scan_folders_path
      toggle('Publisher')
      toggle('Ghost')
      find('.tree-name', text: 'Ghost').click
      expect(page).to have_css('#parent-display', text: 'Publisher/Ghost')
      toggle('Inner')
      accept_confirm { click_button I18n.t('scans.delete_empty_folder') }
      expect(page).to have_no_css('.tree-name', text: 'Ghost')
      expect(page).to have_css('.tree-name', text: '1950') # Publisher's level was reloaded
      expect(page).to have_css('#parent-display', text: I18n.t('scans.parent_folder_root'))
    end

    it 'keeps the folder when the confirmation is dismissed' do
      visit new_folder_scan_folders_path
      toggle('Fresh')
      toggle('Inner')
      dismiss_confirm { click_button I18n.t('scans.delete_empty_folder') }
      expect(page).to have_css('.tree-name', text: 'Inner')
      expect(ScanStorage.folder_exists?('Fresh/Inner')).to be true
    end

    it 'does not offer deletion on the upload form' do
      visit new_scan_folder_path
      toggle('Fresh')
      toggle('Inner')
      expect(page).to have_css('.tree-note', text: I18n.t('scans.browse_empty'))
      expect(page).to have_no_button(I18n.t('scans.delete_empty_folder'))
    end
  end
end
