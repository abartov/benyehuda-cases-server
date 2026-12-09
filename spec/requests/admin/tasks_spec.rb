require 'rails_helper'

RSpec.describe "Admin::Tasks", type: :request do
  let(:admin_user) { create(:user, :admin, :active_user) }
  let(:regular_user) { create(:user, :volunteer, :active_user) }
  let(:editor)      { create(:user, :editor, :active_user) }
  let(:volunteer)   { create(:user, :volunteer, :active_user) }
  let(:project) { create(:project, name: "Test Project") }

  before do
    allow_any_instance_of(ApplicationController).to receive(:require_user).and_return(true)
    allow_any_instance_of(Task).to receive(:delayed_notify_on_changes)
  end

  # ── admin task form rendering ─────────────────────────────────────────────

  describe 'GET /admin/tasks/new' do
    before do
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin_user)
    end

    it 'renders the shared task form with translated labels' do
      get new_admin_task_path

      expect(response).to have_http_status(:success)
      expect(response.body).to include(I18n.t('tasks.form.do_not_publish'))
      expect(response.body).to include(I18n.t('tasks.form.do_not_assign'))
      expect(response.body).to include(I18n.t('remove'))
    end
  end

  # ── flash messages ────────────────────────────────────────────────────────

  describe 'POST /admin/tasks' do
    before do
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin_user)
      # the anniversary notice would otherwise occupy flash[:notice] and mask the controller's message
      allow_any_instance_of(ApplicationController).to receive(:check_anniversary)
    end

    it 'creates the task and interpolates its name into the notice' do
      expect {
        post admin_tasks_path, params: { task: { name: 'New Admin Task', kind_id: 'הקלדה', difficulty: 'normal' } }
      }.to change(Task, :count).by(1)

      expect(flash[:notice]).to eq(I18n.t('flash.admin.tasks.create.notice', task_name: 'New Admin Task'))
    end
  end

  describe 'PUT /admin/tasks/:id' do
    before do
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin_user)
      allow_any_instance_of(ApplicationController).to receive(:check_anniversary)
    end

    it 'interpolates the task name into the notice' do
      task = create(:task, name: 'Renamable Task')

      put admin_task_path(task), params: { task: { name: 'Renamed Task' } }

      expect(flash[:notice]).to eq(I18n.t('flash.admin.tasks.update.notice', task_name: 'Renamed Task'))
    end
  end

  # ── admin tasks list sorting ──────────────────────────────────────────────

  describe 'GET /admin/tasks (index sorting)' do
    before do
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin_user)
    end

    context 'sorting by documents_count' do
      let!(:task_few)  { create(:task, name: 'FewFilesAdminTask',  documents_count: 1) }
      let!(:task_many) { create(:task, name: 'ManyFilesAdminTask', documents_count: 9) }

      it 'sorts ascending' do
        get admin_tasks_path, params: { order_by: { property: 'tasks.documents_count', dir: 'ASC' } }

        expect(response).to have_http_status(:success)
        expect(response.body.index('FewFilesAdminTask')).to be < response.body.index('ManyFilesAdminTask')
      end

      it 'sorts descending' do
        get admin_tasks_path, params: { order_by: { property: 'tasks.documents_count', dir: 'DESC' } }

        expect(response).to have_http_status(:success)
        expect(response.body.index('ManyFilesAdminTask')).to be < response.body.index('FewFilesAdminTask')
      end
    end

    context 'sorting by kind_id' do
      let!(:task_typing)   { create(:task, name: 'TypingTask',   kind_id: :הקלדה) }
      let!(:task_proofing) { create(:task, name: 'ProofingTask', kind_id: :הגהה) }

      it 'does not raise a SQL error' do
        expect {
          get admin_tasks_path, params: { order_by: { property: 'tasks.kind_id', dir: 'ASC' } }
        }.not_to raise_error
        expect(response).to have_http_status(:success)
      end
    end

    context 'SQL injection attempt in order_by property' do
      let!(:task_a) { create(:task, name: 'TaskAlpha') }

      it 'ignores a crafted property and returns tasks unsorted' do
        expect {
          get admin_tasks_path, params: { order_by: { property: '1; DROP TABLE tasks--', dir: 'ASC' } }
        }.not_to raise_error
        expect(response).to have_http_status(:success)
        expect(response.body).to include('TaskAlpha')
      end
    end
  end

  # ── cascade ready_to_publish via admin state override ────────────────────

  describe "PUT /admin/tasks/:id (admin_state set to ready_to_publish)" do
    before do
      allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin_user)
    end

    def other_task_creat_task(kind:)
      create(:task, kind_id: kind, state: 'other_task_creat', editor: editor, assignee: volunteer)
    end

    context 'when a הגהה task is set to ready_to_publish and its parent הקלדה is eligible' do
      let!(:parent_typing)  { other_task_creat_task(kind: :הקלדה) }
      let!(:proofing_task)  { create(:task, kind_id: :הגהה, state: 'assigned',
                                     editor: editor, assignee: volunteer,
                                     parent_id: parent_typing.id) }

      it 'also transitions the parent הקלדה task to ready_to_publish' do
        put admin_task_path(proofing_task),
            params: { task: { admin_state: 'ready_to_publish' } }

        expect(parent_typing.reload.state).to eq('ready_to_publish')
      end
    end

    context 'when the task was already ready_to_publish (no state change)' do
      let!(:parent_typing) { other_task_creat_task(kind: :הקלדה) }
      let!(:proofing_task) { create(:task, kind_id: :הגהה, state: 'ready_to_publish',
                                    editor: editor, assignee: volunteer,
                                    parent_id: parent_typing.id) }

      it 'does not cascade (parent remains unchanged)' do
        put admin_task_path(proofing_task),
            params: { task: { admin_state: 'ready_to_publish' } }

        expect(parent_typing.reload.state).to eq('other_task_creat')
      end
    end

    context 'when an עריכה_טכנית task is set to ready_to_publish with a הגהה → הקלדה chain' do
      let!(:grandparent_typing) { other_task_creat_task(kind: :הקלדה) }
      let!(:parent_proofing) do
        other_task_creat_task(kind: :הגהה).tap { |t| t.update_column(:parent_id, grandparent_typing.id) }
      end
      let!(:tech_edit_task) { create(:task, kind_id: :עריכה_טכנית, state: 'assigned',
                                     editor: editor, assignee: volunteer,
                                     parent_id: parent_proofing.id) }

      it 'transitions both ancestor tasks to ready_to_publish' do
        put admin_task_path(tech_edit_task),
            params: { task: { admin_state: 'ready_to_publish' } }

        expect(parent_proofing.reload.state).to eq('ready_to_publish')
        expect(grandparent_typing.reload.state).to eq('ready_to_publish')
      end
    end
  end

  describe "GET /tasks/:id/start_ingestion" do
    let(:task) { create(:approved_task, name: "Test Task", genre: "שירה", source: "Test Publisher") }
    let(:volunteer_user) { create(:user, :volunteer, :active_user) }
    let!(:document) do
      create(:document,
             task: task,
             user_id: volunteer_user.id,
             document_type: 'maintext',
             file_file_name: 'test.docx')
    end

    before do
      # Mock Paperclip URL to return a .docx URL
      allow_any_instance_of(Paperclip::Attachment).to receive(:url).and_return('https://s3.example.com/test.docx')
    end

    context "when user is admin" do
      before do
        allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin_user)
      end

      context "when task has an associated project" do
        before do
          task.update(project: project)
        end

        it "includes tasks_project_id in the response" do
          get task_start_ingestion_path(task), xhr: true

          expect(response).to have_http_status(:success)
          expect(response.body).to include("ingestible[tasks_project_id]")
          expect(response.body).to include("value=\"#{project.id}\"")
        end

        it "includes other required fields" do
          get task_start_ingestion_path(task), xhr: true

          expect(response.body).to include("ingestible[title]")
          expect(response.body).to include(task.name)
          expect(response.body).to include("ingestible[genre]")
          expect(response.body).to include("ingestible[publisher]")
        end
      end

      context "when task has no associated project" do
        before do
          task.update(project: nil)
        end

        it "does not include tasks_project_id in the response" do
          get task_start_ingestion_path(task), xhr: true

          expect(response).to have_http_status(:success)
          expect(response.body).not_to include("ingestible[tasks_project_id]")
        end

        it "still includes other required fields" do
          get task_start_ingestion_path(task), xhr: true

          expect(response.body).to include("ingestible[title]")
          expect(response.body).to include(task.name)
          expect(response.body).to include("ingestible[genre]")
          expect(response.body).to include("ingestible[publisher]")
        end
      end

      context "when task has no .docx file" do
        before do
          document.update(file_file_name: 'test.doc')
          allow_any_instance_of(Paperclip::Attachment).to receive(:url).and_return('https://s3.example.com/test.doc')
        end

        it "shows error message" do
          get task_start_ingestion_path(task), xhr: true

          expect(response).to have_http_status(:success)
          expect(response.body).to include("לא נמצא קובץ DOCX")
        end
      end
    end

    context "when user is not admin" do
      before do
        allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(regular_user)
      end

      it "denies access" do
        # The before_action :require_admin will redirect or deny access
        # The exact behavior depends on the require_admin implementation
        get task_start_ingestion_path(task), xhr: true

        # Expecting unauthorized or redirect
        expect(response).not_to have_http_status(:success)
      end
    end
  end
end
