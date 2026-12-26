require 'rails_helper'

RSpec.describe 'ScanFolders', type: :request do
  let(:admin) { create(:user, :admin, :active_user) }
  let(:current) { admin }

  before do
    allow_any_instance_of(ApplicationController).to receive(:require_user).and_return(true)
    allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(current)
    allow(ScanStorage).to receive(:list_files).and_return([{ name: 'a.jpg', size: 1000 }])
    allow(ScanStorage).to receive(:presigned_url).and_return('https://s3.example/x?sig=1')
  end

  context 'as a non-admin editor' do
    let(:current) { create(:user, :editor, :active_user) }

    it 'is denied' do
      get scan_folders_path
      expect(response).to redirect_to('/')
      post approve_scan_folder_path(create(:scan_folder))
      expect(response).to redirect_to('/')
      get browse_scan_folders_path(format: :json)
      expect(response).to redirect_to('/')
      post create_folder_scan_folders_path, params: { name: 'x' }
      expect(response).to redirect_to('/')
      delete destroy_folder_scan_folders_path(format: :json), params: { path: 'x' }
      expect(response).to redirect_to('/')
    end
  end

  describe 'GET /scan_folders pills and names' do
    it 'shows slashes as dashes and links status and tag pills to filtered views' do
      tag = FolderTag.create!(name: 'pilltag')
      sf = create(:scan_folder, name: 'pill-folder', title: 'Some Title', author: 'Some Author')
      sf.folder_tags << tag
      get scan_folders_path
      expect(response.body).to include('Some Title - Some Author')
      expect(response.body).not_to include('Some Title / Some Author')
      expect(response.body).to include(%(href="#{scan_folders_path(status: sf.status)}"))
      expect(response.body).to include(%(href="#{scan_folders_path(tag_ids: [tag.id])}"))
    end
  end

  describe 'GET /scan_folders' do
    it 'shows the total count and paginates' do
      create_list(:scan_folder, ScanFoldersController::PER_PAGE + 2)
      get scan_folders_path
      expect(response.body).to include(I18n.t('scans.total_folders', count: ScanFoldersController::PER_PAGE + 2))
      expect(response.body.scan(/id=['"]scan-folder-\d+['"]/).size).to eq ScanFoldersController::PER_PAGE
      get scan_folders_path, params: { page: 2 }
      expect(response.body.scan(/id=['"]scan-folder-\d+['"]/).size).to eq 2
    end

    it 'filters by copyright expiration year' do
      create(:scan_folder, name: 'exp-2040', copyright_expiration_year: 2040)
      create(:scan_folder, name: 'exp-2050', copyright_expiration_year: 2050)
      get scan_folders_path, params: { expiration_year: 2040 }
      expect(response.body).to include('exp-2040')
      expect(response.body).not_to include('exp-2050')
    end

    it 'shows "title / author" instead of the folder name when titled' do
      create(:scan_folder, name: 'raw-name-1', title: ' שיר ', author: 'ביאליק ')
      create(:scan_folder, name: 'raw-name-2')
      get scan_folders_path
      expect(response.body).to include('שיר - ביאליק', 'raw-name-2')
      expect(response.body).not_to include('raw-name-1')
    end

    it 'hides deleted folders unless filtering by that status' do
      create(:scan_folder, name: 'live-one')
      create(:scan_folder, name: 'gone-one', status: 'deleted', deleted_at: 1.day.ago)
      get scan_folders_path
      expect(response.body).to include('live-one')
      expect(response.body).not_to include('gone-one')
      get scan_folders_path, params: { status: 'deleted' }
      expect(response.body).to include('gone-one')
      expect(response.body).not_to include('live-one')
    end

    it 'lists and filters by status, name and ANDed tags' do
      x = create(:folder_tag)
      y = create(:folder_tag)
      create(:scan_folder, name: 'both-folder', folder_tags: [x, y])
      create(:scan_folder, name: 'x-folder', folder_tags: [x])
      create(:scan_folder, name: 'approved-one', status: 'approved')

      get scan_folders_path
      expect(response.body).to include('both-folder', 'x-folder', 'approved-one')
      get scan_folders_path, params: { tag_ids: [x.id, y.id] }
      expect(response.body).to include('both-folder')
      expect(response.body).not_to include('x-folder')
      get scan_folders_path, params: { status: 'approved' }
      expect(response.body).to include('approved-one')
      expect(response.body).not_to include('both-folder')
      get scan_folders_path, params: { q: 'x-fol' }
      expect(response.body).to include('x-folder')
      expect(response.body).not_to include('approved-one')
    end
  end

  describe 'GET /scan_folders styling hooks' do
    it 'renders status badges, tag chips, styled action buttons and an active nav tab' do
      create(:scan_folder, name: 'styled-raw', status: 'raw', folder_tags: [create(:folder_tag, name: 'chip')])
      get scan_folders_path
      expect(response.body).to include('scans-status-raw', 'scans-tag', 'scans-btn-approve', 'postpone-btn')
      expect(response.body).to match(%r{/assets/scans-\h+\.css})
      expect(response.body).to match(/class=['"]active['"]/)
    end
  end

  describe 'GET /scan_folders size column' do
    it 'abbreviates megabytes with a double quote even if the global unit translation differs' do
      folder = create(:scan_folder, name: 'sized')
      allow_any_instance_of(ScanFolder).to receive(:total_size).and_return(5_000_000)
      get scan_folders_path
      expect(CGI.unescapeHTML(response.body)).to include('4.77 מ"ב')
      expect(response.body).not_to include('מ\\ב')
      expect(folder).to be_persisted
    end
  end

  describe 'POST /scan_folders' do
    let(:file) { fixture_file_upload('spec/fixtures/files/scan.jpg', 'image/jpeg') }

    after { FileUtils.rm_rf(ScanStorage::DiskBackend.root) }

    it 'does not touch an existing folder of the same name when a second upload is rejected' do
      ScanStorage.upload('dup', 'orig.jpg', StringIO.new('keep'))
      create(:scan_folder, name: 'dup')
      post scan_folders_path, params: { name: 'dup', files: [file] }
      expect(ScanStorage.list_objects(ScanStorage.folder_prefix('dup')).map { |o| File.basename(o[:key]) }).to eq ['orig.jpg']
      expect(ScanFolder.where(name: 'dup').count).to eq 1
    end

    it 'stores the title and author given in the upload form' do
      post scan_folders_path, params: { name: 'titled', title: ' My Book ', author: 'Some Author', files: [file] }
      folder = ScanFolder.find_by!(name: 'titled')
      expect(folder.title).to eq 'My Book'
      expect(folder.author).to eq 'Some Author'
    end

    it 'leaves title and author empty when omitted' do
      post scan_folders_path, params: { name: 'untitled', files: [file] }
      folder = ScanFolder.find_by!(name: 'untitled')
      expect([folder.title, folder.author]).to eq [nil, nil]
    end

    def upload_named(name)
      Rack::Test::UploadedFile.new(Rails.root.join('spec/fixtures/files/scan.jpg'), 'image/jpeg', original_filename: name)
    end

    it 'does not lose files or duplicate the row when discovery runs mid-upload, and is not actionable until done' do
      statuses = []
      calls = 0
      allow(ScanStorage).to receive(:upload).and_wrap_original do |m, *args, **kw|
        m.call(*args, **kw)
        if (calls += 1) == 1
          SyncScanFolders.call
          statuses << ScanFolder.find_by(name: 'racing').status
        end
      end
      post scan_folders_path, params: { name: 'racing', files: [upload_named('1.jpg'), upload_named('2.jpg')] }
      expect(statuses).to eq ['uploading']
      expect(ScanFolder.where(name: 'racing').count).to eq 1
      expect(ScanFolder.find_by(name: 'racing').status).to eq 'raw'
      expect(ScanStorage.list_objects(ScanStorage.folder_prefix('racing')).size).to eq 2
    end

    it 'rejects duplicate file names instead of silently overwriting one' do
      post scan_folders_path, params: { name: 'dupnames', files: [upload_named('x.jpg'), upload_named('x.jpg')] }
      expect(ScanFolder.where(name: 'dupnames')).to be_empty
      expect(ScanStorage.list_objects(ScanStorage.folder_prefix('dupnames'))).to be_empty
      expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.duplicate_filenames'))
    end

    it 'cleans up partial uploads when a later file fails' do
      calls = 0
      allow(ScanStorage).to receive(:upload).and_wrap_original do |m, *args, **kw|
        calls += 1
        raise 'boom' if calls == 2

        m.call(*args, **kw)
      end
      expect { post scan_folders_path, params: { name: 'partial', files: [upload_named('1.jpg'), upload_named('2.jpg')] } }.to raise_error(RuntimeError, 'boom')
      expect(ScanStorage.list_objects(ScanStorage.folder_prefix('partial'))).to be_empty
      expect(ScanFolder.where(name: 'partial')).to be_empty
    end

    describe 'file count limit' do
      around do |ex|
        old = Rack::Utils.multipart_file_limit
        stub_const('ScanUploadFileLimit::MAX_FILES', 2)
        Rack::Utils.multipart_file_limit = 3 # as the initializer sets it: MAX_FILES + 1
        ex.run
      ensure
        Rack::Utils.multipart_file_limit = old
        FileUtils.rm_rf(ScanStorage::DiskBackend.root)
      end

      it 'accepts exactly the maximum number of files' do
        post scan_folders_path, params: { name: 'two', files: [upload_named('1.jpg'), upload_named('2.jpg')] }
        expect(response).to redirect_to(scan_folders_path)
        expect(ScanFolder.find_by(name: 'two')&.status).to eq 'raw'
      end

      it 'sends an upload with too many files back to the form with an explanation, instead of a 500' do
        post scan_folders_path, params: { name: 'three', files: %w[1 2 3].map { |n| upload_named("#{n}.jpg") } }
        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(new_scan_folder_path(error: 'too_many_files'))
        expect(ScanFolder.where(name: 'three')).to be_empty
        follow_redirect!
        expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.too_many_files', max: 2))
      end

      it 'tells the form the maximum, for checking before upload' do
        get new_scan_folder_path
        expect(Nokogiri::HTML(response.body).at_css('#files')['data-max-files']).to eq '2'
      end
    end

    it 'rejects files too large to become documents' do
      stub_const('ScanFolder::MAX_FILE_SIZE', 1.byte)
      post scan_folders_path, params: { name: 'bigfolder', files: [file] }
      expect(ScanFolder.where(name: 'bigfolder')).to be_empty
      expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.files_too_large', max: 0))
    end

    it 'rejects a file of 300 MB and names the limit' do
      allow_any_instance_of(ActionDispatch::Http::UploadedFile).to receive(:size).and_return(300.megabytes)
      post scan_folders_path, params: { name: 'bigfolder', files: [file] }
      expect(ScanFolder.where(name: 'bigfolder')).to be_empty
      expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.files_too_large', max: 300))
    end

    it 'accepts a file just under 300 MB' do
      allow_any_instance_of(ActionDispatch::Http::UploadedFile).to receive(:size).and_return(300.megabytes - 1)
      post scan_folders_path, params: { name: 'bigfolder', files: [file] }
      expect(ScanFolder.find_by(name: 'bigfolder')&.status).to eq 'raw'
    end

    before do
      FileUtils.mkdir_p(Rails.root.join('spec/fixtures/files'))
      File.binwrite(Rails.root.join('spec/fixtures/files/scan.jpg'), 'x') unless File.exist?(Rails.root.join('spec/fixtures/files/scan.jpg'))
    end

    it 'creates a raw folder and uploads files' do
      expect(ScanStorage).to receive(:upload).with('newf', 'scan.jpg', anything, anything)
      post scan_folders_path, params: { name: 'newf', comment: 'hi', files: [file] }
      sf = ScanFolder.find_by(name: 'newf')
      expect([sf.status, sf.comment]).to eq %w[raw hi]
    end

    it 'accepts a DOCX file, but no other Word format' do
      docx = Rack::Test::UploadedFile.new(StringIO.new('x'), nil, original_filename: 'ocr.docx')
      expect(ScanStorage).to receive(:upload).with('docxf', 'scan.jpg', anything, anything)
      expect(ScanStorage).to receive(:upload).with('docxf', 'ocr.docx', anything, anything)
      post scan_folders_path, params: { name: 'docxf', files: [file, docx] }
      expect(ScanFolder.find_by!(name: 'docxf').status).to eq 'raw'

      doc = Rack::Test::UploadedFile.new(StringIO.new('x'), nil, original_filename: 'ocr.doc')
      expect { post scan_folders_path, params: { name: 'docf', files: [doc] } }.not_to change(ScanFolder, :count)
      expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.not_a_scan'))
    end

    it 'places the folder under the chosen parent, tagged and dated like a synced folder' do
      ScanStorage.upload('עם עובד/1950', 'existing.jpg', StringIO.new('x'))
      post scan_folders_path, params: { name: 'child', parent: 'עם עובד/1950', files: [file] }
      sf = ScanFolder.find_by!(name: 'עם עובד/1950/child')
      expect(sf.status).to eq 'raw'
      expect(sf.folder_tags.map(&:name)).to match_array ['עם עובד', '1950']
      expect(sf.copyright_expiration_year).to eq 1950
      expect(ScanStorage.list_objects(ScanStorage.folder_prefix('עם עובד/1950/child')).map { |o| File.basename(o[:key]) }).to eq ['scan.jpg']
    end

    it 'keeps the chosen parent path verbatim, even with edge whitespace in a folder name' do
      ScanStorage.upload('Publisher ', 'a.jpg', StringIO.new('x'))
      ScanStorage.upload('Publisher', 'b.jpg', StringIO.new('x'))
      post scan_folders_path, params: { name: ' kid ', parent: 'Publisher ', files: [file] }
      expect(ScanFolder.find_by!(name: 'Publisher /kid').folder_tags.map(&:name)).to eq ['Publisher']
      expect(ScanStorage.folder_exists?('Publisher/kid')).to be false
    end

    it 'places the folder at the root when no parent is chosen' do
      post scan_folders_path, params: { name: 'rootling', parent: '', files: [file] }
      expect(ScanFolder.find_by!(name: 'rootling').folder_tags).to be_empty
    end

    ['../escape', '/abs', 'a/./b', 'no-such-parent'].each do |bad|
      it "rejects the parent #{bad.inspect}" do
        expect(ScanStorage).not_to receive(:upload)
        expect { post scan_folders_path, params: { name: 'kid', parent: bad, files: [file] } }.not_to change(ScanFolder, :count)
        expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.invalid_parent'))
      end
    end

    it 'rejects a name already taken under the chosen parent' do
      ScanStorage.upload('P/kid', 'a.jpg', StringIO.new('x'))
      expect { post scan_folders_path, params: { name: 'kid', parent: 'P', files: [file] } }.not_to change(ScanFolder, :count)
      expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.name_taken'))
    end

    it 'keeps the chosen parent when re-rendering the form after an error' do
      ScanStorage.upload('P', 'a.jpg', StringIO.new('x'))
      post scan_folders_path, params: { name: '', parent: 'P', files: [file] }
      expect(response.body).to include('value="P"')
    end

    it 'rejects a duplicate name' do
      create(:scan_folder, name: 'newf')
      expect(ScanStorage).not_to receive(:upload)
      expect { post scan_folders_path, params: { name: 'newf', files: [file] } }.not_to change(ScanFolder, :count)
    end
  end

  describe 'POST /scan_folders/create_folder' do
    after { FileUtils.rm_rf(ScanStorage::DiskBackend.root) }

    it 'shows the form' do
      get new_folder_scan_folders_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("id='parent-tree'")
    end

    it 'creates an empty top-level folder, without a ScanFolder, and goes on to upload into it' do
      expect { post create_folder_scan_folders_path, params: { name: ' Publisher ' } }.not_to change(ScanFolder, :count)
      expect(ScanStorage.browse('')).to eq(folders: ['Publisher'], files: [])
      expect(response).to redirect_to(new_scan_folder_path(parent: 'Publisher'))
      follow_redirect!
      expect(response.body).to include('value="Publisher"')
    end

    it 'creates an empty folder under an existing (possibly empty) folder' do
      ScanStorage.create_folder('Publisher')
      post create_folder_scan_folders_path, params: { name: '1950', parent: 'Publisher' }
      expect(ScanStorage.browse('Publisher')).to eq(folders: ['1950'], files: [])
      expect(response).to redirect_to(new_scan_folder_path(parent: 'Publisher/1950'))
    end

    it 'lets a scan folder be uploaded into the empty folder, tagged after its ancestors' do
      ScanStorage.create_folder('Publisher')
      ScanStorage.create_folder('Publisher/1950')
      file = fixture_file_upload('spec/fixtures/files/scan.jpg', 'image/jpeg')
      post scan_folders_path, params: { name: 'book', parent: 'Publisher/1950', files: [file] }
      sf = ScanFolder.find_by!(name: 'Publisher/1950/book')
      expect(sf.folder_tags.map(&:name)).to match_array %w[Publisher 1950]
      expect(sf.copyright_expiration_year).to eq 1950
    end

    ['', ' ', 'a/b', '.hidden'].each do |bad|
      it "rejects the name #{bad.inspect}" do
        expect(ScanStorage).not_to receive(:create_folder)
        post create_folder_scan_folders_path, params: { name: bad }
        expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.name_required'))
      end
    end

    ['../escape', '/abs', 'no-such-parent'].each do |bad|
      it "rejects the parent #{bad.inspect}" do
        expect(ScanStorage).not_to receive(:create_folder)
        post create_folder_scan_folders_path, params: { name: 'kid', parent: bad }
        expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.invalid_parent'))
      end
    end

    it 'rejects a folder that already exists in storage' do
      ScanStorage.upload('P/kid', 'a.jpg', StringIO.new('x'))
      expect(ScanStorage).not_to receive(:create_folder)
      post create_folder_scan_folders_path, params: { name: 'kid', parent: 'P' }
      expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.name_taken'))
      expect(response.body).to include('value="P"') # keeps the chosen parent
    end

    it 'rejects the name of an existing ScanFolder' do
      create(:scan_folder, name: 'taken')
      expect(ScanStorage).not_to receive(:create_folder)
      post create_folder_scan_folders_path, params: { name: 'taken' }
      expect(CGI.unescapeHTML(response.body)).to include(I18n.t('scans.name_taken'))
    end
  end

  describe 'DELETE /scan_folders/destroy_folder' do
    after { FileUtils.rm_rf(ScanStorage::DiskBackend.root) }

    it 'deletes an empty folder' do
      ScanStorage.create_folder('P')
      ScanStorage.create_folder('P/kid')
      delete destroy_folder_scan_folders_path(format: :json), params: { path: 'P/kid' }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['message']).to eq I18n.t('scans.empty_folder_deleted', folder: 'P/kid')
      expect(ScanStorage.folder_exists?('P/kid')).to be false
      expect(ScanStorage.folder_exists?('P')).to be true
      expect(response.parsed_body['refresh']).to eq 'P'
    end

    it 'points the picker at the nearest ancestor still there, as unmarked ancestors vanish with their last child' do
      ScanStorage.upload('Top', 'a.jpg', StringIO.new('x'))
      ScanStorage.create_folder('Top/Bare/Deeper/kid') # neither Bare nor Deeper has a marker
      delete destroy_folder_scan_folders_path(format: :json), params: { path: 'Top/Bare/Deeper/kid' }
      expect(response.parsed_body['refresh']).to eq 'Top'
      expect(ScanStorage.folder_exists?('Top/Bare')).to be false

      ScanStorage.create_folder('Lone/kid')
      delete destroy_folder_scan_folders_path(format: :json), params: { path: 'Lone/kid' }
      expect(response.parsed_body['refresh']).to eq ''
    end

    it 'refuses a folder holding files or subfolders' do
      ScanStorage.create_folder('P')
      ScanStorage.upload('P/kid', 'a.jpg', StringIO.new('x'))
      ScanStorage.upload('F', 'a.jpg', StringIO.new('x'))
      %w[P P/kid F].each do |path|
        delete destroy_folder_scan_folders_path(format: :json), params: { path: path }
        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['error']).to eq I18n.t('scans.folder_not_empty')
      end
      expect(ScanStorage.list_files('P/kid').size).to eq 1
      expect(ScanStorage.list_files('F').size).to eq 1
    end

    ['', '../escape', 'missing'].each do |bad|
      it "refuses the path #{bad.inspect}" do
        expect(ScanStorage).not_to receive(:delete_empty_folder)
        delete destroy_folder_scan_folders_path(format: :json), params: { path: bad }
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end
  end

  describe 'GET /scan_folders/browse' do
    after { FileUtils.rm_rf(ScanStorage::DiskBackend.root) }

    it 'lists the subfolders (with their full paths) and files of a folder' do
      ScanStorage.upload('A', 'a.jpg', StringIO.new('1'))
      ScanStorage.upload('A/B', 'b.jpg', StringIO.new('2'))
      get browse_scan_folders_path(path: 'A', format: :json)
      expect(response.parsed_body).to eq('folders' => [{ 'name' => 'B', 'path' => 'A/B' }], 'files' => ['a.jpg'])
    end

    it 'lists the root when no path is given' do
      ScanStorage.upload('A', 'a.jpg', StringIO.new('1'))
      get browse_scan_folders_path(format: :json)
      expect(response.parsed_body['folders']).to eq [{ 'name' => 'A', 'path' => 'A' }]
    end

    it 'rejects a path escaping the scans root' do
      get browse_scan_folders_path(path: '../secret', format: :json)
      expect(response).to have_http_status(:bad_request)
    end
  end

  describe 'workflow actions' do
    it 'flashes instead of failing when approving or postponing a folder that already moved on' do
      sf = create(:scan_folder, status: 'approved')
      post approve_scan_folder_path(sf)
      expect(response).to redirect_to(scan_folders_path)
      expect(flash[:error]).to eq I18n.t('scans.invalid_state')
      post postpone_scan_folder_path(sf), params: { expiration_year: 2030 }
      expect(flash[:error]).to eq I18n.t('scans.invalid_state')
      expect(sf.reload.status).to eq 'approved'
    end

    it 'approves a raw folder' do
      sf = create(:scan_folder)
      post approve_scan_folder_path(sf)
      expect(sf.reload.status).to eq 'approved'
    end

    it 'postpones with year-of-death fallback and tags' do
      existing = create(:folder_tag, name: 'old')
      sf = create(:scan_folder)
      post postpone_scan_folder_path(sf), params: { expiration_year: '', year_of_death: '1960',
                                                    tag_ids: [existing.id], new_tags: 'fresh, other' }
      sf.reload
      expect(sf.status).to eq 'postponed'
      expect(sf.copyright_expiration_year).to eq 2031
      expect(sf.folder_tags.map(&:name)).to match_array %w[old fresh other]
    end

    it 'adds chosen and new tags to an existing folder of any active status' do
      existing = create(:folder_tag, name: 'old')
      sf = create(:scan_folder, status: 'complete', folder_tags: [create(:folder_tag, name: 'kept')])
      post add_tags_scan_folder_path(sf), params: { tag_ids: [existing.id], new_tags: 'fresh، other' }
      sf.reload
      expect(sf.folder_tags.map(&:name)).to match_array %w[kept old fresh other]
      expect(sf.status).to eq 'complete'
      expect(flash[:notice]).to eq I18n.t('scans.tags_added')
    end

    it 'reports an error when no tag is given' do
      sf = create(:scan_folder)
      post add_tags_scan_folder_path(sf), params: { new_tags: ' , ' }
      expect(sf.reload.folder_tags).to be_empty
      expect(flash[:error]).to eq I18n.t('scans.tags_required')
    end

    it 'removes one tag from a folder, keeping its other tags and the tag itself' do
      gone = create(:folder_tag, name: 'gone')
      sf = create(:scan_folder, status: 'postponed', folder_tags: [gone, create(:folder_tag, name: 'stays')])
      other = create(:scan_folder, folder_tags: [gone])
      delete remove_tag_scan_folder_path(sf, tag_id: gone.id)
      expect(sf.reload.folder_tags.map(&:name)).to eq ['stays']
      expect(sf.status).to eq 'postponed'
      expect(other.reload.folder_tags).to eq [gone]
      expect(FolderTag.exists?(gone.id)).to be true
      expect(flash[:notice]).to eq I18n.t('scans.tag_removed', tag: 'gone')
    end

    it 'shows a remove button on the tag pills of active folders only' do
      tag = create(:folder_tag, name: 'pill')
      create(:scan_folder, name: 'gone-tagged', status: 'deleted', deleted_at: 1.day.ago, folder_tags: [tag])
      get scan_folders_path(status: 'deleted')
      expect(Nokogiri::HTML(response.body).css('.scans-tag .scans-tag-remove')).to be_empty
      create(:scan_folder, name: 'live-tagged', folder_tags: [tag])
      get scan_folders_path
      expect(Nokogiri::HTML(response.body).css('.scans-tag .scans-tag-remove').size).to eq 1
    end

    it 'offers the add-tags button on active folders only' do
      create(:scan_folder, name: 'active-one')
      create(:scan_folder, name: 'gone-one', status: 'deleted', deleted_at: 1.day.ago)
      get scan_folders_path(status: 'deleted')
      expect(Nokogiri::HTML(response.body).css('button.add-tags-btn')).to be_empty
      get scan_folders_path
      expect(Nokogiri::HTML(response.body).css('button.add-tags-btn').size).to eq 1
    end

    it 'creates a typing task with documents in natural order and completes the folder' do
      allow(ScanStorage).to receive(:list_files).and_call_original # read the files uploaded below
      sf = create(:scan_folder, status: 'approved')
      %w[file2.jpg file11.jpg ocr.docx file1.jpg].each { |n| ScanStorage.upload(sf.name, n, StringIO.new("data of #{n}")) }
      expect(ScanStorage).not_to receive(:read) # streamed to a temp file, not loaded into memory
      attached = []
      allow(Document).to receive(:create!) do |attrs|
        attached << [File.basename(attrs[:file].path), attrs[:file].read]
        attrs
      end
      post create_task_scan_folder_path(sf), params: { title: 'T', author: 'A' }
      sf.reload
      task = Task.find(sf.task_id)
      expect(task.name).to eq 'T / A'
      expect(task.kind_id).to eq 'הקלדה'
      expect(sf.status).to eq 'complete'
      expect(attached).to eq(%w[file1.jpg file2.jpg file11.jpg ocr.docx].map { |n| [n, "data of #{n}"] })
      expect(flash[:notice]).to eq I18n.t('scans.task_created')
      expect(flash[:reminder]).to eq I18n.t('scans.task_metadata_reminder')
    ensure
      FileUtils.rm_rf(ScanStorage::DiskBackend.root)
    end

    it 'refuses a second conversion and non-approved folders' do
      allow(ScanStorage).to receive(:list_files).and_return([])
      done = create(:scan_folder, status: 'approved')
      post create_task_scan_folder_path(done), params: { title: 'T', author: 'A' }
      expect { post create_task_scan_folder_path(done), params: { title: 'T', author: 'A' } }.not_to change(Task, :count)
      raw = create(:scan_folder, status: 'raw')
      expect { post create_task_scan_folder_path(raw), params: { title: 'T', author: 'A' } }.not_to change(Task, :count)
      expect(raw.reload.task_id).to be_nil
    end

    it 'refuses folders with files too large for a Document, before creating a task' do
      allow(ScanStorage).to receive(:list_files).and_return([{ name: 'big.jpg', size: ScanFolder::MAX_FILE_SIZE }])
      sf = create(:scan_folder, status: 'approved')
      expect { post create_task_scan_folder_path(sf), params: { title: 'T', author: 'A' } }.not_to change(Task, :count)
      expect(flash[:error]).to include('big.jpg')
    end

    it 'requires title and author' do
      sf = create(:scan_folder, status: 'approved')
      expect { post create_task_scan_folder_path(sf), params: { title: '', author: '' } }.not_to change(Task, :count)
      expect(sf.reload.status).to eq 'approved'
    end
  end

  describe 'file actions' do
    let(:sf) { create(:scan_folder) }

    it 'GET show as JSON returns the current title and author without listing files' do
      sf.update!(title: 'Fresh Title', author: 'Fresh Author')
      expect(ScanStorage).not_to receive(:list_files)
      get scan_folder_path(sf, format: :json)
      expect(response.parsed_body).to eq('title' => 'Fresh Title', 'author' => 'Fresh Author')
    end

    it 'PATCH update returns the new display name' do
      patch scan_folder_path(sf), params: { title: 'New T', author: 'New A' }
      expect(response.parsed_body['display_name']).to eq 'New T - New A'
    end

    it 'GET show renders the modal with thumbnails' do
      get scan_folder_path(sf)
      expect(response.body).to include('a.jpg', 'rotate-file', 'crop-file', 'delete-file')
    end

    it 'shows TIFFs through the JPEG preview and serves it' do
      sf = create(:scan_folder)
      allow(ScanStorage).to receive(:list_files).and_return([{ name: 'a.tif', size: 1 }])
      allow(ScanStorage).to receive(:presigned_url).and_return('/orig/a.tif')
      allow(ScanStorage).to receive(:preview).with(sf.name, 'a.tif').and_return('jpegdata')
      get scan_folder_path(sf)
      expect(response.body).to include("src='#{preview_scan_folder_path(sf, filename: 'a.tif')}".sub(/\?.*/, ''))
      get preview_scan_folder_path(sf, filename: 'a.tif')
      expect([response.media_type, response.body]).to eq ['image/jpeg', 'jpegdata']
    end

    it 'deletes, rotates and crops only by base filename' do
      expect(ScanStorage).to receive(:delete_file).with(sf.name, 'passwd')
      delete delete_file_scan_folder_path(sf), params: { filename: '../../passwd' }
      expect(ScanStorage).to receive(:rotate).with(sf.name, 'a.jpg')
      post rotate_file_scan_folder_path(sf), params: { filename: 'a.jpg' }
      expect(ScanStorage).to receive(:crop).with(sf.name, 'a.jpg', x: '1', y: '2', width: '3', height: '4')
      post crop_file_scan_folder_path(sf), params: { filename: 'a.jpg', x: 1, y: 2, width: 3, height: 4 }
      expect(response).to have_http_status(:success)
    end

    it 'offers splitting only for PDFs' do
      allow(ScanStorage).to receive(:list_files).and_return([{ name: 'a.jpg', size: 1 }, { name: 'b.pdf', size: 1 }])
      get scan_folder_path(sf)
      expect(response.body.scan('class="split-pdf"').size + response.body.scan("class='split-pdf'").size).to eq 1
      expect(response.body).to include(split_pdf_scan_folder_path(sf))
    end

    it 'shows a DOCX as a placeholder linking to the file, with deletion as its only operation' do
      allow(ScanStorage).to receive(:list_files).and_return([{ name: 'ocr.docx', size: 1 }, { name: 'z.jpg', size: 1 }])
      get scan_folder_path(sf)
      tiles = Nokogiri::HTML(response.body).css('.thumbs_container > .bigthumb') # siblings, not nested
      expect(tiles.size).to eq 2
      tile = tiles.first
      expect(tile.at_css('a').text).to eq 'ocr.docx'
      expect(tile.at_css('.docx-placeholder').text).to include(I18n.t('scans.docx'))
      expect(tile.css('img')).to be_empty
      expect(tile.css('button').map { |b| b['class'] }).to eq ['delete-file']
    end

    it 'splits a PDF by base filename and reports the new files' do
      expect(ScanStorage).to receive(:split_pdf).with(sf.name, 'b.pdf').and_return(%w[b-1.png b-2.png])
      post split_pdf_scan_folder_path(sf), params: { filename: '../b.pdf' }
      expect(response).to have_http_status(:success)
      expect(response.parsed_body['files']).to eq %w[b-1.png b-2.png]
      expect(response.parsed_body['message']).to eq I18n.t('scans.split_pdf_done', count: 2)
    end

    it 'reports split failures' do
      allow(ScanStorage).to receive(:split_pdf).and_raise(ScanStorage::SplitError, 'boom')
      post split_pdf_scan_folder_path(sf), params: { filename: 'b.pdf' }
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to include('boom')
    end

    it 'saves title and author' do
      patch scan_folder_path(sf), params: { title: 'Tt', author: 'Au' }
      expect([sf.reload.title, sf.author]).to eq %w[Tt Au]
    end
  end
end

RSpec.describe 'ScanFolders disk file serving', type: :request do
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
  end

  it 'uploads via the form and serves the stored file' do
    file = fixture_file_upload('spec/fixtures/files/scan.jpg', 'image/jpeg')
    post scan_folders_path, params: { name: 'disk1', files: [file] }
    expect(ScanFolder.find_by(name: 'disk1')).to be_present
    get file_scan_folders_path(folder: 'disk1', filename: 'scan.jpg')
    expect(response).to have_http_status(:success)
    get file_scan_folders_path(folder: '..', filename: 'passwd')
    expect(response).to have_http_status(:not_found)
  end

  describe 'DELETE /scan_folders/:id' do
    it 'soft-deletes, keeping the record and its files' do
      sf = create(:scan_folder, status: 'approved')
      expect(ScanStorage).not_to receive(:delete_direct_files)
      delete scan_folder_path(sf)
      expect(response).to redirect_to(scan_folders_path)
      expect(sf.reload.status).to eq 'deleted'
      expect(sf.deleted_at).to be_within(1.minute).of(Time.zone.now)
    end

    it 'refuses folders still uploading' do
      sf = create(:scan_folder, status: 'uploading')
      delete scan_folder_path(sf)
      expect(sf.reload.status).to eq 'uploading'
      expect(flash[:error]).to eq I18n.t('scans.invalid_state')
    end
  end
end
