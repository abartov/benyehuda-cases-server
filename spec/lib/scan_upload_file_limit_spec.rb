require 'rails_helper'

RSpec.describe ScanUploadFileLimit do
  let(:error) { Rack::Multipart::MultipartPartLimitError.new('Maximum file multiparts in content reached') }
  let(:failing_app) { ->(_env) { raise error } }

  it 'lets Rack accept exactly MAX_FILES files per request' do
    expect(Rack::Utils.multipart_file_limit).to eq described_class::MAX_FILES + 1 # Rack refuses the limit-th file
    expect(described_class::MAX_FILES).to eq 1000
  end

  it 'sends a raw-scan upload with too many files back to the form' do
    status, headers, = described_class.new(failing_app).call(Rack::MockRequest.env_for('/scan_folders', method: 'POST'))
    expect(status).to eq 303
    expect(headers['location']).to eq '/scan_folders/new?error=too_many_files'
  end

  it 'leaves the error alone for other requests' do
    env = Rack::MockRequest.env_for('/documents', method: 'POST')
    expect { described_class.new(failing_app).call(env) }.to raise_error(Rack::Multipart::MultipartPartLimitError)
  end

  it 'passes other requests through untouched' do
    app = ->(_env) { [200, {}, ['ok']] }
    expect(described_class.new(app).call(Rack::MockRequest.env_for('/scan_folders', method: 'POST'))).to eq [200, {}, ['ok']]
  end
end
