require 'rails_helper'

RSpec.describe 'Uploading more scan files than allowed', type: :system, js: true do
  let(:admin) { create(:user, :admin, :active_user) }
  let(:paths) do
    %w[1 2 3].map do |n|
      Rails.root.join('tmp', "count-limit-#{n}.jpg").tap { |p| File.binwrite(p, 'x') }.to_s
    end
  end

  before do
    allow_any_instance_of(ApplicationController).to receive(:require_user).and_return(true)
    allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
    stub_const('ScanUploadFileLimit::MAX_FILES', 2)
  end

  after { paths.each { |p| FileUtils.rm_f(p) } }

  it 'explains the limit as soon as too many files are chosen, and does not submit' do
    visit new_scan_folder_path
    fill_in 'name', with: 'many'
    attach_file 'files', paths
    expect(page).to have_css('#files-error', text: I18n.t('scans.too_many_files', max: 2), visible: true)

    click_button I18n.t('scans.upload')
    expect(page).to have_current_path(new_scan_folder_path)
    expect(page).to have_css('#files-error', visible: true)
    expect(ScanFolder.where(name: 'many')).to be_empty
  end

  it 'clears the explanation once an allowed number of files is chosen' do
    visit new_scan_folder_path
    attach_file 'files', paths
    expect(page).to have_css('#files-error', visible: true)
    attach_file 'files', paths.first(2)
    expect(page).to have_no_css('#files-error', visible: true)
  end
end
