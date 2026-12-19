require 'rails_helper'

RSpec.describe Document, type: :model do
  describe 'attachment size limit' do
    def size_errors(bytes)
      doc = Document.new(file_file_name: 'scan.pdf', file_file_size: bytes)
      doc.valid?
      doc.errors[:file] + doc.errors[:file_file_size]
    end

    it 'accepts files just under 300 MB' do
      expect(size_errors(300.megabytes - 1)).to be_empty
    end

    it 'rejects files of 300 MB or more' do
      expect(size_errors(300.megabytes)).not_to be_empty
    end
  end
end
