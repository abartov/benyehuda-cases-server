require 'rails_helper'

RSpec.describe ScanStorage do
  let(:client) { Aws::S3::Client.new(stub_responses: true, region: 'us-east-1') }

  before { described_class.client = client }
  after { described_class.client = nil }

  def stub_keys(*keys)
    client.stub_responses(:list_objects_v2, contents: keys.map { |k| { key: "raw_scans/#{k}", size: 10 } },
                                            is_truncated: false)
  end

  it 'sorts naturally' do
    stub_keys('f/file11.jpg', 'f/file2.jpg', 'f/file1.jpg', 'f/notes.txt', 'f/sub/x.jpg')
    expect(described_class.list_files('f').map { |f| f[:name] }).to eq %w[file1.jpg file2.jpg file11.jpg]
  end

  it 'discovers folders holding scans with their ancestors' do
    stub_keys('עם עובד/A/1.jpg', 'עם עובד/B/1.pdf', 'עם עובד/readme.txt', 'solo/1.png')
    expect(described_class.discover_folders).to match_array [['עם עובד/A', ['עם עובד']], ['עם עובד/B', ['עם עובד']],
                                                             ['solo', []]]
  end

  it 'accepts Word (DOCX) files alongside scans, though not as images' do
    stub_keys('f/1.jpg', 'f/text.DOCX', 'f/old.doc', 'ocr-only/text.docx')
    expect(described_class.list_files('f').map { |f| f[:name] }).to eq %w[1.jpg text.DOCX]
    expect(described_class.discover_folders).to match_array [['f', []], ['ocr-only', []]]
    expect(described_class.docx_file?('text.DOCX')).to be true
    expect(described_class.docx_file?('1.jpg')).to be false
    expect(described_class.image_file?('text.docx')).to be false
  end

  it 'downloads a scan by streaming it to disk rather than into memory' do
    client.stub_responses(:get_object, body: 'scan-bytes')
    expect(client).to receive(:get_object).with(hash_including(key: 'raw_scans/f/1.jpg', response_target: kind_of(String)))
                                          .and_call_original
    ScanStorage.download('f', '1.jpg') { |file| expect(file.read).to eq 'scan-bytes' }
  end

  it 'deletes a folder' do
    stub_keys('f/1.jpg', 'f/2.jpg')
    expect(client).to receive(:delete_objects).and_call_original
    described_class.delete_folder('f')
  end

  it 'raises when S3 reports per-object delete failures' do
    stub_keys('f/1.jpg')
    client.stub_responses(:delete_objects, errors: [{ key: 'raw_scans/f/1.jpg', code: 'AccessDenied', message: 'no' }])
    expect { described_class.delete_folder('f') }.to raise_error(ScanStorage::S3Backend::DeleteError, /1\.jpg.*AccessDenied/)
  end

  it 'browses one level, with subfolders and files naturally sorted' do
    client.stub_responses(:list_objects_v2, lambda { |ctx|
      expect(ctx.params).to include(prefix: 'raw_scans/A/', delimiter: '/')
      { contents: [{ key: 'raw_scans/A/', size: 0 }, { key: 'raw_scans/A/p10.jpg', size: 1 },
                   { key: 'raw_scans/A/p2.jpg', size: 1 }],
        common_prefixes: [{ prefix: 'raw_scans/A/x11/' }, { prefix: 'raw_scans/A/x2/' }], is_truncated: false }
    })
    expect(described_class.browse('A')).to eq(folders: %w[x2 x11], files: %w[p2.jpg p10.jpg])
  end

  it 'browses the root when given a blank path' do
    client.stub_responses(:list_objects_v2, lambda { |ctx|
      expect(ctx.params[:prefix]).to eq 'raw_scans/'
      { contents: [], common_prefixes: [{ prefix: 'raw_scans/top/' }], is_truncated: false }
    })
    expect(described_class.browse('')).to eq(folders: %w[top], files: [])
  end

  it 'accepts only relative folder paths without dot segments' do
    expect(described_class.valid_folder_path?('עם עובד/1950')).to be true
    ['', '/abs', 'a/../b', 'a/./b', '.hidden', 'a//b', 'a/'].each do |bad|
      expect(described_class.valid_folder_path?(bad)).to be(false), bad.inspect
    end
  end

  it 'refuses to browse an invalid path' do
    expect { described_class.browse('../x') }.to raise_error(ArgumentError)
  end

  it 'refuses to rotate non-images' do
    expect { described_class.rotate('f', 'a.pdf') }.to raise_error(ArgumentError)
  end

  it 'creates an empty folder as a zero-byte folder marker' do
    expect(client).to receive(:put_object).with(hash_including(key: 'raw_scans/עם עובד/new/')).and_call_original
    described_class.create_folder('עם עובד/new')
  end

  it 'deletes only the folder marker of an empty folder' do
    expect(client).to receive(:delete_object).with(hash_including(key: 'raw_scans/a/b/')).and_call_original
    expect(client).not_to receive(:delete_objects)
    described_class.delete_empty_folder('a/b')
  end

  it 'counts a folder as empty only if its marker is all it holds' do
    stub_keys('e/')
    expect(described_class.empty_folder?('e')).to be true
    stub_keys('e/', 'e/x.jpg')
    expect(described_class.empty_folder?('e')).to be false
    stub_keys
    expect(described_class.empty_folder?('e')).to be false
  end

  it 'treats a folder marker as an existing folder that holds no scans' do
    stub_keys('empty/')
    expect(described_class.folder_exists?('empty')).to be true
    expect(described_class.list_files('empty')).to eq []
    expect(described_class.discover_folders).to eq []
  end

  it 'does not mistake folder markers named like scans for scans' do
    stub_keys('Publisher/Series.pdf/', 'empty.jpg/')
    expect(described_class.discover_folders).to eq []
    expect(described_class.list_files('Publisher')).to eq []
  end

end
