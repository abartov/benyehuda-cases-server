require 'rails_helper'

RSpec.describe 'Scan folder thumbnails modal', type: :system, js: true do
  let(:admin) { create(:user, :admin, :active_user) }
  let!(:folder) { create(:scan_folder, name: 'modal-folder') }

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
    ScanStorage.upload('modal-folder', 'a.png', StringIO.new(`convert -size 400x200 xc:red png:-`))
  end

  it 'is centered in the viewport and fits inside it' do
    visit scan_folders_path
    click_link 'modal-folder'
    expect(page).to have_css('.scan-modal-content')
    rect = page.evaluate_script("(function(){var r=document.querySelector('#scan-modal').parentNode.getBoundingClientRect();" \
                                'return [r.top, r.bottom, r.left, r.right, document.documentElement.clientWidth, document.documentElement.clientHeight]})()')
    top, bottom, left, right, w, h = rect
    expect(top).to be >= 0
    expect(bottom).to be <= h
    expect((left + right) / 2.0).to be_within(5).of(w / 2.0)
    expect((top + bottom) / 2.0).to be_within(5).of(h / 2.0)
  end

  it 'scrolls with PageDown after clicking on a tile' do
    %w(b c d).each { |n| ScanStorage.upload('modal-folder', "#{n}.png", StringIO.new(`convert -size 400x200 xc:red png:-`)) }
    visit scan_folders_path
    click_link 'modal-folder'
    expect(page).to have_css('.bigthumb', minimum: 4)
    find(".bigthumb img", match: :first).click
    expect(page.evaluate_script("document.activeElement.id")).to eq "scan-modal"
    page.send_keys(:page_down)
    expect(page).to have_css('#scan-modal') # let scroll settle
    sleep 0.5
    expect(page.evaluate_script("document.querySelector('#scan-modal').scrollTop")).to be > 0
  end

  it 'performs the crop when Enter is pressed' do
    visit scan_folders_path
    click_link 'modal-folder'
    find('.crop-file').click
    expect(page).to have_css('#crop-pane .cropper-container')
    page.send_keys(:enter)
    expect(page).to have_no_css('#crop-pane')
    img = MiniMagick::Image.read(ScanStorage.read('modal-folder', 'a.png'))
    expect([img.width, img.height]).not_to eq [400, 200] # full-image auto-crop box is smaller than original
  end

  it 'splits a PDF into page images and shows them in the modal' do
    ScanStorage.upload('modal-folder', 'doc.pdf', StringIO.new(blank_pdf(pages: 2)))
    visit scan_folders_path
    click_link 'modal-folder'
    find('.split-pdf').click
    expect(page).to have_css('.bigthumb img', count: 3)
    expect(page).to have_link('doc-1.png')
    expect(page).to have_link('doc-2.png')
    expect(page).to have_content(I18n.t('scans.split_pdf_done', count: 2))
    expect(ScanStorage.list_files('modal-folder').map { |f| f[:name] }).to eq %w[a.png doc-1.png doc-2.png doc.pdf]
  end

  it 'shows a text placeholder for a DOCX, which can only be deleted' do
    ScanStorage.upload('modal-folder', 'ocr.docx', StringIO.new('x'))
    visit scan_folders_path
    click_link 'modal-folder'
    tile = find('.bigthumb', text: 'ocr.docx')
    expect(tile).to have_css('.docx-placeholder .docx-line', count: 8)
    expect(tile).to have_content(I18n.t('scans.docx'))
    expect(tile).to have_css('button', count: 1)
    accept_confirm { tile.find('.delete-file').click }
    expect(page).to have_no_css('.bigthumb', text: 'ocr.docx')
    expect(page).to have_css('.bigthumb', text: 'a.png')
    expect(ScanStorage.list_files('modal-folder').map { |f| f[:name] }).to eq ['a.png']
  end

  it 'prefills the create-task dialog with title/author saved after the list was rendered' do
    folder.update!(status: 'approved', title: 'Old Title', author: 'Old Author')
    visit scan_folders_path
    click_link 'Old Title - Old Author'
    fill_in 'meta_title', with: 'New Title'
    fill_in 'meta_author', with: 'New Author'
    click_button I18n.t('scans.save')
    expect(page).to have_css('#scan-meta-msg', text: I18n.t('scans.saved'))
    find('#scan-modal .close-modal').click
    expect(page).to have_link('New Title - New Author')
    click_button I18n.t('scans.create_task')
    expect(page).to have_field('task_title', with: 'New Title')
    expect(page).to have_field('task_author', with: 'New Author')
  end

  it 'shows a loading indicator until the thumbnails modal is shown' do
    allow_any_instance_of(ScanFolder).to receive(:files).and_wrap_original { |m| sleep 1.5; m.call }
    visit scan_folders_path
    click_link 'modal-folder'
    expect(page).to have_css('#scan-loading', visible: true)
    expect(page).to have_css('.scan-modal-content')
    expect(page).to have_no_css('#scan-loading', visible: true)
  end

  it 'adds an existing and a new tag to a folder from the list' do
    create(:folder_tag, name: 'existing-tag')
    visit scan_folders_path
    within("#scan-folder-#{folder.id}") { click_button I18n.t('scans.add_tags') }
    within('#tags-modal') do
      select 'existing-tag', from: 'add_tag_ids'
      fill_in 'add_new_tags', with: 'brand-new'
      click_button I18n.t('scans.add_tags_submit')
    end
    expect(page).to have_content(I18n.t('scans.tags_added'))
    within("#scan-folder-#{folder.id}") do
      expect(page).to have_css('.scans-tag', text: 'existing-tag')
      expect(page).to have_css('.scans-tag', text: 'brand-new')
    end
  end

  it 'removes a tag by clicking the x on its pill' do
    folder.update!(folder_tags: [create(:folder_tag, name: 'drop-me'), create(:folder_tag, name: 'keep-me')])
    visit scan_folders_path
    within("#scan-folder-#{folder.id}") do
      find('.scans-tag', text: 'drop-me').find('.scans-tag-remove').click
    end
    expect(page).to have_content(I18n.t('scans.tag_removed', tag: 'drop-me'))
    within("#scan-folder-#{folder.id}") do
      expect(page).to have_no_css('.scans-tag', text: 'drop-me')
      expect(page).to have_css('.scans-tag', text: 'keep-me')
    end
  end

  describe 'postpone and create-task dialogs on a short viewport' do
    before do
      @window = page.driver.browser.manage.window
      @old_size = @window.size
      @window.resize_to(1400, 350)
    end

    after { @window.resize_to(@old_size.width, @old_size.height) }

    def expect_centered_and_fitting(dialog_id)
      expect(page).to have_css("##{dialog_id}", visible: true)
      top, bottom, left, right, w, h, scrollable = page.evaluate_script(
        "(function(){var c=document.getElementById('#{dialog_id}'), r=c.parentNode.getBoundingClientRect();" \
        'return [r.top, r.bottom, r.left, r.right, document.documentElement.clientWidth, ' \
        'window.innerHeight, c.scrollHeight > c.clientHeight]})()'
      )
      expect(top).to be >= 0
      expect(bottom).to be <= h
      expect((left + right) / 2.0).to be_within(5).of(w / 2.0)
      expect((top + bottom) / 2.0).to be_within(5).of(h / 2.0)
      expect(scrollable).to be true # content taller than the room left: scrolls instead of being cut off
    end

    it 'centers the postpone dialog and scrolls its content' do
      visit scan_folders_path
      click_button I18n.t('scans.postpone')
      expect_centered_and_fitting('postpone-modal')
    end

    it 'centers the create-task dialog and scrolls its content' do
      folder.update!(status: 'approved')
      visit scan_folders_path
      click_button I18n.t('scans.create_task')
      expect_centered_and_fitting('task-modal')
    end
  end
end
