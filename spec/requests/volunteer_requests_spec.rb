require 'rails_helper'

RSpec.describe 'VolunteerRequests', type: :request do
  let(:user) { create(:user, :active_user) }

  before do
    post '/user_sessions', params: { user_session: { email: user.email, password: 'qweqwe' } }
  end

  describe 'GET /volunteer_requests/new' do
    it 'renders the form with the translated id-number label' do
      get new_volunteer_request_path

      expect(response).to have_http_status(:success)
      expect(response.body).to include(User.human_attribute_name(:zehut))
    end
  end
end