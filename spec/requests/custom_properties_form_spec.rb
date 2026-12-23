require 'rails_helper'

# Custom property inputs are submitted under the names the forms render; Rack 3 stopped
# tolerating the malformed task[task_properties[61]][custom_value] names they used to have.
# These specs submit the rendered names verbatim, so Rack's real parsing is exercised.
RSpec.describe 'Custom property form fields', type: :request do
  FIELD_NAME = /\A(\w+)\[(\w+_properties)\]\[(\d+)\]\[custom_value\]\z/

  def property_field_names(association)
    Nokogiri::HTML(response.body).css('input, textarea, select').map { |e| e['name'] }.compact
            .select { |n| n.include?(association) }.uniq
  end

  def form_body(values)
    values.map { |name, value| "#{CGI.escape(name)}=#{CGI.escape(value)}" }.join('&')
  end

  def submit(method, path, values)
    send(method, path, params: form_body(values), headers: { 'CONTENT_TYPE' => 'application/x-www-form-urlencoded' })
  end

  describe 'admin task form' do
    let(:admin) { create(:user, :admin, :active_user) }
    let(:task) { create(:task) }

    before do
      allow_any_instance_of(ApplicationController).to receive(:require_user).and_return(true)
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
      allow_any_instance_of(Task).to receive(:delayed_notify_on_changes)
    end

    it 'renders well-formed names and saves the submitted values' do
      get edit_admin_task_path(task)
      names = property_field_names('task_properties')
      expect(names).not_to be_empty
      expect(names).to all(match(FIELD_NAME))

      instructions = names.find { |n| n.include?('[61]') }
      submit(:patch, admin_task_path(task), names.to_h { |n| [n, ''] }.merge(instructions => 'special instructions'))

      expect(response).not_to have_http_status(:internal_server_error)
      expect(task.reload.task_properties.detect { |p| p.property_id == 61 }&.custom_value).to eq 'special instructions'

      get edit_admin_task_path(task) # and shows it again when reopened
      expect(response.body).to include('special instructions')
    end
  end

  describe 'user profile form' do
    let(:user) { create(:user, :active_user) }

    before do
      post '/user_sessions', params: { user_session: { email: user.email, password: 'qweqwe' } }
    end

    it 'renders well-formed names and saves the submitted values' do
      get edit_user_path(user)
      names = property_field_names('user_properties')
      expect(names).not_to be_empty
      expect(names).to all(match(FIELD_NAME))

      address = names.find { |n| n.include?('[1]') }
      submit(:patch, user_path(user), names.to_h { |n| [n, ''] }.merge(address => '1 Herzl St.'))

      expect(response).to have_http_status(:ok)
      expect(user.reload.user_properties.detect { |p| p.property_id == 1 }&.custom_value).to eq '1 Herzl St.'
    end
  end
end
