require 'rails_helper'

RSpec.describe TabsHelper do
  describe 'TABS' do
    it 'resolves every tab title through I18n' do
      TabsHelper::TABS.each do |tab|
        expect(I18n.t(tab[:title])).to be_a(String)
      end
    end
  end
end