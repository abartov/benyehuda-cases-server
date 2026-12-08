require 'rails_helper'

RSpec.describe 'User profile form', type: :request do
  let(:user) { create(:user, :active_user) }

  before do
    post '/user_sessions', params: { user_session: { email: user.email, password: 'qweqwe' } }
  end

  describe 'GET /users/:id/edit' do
    it 'renders the form with the translated id-number label' do
      get edit_user_path(user)

      expect(response).to have_http_status(:success)
      expect(response.body).to include(User.human_attribute_name(:zehut))
    end
  end
end