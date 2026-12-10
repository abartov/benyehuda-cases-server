require 'rails_helper'

RSpec.describe UserHelper, type: :helper do
  describe '#email_notifications' do
    it 'omits an email frequency that has no translation key' do
      user = build(:user, email_frequency: 'hourly', notify_on_comments: false, notify_on_status: false)

      expect(helper.email_notifications(user)).to eq(I18n.t('notifications.none'))
    end
  end
end