require 'rails_helper'

RSpec.describe "Projects", type: :request do
  describe "GET /projects" do
    it "works! (now write some real specs)" do
      get projects_path
      expect(response).to have_http_status(200)
    end
  end

  describe "GET /projects/new" do
    it "renders the form with translated attribute labels" do
      get new_project_path

      expect(response).to have_http_status(:success)
      expect(response.body).to include(Project.human_attribute_name(:name))
      expect(response.body).to include(Project.human_attribute_name(:description))
      expect(response.body).to include(Project.human_attribute_name(:status))
    end
  end
end
