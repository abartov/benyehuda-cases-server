require 'rails_helper'

RSpec.describe ScanStorage::DiskBackend do
  around do |ex|
    old = ScanStorage.instance_variable_get(:@backend)
    ScanStorage.backend = described_class.new
    ex.run
    FileUtils.rm_rf(described_class.root)
    ScanStorage.backend = old
  end

  it 'round-trips upload, list, read, delete' do
    ScanStorage.upload('f', 'file2.jpg', StringIO.new('b'))
    ScanStorage.upload('f', 'file10.jpg', StringIO.new('cc'))
    ScanStorage.upload('g', 'x.jpg', StringIO.new('d'))
    expect(ScanStorage.list_files('f').map { |x| [x[:name], x[:size]] }).to eq [['file2.jpg', 1], ['file10.jpg', 2]]
    expect(ScanStorage.read('f', 'file2.jpg')).to eq 'b'
    expect(ScanStorage.folder_exists?('f')).to be true
    ScanStorage.delete_file('f', 'file2.jpg')
    expect(ScanStorage.list_files('f').size).to eq 1
    ScanStorage.delete_folder('f')
    expect(ScanStorage.folder_exists?('f')).to be false
    expect(ScanStorage.folder_exists?('g')).to be true
  end

  it 'downloads a scan into a temp file named after it, removed afterwards' do
    ScanStorage.upload('f', 'page 1.tif', StringIO.new('scan-bytes'))
    path = nil
    ScanStorage.download('f', 'page 1.tif') do |file|
      path = file.path
      expect(File.basename(path)).to eq 'page 1.tif'
      expect(file.read).to eq 'scan-bytes'
    end
    expect(File.exist?(path)).to be false
  end

  it 'browses one level of folders and files' do
    ScanStorage.upload('A', 'a.jpg', StringIO.new('1'))
    ScanStorage.upload('A/B10', 'b.jpg', StringIO.new('2'))
    ScanStorage.upload('A/B2/C', 'c.jpg', StringIO.new('3'))
    expect(ScanStorage.browse('')).to eq(folders: ['A'], files: [])
    expect(ScanStorage.browse('A')).to eq(folders: %w[B2 B10], files: ['a.jpg'])
    expect(ScanStorage.browse('missing')).to eq(folders: [], files: [])
  end

  it 'does not list directories holding no files, as S3 has no such folders' do
    ScanStorage.upload('A/kept', 'a.jpg', StringIO.new('1'))
    ScanStorage.upload('A/emptied', 'b.jpg', StringIO.new('2'))
    ScanStorage.delete_file('A/emptied', 'b.jpg')
    FileUtils.mkdir_p(described_class.root.join('raw_scans', 'A', 'hollow', 'deeper'))
    expect(ScanStorage.browse('A')[:folders]).to eq ['kept']
  end

  it 'deletes only a folder\'s direct files, leaving nested folders alone' do
    ScanStorage.upload('A', 'a.jpg', StringIO.new('1'))
    ScanStorage.upload('A/B', 'b.jpg', StringIO.new('2'))
    ScanStorage.delete_direct_files('A')
    expect(ScanStorage.list_files('A')).to be_empty
    expect(ScanStorage.list_files('A/B').size).to eq 1
  end

  it 'renders a JPEG preview of a TIFF with the same dimensions' do
    Tempfile.create(['p', '.tif']) do |f|
      MiniMagick::Tool::Convert.new { |c| c.size '40x20'; c << 'xc:red'; c << f.path }
      ScanStorage.upload('t', 'p.tif', StringIO.new(File.binread(f.path)))
    end
    img = MiniMagick::Image.read(ScanStorage.preview('t', 'p.tif'))
    expect([img.type, img.width, img.height]).to eq ['JPEG', 40, 20]
  end

  it 'rejects an unsupported SCAN_STORAGE value rather than falling back to disk' do
    ScanStorage.backend = nil
    stub_const('ENV', ENV.to_hash.merge('SCAN_STORAGE' => 's33'))
    expect { ScanStorage.backend }.to raise_error(ArgumentError, /s33/)
  end

  it 'refuses keys escaping the root' do
    expect { described_class.new.path_for('../../etc/passwd') }.to raise_error(ArgumentError)
  end

  it 'builds a servable url' do
    ScanStorage.upload('a b', 'p.jpg', StringIO.new('x'))
    expect(ScanStorage.presigned_url('a b', 'p.jpg')).to start_with('/scan_folders/file?')
    expect(ScanStorage.disk_path('a b', 'p.jpg')).to be_file
  end

  describe '.split_pdf' do
    before { ScanStorage.upload('s', 'book.pdf', StringIO.new(blank_pdf(pages: 3, width: 72, height: 144))) }

    it 'adds one PNG per page at 200 DPI to the same folder, keeping the PDF' do
      expect(ScanStorage.split_pdf('s', 'book.pdf')).to eq %w[book-1.png book-2.png book-3.png]
      expect(ScanStorage.list_files('s').map { |f| f[:name] }).to eq %w[book-1.png book-2.png book-3.png book.pdf]
      img = MiniMagick::Image.read(ScanStorage.read('s', 'book-2.png'))
      expect([img.type, img.width, img.height]).to eq ['PNG', 200, 400] # 1"x2" page at 200 DPI
    end

    it 'runs mutool convert with the configured resolution' do
      expect(Open3).to receive(:capture3)
        .with('mutool', 'convert', '-O', 'resolution=200', '-o', end_with('/page-%d.png'), end_with('.pdf'))
        .and_call_original
      ScanStorage.split_pdf('s', 'book.pdf')
    end

    it 'refuses to overwrite existing files, writing nothing' do
      ScanStorage.upload('s', 'book-2.png', StringIO.new('mine'))
      expect { ScanStorage.split_pdf('s', 'book.pdf') }.to raise_error(ScanStorage::SplitError, /book-2\.png/)
      expect(ScanStorage.list_files('s').map { |f| f[:name] }).to eq %w[book-2.png book.pdf]
      expect(ScanStorage.read('s', 'book-2.png')).to eq 'mine'
    end

    it 'removes the pages it uploaded when a later upload fails, so a retry succeeds' do
      calls = 0
      allow(ScanStorage.backend).to receive(:put).and_wrap_original do |m, *args|
        calls += 1
        raise 'S3 hiccup' if calls == 2

        m.call(*args)
      end
      expect { ScanStorage.split_pdf('s', 'book.pdf') }.to raise_error(ScanStorage::SplitError, /S3 hiccup/)
      expect(ScanStorage.list_files('s').map { |f| f[:name] }).to eq %w[book.pdf]

      calls = 10
      expect(ScanStorage.split_pdf('s', 'book.pdf')).to eq %w[book-1.png book-2.png book-3.png]
    end

    it 'waits for (and gives up on) another split holding the folder lock, writing nothing' do
      stub_const('ScanStorage::SPLIT_LOCK_TIMEOUT', 0)
      other = Mysql2::Client.new(**ActiveRecord::Base.connection_db_config.configuration_hash.symbolize_keys)
      lock = other.escape("scan_split:#{Digest::SHA1.hexdigest('s')}")
      other.query("SELECT GET_LOCK('#{lock}', 0)")
      expect { ScanStorage.split_pdf('s', 'book.pdf') }
        .to raise_error(ScanStorage::SplitError, I18n.t('scans.split_pdf_busy'))
      expect(ScanStorage.list_files('s').map { |f| f[:name] }).to eq %w[book.pdf]
      other.query("SELECT RELEASE_LOCK('#{lock}')")
      expect(ScanStorage.split_pdf('s', 'book.pdf').size).to eq 3
    ensure
      other&.close
    end

    it 'reports a broken PDF' do
      ScanStorage.upload('s', 'bad.pdf', StringIO.new('not a pdf'))
      expect { ScanStorage.split_pdf('s', 'bad.pdf') }.to raise_error(ScanStorage::SplitError)
      expect(ScanStorage.list_files('s').map { |f| f[:name] }).to eq %w[bad.pdf book.pdf]
    end

    it 'reports a missing mutool binary' do
      allow(Open3).to receive(:capture3).and_raise(Errno::ENOENT, 'mutool')
      expect { ScanStorage.split_pdf('s', 'book.pdf') }.to raise_error(ScanStorage::SplitError, /mutool/)
    end

    it 'rejects non-PDF files' do
      expect { ScanStorage.split_pdf('s', 'a.jpg') }.to raise_error(ArgumentError)
    end
  end
  describe 'empty folders' do
    it 'creates a folder that exists, is browsable, and holds no files' do
      ScanStorage.create_folder('Top')
      ScanStorage.create_folder('Top/Sub')
      expect(ScanStorage.folder_exists?('Top')).to be true
      expect(ScanStorage.folder_exists?('Top/Sub')).to be true
      expect(ScanStorage.browse('')).to eq(folders: ['Top'], files: [])
      expect(ScanStorage.browse('Top')).to eq(folders: ['Sub'], files: [])
      expect(ScanStorage.browse('Top/Sub')).to eq(folders: [], files: [])
      expect(ScanStorage.list_files('Top/Sub')).to eq []
      expect(ScanStorage.discover_folders).to eq []
    end

    it 'keeps the folder listed after files are added and removed under it' do
      ScanStorage.create_folder('P')
      ScanStorage.upload('P/book', 'a.jpg', StringIO.new('1'))
      expect(ScanStorage.browse('P')).to eq(folders: ['book'], files: [])
      expect(ScanStorage.discover_folders).to eq [['P/book', ['P']]]
      ScanStorage.delete_folder('P/book')
      expect(ScanStorage.browse('')).to eq(folders: ['P'], files: [])
    end

    it 'does not mistake a folder named like a scan for a scan' do
      ScanStorage.create_folder('empty.jpg')
      ScanStorage.create_folder('Publisher')
      ScanStorage.create_folder('Publisher/Series.pdf')
      expect(ScanStorage.discover_folders).to eq []
      expect(ScanStorage.list_files('Publisher')).to eq []
      expect(ScanStorage.browse('Publisher')).to eq(folders: ['Series.pdf'], files: [])
      expect(SyncScanFolders.call).to eq 0
    end

    it 'is removed by deleting the folder' do
      ScanStorage.create_folder('gone')
      ScanStorage.delete_folder('gone')
      expect(ScanStorage.folder_exists?('gone')).to be false
    end

    it 'rejects invalid paths' do
      ['', '../x', 'a//b', '.hidden'].each do |bad|
        expect { ScanStorage.create_folder(bad) }.to raise_error(ArgumentError), bad.inspect
        expect { ScanStorage.delete_empty_folder(bad) }.to raise_error(ArgumentError), bad.inspect
      end
    end

    it 'tells empty folders from ones holding anything, or missing ones' do
      ScanStorage.create_folder('E')
      ScanStorage.create_folder('Parent')
      ScanStorage.create_folder('Parent/Kid')
      ScanStorage.upload('Files', 'a.jpg', StringIO.new('1'))
      expect(ScanStorage.empty_folder?('E')).to be true
      expect(ScanStorage.empty_folder?('Parent/Kid')).to be true
      expect(ScanStorage.empty_folder?('Parent')).to be false
      expect(ScanStorage.empty_folder?('Files')).to be false
      expect(ScanStorage.empty_folder?('missing')).to be false
    end

    it 'deletes an empty folder, leaving its parent' do
      ScanStorage.create_folder('Parent')
      ScanStorage.create_folder('Parent/Kid')
      ScanStorage.delete_empty_folder('Parent/Kid')
      expect(ScanStorage.folder_exists?('Parent/Kid')).to be false
      expect(ScanStorage.browse('')).to eq(folders: ['Parent'], files: [])
      expect(ScanStorage.browse('Parent')).to eq(folders: [], files: [])
      ScanStorage.create_folder('Parent/Kid') # can be created again
      expect(ScanStorage.empty_folder?('Parent/Kid')).to be true
    end

    it 'never deletes anything under the folder, which then stays' do
      ScanStorage.create_folder('P')
      ScanStorage.upload('P/book', 'a.jpg', StringIO.new('1'))
      ScanStorage.delete_empty_folder('P')
      expect(ScanStorage.list_files('P/book').map { |f| f[:name] }).to eq ['a.jpg']
      expect(ScanStorage.browse('')).to eq(folders: ['P'], files: [])
    end
  end
end
